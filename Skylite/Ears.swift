import AVFoundation
import Speech

/// On-device speech recognition with one continuous mic session. An utterance ends after a short silence.
/// Errors stop listening and are reported; nothing restarts by itself.
@MainActor final class Ears {
    var onPartial: (String) -> Void = { _ in }
    var onUtterance: (String) -> Void = { _ in }
    var onStatus: (String) -> Void = { _ in }
    var onError: (String) -> Void = { _ in }
    var silence = 0.6

    private var engine: AVAudioEngine?
    private var analyzer: SpeechAnalyzer?
    private var work: Task<Void, Never>?
    private var endpoint: Task<Void, Never>?
    private var settled = ""   // Final text of the current utterance
    private var volatile = ""  // Text still being revised
    private var lastResult = Date()

    func start() {
        stop()
        work = Task {
            do {
                guard await AVCaptureDevice.requestAccess(for: .audio) else { throw ModelError("Microphone permission denied") }
                let engine = AVAudioEngine()
                let input = engine.inputNode
                try await run(format: input.outputFormat(forBus: 0)) { feeder in
                    feeder.tap(input)
                    try engine.start()
                    self.engine = engine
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
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [],
                                            reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
        if let install = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            onStatus("Downloading Apple's speech model…")
            try await install.downloadAndInstall()
        }
        guard let target = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]),
              let feeder = Feeder(from: format, to: target) else { throw ModelError("Unsupported microphone format") }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        try await analyzer.start(inputSequence: feeder.stream)
        try Task.checkCancellation()
        self.analyzer = analyzer
        try begin(feeder)
        onStatus("Listening")
        endpoint = Task { await watchForSilence(feeder, analyzer) }
        for try await r in transcriber.results {
            let text = String(r.text.characters)
            if r.isFinal { settled += text; volatile = "" } else { volatile = text }
            lastResult = Date()
            if !said.isEmpty { onPartial(said) }
        }
    }

    private var said: String {
        let edges = CharacterSet.whitespacesAndNewlines.union(.init(charactersIn: ",.… "))
        return String((settled + volatile).drop { $0.unicodeScalars.allSatisfy(edges.contains) })
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Text arrives in bursts, so the audio level decides when speech ended.
    /// The recognizer is then flushed, so the utterance is complete before it is submitted.
    private func watchForSilence(_ feeder: Feeder, _ analyzer: SpeechAnalyzer) async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(40))
            let quiet = feeder.spoke && feeder.quietFor > silence
            let stalled = !said.isEmpty && Date().timeIntervalSince(lastResult) > 2  // Noisy room
            guard quiet || stalled else { continue }
            feeder.spoke = false
            try? await analyzer.finalize(through: nil)
            try? await Task.sleep(for: .milliseconds(120))  // Last results land just after the flush.
            guard !Task.isCancelled else { return }
            let text = said
            (settled, volatile) = ("", "")
            if !text.isEmpty { onUtterance(text) }
        }
    }

    func stop() {
        work?.cancel()
        endpoint?.cancel()
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        (engine, analyzer, work, endpoint) = (nil, nil, nil, nil)
        (settled, volatile) = ("", "")
    }
}

/// Converts audio to the recognizer's format. Runs on the audio thread.
final class Feeder: @unchecked Sendable {
    let stream: AsyncStream<AnalyzerInput>
    private let out: AsyncStream<AnalyzerInput>.Continuation
    private let converter: AVAudioConverter
    private let lock = NSLock()
    private var heard = false, lastLoud = Date(), floor: Float = 0.01

    /// Speech since this was last cleared.
    var spoke: Bool {
        get { lock.withLock { heard } }
        set { lock.withLock { heard = newValue } }
    }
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
        }
    }

    init?(from: AVAudioFormat, to: AVAudioFormat) {
        guard from.sampleRate > 0, let c = AVAudioConverter(from: from, to: to) else { return nil }
        c.primeMethod = .none
        converter = c
        (stream, out) = AsyncStream.makeStream()
    }

    func tap(_ node: AVAudioInputNode) {
        node.installTap(onBus: 0, bufferSize: 2048, format: converter.inputFormat) { [self] buffer, _ in feed(buffer) }
    }

    func feed(_ buffer: AVAudioPCMBuffer) {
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
        if b.frameLength > 0 { out.yield(AnalyzerInput(buffer: b)) }
    }
}
