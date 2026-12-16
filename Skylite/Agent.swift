import AppKit
import Combine
import SwiftUI

struct Step: Identifiable {
    let id: Int
    var action: Action
    var capture = 0.0, firstToken = 0.0, generate = 0.0, act = 0.0
    var total: Double { capture + firstToken + generate + act }
}

/// How a task ended. Giving up is never shown as done.
struct Ending {
    var text: String
    var finished: Bool
}

/// What the loop is doing, for the interface.
enum Phase { case idle, thinking, acting, paused, asking, approval, done, error }

/// The baseline loop: screenshot, think, act, settle, repeat.
/// User input pauses it; after a short idle it looks again and carries on.
@MainActor final class Agent: ObservableObject {
    @Published var input = ""
    @Published var status = "Ready"
    @Published var steps: [Step] = []
    @Published var running = false
    @Published var listening = false {
        didSet {
            guard !demo, !practice else { return }
            UserDefaults.standard.set(listening, forKey: "listening")
            listening ? ears.start() : ears.stop()
            if !listening { asleep = false; earsLoading = false; if !typing { input = "" } }
        }
    }
    /// The microphone is on but only waits for “Hey Skylight”.
    @Published private(set) var asleep = false {
        didSet {
            guard !demo, asleep != oldValue else { return }
            ears.asleep = asleep
            if !practice { UserDefaults.standard.set(asleep, forKey: "asleep") }
            if asleep { overheard = []; if !typing { input = "" } }
        }
    }
    @Published var phase = Phase.idle
    @Published private(set) var ignored = false  // Just heard something that wasn't for it
    @Published private var earsLoading = false
    @Published private var modelLoading = false
    var loading: Bool { earsLoading || modelLoading }  // A model is on its way
    @Published var aim: CGPoint?   // Where the next click lands, top-left based
    @Published var caption = ""    // The current step, in words
    @Published private(set) var notes: [Note] = []

    @AppStorage var width: Int
    @AppStorage var effort: String
    @AppStorage var settle: Int
    @AppStorage var speak: Bool
    @AppStorage var dryRun: Bool

    var beforeRun: () -> Void = {}

    /// Something is being typed in the field: a running task waits, and speech leaves the field alone.
    var typing = false { didSet { ears.muted = typing || speaking } }
    private var speaking = false { didSet { ears.muted = typing || speaking } }

    /// Fake data only: no model, mic, monitors or saved settings.
    let demo: Bool
    private let practice: Bool  // A pretend Mac: no mic, monitors or permissions
    private let world: World
    let memory: Memory
    /// The one the Shortcuts app talks to.
    private(set) static weak var main: Agent?
    var demoLevel: Float = 0
    /// Voice level, 0 to 1.
    var level: Float { demo ? demoLevel : ears.level }

    private let ears = Ears(), mouth = Mouth()
    private var work: Task<Void, Never>?
    private var task = ""
    private var latest = ""  // The newest thing the user said, for display
    private(set) var history: [String] = []
    private var turns: [Turn] = []  // Earlier requests, in memory only
    private var before: Shot?
    private var windows: [String] = []
    private var seen: [Control] = []
    private var noted = 0      // How much of the history has its result written down
    private var loops = Loops()
    private var warned = false  // Told once that it is repeating itself
    private var current: Task<Ending?, Error>?
    private var first: Shot?   // The screen when the task began
    private var checking = false            // Acting is over, only the last look is left
    private var upNext: String?             // Said during that look: a new request
    private var doubts = 0     // Times "done" turned out not to be
    private var asking = false, replied = false
    private var corrections: [String] = []  // Said mid-task, waiting to be picked up
    private var restated: String?           // The same request, said more fully
    private var acted = false
    private var judging = 0                  // Words heard, not yet known to be for us
    private var judge: Task<Void, Never>?
    private var overheard: [(text: String, at: Date)] = []  // In memory only, and forgotten after two minutes
    private var spoken = false               // The task came by voice
    private var called = Date.distantPast    // When it was called by name, so the next words are surely for it
    private var said: [String] = []          // The user's own words for this task, oldest first
    private var answer = ""                  // Their last answer
    private var approved: Set<Gate.Kind> = [], refused: Set<Gate.Kind> = [], unclear = 0
    private var unattended = false           // Started by a shortcut, perhaps with nobody there
    private var rethink = true              // Think before the next step

