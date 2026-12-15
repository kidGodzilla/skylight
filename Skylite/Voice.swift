import AVFoundation
import FluidAudio
import Speech

/// On-device speech recognition. An utterance ends after a short silence.
/// Not main-actor bound: audio and speech callbacks arrive on their own threads. State lives on main.
final class Ears {
    var onPartial: (String) -> Void = { _ in }
    var onUtterance: (String) -> Void = { _ in }
    var onError: (String) -> Void = { _ in }
    var silence = 0.7

    private let engine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var timer: Timer?
    private var text = ""
    private var session = 0

    func start() {
        SFSpeechRecognizer.requestAuthorization { speech in
            AVCaptureDevice.requestAccess(for: .audio) { mic in
                DispatchQueue.main.async {
                    guard speech == .authorized, mic else { return self.onError("Microphone or speech permission denied") }
                    self.begin()
                }
            }
        }
    }

    private func begin() {
        stop()
        guard let recognizer, recognizer.supportsOnDeviceRecognition else {
            return onError("On-device speech recognition is unavailable")
        }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.requiresOnDeviceRecognition = true
        req.shouldReportPartialResults = true
        request = req
        let id = session
        let input = engine.inputNode
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in req.append(buffer) }
        do { try engine.start() } catch { stop(); return onError(error.localizedDescription) }
        task = recognizer.recognitionTask(with: req) { result, error in
            DispatchQueue.main.async {
                guard id == self.session else { return }
                if let result { self.heard(result.bestTranscription.formattedString) }
                if error != nil {  // Usually "no speech" after a long silence: listen again.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { if id == self.session { self.begin() } }
                }
            }
        }
    }

    private func heard(_ s: String) {
        guard !s.isEmpty else { return }
        text = s
        onPartial(s)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: silence, repeats: false) { [weak self] _ in
            guard let self else { return }
            let said = self.text
            self.begin()
            self.onUtterance(said)
        }
    }

    func stop() {
        session += 1
        timer?.invalidate()
        text = ""
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        request?.endAudio()
        task?.cancel()
        (request, task) = (nil, nil)
    }
}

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
