import AVFoundation
import FluidAudio

/// Kokoro on the Neural Engine, leaving the GPU to Qwen. First use downloads the voice model.
@MainActor final class Mouth {
    private var loading: Task<KokoroAneManager, Error>?
    private var player: AVAudioPlayer?

    @discardableResult func load() -> Task<KokoroAneManager, Error> {
        if let loading { return loading }
        let t = Task.detached {
            let k = KokoroAneManager(defaultVoice: "af_heart", version: .v3)
            try await k.initialize(prewarm: .stages)
            return k
        }
        loading = t
        return t
    }

    /// Returns when playback ends.
    func speak(_ text: String) async throws {
        let kokoro: KokoroAneManager
        do { kokoro = try await load().value } catch { loading = nil; throw error }
        let p = try AVAudioPlayer(data: try await kokoro.synthesize(text: text))
        player = p
        p.play()
        while p.isPlaying, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) }
        p.stop()
    }

    func stop() { player?.stop() }
}
