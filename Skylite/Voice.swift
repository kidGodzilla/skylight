import AVFoundation
import FluidAudio

/// Kokoro on the Neural Engine, leaving the GPU to Qwen. First use downloads the voice model (about 1 GB).
/// Never blocks: a reply that comes before the voice is ready is simply not spoken.
@MainActor final class Mouth {
    private var kokoro: KokoroAneManager?
    private var loading = false
    private var speech: Task<Void, Never>?
    private var engine: AVAudioEngine?, player: AVAudioPlayerNode?

    /// True only while sound is playing, so the mic can ignore it.
    var onPlaying: (Bool) -> Void = { _ in }
    /// What is being read aloud, then nil: for `Ears.saying`, so it can be talked over.
    var onSaying: (String?) -> Void = { _ in }

    /// Takes a few seconds, so do it as soon as speaking is turned on.
    func load() {
        guard kokoro == nil, !loading else { return }
        loading = true
        Task {
            kokoro = try? await Self.voice()
            loading = false
        }
    }

    nonisolated static func voice() async throws -> KokoroAneManager {
        let k = KokoroAneManager(defaultVoice: "af_heart", version: .v3)
        try await k.initialize(prewarm: .stages)
        return k
    }

    /// Pieces of sound as they are ready. A long first sentence starts with its first clause, so the voice starts sooner.
    nonisolated static func render(_ text: String, with k: KokoroAneManager) -> AsyncThrowingStream<AVAudioPCMBuffer, Error> {
        AsyncThrowingStream { out in
            let work = Task {
                do {
                    var first = true  // It opens with a third of a second of nothing
                    for part in parts(text) {
                        for try await r in k.synthesizeStreaming(text: part) {
                            try Task.checkCancellation()
                            guard let f = AVAudioFormat(standardFormatWithSampleRate: Double(r.sampleRate), channels: 1), !r.samples.isEmpty else { continue }
                            let samples = first ? Array(r.samples.dropFirst(max(0, (r.samples.firstIndex { abs($0) > 0.004 } ?? 0) - r.sampleRate / 40))) : r.samples
                            first = false
                            guard let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(samples.count)) else { continue }
                            b.frameLength = b.frameCapacity
                            samples.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: $0.count) }
                            out.yield(b)
                        }
                    }
                    out.finish()
                } catch { out.finish(throwing: error) }
            }
            out.onTermination = { _ in work.cancel() }
        }
    }

    nonisolated static func parts(_ text: String) -> [String] {
        let first = text.prefix { !".?!".contains($0) }
        guard first.count > 70, let cut = first.indices.first(where: { ",;:".contains(text[$0]) && text.distance(from: text.startIndex, to: $0) > 15 && text[text.index(after: $0)...].hasPrefix(" ") }) else { return [text] }
        return [String(text[...cut]), String(text[text.index(after: cut)...]).trimmingCharacters(in: .whitespaces)]
    }

    /// One voice at a time: a new reply replaces the current one.
    func speak(_ text: String) {
        guard let kokoro else { return load() }
        silence()
        speech = Task {
            var started = false
            let left = Left()
            do {
                for try await b in Self.render(text, with: kokoro) {
                    try Task.checkCancellation()
                    if !started {
                        let engine = AVAudioEngine(), player = AVAudioPlayerNode()
                        engine.attach(player)
                        engine.connect(player, to: engine.mainMixerNode, format: b.format)
                        try engine.start()
                        player.play()
                        (self.engine, self.player, started) = (engine, player, true)
                        onSaying(text)
                        onPlaying(true)
                    }
                    left.add(1)
                    player?.scheduleBuffer(b, completionCallbackType: .dataPlayedBack) { _ in left.add(-1) }
                }
            } catch {}
            while left.count > 0, engine?.isRunning == true, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(30)) }
            if !Task.isCancelled { silence() }
        }
    }

    /// Silent before this returns.
    func stop() { silence() }

    private func silence() {
        speech?.cancel()
        speech = nil
        guard let engine else { return }
        player?.stop()
        engine.stop()
        (self.engine, player) = (nil, nil)
        onPlaying(false)
        onSaying(nil)
    }

    /// Pieces still to be heard.
    private final class Left: @unchecked Sendable {
        private let lock = NSLock()
        private var n = 0
        func add(_ k: Int) { lock.withLock { n += k } }
        var count: Int { lock.withLock { n } }
    }
}
