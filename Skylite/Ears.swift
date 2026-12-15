import AVFoundation
import Speech

/// On-device speech recognition with one continuous mic session. An utterance ends after a short silence.
/// Errors stop listening and are reported; nothing restarts by itself.
@MainActor final class Ears {
    var onPartial: (String) -> Void = { _ in }
    var onUtterance: (String) -> Void = { _ in }
    var onStatus: (String) -> Void = { _ in }
    var onError: (String) -> Void = { _ in }
    var silence = 0.9  // Shorter splits commands at a natural pause

    /// How loud the voice is right now, 0 to 1.
    var level: Float { feeder?.level ?? 0 }

    /// Ignores sound without ending the session.
    var muted = false { didSet { feeder?.muted = muted } }

    private var engine: AVAudioEngine?
    private var feeder: Feeder?
    private var deviceChange: NSObjectProtocol?
    private var started = Date.distantPast
    private var analyzer: SpeechAnalyzer?
    private var work: Task<Void, Never>?
    private var endpoint: Task<Void, Never>?
    private var settled = ""   // Final text of the current utterance
    private var volatile = ""  // Text still being revised
    private var lastResult = Date()

    func start() {
        stop()
        started = Date()
        work = Task {
            do {
                guard await AVCaptureDevice.requestAccess(for: .audio) else { throw ModelError("Microphone permission denied") }
                let engine = AVAudioEngine()
                let input = engine.inputNode
                try await run(format: input.outputFormat(forBus: 0)) { feeder in
                    feeder.tap(input)
                    try engine.start()
                    self.engine = engine
                    self.watchDevice(engine)
                }
            } catch {
                guard !Task.isCancelled else { return }
                stop()
                onError("Listening failed: \(error.localizedDescription)")
            }
        }
    }

    /// Transcribes until cancelled. `begin` starts the audio source.
    func run(format: AVAudioFormat, begin: (Feeder) throws -> Void) async throws {
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US")) else {
            throw ModelError("On-device speech recognition is unavailable on this Mac")
        }
        func makeTranscriber() -> SpeechTranscriber {
            SpeechTranscriber(locale: locale, transcriptionOptions: [],
                              reportingOptions: [.volatileResults], attributeOptions: [])
        }
        let first = makeTranscriber()
        if let install = try await AssetInventory.assetInstallationRequest(supporting: [first]) {
            onStatus("Downloading Apple's speech model…")
            try await install.downloadAndInstall()
        }
        guard let target = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [first]),
              let feeder = Feeder(from: format, to: target) else { throw ModelError("Unsupported microphone format") }
        feeder.muted = muted
        self.feeder = feeder
        var stream = feeder.nextStream()
        try Task.checkCancellation()
        try begin(feeder)
        onStatus("Listening")

        // A fresh recognizer per utterance: a reused one carries leftovers over and starts missing words.
        // The mic keeps running, and sound that arrives in between waits in the next stream.
        while !Task.isCancelled {
            let transcriber = makeTranscriber()
            let analyzer = SpeechAnalyzer(modules: [transcriber], options: .init(priority: .userInitiated, modelRetention: .processLifetime))
            self.analyzer = analyzer
            (settled, volatile) = ("", "")
            try await analyzer.start(inputSequence: stream)
            endpoint = Task {
                let next = await utteranceEnd(feeder)
                guard let next else { return }
                stream = next
                try? await analyzer.finalizeAndFinishThroughEndOfInput()
            }
            for try await r in transcriber.results {
                let text = String(r.text.characters)
                if r.isFinal { settled += text; volatile = "" } else { volatile = text }
                lastResult = Date()
                if !said.isEmpty, !muted { onPartial(said) }
            }
            await endpoint?.value
            try Task.checkCancellation()
            let text = said
            if muted { continue }
            if text.isEmpty { onPartial("") } else { onUtterance(text) }
        }
    }

    /// Plugging in headphones stops the engine, so start again on the new device. At most every 2 s, so it can't loop.
    private func watchDevice(_ engine: AVAudioEngine) {
        deviceChange = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let wait = max(0.2, 2 - Date().timeIntervalSince(self.started))
                self.stop()
                self.work = Task {
                    try? await Task.sleep(for: .seconds(wait))
                    if !Task.isCancelled { self.start() }
                }
            }
        }
    }

    private var said: String {
        let edges = CharacterSet.whitespacesAndNewlines.union(.init(charactersIn: ",.… "))
        return String((settled + volatile).drop { $0.unicodeScalars.allSatisfy(edges.contains) })
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Text arrives in bursts, so the audio level decides when speech ended.
    /// Returns the stream that the next utterance goes to.
    private func utteranceEnd(_ feeder: Feeder) async -> AsyncStream<AnalyzerInput>? {
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(40))
            let quiet = feeder.spoke && feeder.quietFor > silence
            let stalled = !said.isEmpty && Date().timeIntervalSince(lastResult) > 2  // Noisy room
            if quiet || stalled { return Task.isCancelled ? nil : feeder.nextStream() }
        }
        return nil
    }

    func stop() {
        work?.cancel()
        endpoint?.cancel()
        if let deviceChange { NotificationCenter.default.removeObserver(deviceChange) }
        deviceChange = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        (engine, analyzer, work, endpoint, feeder) = (nil, nil, nil, nil, nil)
        (settled, volatile) = ("", "")
    }
}

