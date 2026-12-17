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

    /// What was said so far is probably a whole request, a moment before that is certain. Good for work nobody would notice.
    var onLikely: (String) -> Void = { _ in }
    /// They went on, or it came to nothing: throw that work away. Always comes before anything newer.
    var onRetract: () -> Void = {}
    /// Something is running that “Stop” would stop. Then it is listened for word by word.
    var busy: () -> Bool = { false }
    /// “Stop”, “Cancel” or “Never mind”, and nothing else. Comes instead of `onUtterance`.
    var onStop: () -> Void = {}
    /// The reply being read aloud, so that it isn't taken for a request. nil once it ends.
    var saying: String? { didSet { if saying != oldValue { recorder?.guarding = saying != nil }; if saying == nil, oldValue != nil { (echo, echoUntil) = (oldValue, Date().addingTimeInterval(0.7)) } } }
    /// Someone spoke over the reply.
    var onInterrupt: () -> Void = {}
    private var echo: String?, echoUntil = Date.distantPast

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
        var heard = Heard(), lastLook = Date.distantPast
        var pausedAt = -1, checked = -1  // The pauses already looked at: as soon as it fell quiet, and just before sending
        var calls = 0  // Looks in a row that held the name
        var began = Date(), words = ""
        var likely: String?, reply: String?, overAt: Int?  // Where in the sound someone began to talk over the reply
        var odd = 0, doubted: String?  // Looks in a row with words the reply doesn't have, and that reply until the end
        defer { if likely != nil { onRetract() } }

        func retract() { if likely != nil { likely = nil; onRetract() } }
        func forget() { hearing = false; retract(); onPartial("") }

        while !Task.isCancelled {
            try await Task.sleep(for: .milliseconds(hearing || saying != nil ? 20 : 50))
            let now = recorder.state
            if saying != nil, let at = recorder.talkedOver {  // Much louder than the reply has been: silence it first, then find out what they said
                (overAt, reply) = (at, saying)
                recorder.guarding = false
                recorder.drop(at - 3_200 - now.first)
                onInterrupt()
                saying = nil
            }
            guard now.speaking else {
                if let at = overAt, now.lastVoice < at, now.quiet * 16_000 + Double(now.lastVoice - at) > 16_000 { (overAt, reply) = (nil, nil) }
                if hearing { forget() }
                continue
            }
            if !hearing {
                hearing = true
                if !canExtend() { sent = [] }
                (pausedAt, checked, calls, odd, doubted, heard, words) = (-1, -1, 0, 0, nil, Heard(), "")
                (began, lastLook) = (Date(), Date())  // A split second of sound makes it guess
                if overAt == nil { reply = saying ?? (Date() < echoUntil ? echo : nil) }
            }
            if reply == nil, let saying { reply = saying }
            let settled = now.quiet >= Self.settle
            let wait = Self.wait(heard, voiceUntil: now.lastVoice - now.first)
            let due = settled && (pausedAt != now.lastVoice || (checked != now.lastVoice && now.quiet >= wait - 0.06))
            guard due || (!settled && Date().timeIntervalSince(lastLook) > (asleep ? 1 : busy() || reply != nil ? 0.15 : 0.25)) else {
                if settled, checked == now.lastVoice, now.quiet >= wait { try await send() }
                continue
            }
            let again = settled && pausedAt == now.lastVoice
            if settled { if again { checked = pausedAt } else { pausedAt = now.lastVoice } }
            lastLook = Date()
            let audio = recorder.audio, latest = try await Parakeet.shared.hear(audio)
            let after = recorder.state
            guard after.speaking else { continue }
            if !(again && likely != nil && latest.resembles(heard)) { heard = latest }  // Nothing new was said, so a spelling doesn't matter

            if Self.isNoise(heard.text) {  // Sound without words is not a command.
                if !settled, Date().timeIntervalSince(began) > 4 { _ = recorder.take(); forget() }
                continue
            }
            if let said = reply {
                // Once it has gone quiet, every word is theirs, even one the reply had in it.
                let mine = overAt.flatMap { at in heard.words.contains { $0.end > Double(at - after.first) / 16_000 + 0.35 } ? heard.words.first : nil }
                let other = heard.beyond(said)
                odd = other == nil ? 0 : odd + 1
                guard let own = overAt == nil && odd < 2 ? nil : other ?? mine else {  // Only its own voice so far, or a first doubt
                    if audio.count > 16_000 * 8 { recorder.trim(to: 5) }
                    continue
                }
                if overAt == nil {
                    onInterrupt()
                    recorder.drop(Int(max(0, own.start - 0.15) * 16_000))
                    heard = heard.from(own.start)
                    doubted = said
                }
                (reply, saying, echo, overAt) = (nil, nil, nil, nil)
            }
            let letters = heard.text.lowercased().filter { $0.isLetter || $0.isNumber }
            let same = letters == words
            words = letters
            if asleep {
                // Half a word can sound like the name (“Hey, Skylar”), so it has to still be there on the next look.
                if !settled {
                    calls = Wake.request(in: heard.text) == nil ? 0 : calls + 1
                    if calls > 1 { asleep = false; calls = 0; onCalled() } else if calls == 0 { recorder.trim(to: 4) }  // Long enough to hold the whole phrase
                }
            }
            // Loudness can't tell a fan or music from a voice, but words that stop coming can.
            if settled, busy(), Wake.stops(heard.lastSaid), after.quiet < 0.2 { pausedAt = -1; continue }  // “Stop by the shop” has a gap too
            let silent = Double(audio.count) / 16_000 - heard.end
            if busy(), Wake.stops(heard.lastSaid), settled ? after.lastVoice == now.lastVoice : same && silent > 0.4 {
                _ = recorder.take()
                forget()
                sent = []
                onStop()
                continue
            }
            if !asleep {
                if let l = likely, l != letters { retract() }
                if !same || settled { onPartial(heard.text) }
                let whole = Phrase.of(heard.text) >= .ready && !heard.trailing(Double(after.lastVoice - after.first) / 16_000)
                if likely == nil, whole, settled ? after.lastVoice == now.lastVoice : same && silent > 0.35 { likely = letters; onLikely(heard.text) }
            }
            if !settled, same, silent > Self.wait(heard, voiceUntil: nil) + 0.25, silent > 0.7 { try await send() }
        }

        func send() async throws {
            let new = recorder.take(), text = heard.text
            if reply != nil || Self.isNoise(text) || doubted.map({ heard.beyond($0) == nil }) == true { (reply, overAt) = (nil, nil); return forget() }
            let whole = sent.isEmpty ? nil : try await Parakeet.shared.transcribe(sent + new)
            hearing = false
            likely = nil  // It was right
            onUtterance(text, whole)
            sent = sent.count + new.count < 16_000 * 30 ? sent + new : []
        }
    }

    /// Quiet before the first look. Shorter than this is only the gap inside a word.
    private static let settle = 0.16

    /// How long to wait for more. `voiceUntil` is where the voice ended, in samples.
    private static func wait(_ h: Heard, voiceUntil: Int?) -> Double {
        if let v = voiceUntil, h.trailing(Double(v) / 16_000) { return Phrase.hanging.wait }
        return Phrase.of(h.text).wait
    }

    private static func isNoise(_ text: String) -> Bool {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.allSatisfy { Phrase.fillers.contains(String($0)) }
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

/// Words, and when each was said, in seconds from the start of the sound.
struct Heard: Sendable {
    struct Word: Sendable { var text: String, start: Double, end: Double }
    var text = "", words: [Word] = []
    var end: Double { words.last { $0.end > 0 }?.end ?? 0 }

    /// The voice went on well after the last word: “ummm”.
    func trailing(_ voiceEnd: Double) -> Bool { !words.isEmpty && voiceEnd - end > 0.45 }

    /// What came after the last sentence and a pause: “… and that's fine. [pause] Stop.”
    var lastSaid: String {
        for i in words.indices.dropFirst().reversed() where words[i].start - words[i - 1].end > 0.3 && words[i - 1].text.last.map({ ".?!".contains($0) }) == true {
            return words[i...].map(\.text).joined(separator: " ")
        }
        return text
    }

    func from(_ start: Double) -> Heard {
        let w = words.filter { $0.start >= start }
        return Heard(text: w.map(\.text).joined(separator: " "), words: w.map { Word(text: $0.text, start: $0.start - max(0, start - 0.15), end: $0.end - max(0, start - 0.15)) })
    }

    /// The first word that isn't from the reply being read aloud. One odd word is a mishearing, two together are someone else.
    func beyond(_ reply: String) -> Word? {
        let known = Set(Phrase.words(reply)), mine = words.filter { !Phrase.words($0.text).isEmpty }
        let odd = mine.map { w in !Phrase.words(w.text).allSatisfy { w in Phrase.fillers.contains(w) || known.contains { Self.near($0, w) } } }
        for i in mine.indices where odd[i] {
            if i > 0, odd[i - 1] { return mine[i - 1] }
            if Wake.stops(mine[i].text) { return mine[i] }
        }
        return nil
    }

    /// The same words, give or take how one or two are spelled.
    func resembles(_ h: Heard) -> Bool {
        let a = Phrase.words(text), b = Phrase.words(h.text)
        return a.count == b.count && zip(a, b).allSatisfy(Self.near)
    }

    private static func near(_ a: String, _ b: String) -> Bool {
        if a == b || (min(a.count, b.count) > 1 && (a.hasPrefix(b) || b.hasPrefix(a))) { return true }
        let x = Array(a), y = Array(b)
        guard max(x.count, y.count) > 3, abs(x.count - y.count) < 3 else { return false }
        var row = Array(0...y.count)
        for i in 1...x.count {
            var last = row[0]
            row[0] = i
            for j in 1...y.count { (last, row[j]) = (row[j], min(row[j] + 1, row[j - 1] + 1, last + (x[i - 1] == y[j - 1] ? 0 : 1))) }
        }
        return row[y.count] * 2 <= max(x.count, y.count)
    }
}

/// How finished some words sound.
enum Phrase: Int, Comparable {
    case hanging, open, ready, closed  // “Reply to” · “Reply to Theo” · “Open the email” · “Scroll down”
    static func < (a: Phrase, b: Phrase) -> Bool { a.rawValue < b.rawValue }

    /// Seconds of quiet before it counts as the end. A wrong guess is cheap: carrying on extends it.
    var wait: Double { switch self { case .hanging: 1.7; case .open: 0.8; case .ready: 0.6; case .closed: 0.35 } }

    static let fillers: Set = ["um", "uh", "umm", "uhh", "hmm", "mm", "mhm", "ah", "oh", "er", "erm"]
    static func words(_ text: String) -> [String] {
        text.lowercased().replacingOccurrences(of: "’", with: "'").split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
    }

    private static let more: Set = ["and", "or", "but", "to", "the", "a", "an", "from", "of", "for", "with", "at", "by", "into", "onto", "about", "my", "your", "our", "their", "its", "saying", "say", "says", "because",
        "if", "when", "while", "is", "are", "was", "called", "named", "titled", "then", "so", "as", "than", "which", "who", "where", "every", "new", "some", "any", "between", "until", "also", "i", "i'm", "i'll", "i'd", "i've",
        "it's", "he's", "she's", "we're", "we", "he", "she", "they", "can", "could", "would", "will", "not", "very", "just", "like", "other", "dear", "mr", "mrs", "dr", "under", "without", "instead of"]
    private static let particles: Set = ["zoom", "log", "sign", "turn", "switch", "carry", "keep", "plug"]
    /// Mean nothing on their own.
    private static let needy: Set = ["open", "find", "search", "show", "email", "send", "move", "rename", "type", "write", "go", "copy", "put", "make", "create", "add", "set", "change", "turn", "tell", "switch", "look", "click", "book", "draft", "remind", "press", "drag", "start", "play", "reply", "forward"]
    /// Usually said with a second half: “Rename the file … to budget”.
    private static let paired: [String: Set<String>] = ["move": ["to", "into", "onto", "up", "down", "left", "right"], "rename": ["to"], "change": ["to", "from"], "set": ["to", "for", "at"], "put": ["on", "in", "into", "to", "back", "onto", "away"],
        "tell": ["that", "to", "i", "i'm", "i'll", "we", "it's"], "remind": ["to", "about", "that"], "email": ["about", "that", "saying", "and", "to"], "reply": ["saying", "and", "that", "with"], "message": ["saying", "that", "and"], "text": ["saying", "that", "and"],
        "drag": ["to", "into", "onto"], "add": ["to"], "send": ["to", "it", "this", "that"]]

    static func of(_ text: String) -> Phrase {
        var w = words(Wake.request(in: text) ?? text)
        if w.last.map(fillers.contains) == true { return .hanging }
        w.removeAll(where: fillers.contains)
        while let f = w.first, ["okay", "ok", "now", "and", "then", "so", "please", "skylight", "no", "actually", "yeah", "just"].contains(f) { w.removeFirst() }
        if w.count > 2, ["can", "could", "would", "will"].contains(w[0]), w[1] == "you" { w.removeFirst(w[2] == "please" ? 3 : 2) }
        guard let first = w.first, let last = w.last else { return .open }
        if last == "please", w.count > 1 { return .closed }
        if more.contains(last) { return .hanging }
        if ["in", "on"].contains(last), !(particles.contains(first) && w.count < 5) { return .hanging }
        if last == "that", ["email", "tell", "text", "message", "say", "write", "remind", "reply", "note"].contains(first) { return .hanging }
        if w.count == 1 { return needy.contains(first) ? .hanging : Wake.verbs.contains(first) ? .ready : .open }
        if w.count == 2, last == "me", ["show", "find", "tell", "remind"].contains(first) { return .hanging }
        if let rest = paired[first], rest.isDisjoint(with: w.dropFirst()) { return .open }
        if Wake.isWhole(w) { return .closed }
        if text.hasSuffix("?"), w.count > 3 { return .ready }
        return Wake.verbs.contains(first) ? .ready : .open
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

    func transcribe(_ audio: [Float]) async throws -> String { try await hear(audio).text }

    func hear(_ audio: [Float]) async throws -> Heard {
        try await load()
        guard let asr else { return Heard() }
        // A little silence on both sides keeps first and last words whole, and meets the minimum length.
        let pad = [Float](repeating: 0, count: 4_000)
        var state = try TdtDecoderState()
        let r = try await asr.transcribe(pad + audio + pad + pad, decoderState: &state)
        var words: [Heard.Word] = []
        for t in r.tokenTimings ?? [] {  // A new word starts with a space
            let piece = t.token.replacingOccurrences(of: "\u{2581}", with: " ")
            if words.isEmpty || piece.hasPrefix(" ") { words.append(.init(text: "", start: t.startTime - 0.25, end: 0)) }
            words[words.count - 1].text += piece.trimmingCharacters(in: .whitespaces)
            if piece.contains(where: { $0.isLetter || $0.isNumber }) { words[words.count - 1].end = t.endTime - 0.25 }
        }
        return Heard(text: r.text.trimmingCharacters(in: .whitespacesAndNewlines), words: words)
    }
}

/// Keeps 16 kHz mono sound and tracks where speech is. `feed` runs on the audio thread.
final class Recorder: @unchecked Sendable {
    struct State { var speaking: Bool, quiet: Double, lastVoice: Int, first: Int }  // Positions, in samples; `first` is where the kept sound begins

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
    private var guarded = 0, loudest: Float = 0, recent: [Float] = [], over = 0, overAt: Int?  // While a reply is read aloud

    private static let frame = 320       // 20 ms
    private static let preroll = 8_000   // 0.5 s kept from before speech was noticed

    init?(from format: AVAudioFormat) {
        guard format.sampleRate > 0,
              let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false),
              let c = AVAudioConverter(from: format, to: target) else { return nil }
        c.primeMethod = .none
        converter = c
    }

    var state: State { lock.withLock { State(speaking: talking, quiet: Double(total - lastVoice) / 16_000, lastVoice: lastVoice, first: total - samples.count) } }
    var audio: [Float] { lock.withLock { samples } }
    var level: Float { lock.withLock { silenced ? 0 : meter } }
    var muted: Bool {
        get { lock.withLock { silenced } }
        set { lock.withLock { silenced = newValue; if newValue { reset() } } }
    }

    /// On while a reply is read aloud: learns how loud that is here, if it is heard at all, and notices a nearer voice.
    var guarding: Bool {
        get { lock.withLock { guarded > 0 } }
        set { lock.withLock { (guarded, loudest, recent, over, overAt) = (newValue ? 1 : 0, 0, [], 0, nil) } }
    }
    var talkedOver: Int? { lock.withLock { overAt } }

    /// Hands over the utterance and starts afresh.
    func take() -> [Float] { lock.withLock { defer { reset() }; return samples } }

    /// Keeps only the newest sound.
    func trim(to seconds: Int) { lock.withLock { if samples.count > seconds * 16_000 { samples.removeFirst(samples.count - seconds * 16_000) } } }

    /// Lets go of the oldest sound.
    func drop(_ n: Int) { lock.withLock { samples.removeFirst(min(max(0, n), samples.count)) } }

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
        let above = 20 * log10(max(level, 1e-6) / floor)
        meter = max(min(max((above - 8) / 24, 0), 1), meter * 0.85)
        if guarded > 0, overAt == nil {
            guarded += 1
            recent.append(smooth)
            if recent.count > 10 { loudest = max(loudest, recent.removeFirst()) }
            over = guarded > 35 && smooth > max(loudest * 1.8, floor * 4, 0.003) ? over + 1 : 0
            if over >= 4 { overAt = total - 3 * f.count }
        }

        // Easy to keep going, harder to start: soft word endings count, clicks and taps don't.
        let voiced = level > max(floor * (talking ? 2 : 3.2), talking ? 0.0008 : 0.0015)
        voiceRun = voiced ? voiceRun + 1 : max(0, voiceRun - 1)
        if !talking, voiceRun >= 6 { talking = true; lastVoice = total }
        if talking { if voiced, voiceRun >= 2 { lastVoice = total } }
        else if samples.count > Self.preroll + 3_200 { samples.removeFirst(samples.count - Self.preroll) }
    }
}