    private var takenOver = false
    private var lastUserInput = Date.distantPast
    private var clicks = 0, keys = 0
    private var resumedAt = 0  // Step count at the last resume
    private let idle = 2.0
    private var monitors: [Any] = []
    private var ignoreUserUntil = Date.distantPast
    private var travel = 0.0
    private var lastEscape = Date.distantPast
    private let maxSteps = 25

    /// A question is on screen.
    var waiting: Bool { asking && !replied }

    init(demo: Bool = false, world: World? = nil, memory: Memory? = nil) {
        self.demo = demo
        practice = world != nil
        self.world = world ?? Mac()
        self.memory = memory ?? (demo || world != nil ? Memory(file: nil) : .shared)
        let store = demo || world != nil ? UserDefaults(suiteName: "local.skylite.demo") : nil
        _width = AppStorage(wrappedValue: 1024, "width", store: store)
        _effort = AppStorage(wrappedValue: "auto", "effort", store: store)
        _settle = AppStorage(wrappedValue: 250, "settle", store: store)
        _speak = AppStorage(wrappedValue: false, "speak", store: store)
        _dryRun = AppStorage(wrappedValue: false, "dryRun", store: store)
        guard !demo, !practice else { return }
        ears.onPartial = { [weak self] in
            guard self?.typing == false else { return }
            self?.input = Wake.request(in: $0) ?? $0
            if !$0.isEmpty, self?.running == false, self?.aside == false { self?.clearNotes() }  // The last answer makes way.
        }
        ears.onUtterance = { [weak self] in if self?.typing == false { self?.hear($0, whole: $1) } }
        ears.onCalled = { [weak self] in self?.called = Date(); self?.asleep = false }
        ears.canExtend = { [weak self] in self?.canExtend ?? false }
        ears.onStatus = { [weak self] in
            self?.earsLoading = $0 != "Listening"
            if self?.running == false { self?.status = $0 }
        }
        ears.onError = { [weak self] in self?.listening = false; self?.status = $0; self?.phase = .error }
        if UserDefaults.standard.bool(forKey: "listening") {
            let slept = UserDefaults.standard.bool(forKey: "asleep")
            DispatchQueue.main.async { self.listening = true; self.asleep = slept }
        }
        mouth.onPlaying = { [weak self] in self?.speaking = $0 }  // Don't transcribe ourselves.
        Engine.shared.$state.sink { [weak self] s in
            guard let self else { return }
            modelLoading = s != .ready
            if case .failed(let why) = s, !running { (status, phase) = (why, .error) }
        }.store(in: &bag)
        watchUser()
        HotKey.install { [weak self] in self?.toggleListening() }
        Self.main = self
    }
    private var bag: Set<AnyCancellable> = []

    var median: Double? {
        let t = steps.map(\.total).sorted()
        return t.isEmpty ? nil : t[t.count / 2]
    }

    /// A spoken request nothing has been done for yet. More speech belongs to it.
    private var canExtend: Bool { (spoken && running && !acted && !asking) || (judging > 0 && !running) }

    /// People nearby are talking to each other, so there is no point waiting for them to finish.
    private var aside: Bool { overheard.last.map { Date().timeIntervalSince($0.at) < 15 } ?? false }

    /// Never act or reply over someone talking to us.
    private func hush() async throws {
        while (ears.hearing && !aside && !asleep) || judging > 0 { try await Task.sleep(for: .milliseconds(50)) }
    }

    // MARK: Listening

    /// Awake, or waiting for its name.
    func sleep() {
        guard listening, !asleep else { return }
        asleep = true
        show(Note(Wake.hint))
    }
    func wake() { if !listening { listening = true }; asleep = false }
    func toggleListening() { listening && !asleep ? sleep() : wake() }

    /// Understood without the model. The microphone can only be turned back on by hand.
    private func heeds(_ text: String) -> Bool {
        if Wake.sleeps(text) {
            input = ""
            if asleep { show(Note(Wake.hint)) } else if listening { sleep() } else { show(Note("The microphone is already off.")) }
            return true
        }
        if Wake.micOff(text) {
            input = ""
            listening = false
            show(Note("Microphone off. Press \(HotKey.label) or click the notch's mic to turn it on."))
            return true
        }
        return false
    }

