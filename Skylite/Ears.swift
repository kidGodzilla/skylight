import AVFoundation
import FluidAudio

/// Listens for whole utterances. Sound is recorded until the person is really finished, then that one recording is
/// transcribed on its own, so text is never stitched together, repeated or sent in pieces.
@MainActor final class Ears {
    var onPartial: (String) -> Void = { _ in }
    /// What was just said. If it continues the last utterance ("Open the email" … "from Sam"), `whole` is both as one.
    var onUtterance: (_ text: String, _ whole: String?) -> Void = { _, _ in }
    /// Whether the last utterance can still be continued: nothing has been done about it yet.
    var canExtend: () -> Bool = { false }
    var onStatus: (String) -> Void = { _ in }
    var onError: (String) -> Void = { _ in }

    /// Someone is speaking, or paused mid-sentence.
    private(set) var hearing = false
    /// How loud the voice is right now, 0 to 1.
    var level: Float { recorder?.level ?? 0 }
    /// Waiting to be called by name: nothing is shown, and older sound is dropped.
    var asleep = false
    var onCalled: () -> Void = {}

    /// Ignores sound without ending the session.
    var muted = false { didSet { recorder?.muted = muted } }

    /// Seconds of quiet that end an utterance. A wrong guess is cheap: carrying on extends it.
    var pause = 0.8

    private var engine: AVAudioEngine?
    private var recorder: Recorder?
    private var work: Task<Void, Never>?
    private var deviceChange: NSObjectProtocol?
    private var started = Date.distantPast

    func start() {
        stop()
        started = Date()
        work = Task {
            do {
                guard await AVCaptureDevice.requestAccess(for: .audio) else { throw ModelError("Microphone permission denied") }
                onStatus("Loading speech model…")
                try await Parakeet.shared.load()
                try Task.checkCancellation()
                let engine = AVAudioEngine()
                let input = engine.inputNode
                guard let recorder = Recorder(from: input.outputFormat(forBus: 0)) else { throw ModelError("Unsupported microphone format") }
                recorder.tap(input)
                try engine.start()
                self.engine = engine
                watchDevice(engine)
                onStatus("Listening")
                try await run(recorder)
            } catch {
                guard !Task.isCancelled else { return }
                stop()
                onError("Listening failed: \(error.localizedDescription)")
            }
        }
    }

    func run(_ recorder: Recorder) async throws {
        self.recorder = recorder
        recorder.muted = muted
        var sent: [Float] = []  // The last utterance, in case it continues
        var pausedAt = -1, pauseText = "", lastPartial = Date.distantPast
        var calls = 0  // Looks in a row that held the name
        var began = Date(), grew = Date(), words = ""  // When the transcript last changed

        while !Task.isCancelled {
            try await Task.sleep(for: .milliseconds(50))
            let now = recorder.state
            guard now.speaking else {
                if hearing { hearing = false; onPartial("") }
                continue
            }
            if !hearing {
                hearing = true
                if !canExtend() { sent = [] }
                (pausedAt, pauseText, calls) = (-1, "", 0)
                (began, grew, words, lastPartial) = (Date(), Date(), "", Date())  // A split second of sound makes it guess
            }
            var finished = false
            if now.quiet < 0.4 {  // Still talking, or a noisy room: show words as they come.
                guard Date().timeIntervalSince(lastPartial) > (asleep ? 1 : 0.6) else { continue }
                lastPartial = Date()
                let text = try await Parakeet.shared.transcribe(recorder.audio)
                guard recorder.state.speaking else { continue }
                let heard = text.lowercased().filter(\.isLetter)
                if heard != words { (words, grew) = (heard, Date()) }
                if Self.isNoise(text) {  // Sound without words is not a command.
                    if Date().timeIntervalSince(began) > 4 { _ = recorder.take() }
                    continue
                }
                if asleep {
                    // Half a word can sound like the name (“Hey, Skylar”), so it has to still be there on the next look.
                    calls = Wake.request(in: text) == nil ? 0 : calls + 1
                    if calls > 1 { asleep = false; calls = 0; onCalled() } else if calls == 0 { recorder.trim(to: 4) }  // Long enough to hold the whole phrase
                }
                if !asleep { onPartial(text) }
                // Loudness can't tell a fan or music from a voice, but words that stop coming can.
                finished = Date().timeIntervalSince(grew) > 1.4
                guard finished else { continue }
                (pausedAt, pauseText) = (recorder.state.lastVoice, text)
            } else if pausedAt != now.lastVoice {  // One transcription per pause.
                pauseText = try await Parakeet.shared.transcribe(recorder.audio)
                pausedAt = now.lastVoice
                if !pauseText.isEmpty, !asleep { onPartial(pauseText) }
            }
            // They may have gone on while that ran.
            let after = recorder.state
            guard finished || (after.lastVoice == pausedAt && after.quiet >= pause) else { continue }

            let new = recorder.take()
            if Self.isNoise(pauseText) { hearing = false; onPartial(""); continue }
            let whole = sent.isEmpty ? nil : try await Parakeet.shared.transcribe(sent + new)
            hearing = false
            onUtterance(pauseText, whole)
            sent = sent.count + new.count < 16_000 * 30 ? sent + new : []
        }
    }

    private static func isNoise(_ text: String) -> Bool {
        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }
        return words.allSatisfy { ["um", "uh", "hmm", "mm", "mhm", "ah", "oh", "er"].contains($0) }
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