/// Converts audio to the recognizer's format. Runs on the audio thread.
final class Feeder: @unchecked Sendable {
    private var out: AsyncStream<AnalyzerInput>.Continuation?
    private let converter: AVAudioConverter
    private let lock = NSLock()
    private var heard = false, lastLoud = Date(), floor: Float = 0.01, meter: Float = 0

    /// Level over the noise floor, 0 to 1, with a short decay.
    var level: Float { lock.withLock { silenced ? 0 : meter } }

    private var silenced = false
    var muted: Bool {
        get { lock.withLock { silenced } }
        set { lock.withLock { silenced = newValue } }
    }

    /// Speech in the current stream.
    var spoke: Bool { lock.withLock { heard } }
    var quietFor: TimeInterval { lock.withLock { Date().timeIntervalSince(lastLoud) } }

    /// Loud means about 10 dB over a noise floor that falls fast and rises slowly.
    private func measure(_ b: AVAudioPCMBuffer) {
        guard let d = b.floatChannelData?[0], b.frameLength > 0 else { return }
        var sum: Float = 0
        for i in 0..<Int(b.frameLength) { sum += d[i * b.stride] * d[i * b.stride] }
        let level = (sum / Float(b.frameLength)).squareRoot()
        lock.withLock {
            floor = level < floor ? max(level, 0.0005) : min(floor * 1.005, 0.05)
            if level > max(floor * 3, 0.003) { (heard, lastLoud) = (true, Date()) }
            let over = 20 * log10(max(level, 1e-6) / max(floor, 1e-6))
            meter = max(min(max((over - 6) / 22, 0), 1), meter * 0.7)
        }
    }

    init?(from: AVAudioFormat, to: AVAudioFormat) {
        guard from.sampleRate > 0, let c = AVAudioConverter(from: from, to: to) else { return nil }
        c.primeMethod = .none
        converter = c
    }

    /// Ends the current stream and sends sound to a new one, without a gap.
    func nextStream() -> AsyncStream<AnalyzerInput> {
        let (stream, next) = AsyncStream<AnalyzerInput>.makeStream()
        let old = lock.withLock { () -> AsyncStream<AnalyzerInput>.Continuation? in
            defer { (out, heard) = (next, false) }
            return out
        }
        old?.finish()
        return stream
    }

    func tap(_ node: AVAudioInputNode) {
        node.installTap(onBus: 0, bufferSize: 2048, format: converter.inputFormat) { [self] buffer, _ in feed(buffer) }
    }

    func feed(_ buffer: AVAudioPCMBuffer) {
        guard !muted else { return }
        measure(buffer)
        let ratio = converter.outputFormat.sampleRate / converter.inputFormat.sampleRate
        let frames = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 16
        guard let b = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: frames) else { return }
        var used = false
        converter.convert(to: b, error: nil) { _, status in
            status.pointee = used ? .noDataNow : .haveData
            defer { used = true }
            return used ? nil : buffer
        }
        if b.frameLength > 0 { _ = lock.withLock { out?.yield(AnalyzerInput(buffer: b)) } }
    }
}
