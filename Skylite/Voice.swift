import AVFoundation
import FluidAudio

/// Kokoro on the Neural Engine, leaving the GPU to Qwen. First use downloads the voice model (about 1 GB).
/// Never blocks: a reply that comes before the voice is ready is simply not spoken.
@MainActor final class Mouth {
    private var kokoro: KokoroAneManager?
    private var loading = false
    private var speech: Task<Void, Never>?

    /// True only while sound is playing, so the mic can ignore it.
    var onPlaying: (Bool) -> Void = { _ in }

    func load() {
        guard kokoro == nil, !loading else { return }
        loading = true
        Task {
            kokoro = try? await Task.detached {
                let k = KokoroAneManager(defaultVoice: "af_heart", version: .v3)
                try await k.initialize(prewarm: .stages)
                return k
            }.value
            loading = false
        }
    }

    /// One voice at a time: a new reply replaces the current one.
    func speak(_ text: String) {
        guard let kokoro else { return load() }
        let previous = speech
        previous?.cancel()
        speech = Task {
            await previous?.value
            guard !Task.isCancelled, let wav = try? await kokoro.synthesize(text: text),
                  !Task.isCancelled, let player = try? AVAudioPlayer(data: wav) else { return }
            onPlaying(true)
            player.play()
            while player.isPlaying, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) }
            player.stop()
            onPlaying(false)
        }
    }

    func stop() { speech?.cancel() }
}