    func stop() {
        work?.cancel()
        if let deviceChange { NotificationCenter.default.removeObserver(deviceChange) }
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        (engine, recorder, work, deviceChange, hearing) = (nil, nil, nil, nil, false)
    }
}

/// Parakeet v2 (English), on the Neural Engine. First use downloads it (about 500 MB).
actor Parakeet {
    static let shared = Parakeet()
    private var asr: AsrManager?

    func load() async throws {
        guard asr == nil else { return }
        let manager = AsrManager(config: .default)
        try await manager.loadModels(try await AsrModels.downloadAndLoad(version: .v2))
        asr = manager
    }

    func transcribe(_ audio: [Float]) async throws -> String {
        try await load()
        guard let asr else { return "" }
        // A little silence on both sides keeps first and last words whole, and meets the minimum length.
        let pad = [Float](repeating: 0, count: 4_000)
        var state = try TdtDecoderState()
        return try await asr.transcribe(pad + audio + pad + pad, decoderState: &state).text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Keeps 16 kHz mono sound and tracks where speech is. `feed` runs on the audio thread.
final class Recorder: @unchecked Sendable {
    struct State { var speaking: Bool, quiet: Double, lastVoice: Int }

    private let converter: AVAudioConverter
    private let lock = NSLock()
    private var samples: [Float] = []
    private var total = 0          // Samples ever received, so positions stay unique
    private var voiceRun = 0, lastVoice = 0, talking = false
    private var floor: Float = 0.004, meter: Float = 0
    private var smooth: Float = 0, lows: [Float] = [], low = Float.infinity, frames = 0
    private var lastIn: Float = 0, lastOut: Float = 0
    private var pending: [Float] = []
    private var silenced = false

    private static let frame = 320       // 20 ms
    private static let preroll = 8_000   // 0.5 s kept from before speech was noticed

    init?(from format: AVAudioFormat) {
        guard format.sampleRate > 0,
              let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false),
              let c = AVAudioConverter(from: format, to: target) else { return nil }
        c.primeMethod = .none
        converter = c
    }

    var state: State { lock.withLock { State(speaking: talking, quiet: Double(total - lastVoice) / 16_000, lastVoice: lastVoice) } }
    var audio: [Float] { lock.withLock { samples } }
    var level: Float { lock.withLock { silenced ? 0 : meter } }
    var muted: Bool {
        get { lock.withLock { silenced } }
        set { lock.withLock { silenced = newValue; if newValue { reset() } } }
    }

    /// Hands over the utterance and starts afresh.
    func take() -> [Float] { lock.withLock { defer { reset() }; return samples } }

    /// Keeps only the newest sound.
    func trim(to seconds: Int) { lock.withLock { if samples.count > seconds * 16_000 { samples.removeFirst(samples.count - seconds * 16_000) } } }

    private func reset() { (samples, talking, voiceRun, meter) = ([], false, 0, 0) }

    func tap(_ node: AVAudioInputNode) {
        node.installTap(onBus: 0, bufferSize: 2048, format: converter.inputFormat) { [self] buffer, _ in feed(buffer) }
    }

    func feed(_ buffer: AVAudioPCMBuffer) {
        let frames = AVAudioFrameCount(Double(buffer.frameLength) * 16_000 / converter.inputFormat.sampleRate) + 16
        guard let b = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: frames) else { return }
        var used = false
        converter.convert(to: b, error: nil) { _, status in
            status.pointee = used ? .noDataNow : .haveData
            defer { used = true }
            return used ? nil : buffer
        }
        guard b.frameLength > 0, let d = b.floatChannelData?[0] else { return }
        lock.withLock {
            guard !silenced else { return }
            pending.append(contentsOf: UnsafeBufferPointer(start: d, count: Int(b.frameLength)))
            while pending.count >= Self.frame {
                measure(pending.prefix(Self.frame))
                pending.removeFirst(Self.frame)
            }
        }
    }

    private func measure(_ f: ArraySlice<Float>) {
        samples.append(contentsOf: f)
        total += f.count
        var sum: Float = 0
        for x in f {  // Drop rumble below about 120 Hz.
            lastOut = 0.954 * (lastOut + x - lastIn)
            lastIn = x
            sum += lastOut * lastOut
        }
        let level = (sum / Float(f.count)).squareRoot()
        // The floor is the quietest moment of the last few seconds: even quick speech has gaps, and a fan has none.
        // Pure silence is a microphone still starting, not a quiet room.
        if level > 0.00002 {
            smooth = smooth == 0 ? level : smooth * 0.8 + level * 0.2
            low = min(low, smooth)
            frames += 1
            if frames % 25 == 0 {  // Every half second
                lows.append(low)
                if lows.count > 10 { lows.removeFirst() }
                low = smooth
            }
            floor = min(max(min(low, lows.min() ?? low) * 1.2, 0.0002), 0.05)
        }
        let over = 20 * log10(max(level, 1e-6) / floor)
        meter = max(min(max((over - 8) / 24, 0), 1), meter * 0.85)

        // Easy to keep going, harder to start: soft word endings count, clicks and taps don't.
        let voiced = level > max(floor * (talking ? 2 : 3.2), talking ? 0.0008 : 0.0015)
        voiceRun = voiced ? voiceRun + 1 : max(0, voiceRun - 1)
        if !talking, voiceRun >= 6 { talking = true; lastVoice = total }
        if talking { if voiced, voiceRun >= 2 { lastVoice = total } }
        else if samples.count > Self.preroll + 3_200 { samples.removeFirst(samples.count - Self.preroll) }
    }
}