    /// Speech may be meant for someone else, so it has to be judged first. Typing never is, nor anything said after its name.
    func hear(_ text: String, whole: String? = nil) {
        let request = Wake.request(in: text), justCalled = Date().timeIntervalSince(called) < 8
        if asleep {
            if request == nil { return isStop(text) && running ? submit(text) : () }
            asleep = false
        }
        if heeds(text) { return }
        if let request, justCalled || Wake.opens(text) {
            if request.isEmpty { called = Date(); input = ""; return }
            called = .distantPast
            if heeds(request) { return }
            overheard = []
            return take(request, whole: nil)
        }
        if isStop(text) { return submit(text) }
        if justCalled, request == nil {
            called = .distantPast
            overheard = []
            return take(text, whole: nil)
        }
        let late = checking, earlier = judge
        judging += 1
        if !asking, phase == .thinking { current?.cancel() }  // Frees the model to judge this at once.
        judge = Task {
            await earlier?.value
            // The start of this sentence was ignored on its own, so judge all of it.
            if !practice { try? await Engine.shared.waitUntilReady() }
            let words = whole != nil && !running ? whole! : text
            overheard.removeAll { Date().timeIntervalSince($0.at) > 120 }
            let ours = (try? await Model(effort: "off").isForUs(words, doing: running ? task : nil, question: waiting ? status : nil, earlier: turns, overheard: overheard.suffix(6).map(\.text))) ?? true
            judging -= 1
            if ours {
                overheard = []
                if running, late { checking = true }
                take(words, whole: whole)
            } else {
                overheard.append((words, Date()))
                if !typing { input = "" }
                ignored = true
                let count = overheard.count
                Task { try? await Task.sleep(for: .seconds(2.5)); if count == overheard.count || overheard.isEmpty { ignored = false } }
            }
        }
    }

    private func take(_ text: String, whole: String?) {
        if let whole, spoken, running, !acted, !asking {
            input = ""
            restated = whole
            (latest, status) = (text, text)
            current?.cancel()
            return
        }
        let wasRunning = running
        submit(text)
        spoken = running && !wasRunning
    }

    private func isStop(_ text: String) -> Bool {
        ["stop", "stop it", "cancel", "never mind", "nevermind"]
            .contains(text.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespaces)))
    }

    func submit(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        input = ""
        guard !text.isEmpty, !demo else { return }
        if isStop(text) { return stop("Stopped by the user") }
        if heeds(text) { return }
        spoken = false
        if running {
            if asking {
                history.append("User answered: “\(text)”")
                latest = text
                answer = text
                said.append(text)
                replied = true
            } else if checking {  // The old request is over, so this is the next one.
                upNext = text
                (latest, status) = (text, text)
                work?.cancel()
            } else {  // A correction drops whatever was about to happen.
                corrections.append(text)
                said.append(text)
                (approved, refused) = ([], [])
                (latest, status) = (text, text)
                current?.cancel()
            }
            return
        }
        guard permitted() else { return }
        start(text)
    }

    /// From the Shortcuts app. Nobody may be watching, so anything that can't be taken back waits for a yes.
    func begin(unattended text: String) throws {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw ModelError("The task is empty.") }
        guard !running else { throw ModelError("Skylight is busy with another task.") }
        if (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true { throw ModelError("The Mac is locked, so Skylight can't see the screen.") }
        guard permitted() else { throw ModelError(status) }
        start(text)
        unattended = true
    }

    func stop(_ why: String) {
        upNext = nil
        mouth.stop()
        guard running else { return }
        work?.cancel()
        status = why
    }

    private func permitted() -> Bool {
        if practice { return true }
        if !CGPreflightScreenCaptureAccess() {
            CGRequestScreenCaptureAccess()
            status = "Allow Screen Recording, then reopen Skylight"
            phase = .error
            return false
        }
        let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if !dryRun, !Setup.mayControl, !AXIsProcessTrustedWithOptions(prompt) {
            status = "Allow \(Setup.controlName) in System Settings, then try again"
            phase = .error
            return false
        }
        return true
    }

    private func start(_ text: String) {
        mouth.stop()
        (said, answer, approved, refused, unclear, unattended) = ([text], "", [], [], 0, false)
        task = pinned(text, to: world.name())
        (steps, history, before, resumedAt) = ([], [], nil, 0)
        (first, doubts, checking, upNext) = (nil, 0, false, nil)
        (warned, seen, noted) = (false, [], 0)
        loops = Loops()
        (takenOver, clicks, keys) = (false, 0, 0)
        (corrections, restated, acted, rethink, asking) = ([], nil, false, true, false)
        running = true
        (latest, status) = (text, text)
        (phase, aim, caption) = (.thinking, nil, "")
        clearNotes()
        travel = 0
        ignoreUserUntil = Date().addingTimeInterval(0.8)
        if speak { mouth.load() }
        beforeRun()
        work = Task {
            var final: Ending?
            do { final = try await loop() } catch {
                if !Task.isCancelled { status = error.localizedDescription; phase = .error }
            }
            aim = nil
            running = false
            removeNotes { $0.lasting }
            turns.append(Turn(request: task, steps: history, outcome: final.map { ($0.finished ? "" : "Not finished. ") + $0.text }
                              ?? (upNext == nil ? status : "Looked finished, but the user moved on before it was checked.")))
            if turns.count > 20 { turns.removeFirst() }
            memory.note(Memory.Record(at: Date(), request: said.first ?? task, steps: steps.filter { ![.done, .wait, .ask].contains($0.action.action) }.map(\.action.record), outcome: final?.text ?? status, finished: final?.finished ?? false))
            if let next = upNext { return start(next) }
            guard let final else {
                if phase != .error { phase = .idle }
                return
            }
            status = final.text
            phase = final.finished ? .done : .error
            if final.finished { show(Note(final.text)) }
            if speak { mouth.speak(final.text) }
        }
    }

    private func loop() async throws -> Ending {
        if !practice, !Engine.shared.isReady {
            status = "Getting ready…"
            try await Engine.shared.waitUntilReady()
            status = latest
        }
        try await world.prepare()
        for n in 1...maxSteps {
            if takenOver { try await waitForUser() }
            while judging > 0 { try await Task.sleep(for: .milliseconds(30)) }
            if let full = restated {
                task = pinned(full, to: world.name())
                (restated, history, before, rethink, noted) = (nil, [], nil, true, 0)
                said = [full]
            }
            for c in corrections {  // What they said last is the task now. The old request only explains it.
                history.append("User corrected you: “\(c)”")
                task = "\(c) (said to correct or change this earlier request, which no longer stands as it was: “\(task.components(separatedBy: " (said to correct").first ?? task)”)"
            }
            if !corrections.isEmpty { (corrections, rethink, resumedAt) = ([], true, steps.count) }
            let t = Task { try await step(n) }
            current = t
            do {
                let final = try await withTaskCancellationHandler { try await t.value } onCancel: { t.cancel() }
                if let final, corrections.isEmpty, restated == nil, judging == 0 { return final }
            } catch {
                try Task.checkCancellation()
                guard takenOver || !corrections.isEmpty || restated != nil || judging > 0 || resumed(error) else { throw error }
            }
        }
        return Ending(text: "I stopped after \(maxSteps) steps.", finished: false)
    }

    /// A step dropped to judge some words, which turned out not to be for us, is simply taken again.
    private func resumed(_ e: Error) -> Bool { e is CancellationError || (e as? URLError)?.code == .cancelled }

    /// Returns an ending when the task is over.
    /// Keys that work without anything to see, so they aren't mistaken for failures.
    private static func quiet(_ s: Step?) -> String? {
        guard let s, s.action.action == .key, let k = s.action.text?.lowercased().replacingOccurrences(of: " ", with: "") else { return nil }
        return ["cmd+a": " (selected everything; typing now replaces it)", "cmd+c": " (copied; nothing to see)"][k]
    }

    private func step(_ n: Int) async throws -> Ending? {
        phase = .thinking
        var t = Date()
        func lap() -> Double { defer { t = Date() }; return Date().timeIntervalSince(t) }

        let shot = try await world.capture(width: width)
        let now = world.names(at: nil)
        let controls = await world.controls()
        if let before, history.count > noted, steps.last?.action.action != .use, history.last?.contains("Checked the screen:") != true, history.last?.hasPrefix("You are repeating") != true {
            let change = Windows.change(from: windows, to: now) + (windows.first == now.first ? Control.change(from: seen, to: controls) : "")
            history[history.count - 1] += shot.differs(from: before) || !change.isEmpty ? " (screen changed\(change))" : Self.quiet(steps.last) ?? (history.last?.contains("confirmed by macOS: it") == true ? "" : " (no visible change)")
        }
        // The same step making the same change again means something in between undid it.
        let state = controls.isEmpty ? "" : (now + controls.map { "\($0.role)|\($0.label)|\($0.value)|\($0.frame.integral)" }).joined(separator: "\n")
        let again = history.count > noted || steps.isEmpty ? loops.see(state, after: steps.last.map { "\($0.action.action) \($0.action.text ?? "")" } ?? "") : 0
        if again == 2 {
            rethink = true
            history.append("You have now made this same change twice, so you are doing and undoing it. If the screen is how the Task wants it, you are done. Otherwise try another way.")
        } else if again > 2 { return Ending(text: "I kept doing and undoing the same thing, so I stopped.", finished: false) }
        noted = history.count  // A step taken again after an interruption is not described twice.
        (windows, seen) = (now, controls)
        let minimized = await world.minimized()
        let previous = before ?? first ?? shot
        before = shot
        if first == nil { first = shot }
        let capture = lap()

        // Think at the start, after the user steps in, and when a step did nothing. Otherwise be quick.
        let think = rethink || history.last?.hasSuffix("(no visible change)") == true
        let reply = try await Model(effort: effort == "auto" ? (think ? "low" : "off") : effort, facts: memory.facts, now: world.now, tools: !world.demo).next(task: task, earlier: turns, steps: history, window: now.first ?? "none", windows: now, minimized: minimized, controls: controls, jpeg: shot.jpeg)
        try await hush()  // Never act or reply over someone talking.
        rethink = false
        var a = reply.action
        var needsClick = a.action == .fill
        if let id = a.id, ![.window, .open_app, .key, .use].contains(a.action), controls.indices.contains(id - 1) {
            let f = controls[id - 1].frame, s = CGDisplayBounds(CGMainDisplayID())
            a.x = Int(((f.midX - s.minX) / s.width * 1000).rounded()); a.y = Int(((f.midY - s.minY) / s.height * 1000).rounded())
            if !controls[id - 1].label.isEmpty { a.target = String(controls[id - 1].label.prefix(80)) }
            if a.action == .type, controls[id - 1].role == "field", !controls[id - 1].focused { needsClick = true }
        }
        status = latest
        caption = a.caption
        var step = Step(id: n, action: a, capture: capture, firstToken: reply.firstToken,
                        generate: reply.total - reply.firstToken)
        // It is often too sure of itself, so "done" has to survive a second look at the screen.
        if a.action == .done || (a.saysFinished && !history.isEmpty) {
            status = "Checking it worked…"
            checking = true
            defer { checking = false }
            let v = try await Model(effort: "low").check(task: task, earlier: turns, steps: history, claim: a.say ?? "Nothing is left to do.", controls: controls,
                                                         start: (first ?? shot).jpeg, before: previous.jpeg, now: shot.jpeg)
            try await hush()
            status = latest
            if a.action == .done { steps.append(step) }
            switch v.status {
            case .done: return Ending(text: a.action == .done ? a.say ?? v.say : v.say, finished: true)
            case .impossible: return Ending(text: v.say, finished: false)
            case .not_done:
                doubts += 1
                if doubts > 2 { return Ending(text: "I couldn't finish this. Still missing: \(v.missing)", finished: false) }
                history.append("\(n). Checked the screen: probably not done. \(v.evidence) Still missing: \(v.missing)")
                rethink = true
                checking = false
                if v.committed {  // Trying again could send or buy it twice.
                    try await ask("\(v.say) Try again?")
                    return nil
                }
                if a.action == .done { return nil }
            }
        }
        if [.click, .double_click, .right_click, .fill, .scroll].contains(a.action), (try? Hands.point(a)) == nil || (a.x == 0 && a.y == 0) {
            steps.append(step)
            history.append("\(n). \(a.action.rawValue) failed: no position. Look for it again, or try another way")
            rethink = true
            return nil
        }
        if a.x != nil, let p = try? Hands.point(a) { aim = p } else if ![.type, .key].contains(a.action) { aim = nil }
        if dryRun { steps.append(step); return Ending(text: "Dry run: \(a.summary)", finished: true) }
        if a.action == .ask {
            steps.append(step)
            let blank = "ask failed: say must hold the question itself, such as “The blue file or the red one?”"
            if (a.say ?? "").trimmingCharacters(in: .whitespaces).isEmpty, history.last?.contains(blank) != true {
                history.append("\(n). \(blank)")
                return nil
            }
            answer = ""
            try await ask(a.say ?? "What should I do next?")
            if let kind = Gate.kind(asking: a.say ?? ""), Gate.yes(answer) == true { approved.insert(kind); refused.remove(kind) }
            return nil
        }
        // The model says what it thinks is risky. The gate doesn't take its word for it.
        let gate = consequence(of: a, in: controls, window: now.first ?? "")
        if let gate, refused.contains(gate.kind) {
            steps.append(step)
            history.append("\(n). Not done, because the user has not said yes to it: \(a.summary). Finish without it, or stop")
            rethink = true
            return nil
        }
        let blocked = gate.map { !approved.contains($0.kind) && (unattended && $0.kind != .remember && $0.kind != .run || !Gate.asked($0.kind, in: said, name: a.text ?? "")) } ?? false
        if blocked, gate?.kind == .remember {
            steps.append(step)
            history.append("\(n). Not remembered: the user didn't ask for that")
            return nil
        }
        if blocked || (a.risky && !(gate.map { approved.contains($0.kind) } ?? false)) {  // Ask in words and take any answer. The model reads it and decides again.
            steps.append(step)
            history.append("\(n). Not done yet, checking first: \(a.summary)")
            answer = ""
            try await ask(blocked ? gate!.question : a.say ?? "\(a.caption)?", as: .approval)
            if let kind = gate?.kind {
                switch Gate.yes(answer) {
                case true?: approved.insert(kind); refused.remove(kind)
                case false?: refused.insert(kind)
                case nil: unclear += 1; if unclear > 1 { refused.insert(kind) }
                }
            }
            return nil
        }
        if a.action != .wait { acted = true }
        phase = .acting  // Set before the click, so the island can get out of its way.
        t = Date()
        let place = (try? Hands.point(a)).map { " in \(world.name(at: $0))" } ?? ""
        history.append("\(n). \(a.summary)\(place)")
        var note: String?
        do {
            if needsClick {
                var click = a
                (click.action, click.text) = (.click, nil)
                _ = try await world.perform(click)
                try await Task.sleep(for: .milliseconds(120))
            }
            var move = a
            if a.action == .fill {
                (move.action, move.text) = (.key, "cmd+a")
                _ = try await world.perform(move)
                (move.action, move.text) = (a.text?.isEmpty == false ? .type : .key, a.text?.isEmpty == false ? a.text : "delete")
            }
            note = try await world.perform(move)
            if let gate { approved.remove(gate.kind) }  // One yes, one time
            if a.action == .use { history[history.count - 1] += " (confirmed by macOS) \(note ?? "")" }
        } catch {
            history[history.count - 1] += Task.isCancelled ? " (interrupted)" : " (failed: \(error.localizedDescription))"
            try Task.checkCancellation()
            guard error is ModelError else { throw error }
            rethink = true  // Tell the model and let it find another way.
        }
        if a.action == .window, a.text != "close", history.last?.contains("(failed") == false { history[history.count - 1] += " (confirmed by macOS\(note.map { ": " + $0 } ?? ""))" }
        step.act = lap()
        steps.append(step)

        // Three of the last six steps being the same one means it is going in circles.
        if a.action != .scroll, steps.dropFirst(resumedAt).suffix(6).filter({ $0.action.resembles(a) }).count >= 3 || (a.action == .fill && steps.dropFirst(resumedAt).suffix(3).filter({ $0.action == a }).count >= 2) {
            if warned { return Ending(text: "I'm going in circles, so I stopped.", finished: false) }
            (warned, rethink, resumedAt) = (true, true, steps.count)
            history.append("You are repeating yourself and it isn't working. Do something different: another control, a shortcut, a menu, or scroll.")
        }
        try await Task.sleep(for: .milliseconds(settle))
        return nil
    }

    /// What a step would send, pay, delete or run, whatever the model calls it.
    private func consequence(of a: Action, in controls: [Control], window: String) -> (kind: Gate.Kind, question: String)? {
        var kind: Gate.Kind?
        switch a.action {
        case .use: return world.consequence(a)
        case .click, .double_click:
            let p = try? Hands.point(a)
            let under = controls.filter { c in p.map(c.frame.contains) ?? false }.min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
            if let under { if !["row", "text", "field", "tab"].contains(under.role) { kind = Gate.kind(label: under.label) } }
            if kind == nil, under.map({ !["row", "text", "field", "tab"].contains($0.role) }) ?? true { kind = Gate.kind(label: a.target) }
        case .key: kind = Gate.kind(key: a.text ?? "", window: window, typed: [.type, .fill].contains(steps.last?.action.action))
        case .type: kind = Gate.sendsByTyping(a.text ?? "", window: window) ? .send : nil
        default: break
        }
        return kind.map { ($0, Gate.question($0, a)) }
    }

    /// Waits for a typed or spoken answer. Doing something on screen instead counts as a takeover.
    private func ask(_ question: String, as kind: Phase = .asking) async throws {
        replied = false
        status = question
        phase = kind
        show(Note(question, lasting: true))
        history.append("Asked the user: \(question)")
        asking = true
        defer { asking = false; removeNotes { $0.lasting } }
        if speak { mouth.speak(question) }
        let began = Date()
        while !replied {
            if unattended, Date().timeIntervalSince(began) > 600 { throw ModelError("Nobody answered, so I stopped at: \(question)") }
            try await Task.sleep(for: .milliseconds(100))
        }
        unattended = false  // Someone is here
        rethink = true
        status = latest
        phase = .thinking
    }

    // MARK: Notes

    /// Writes words on the screen. They fade after a reading time, on Esc, or when the next task starts.
    func show(_ note: Note) {
        notes.append(note)
        guard !note.lasting else { return }
        Task {
            try? await Task.sleep(for: .seconds(note.readingTime))
            removeNotes { $0.id == note.id }
        }
    }

    func clearNotes() { removeNotes { _ in true } }

    private func removeNotes(where gone: (Note) -> Bool) {
        if notes.contains(where: gone) { notes.removeAll(where: gone) }
    }

    // MARK: Takeover

    private func takeOver() {
        takenOver = true
        status = "You have control. I'll continue when you pause."
        current?.cancel()
        mouth.stop()
        (phase, aim) = (.paused, nil)
    }

    private var userIsBusy: Bool {
        Date().timeIntervalSince(lastUserInput) < idle || NSEvent.pressedMouseButtons != 0 || !input.isEmpty || typing
    }

    private func waitForUser() async throws {
        while userIsBusy { try await Task.sleep(for: .milliseconds(100)) }
        // Counts only: what was typed is never recorded.
        history.append("User took over: \(clicks) clicks, \(keys) keys pressed")
        (takenOver, clicks, keys, travel, resumedAt, rethink) = (false, 0, 0, 0, steps.count, true)
        status = "Checking what changed…"
        phase = .thinking
    }

    /// Real input pauses the task. Esc twice always stops.
    private func watchUser() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseDown, .rightMouseDown, .scrollWheel, .keyDown]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] e in
            let synthetic = e.cgEvent?.getIntegerValueField(.eventSourceUserData) == Hands.tag
            MainActor.assumeIsolated {
                guard let self, self.running, !synthetic else { return }
                if e.type == .keyDown { self.checkEscape(e) }
                self.userDid(e.type, moved: e.type == .mouseMoved ? hypot(e.deltaX, e.deltaY) : 0)
            }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            MainActor.assumeIsolated { self?.checkEscape(e) }
            return e
        }) { monitors.append(m) }
    }

    private func checkEscape(_ e: NSEvent) {
        guard e.keyCode == 53 else { return }
        removeNotes { !$0.lasting }
        if Date().timeIntervalSince(lastEscape) < 1 { stop("Stopped") }
        lastEscape = Date()
    }

    func userDid(_ type: NSEvent.EventType, moved: Double = 0) {
        guard running, Date() > ignoreUserUntil else { return }
        let gap = Date().timeIntervalSince(lastUserInput)
        lastUserInput = Date()
        switch type {
        case .keyDown: keys += 1
        case .leftMouseDown, .rightMouseDown: clicks += 1
        case .mouseMoved where !takenOver:
            // Ignore bumps, and moving about while a question is open.
            travel = gap > 0.5 ? moved : travel + moved
            guard travel > 60, !asking else { return }
        default: break
        }
        if !takenOver { takeOver() }
    }
}
