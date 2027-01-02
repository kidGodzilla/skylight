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
    var from: String? = nil  // Claude or Codex, whose words these are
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
    @Published private(set) var ink: [Ink] = []

    @AppStorage var width: Int
    @AppStorage var effort: String { didSet { let e = effort; Engine.openings = { Model.openings(effort: e) }; Engine.warm() } }
    @AppStorage var settle: Int
    @AppStorage var speak: Bool
    @AppStorage var dryRun: Bool
    @AppStorage var askClaude: Bool
    @AppStorage var askCodex: Bool
    @Published var advisors: [Advisor] = []  // Those installed
    var consult: (Advisor, String) async throws -> String = { try await $0.ask($1) }
    private var consulting: Date?  // Since when it waits for an answer from one. The user can use the Mac meanwhile

    var beforeRun: () -> Void = {}

    /// Something is being typed in the field: a running task waits, and speech leaves the field alone.
    var typing = false { didSet { ears.muted = typing; if typing, !oldValue { prime() } } }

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
    private var aimed: Action?  // The last step, if it was aimed at the picture and not at a control
    private var unseen = false  // The last step changed nothing that has a name
    private var blind = false  // The last look had names only
    private var pointed = false, waited = false  // Told to draw; waited for a page
    private var hollow = false  // Told that the message it was about to send is empty
    private var shaky = false  // The last thing typed wasn't seen to arrive
    private var carried: Set<Gate.Kind> = [], sentAt: Int?, sentBy: (window: String, at: Date)?  // What was sent, paid or deleted in this task, and the step that last sent something
    private var balked = false  // The last thing tried failed, and only looking things up has worked since
    private var previous: Shot?, idleLooks = 0, worked = false
    private var ahead: (task: String, work: Task<Look, Error>, feed: Feed)?  // Started before they finished speaking
    private var loops = Loops()
    private var warnings = 0  // Times told that it is repeating itself, since anything new came of a step
    private var doubted = 0   // Step count at the last doubt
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
    private var pages = Pages(), bare: Set<String> = [], drawn: [String: Bool] = [:]  // Windows, and whether much of them has no names
    private var focus: (window: String, frame: CGRect, area: CGRect, looks: Int)?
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
    private let maxSteps = 2000  // Looks. Only a runaway gets here: when to stop is the model's to say
    private var seen: Set<String> = [], stale: Set<Int> = []  // Screens so far, and the steps that led to nothing new
    private var combed = 0  // Times it was sent back for a part it had left out

    /// A question is on screen.
    var waiting: Bool { asking && !replied }

    init(demo: Bool = false, world: World? = nil, memory: Memory? = nil) {
        self.demo = demo
        practice = world != nil
        self.world = world ?? Mac()
        self.memory = memory ?? (demo || world != nil ? Memory(file: nil) : .shared)
        let store = demo || world != nil ? UserDefaults(suiteName: "local.skylite.demo") : nil
        _width = AppStorage(wrappedValue: 768, "width", store: store)
        _effort = AppStorage(wrappedValue: "auto", "effort", store: store)
        _settle = AppStorage(wrappedValue: 250, "settle", store: store)
        _speak = AppStorage(wrappedValue: false, "speak", store: store)
        _dryRun = AppStorage(wrappedValue: false, "dryRun", store: store)
        _askClaude = AppStorage(wrappedValue: false, "askClaude", store: store)
        _askCodex = AppStorage(wrappedValue: false, "askCodex", store: store)
        if demo { advisors = Advisor.allCases }
        if demo || practice { consult = { a, _ in throw ModelError("\(a.name) is never asked in practice") } }
        guard !demo, !practice else { return }
        findAdvisors()
        Setting.stopListening = { [weak self] in
            guard let self, listening else { return "The microphone is already off." }
            asleep = true
            return "Not listening now, until someone says “Hey Skylight”."
        }
        ears.onPartial = { [weak self] in
            guard self?.typing == false else { return }
            self?.input = Wake.request(in: $0) ?? $0
            if !$0.isEmpty, self?.running == false, self?.aside == false { self?.clearNotes(answers: false); self?.prime() }  // The last answer makes way.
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
        ears.busy = { [weak self] in self?.running == true }
        ears.onStop = { [weak self] in if self?.typing == false { self?.input = ""; self?.stop("Stopped by the user") } }
        ears.onInterrupt = { [weak self] in self?.mouth.stop() }
        ears.onLikely = { [weak self] in self?.guess($0) }
        ears.onRetract = { [weak self] in self?.unlikely() }
        mouth.onSaying = { [weak self] in self?.ears.saying = $0 }  // So it isn't taken for a request
        if speak { mouth.load() }
        Engine.shared.$state.sink { [weak self] s in
            guard let self else { return }
            modelLoading = s != .ready && s != .off
            if case .failed(let why) = s, !running { (status, phase) = (why, .error) }
        }.store(in: &bag)
        let e = effort
        Engine.openings = { Model.openings(effort: e) }
        watchUser()
        HotKey.install { [weak self] in self?.toggleListening() }
        Self.main = self
        Timers.announce = { [weak self] in
            self?.show(Note($0))
            NSSound(named: "Glass")?.play()
            if self?.speak == true { self?.mouth.speak($0) }
        }
    }
    private var bag: Set<AnyCancellable> = []

    var median: Double? {
        let t = steps.map(\.total).sorted()
        return t.isEmpty ? nil : t[t.count / 2]
    }

    /// A spoken request nothing has been done for yet. More speech belongs to it.
    private var canExtend: Bool { (spoken && running && !acted && !asking && (consulting.map { Date().timeIntervalSince($0) < 4 } ?? true)) || (judging > 0 && !running) }

    // MARK: Claude and Codex

    func isOn(_ a: Advisor) -> Bool { a == .claude ? askClaude : askCodex }
    func toggle(_ a: Advisor) {
        if a == .claude { askClaude.toggle() } else { askCodex.toggle() }
        objectWillChange.send()
    }
    /// Again whenever the settings open, as one may have just been installed.
    func findAdvisors() {
        guard !demo, !practice else { return }
        Task { let found = await Advisor.installed(); if found != advisors { advisors = found } }
    }

    /// What can be done without the model, as things are now.
    private static let slow = CommandLine.arguments.contains("--no-quick")  // Everything goes to the model, to test what the shortcuts are worth
    private func quick(_ text: String, now: Date = Date(), after last: Action? = nil) -> Quick.Plan? {
        if Self.slow { return nil }
        guard let p = Quick.plan(text, apps: Quick.apps(in: world), windows: world.names(at: nil), front: world.name(), now: now, last: last, asks: Set(advisors.filter(isOn))) else { return nil }
        return p.ask != nil || literal(p, text) ? p : nil
    }

    /// One plain thing, meant as it stands. Anything that needs a guess goes to the model, and so does what they told it something about.
    private func literal(_ p: Quick.Plan, _ text: String) -> Bool {
        func words(_ s: String) -> Set<String> { Set(s.lowercased().split { !$0.isLetter }.map(String.init).filter { $0.count > 3 }) }
        let sure: Set<Tool> = [.media, .system, .timer, .app_quit]
        guard text.split(separator: " ").count <= 7, Set(p.actions.map(\.action)).count == 1, p.actions.count == 1 || p.actions[0].action == .window,
              p.actions.allSatisfy({ [.scroll, .key, .window, .open_app].contains($0.action) || $0.tool.map(sure.contains) == true }) else { return false }
        return !memory.facts.contains { !words($0).isDisjoint(with: words(text)) }
    }

    /// “Ask Claude how …”. Whatever happens, the local model stays out of it.
    private func advice(on text: String) async throws -> Ending? {
        guard let a = quick(text)?.ask else { return nil }
        let doing = "Asking \(a.who.name)" + (a.selection ? " about the selected text" : "")
        if dryRun { return Ending(text: "Dry run: \(doing)", finished: true) }
        unlikely()
        (status, caption, consulting) = (doing, doing, Date())
        defer { consulting = nil }
        var question = a.question
        if a.selection {
            guard let s = try? await world.perform(Action(left: "", action: .use, tool: .selection, target: "", risky: false)) else {
                try Task.checkCancellation()
                throw ModelError("No text is selected, or this app doesn't share it.")
            }
            question += "\n\n" + s
        }
        let answer = try await consult(a.who, question)
        try await hush()
        return Ending(text: answer, finished: true, from: a.who.name)
    }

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
        if !practice, !running, Wake.recalibrates(text) {
            input = ""
            Gaze.shared.setUp()
            return true
        }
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
        if let h = hasty {
            hasty = nil
            if h.words == Self.letters(text), Date().timeIntervalSince(h.at) < 5 { input = ""; return }  // Already done
        }
        let request = Wake.request(in: text), justCalled = Date().timeIntervalSince(called) < 8
        if asleep {
            if request == nil { return isStop(text) && running ? submit(text) : () }
            asleep = false
        }
        if heeds(text) { return }
        if listening, let first = Wake.before(text) {  // “Open Safari, then stop listening”
            hear(first)
            return sleep()
        }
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
        let full = whole != nil && (!running || (spoken && !acted && !asking)) ? whole! : text
        // They looked at the notch while saying it, and nobody else is being talked to
        let glance = practice ? Gaze.Glance.unknown : Gaze.shared.glance(over: Double(full.count) / 14 + 1)
        if glance == .notch, judging == 0, !aside { overheard = []; return take(full, whole: whole) }
        if !running, judging == 0, !aside, quick(full)?.ask != nil { return take(full, whole: nil) }
        if judging == 0 {  // Plain cases need no model
            switch meant(full) {
            case .yes: overheard = []; return take(full, whole: whole)
            case .no: return ignore(full)
            case .unsure: break
            }
        }
        if !running, judging == 0, !aside, !Quick.everyday(text), quick(text) != nil { return take(text, whole: nil) }
        let late = checking, earlier = judge, stopped = halt
        judging += 1
        if !asking, phase == .thinking { current?.cancel() }  // Frees the model to judge this at once.
        judge = Task {
            await earlier?.value
            // The start of this sentence was ignored on its own, so judge all of it.
            if !practice { try? await Engine.shared.waitUntilReady() }
            let words = whole != nil && !running ? whole! : text
            let known = early.flatMap { $0.words == Self.letters(words) && !running ? $0.work : nil }
            early = nil
            if known == nil { unlikely() }  // Thinking about other words would only hold this up
            let ours = !practice && Engine.isOff ? false : (try? await (known ?? verdict(on: words)).value) ?? false  // Better to miss a request than act on talk
            judging -= 1
            guard stopped == halt else { return }  // They said stop in the meantime
            if ours {
                overheard = []
                if running, late { checking = true }
                take(words, whole: whole)
            } else {
                ignore(words)
            }
        }
    }

    private func meant(_ words: String) -> Wake.Meant {
        let recent = Date().addingTimeInterval(-120)
        return Wake.meant(words, running: running, asked: waiting, talking: overheard.contains { $0.at > recent })
    }

    private func ignore(_ words: String) {
        unlikely()
        overheard.append((words, Date()))
        if !typing { input = "" }
        ignored = true
        let count = overheard.count
        Task { try? await Task.sleep(for: .seconds(2.5)); if count == overheard.count || overheard.isEmpty { ignored = false } }
    }

    private var hasty: (words: String, at: Date)?  // Done at the first pause, before the sentence had surely ended

    /// “Scroll down” needn't wait to see whether more follows.
    private func atOnce(_ text: String) -> Bool {
        guard !running, !asleep, judging == 0, !dryRun, Phrase.of(text) == .closed, !Quick.everyday(text),
              let p = quick(text), Quick.harmless(p) else { return false }
        submit(text)
        spoken = running
        hasty = (Self.letters(text), Date())
        return true
    }

    /// Probably the end of a sentence. If it is surely for us, start thinking.
    private func guess(_ text: String) {
        let request = Wake.request(in: text), justCalled = Date().timeIntervalSince(called) < 8
        guard !asleep || request != nil, !typing else { return }
        if let request, !request.isEmpty, justCalled || Wake.opens(text) { return likely(request) }
        if justCalled { return likely(text) }
        if !running, !aside, quick(text)?.ask != nil { return }  // Surely for us, and nothing to think about
        switch meant(text) {
        case .yes: if !atOnce(text) { likely(text) }
        case .no: break
        case .unsure:  // Find out during the silence, then think
            guard !running, judging == 0, practice || Engine.shared.isReady else { return }
            let work = verdict(on: text)
            early = (Self.letters(text), work)
            Task { if (try? await work.value) == true, early?.words == Self.letters(text), !running { likely(text) } }
        }
    }
    private var early: (words: String, work: Task<Bool, Error>)?  // Whether what was just said is for us, asked before it surely ended
    private static func letters(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
    private func verdict(on words: String) -> Task<Bool, Error> {
        overheard.removeAll { Date().timeIntervalSince($0.at) > 120 }
        let looked = practice ? Gaze.Glance.unknown : Gaze.shared.glance(over: Double(words.count) / 14 + 1)
        let doing = running ? task : nil, question = waiting ? status : nil, turns = turns, before = overheard.suffix(6).map(\.text)
        return Task { try await Model(effort: "off").isForUs(words, doing: doing, question: question, earlier: turns, overheard: before, away: looked == .away) }
    }

    private func take(_ text: String, whole: String?) {
        if let whole, spoken, running, !acted, !asking {
            input = ""
            if consulting != nil {  // They hadn't finished the question
                (upNext, latest, status) = (whole, whole, whole)
                work?.cancel()
                return
            }
            restated = whole
            (latest, status) = (text, text)
            current?.cancel()
            return
        }
        let wasRunning = running
        submit(text)
        spoken = running && !wasRunning
    }

    private func isStop(_ text: String) -> Bool { Wake.stops(text) }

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
            } else if checking || consulting != nil {  // The old request is over, so this is the next one.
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
        halt += 1
        unlikely()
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
        if !dryRun, !Setup.mayControl, !Setup.askControl() {
            status = "Allow \(Setup.controlName) in System Settings, then try again"
            phase = .error
            return false
        }
        return true
    }

    private var primed = Date.distantPast
    /// Someone has begun to talk or type: the model reads the screen meanwhile, which is most of what it has to read.
    func prime() {
        guard !running, ahead == nil, !asleep, Date().timeIntervalSince(primed) > 4, practice || Engine.shared.isReady, practice || CGPreflightScreenCaptureAccess() else { return }
        primed = Date()
        world.seek("")
        Task {
            try await world.prepare()
            let l = try await look(), picture = l.named ? nil : try await l.picture!.value
            guard !running, ahead == nil else { return }  // Too late to help
            await model().prime(earlier: turns, window: l.said, windows: l.names, minimized: l.minimized, controls: l.controls, jpeg: picture?.jpeg)
        }
    }

    /// They seem to be done talking: looks and thinks already, but does nothing. Thrown away if more words come.
    func likely(_ text: String) {
        guard !running, judging == 0, practice || Engine.shared.isReady, practice || CGPreflightScreenCaptureAccess() else { return }
        let task = pinned(text.trimmingCharacters(in: .whitespacesAndNewlines), to: world.name())
        guard ahead?.task != task else { return }
        guard quick(text) == nil else { return }  // Needs no thought
        ahead?.work.cancel(); ahead?.feed.cancel()
        world.seek(text)
        let feed = Feed()
        ahead = (task, Task {
            try await world.prepare()
            let l = try await look()
            try Task.checkCancellation()
            think(task, about: l, picture: l.named ? nil : try await l.picture!.value, into: feed)
            return l
        }, feed)
    }
    /// Sets the model going. Its steps come through the feed.
    private func think(_ task: String, about l: Look, picture: Shot?, close: (jpeg: Data, area: CGRect)? = nil, into feed: Feed) {
        var m = model(stuck: stuck)
        if close != nil { m.patience = 900 }  // Reading a picture takes words
        let turns = turns, history = history, notes = pages.recall(besides: Pages.lines(l.controls)), world = world
        feed.start { [m] each in
            let named = await world.named(in: task), notes = named.isEmpty ? notes : ["Files and folders the Task calls by name, as they were when it began. The numbers work with the files tools:\n" + named] + notes
            return try await m.next(task: task, earlier: turns, steps: history, window: l.said, windows: l.names, minimized: l.minimized, controls: l.controls, commands: l.commands, notes: notes, jpeg: picture?.jpeg, close: close?.jpeg, closer: { x, y in
                if let close, close.area.insetBy(dx: -120, dy: -120).contains(CGPoint(x: x, y: y)) { return close }  // Sharpest, and guesses at small things are often off
                return picture?.closer(x, y)
            }, each: each)
        }
    }
    func unlikely() {
        ahead?.work.cancel(); ahead?.feed.cancel(); ahead = nil
        early?.work.cancel(); early = nil
    }

    private func start(_ text: String) {
        let lastDone = steps.last { ![.done, .ask, .wait].contains($0.action.action) }?.action
        mouth.stop()
        (said, answer, approved, refused, unclear, unattended) = ([text], "", [], [], 0, false)
        task = pinned(text, to: world.name())
        if let a = ahead, a.task != task { unlikely() }
        (steps, history, before, resumedAt) = ([], [], nil, 0)
        (first, doubts, checking, upNext) = (nil, 0, false, nil)
        (warnings, doubted, unseen, previous, idleLooks, worked, blind, balked) = (0, 0, false, nil, 0, false, false, false)
        (carried, sentAt, sentBy, pointed, waited, hollow) = ([], nil, nil, false, false, false)
        loops = Loops()
        (seen, stale, combed) = ([], [], 0)
        (pages, bare, drawn, focus) = (Pages(), [], [:], nil)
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
            do {
                final = try await advice(on: text)
                if final == nil { final = try await instantly(text, after: lastDone) }
                if final == nil { final = try await loop() }
            } catch {
                if !Task.isCancelled { status = error.localizedDescription; phase = .error }
            }
            aim = nil
            running = false
            removeNotes { $0.lasting && !$0.drawn }
            turns.append(Turn(request: task, steps: history, outcome: final.map { ($0.finished ? "" : "Not finished. ") + ($0.from.map { "\($0) answered: " } ?? "") + ($0.from == nil ? $0.text : String($0.text.prefix(600))) }
                              ?? (upNext == nil ? status : steps.isEmpty ? "The user moved on." : "Looked finished, but the user moved on before it was checked.")))
            if turns.count > 20 { turns.removeFirst() }
            memory.note(Memory.Record(at: Date(), request: said.first ?? task, steps: steps.filter { ![.done, .wait, .ask].contains($0.action.action) }.map(\.action.record), outcome: final?.text ?? status, finished: final?.finished ?? false))
            if let next = upNext { return start(next) }
            guard let final else {
                if phase != .error { phase = .idle }
                return
            }
            status = final.text
            phase = final.finished ? .done : .error
            if final.finished, !steps.allSatisfy({ [.key, .scroll, .type].contains($0.action.action) }) || steps.isEmpty { show(final.from.map { Note.answer(final.text, from: $0, height: Screen.frame.height * 0.6) } ?? Note(final.text)) }
            if speak { mouth.speak(final.text) }
        }
    }

    /// Simple requests, done without the model. nil hands over to it, with whatever was already done.
    private func instantly(_ text: String, after previous: Action?) async throws -> Ending? {
        if let e = try await press(text) { return e }
        guard history.isEmpty else { return nil }
        guard !dryRun, let plan = quick(text, now: world.now, after: previous), !(world.demo && plan.actions.contains { $0.action == .use }) else { return nil }
        acted = true
        phase = .acting
        let quick = Task { try await Quick.run(plan, on: world) { [weak self] in self?.caption = $0.caption } as Quick.Outcome? }
        current = Task { _ = try? await withTaskCancellationHandler { try await quick.value } onCancel: { quick.cancel() }; return nil }
        guard let out = try await withTaskCancellationHandler(operation: { try await quick.value }, onCancel: { quick.cancel() }) else { return nil }
        try Task.checkCancellation()
        history = out.done.enumerated().map { "\($0.offset + 1). \($0.element.action.summary)" + ([.use, .window].contains($0.element.action.action) ? " (confirmed: \($0.element.note ?? ""))" : "") }
        if takenOver || !corrections.isEmpty {  // The model works out what is left
            phase = .thinking
            return nil
        }
        if let problem = out.problem {
            history.append("The next part failed: \(problem)")
            phase = .thinking
            return nil
        }
        steps = out.done.enumerated().map { Step(id: $0.offset + 1, action: $0.element.action) }
        return Ending(text: out.say.isEmpty ? "Done." : out.say, finished: true)
    }

    /// “Click Archive”, when exactly one thing in the front window has that name. nil leaves it to the model.
    private func press(_ text: String) async throws -> Ending? {
        guard !dryRun, !Self.slow, Quick.pressed(text) != nil, world.prompt() == nil else { return nil }
        let now = await glance()
        guard let c = Quick.spot(text, in: now.controls) else { return nil }
        let s = Screen.frame
        let a = Action(left: "", action: .click, target: String(c.label.prefix(80)), risky: false, x: Int(((c.frame.midX - s.minX) / s.width * 1000).rounded()), y: Int(((c.frame.midY - s.minY) / s.height * 1000).rounded()))
        guard consequence(of: a, in: now.controls, window: now.front) == nil else { return nil }
        (acted, phase, caption, aim) = (true, .acting, a.caption, try? Hands.point(a))
        let t = Date()
        history = ["1. \(a.summary) in \(now.front)"]
        do {
            let done = try await world.act(a, on: c)
            _ = await world.settle(max: Double(max(settle, 50)) / 1000)
            let next = await glance()
            guard done.proof == .confirmed || next.state != now.state else { throw ModelError("no visible change") }
            steps = [Step(id: 1, action: a, act: Date().timeIntervalSince(t))]
            return corrections.isEmpty && !takenOver ? Ending(text: "Clicked \(c.label.prefix(60)).", finished: true) : nil
        } catch {
            try Task.checkCancellation()
            history = ["1. \(a.summary) (\(error.localizedDescription))"]
            phase = .thinking
            return nil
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
                (restated, history, before, rethink, unseen) = (nil, [], nil, true, false)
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
        return Ending(text: "I stopped after looking \(maxSteps) times.", finished: false)
    }

    /// A step dropped to judge some words, which turned out not to be for us, is simply taken again.
    private func resumed(_ e: Error) -> Bool { e is CancellationError || (e as? URLError)?.code == .cancelled }

    /// Keys that work without anything to see, so they aren't mistaken for failures.
    private static func quiet(_ a: Action) -> String? {
        guard a.action == .key, let k = a.text?.lowercased().replacingOccurrences(of: " ", with: "") else { return nil }
        return ["cmd+a": " (selected everything; typing now replaces it)", "cmd+c": " (copied; nothing to see)"][k]
    }

    /// The screen at one moment.
    private struct Look {
        var names: [String], controls: [Control], minimized: [String] = [], commands: [String] = [], picture: Task<Shot, Error>? = nil, typist: String? = nil, pageless = false, drawn = false, file: String? = nil
        var front: String { names.first ?? "none" }
        /// For the model: keys don't always go to the window in front.
        var said: String { front + (file.map { " (a file saved at \($0))" } ?? "") + (typist.map { ". Keys go to \($0), which has no window in front" } ?? "") }
        var named: Bool { !pageless && !drawn && controls.filter { $0.role != "text" }.count >= 5 }
        /// What can be read, to tell whether anything changed. Empty when the window names nothing.
        var state: String { controls.isEmpty ? "" : (names + controls.map { "\($0.role)|\($0.label)|\($0.value)|\($0.frame.integral)" }).joined(separator: "\n") }
        /// Where everything is, whatever it holds.
        var layout: [String] { controls.map { "\($0.role)|\($0.label)|\($0.frame.integral)" } }
        func shows(_ words: String) -> Bool {
            let w = Self.plain(words)
            return w.count > 1 && (names.contains { Self.plain($0).contains(w) } || controls.contains { Self.plain($0.label + " " + $0.value).contains(w) })
        }
        private static func plain(_ s: String) -> String { s.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : " " }.joined().split(separator: " ").joined(separator: " ") }
    }

    /// Names only, which takes milliseconds.
    private func glance() async -> Look {
        if running { world.seek(said.joined(separator: " ")) }
        let names = world.names(at: nil)
        let typist = world.typist()
        let controls = await contents(of: names.first ?? "none")
        return Look(names: names, controls: controls, typist: typist, pageless: world.pageless, file: world.frontFile)
    }

    private func look() async throws -> Look {
        // What is drawn may still be on the move, and nothing announces when it comes to rest
        let area = aimed == nil ? nil : focus?.area
        let picture = Task {
            var shot = try await world.capture(width: width)
            guard let area else { return shot }
            for _ in 0..<8 {
                try await Task.sleep(for: .milliseconds(120))
                let next = try await world.capture(width: width)
                defer { shot = next }
                if !next.differs(from: shot, in: area) { return next }
            }
            return shot
        }  // Taken now, waited for only when it is needed
        var l = await glance()
        async let minimized = world.minimized()
        async let commands = commands()
        pages.read(Pages.lines(l.controls), in: l.front, more: Pages.more(l.controls))
        if pages.wantsRest(of: l.front), let r = await Labels.below(Pages.longer(l.controls)) { pages.rest(Pages.lines(r.words), in: l.front, whole: r.whole) }
        (l.minimized, l.commands) = await (minimized, commands)
        if let known = drawn[l.front] { l.drawn = known } else if l.named, let shot = try? await picture.value { l.drawn = notes(shot, of: l) }  // Waited for once in each window
        l.picture = picture
        return l
    }

    /// The part of a drawn window that the task is about, close up. The model says once where that is; pictures are shrunk before it sees them, so small print is lost in the whole screen.
    private func closeup(_ l: Look, _ shot: Shot) async -> (jpeg: Data, area: CGRect)? {
        func part(_ area: CGRect) -> (jpeg: Data, area: CGRect)? { shot.part(area).map { ($0, area) } }
        guard l.drawn, let w = world.frontFrame else { return nil }
        if let f = focus, f.window == l.front, f.frame == w, f.looks < 15 { focus!.looks += 1; return part(f.area) }
        let s = Screen.frame, whole = CGRect(x: (w.minX - s.minX) / s.width * 1000, y: (w.minY - s.minY) / s.height * 1000, width: w.width / s.width * 1000, height: w.height / s.height * 1000)
        let found = try? await model().focus(on: said.joined(separator: " "), window: l.front, jpeg: shot.jpeg) { shot.part($0) }
        // Some room around it, as things move and grow
        let area = (found.map { $0.insetBy(dx: -$0.width * 0.06, dy: -$0.height * 0.1) } ?? whole).intersection(whole)
        guard !area.isNull, area.width > 60, area.height > 60 else { return part(whole.intersection(CGRect(x: 0, y: 0, width: 1000, height: 1000))) }
        if Model.trace { print("TRACE focus \(area.integral) in \(l.front)") }
        focus = (l.front, w, area, 0)
        return part(area)
    }

    /// Whether much of a window is a picture with no names in it, so that the names alone would leave out what matters.
    @discardableResult private func notes(_ shot: Shot, of l: Look) -> Bool {
        guard let w = world.frontFrame else { return false }
        let part = shot.unnamed(in: w, besides: l.controls, on: Screen.frame)
        if Model.trace { print(String(format: "TRACE unnamed %.2f in \(l.front)", part)) }
        drawn[l.front] = part > 0.25
        return part > 0.25
    }

    /// One look, and the steps it leads to. Returns an ending when the task is over.
    private func step(_ n: Int) async throws -> Ending? {
        phase = .thinking
        var t = Date()
        func lap() -> Double { defer { t = Date() }; return Date().timeIntervalSince(t) }

        while let who = world.prompt() {  // Only the user answers macOS itself
            status = "Answer the \(who) and I'll carry on."
            phase = .paused
            try await Task.sleep(for: .milliseconds(300))
        }
        if phase == .paused { (status, phase) = (latest, .thinking) }
        let now: Look, feed: Feed
        if history.isEmpty, let a = ahead, a.task == task, let l = try? await a.work.value, a.feed.whole != nil, !l.state.isEmpty, l.state == (await glance()).state {
            (now, feed, ahead) = (l, a.feed, nil)
            blind = now.named  // Worked out while they were still talking
        } else {
            unlikely()
            now = try await look()
            feed = Feed()
            if unseen, let last = history.last, let before {
                let shot = try await now.picture!.value  // Nothing it named had changed, so go by the picture
                worked = shot.differs(from: before)
                history[history.count - 1] = last + (worked ? " (screen changed)" : " (no visible change)")
                if worked { warnings = 0 } else { stale.insert(steps.count) }
            }
            // A clock or a score that ticks says nothing about whether the thing acted on moved
            else if let a = aimed, let last = history.last, let before, let f = focus, now.drawn || drawn[now.front] == true, f.window == now.front {
                let shot = try await now.picture!.value
                if Model.trace { print("TRACE moved \(shot.differs(from: before, in: f.area)) after \(a.summary)") }
                if !shot.differs(from: before, in: f.area) {
                    worked = false
                    stale.insert(steps.count)
                    history[history.count - 1] = last + " but nothing in the picture itself moved" + (a.action == .drag ? ": it went back. On a pile or a list things land at its end, so let go a little further along, or just click the thing" : ", so this did nothing" + (a.id == nil ? "" : Self.onlyWords))
                }
            }
            // Drawing card after card always changes something, while better moves lie there unseen
            if focus?.window == now.front, let s = steps.last?.action, [.click, .double_click].contains(s.action), steps.count >= 3, steps.dropFirst(resumedAt).suffix(3).filter({ $0.action.resembles(s) }).count == 3, let last = history.last {
                history[history.count - 1] = last + ". That is the same step three times running. Before doing it again, go through everything in the picture one by one: something else may get further"
                rethink = true
            }
            unseen = false
            aimed = nil
            // Names say nearly everything, and reading the picture takes as long as all the rest. It is shown when they don't, or when something went wrong.
            let stuck = blind || doubts > 0 || (rethink && !history.isEmpty) || history.last?.hasSuffix("(no visible change)") == true
            blind = !stuck && now.named
            let picture = blind ? nil : try await now.picture!.value
            let close = if let picture { await closeup(now, picture) } else { nil as (jpeg: Data, area: CGRect)? }
            think(task, about: now, picture: picture, close: close, into: feed)
        }
        defer { feed.cancel() }  // Whatever it still had to say no longer fits
        let capture = lap()
        let begins = try await feed.step(0)
        let thought = lap()
        let shot = try await now.picture!.value  // Before anything is touched
        notes(shot, of: now)
        previous = before ?? first ?? shot
        before = shot
        if first == nil { first = shot }
        try await hush()  // Never act or reply over someone talking.
        rethink = false
        status = latest

        shaky = false
        guard begins != nil else {
            let plan = try await feed.whole!.value.plan
            if !plan.finished, blind { return nil }  // It asks to see the screen
            blind = false
            if !plan.finished {
                idleLooks += 1
                if idleLooks > 2 { return Ending(text: "I couldn't work out what to do next.", finished: false) }
                history.append("You gave no step, though the task isn't finished. Give one, ask, or give say if it is finished.")
                rethink = true
                return nil
            }
            idleLooks = 0
            return try await finish(plan, from: now, to: now, sure: true)
        }
        blind = false
        idleLooks = 0
        let r = try await run(feed, seen: now, timing: (capture: capture, think: thought))
        if Model.trace { print(String(format: "TRACE look %.2f first step %.2f act %.2f", capture, thought, lap())) }
        if let end = r.ending { return end }
        guard r.through else { return nil }
        let plan = try await feed.whole!.value.plan
        guard plan.finished else { return nil }
        if steps.last?.action.tool?.reads == true { return nil }  // Written before it had read the answer, so it can't hold it
        return try await finish(plan, from: now, to: r.look, sure: r.sure)
    }

    /// Two of the last few steps failed or changed nothing, it went in a circle, or it wasn't done after all. One slip is often put right without much thought.
    private var stuck: Bool {
        func has(_ l: String, _ marks: [String]) -> Bool { marks.contains(where: l.contains) }
        return history.suffix(4).filter { has($0, ["(no visible change)", "(failed: ", " failed: "]) }.count > 1 || history.last.map { has($0, ["You are repeating yourself", "You have now made this same change", "probably not done"]) } == true
    }

    /// On Auto, it thinks longer only when stuck.
    private func model(stuck: Bool = false) -> Model {
        Model(effort: stuck && effort == "auto" ? "high" : Model.plain(effort), facts: memory.facts, now: world.now, tools: !world.demo)
    }

    /// The app that keys go to.
    private var keyboard: String { world.typist() ?? world.name().components(separatedBy: " “")[0] }
    private func keyboard(_ l: Look) -> String { l.typist ?? l.front.components(separatedBy: " “")[0] }
    private func has(_ app: String, at want: String) -> Bool {
        func plain(_ s: String) -> String { s.lowercased().replacingOccurrences(of: ".app", with: "").filter { $0.isLetter || $0.isNumber } }
        let a = plain(app), w = plain(want)
        return w.isEmpty || a == w || a.contains(w) || w.contains(a)  // “Chrome” for “Google Chrome”, “Code” for “Visual Studio Code”
    }

    /// Takes the steps one after another, for as long as the screen goes along. `through`: all were taken. `sure`: each is known to have worked.
    private func run(_ feed: Feed, seen start: Look, timing: (capture: Double, think: Double)) async throws -> (through: Bool, sure: Bool, look: Look, ending: Ending?) {
        var now = start, sure = true, meant = keyboard(start)
        var i = -1, scrolled = false
        while let wanted = try await feed.step(i + 1) {
            i += 1
            try Task.checkCancellation()
            var a = wanted, on: Control?
            if let id = a.id, ![.window, .open_app, .key, .use, .draw, .menu].contains(a.action), start.controls.indices.contains(id - 1) {
                let c = start.controls[id - 1]
                // With a Delete on every row, the rows may have moved up, and the one there now isn't the one that was meant.
                if i > 0, start.controls.filter({ $0.role == c.role && $0.label == c.label }).count > 1, now.layout != start.layout {
                    history.append("Stopped before “\(a.action.rawValue) \(c.label.prefix(60))”: several have that name and things have moved. Look again.")
                    return (false, false, now, nil)
                }
                guard let here = i == 0 ? c : c.find(in: now.controls) else {
                    history.append("Stopped before “\(a.action.rawValue) \(c.label.prefix(60))”: it isn't there any more. Look again.")
                    return (false, false, now, nil)
                }
                on = here
                let s = Screen.frame
                a.x = Int(((here.frame.midX - s.minX) / s.width * 1000).rounded()); a.y = Int(((here.frame.midY - s.minY) / s.height * 1000).rounded())
                if !here.label.isEmpty { a.target = String(here.label.prefix(80)) }
                // Typing into a short field that holds something means changing it, not adding to the end: “5:00 PM5:00 PM”.
                if a.action == .type, here.role == "field", !here.value.isEmpty, here.frame.height < 44, a.text?.first?.isWhitespace == false { a.action = .fill }
            } else if i > 0, a.x != nil, now.front != start.front { return (false, false, now, nil)  // That place now belongs to something else
            } else if i > 0, a.id == nil, a.x != nil, !a.target.isEmpty, [.click, .double_click, .right_click].contains(a.action) {
                // Its place was guessed before it could be seen, but its name is on screen now
                let named = now.controls.filter { $0.role != "text" && $0.label.compare(a.target, options: .caseInsensitive) == .orderedSame }
                if named.count == 1 {
                    on = named[0]
                    let s = Screen.frame
                    a.x = Int(((named[0].frame.midX - s.minX) / s.width * 1000).rounded()); a.y = Int(((named[0].frame.midY - s.minY) / s.height * 1000).rounded())
                } else if scrolled {
                    history.append("Stopped before “\(a.action.rawValue) \(a.target.prefix(60))”: things have moved since you looked, so its place was only a guess. Look again.")
                    return (false, false, now, nil)
                }
            }
            if a.action == .scroll { scrolled = true }
            if a.scrollsTo != nil, on == nil, a.x == nil, let area = now.controls.filter({ $0.role == "scroll area" }).max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) ?? now.controls.first(where: { $0.role == "row" }) {
                on = area  // It didn't say where, so the biggest list or page
                let s = Screen.frame
                a.x = Int((area.frame.midX - s.minX) / s.width * 1000); a.y = Int((area.frame.midY - s.minY) / s.height * 1000)
            }
            if on == nil, [.key, .type].contains(a.action) {
                // Only to the app it was meant for: the one just opened, or the one that was in front
                for _ in 0..<60 where !has(keyboard, at: meant) { try await Task.sleep(for: .milliseconds(50)) }
                guard has(keyboard, at: meant) else {
                    history.append("Stopped before “\(a.summary)”: \(keyboard) has the keyboard, not \(meant). Bring the right window to the front first.")
                    return (false, false, now, nil)
                }
            }
            if a.action == .open_app { meant = a.text ?? "" } else if a.action == .window, ["front", "restore"].contains(a.text) { meant = a.target.components(separatedBy: " “")[0] } else if a.action != .key, a.action != .type || a.text?.lowercased().contains("cmd+tab") == true { meant = "" }
            caption = a.caption
            let step = Step(id: steps.count + 1, action: a, capture: i == 0 ? timing.capture : 0, firstToken: i == 0 ? timing.think : 0)
            switch try await take(a, on: on, step: step, now: now) {
            case .end(let e): return (false, false, now, e)
            case .look: worked = false; return (false, false, now, nil)
            case .still: continue
            case .did(let confirmed):
                if a.tool?.reads != true, a.action != .wait { balked = false }
                var next = await glance()
                if Desk.waits(next.names), !Desk.waits(now.names) {  // Never left open: everything else is out of reach behind it
                    _ = try? await world.perform(Action(left: "", action: .key, target: "", risky: false, text: "escape"))
                    for _ in 0..<15 where Desk.waits(next.names) { try await Task.sleep(for: .milliseconds(100)); next = await glance() }
                    guard !Desk.waits(next.names) else { return (false, false, next, Ending(text: "macOS is stuck opening split screen, so I stopped. If Escape doesn't close it, run “killall Dock” in Terminal.", finished: false)) }
                    history.append("That opened split screen, which was closed again. Put windows side by side with window, text left or right")
                    return (false, false, next, nil)
                }
                let change = Windows.change(from: now.names, to: next.names) + (now.front == next.front ? Control.change(from: now.controls, to: next.controls) : "")
                pages.read(Pages.lines(next.controls), in: next.front, scrolled: a.action == .scroll, more: Pages.more(next.controls))
                let same = change.isEmpty && now.state == next.state
                if !change.isEmpty { history[history.count - 1] += " (screen changed\(change))" }
                else if let q = Self.quiet(a) { history[history.count - 1] += q }
                else if !same { history[history.count - 1] += " (screen changed)" }
                // Typing already went to this field, so a click on it has nothing to change
                let ready = same && a.action == .click && { $0?.role == "field" && $0?.focused == true }(a.lands(among: next.controls))
                if ready { history[history.count - 1] += " (typing goes here now, so type)" }
                aimed = (on == nil || on?.role == "text") && a.x != nil && [.click, .double_click, .drag].contains(a.action) ? a : nil
                if same, on?.role == "text", !ready { history[history.count - 1] += Self.onlyWords }
                unseen = same && !confirmed && !ready && Self.quiet(a) == nil && a.action != .wait
                if unseen { sure = false }
                // A question or an error came up, so what was said beforehand may not be true
                if next.controls.contains(where: { $0.onReturn }), !now.controls.contains(where: { $0.onReturn }) { sure = false }
                // A click that led somewhere else got there, which is not yet what was asked for. Sending closes a window, and is the last of it
                if !confirmed, [.click, .double_click].contains(a.action), next.names.count >= now.names.count, consequence(of: a, in: now.controls, window: now.front) == nil, Self.moved(from: now.controls, to: next.controls) { sure = false }
                if a.action != .wait, !ready { worked = !unseen }
                if same, confirmed, a.action == .window {
                    history[history.count - 1] += ". The window is how it should be, so don't do this again"
                    if steps.dropLast().last?.action.resembles(a) == true, i == 0, steps.allSatisfy({ [.window, .open_app].contains($0.action.action) }), try await feed.step(1) == nil { return (true, true, next, Ending(text: "\(a.target.components(separatedBy: " “").first ?? a.target) is how you wanted it.", finished: true)) }
                }
                if [.type, .fill].contains(a.action) {
                    let text = Reach.loose(a.text ?? "")
                    shaky = !confirmed && !text.isEmpty && !next.controls.contains { $0.role == "field" && Reach.loose($0.value).contains(text) }
                }
                if let wrong = Self.mischosen(a, on, from: now.controls, to: next.controls) {
                    if let q = Self.quiet(a) { history[history.count - 1] = history[history.count - 1].replacingOccurrences(of: q, with: "") }  // It didn't select everything after all
                    history.append(wrong)
                    return (false, false, next, nil)
                }
                // The same step making the same change again means something in between undid it.
                let again = loops.see(next.state, after: "\(a.action) \(a.text ?? "")")
                if again > 5 { return (false, false, next, Ending(text: "I kept doing and undoing the same thing, so I stopped.", finished: false)) }
                now = next
                if again >= 2 {
                    rethink = true
                    history.append("You have now made this same change \(again) times, so you are doing and undoing it. If the screen is how the Task wants it, you are done. Otherwise try another way.")
                    return (false, false, now, nil)
                }
                // Archiving ten messages is the same click ten times, each with a new result.
                if seen.isEmpty { seen.insert(now.state) }
                if !next.state.isEmpty, seen.insert(next.state).inserted { warnings = 0 } else if !unseen { stale.insert(steps.count) }  // Unseen: the picture tells, at the next look
                if repeats(a) {
                    if warnings >= 4 { return (false, false, now, Ending(text: "I'm going in circles, so I stopped.", finished: false)) }
                    (warnings, rethink, resumedAt) = (warnings + 1, true, steps.count)
                    history.append("You are repeating yourself and it isn't working. Do something different: another control, a shortcut, a menu, or scroll. If nothing is left to try, give no steps and say what stopped you.")
                    return (false, false, now, nil)
                }
                if unseen, ![.key, .type].contains(a.action) { return (try await feed.step(i + 1) == nil, false, now, nil) }  // It may not have worked, so look before building on it
            }
        }
        return (true, sure, now, nil)
    }

    static let onlyWords = ". Those are only words, which do nothing. If you meant something in the picture, give no id: its name as target, and its own x,y"

    /// Three of the last few steps being the same one, with nothing to show for it, means it is going in circles.
    private func repeats(_ a: Action) -> Bool {
        guard a.action != .scroll, a.action != .wait else { return false }
        let recent = steps.dropFirst(resumedAt).suffix(10).filter { stale.contains($0.id) || $0.action.action == .fill }
        return recent.suffix(6).filter { $0.action.resembles(a) }.count >= 3 || (a.action == .fill && recent.suffix(3).filter { $0.action.resembles(a) && $0.action.text == a.text }.count >= 2)
    }

    private enum Taken { case did(confirmed: Bool), still, look, end(Ending) }

    /// One step: asks first where it must, then does it.
    private func take(_ a: Action, on c: Control?, step given: Step, now: Look) async throws -> Taken {
        var step = given
        let n = step.id
        if (a.action == .use && a.tool == nil) || ([.window, .open_app, .key, .menu].contains(a.action) && (a.text ?? "").isEmpty) {
            steps.append(step)
            history.append("\(n). \(a.action.rawValue) failed: \(a.action == .use ? "tool" : "text") is missing")
            rethink = true
            return .look
        }
        // A bare position is often one copied from an earlier step, and nothing could tell that it is the wrong one
        if c == nil, a.id == nil, a.target.isEmpty, a.x != nil, [.click, .double_click, .right_click, .drag].contains(a.action) {
            history.append("Skipped a \(a.action.rawValue) at \(a.x ?? 0),\(a.y ?? 0), because it had no target. Whatever has no id needs a target naming it, next to x,y")
            rethink = true
            return .look
        }
        if c == nil, [.click, .double_click, .right_click, .fill, .scroll, .drag].contains(a.action), (try? Hands.point(a)) == nil || (a.x == 0 && a.y == 0) {
            steps.append(step)
            history.append("\(n). \(a.action.rawValue) \(a.target) failed: no position. Give its id or x,y, or try another way")
            rethink = true
            return .look
        }
        if a.x != nil, let p = try? Hands.point(a) { aim = p } else if ![.type, .key].contains(a.action) { aim = nil }
        if dryRun { steps.append(step); return .end(Ending(text: "Dry run: \(a.summary)", finished: true)) }
        if a.action == .ask {
            steps.append(step)
            let blank = "ask failed: text must hold the question itself, such as “The blue file or the red one?”"
            if (a.say ?? "").trimmingCharacters(in: .whitespaces).isEmpty, history.last?.contains(blank) != true {
                history.append("\(n). \(blank)")
                return .look
            }
            answer = ""
            try await ask(a.say ?? "What should I do next?")
            if let kind = Gate.kind(asking: a.say ?? ""), Gate.yes(answer) == true { approved.insert(kind); refused.remove(kind) }
            return .look
        }
        if a.action == .draw, Screen.frame.origin != .zero {  // The overlay covers the main display only
            steps.append(step)
            history.append("\(n). draw failed: that window is on another display, where marks can't be drawn. Say it in words")
            rethink = true
            return .look
        }
        if a.action == .draw {  // Changes nothing, so it needs no check, no question and no waiting
            let marks = (a.marks ?? []).prefix(6).map { $0.righted(in: now.controls, said: said) }, placed = marks.compactMap { Ink($0, controls: now.controls, screen: Screen.frame) }
            draw(placed)
            steps.append(step)
            history.append("\(n). " + (placed.isEmpty ? marks.isEmpty ? "cleared the marks" : "draw failed: no mark had a place. Give an id, or x,y and x2,y2" : "drawn: " + placed.map(\.summary).joined(separator: "; ")))
            if placed.isEmpty, !marks.isEmpty { rethink = true; return .look }
            worked = true
            if now.named, marks.contains(where: { $0.id == nil }), !steps.dropLast().contains(where: { $0.action.action == .draw }) {  // Placed by eye among things with names: easily one row off
                history[history.count - 1] += ". Placed by x,y: if that isn't the right thing, draw it again by id"
                return .look
            }
            return .still
        }
        // Asked to be shown: getting to the window is fine, pressing things in it isn't.
        if let s = said.last, Gate.onlyShow(s), ![.wait, .open_app, .window, .scroll].contains(a.action) {
            steps.append(step)
            history.append("\(n). Not done: \(a.summary). The user only wants to be shown. Draw on the window as it is now")
            rethink = true
            return .look
        }
        // Opening the page that is already there would ask for nothing and lose the place.
        if a.action == .use, a.tool == .web, now.controls.contains(where: { $0.role == "field" && Web.same($0.value, a.text ?? "") }) {
            steps.append(step)
            history.append("\(n). Not needed: that page is already open. Read what is here, scroll to words on it, or answer")
            rethink = true
            return .look
        }
        // Commands can do anything to a Mac, and hardly any of it shows. Only for those who asked for one.
        if a.action == .open_app, Gate.isTerminal(a.text ?? ""), !Gate.wantsTerminal(said) {
            steps.append(step)
            history.append("\(n). Not done: \(a.summary). The user didn't ask for a command. Do it in the app itself, a menu or System Settings")
            rethink = true
            return .look
        }
        // A permission is the user's to give. The prompt may also have come up since the last look.
        if world.prompt() != nil || (c == nil && [.click, .double_click].contains(a.action) && a.target.lowercased().hasPrefix("allow")) {
            steps.append(step)
            history.append("\(n). Not done: \(a.summary). A macOS prompt is in the way and only the user may answer it")
            if world.prompt() == nil { try await ask("Something is asking for permission. Allow it yourself if you want to, then tell me to go on.") }
            return .look
        }
        // The model says what it thinks is risky. The gate doesn't take its word for it.
        let gate = consequence(of: a, in: now.controls, window: now.front)
        if let gate, refused.contains(gate.kind) {
            steps.append(step)
            if history.suffix(4).filter({ $0.contains("the user has not said yes to it") }).count > 1 { throw ModelError("I stopped, because this needs your yes first: \(a.caption).") }  // It would ask for the same thing for ever
            history.append("\(n). Not done, because the user has not said yes to it: \(a.summary). Finish without it, or stop")
            rethink = true
            return .look
        }
        let blocked = gate.map { !approved.contains($0.kind) && (unattended && ![.remember, .run, .open].contains($0.kind) || !Gate.asked($0.kind, in: said, name: a.text ?? "")) } ?? false
        if blocked, gate?.kind == .remember {
            steps.append(step)
            history.append("\(n). Not remembered: the user didn't ask for that")
            return .look
        }
        if shaky, gate?.kind == .send || gate?.kind == .pay {  // What was typed may still be arriving
            shaky = false
            steps.append(step)
            history.append("\(n). Not done yet: \(a.summary). It isn't certain that everything typed has arrived. Read the message as it is now, put it right if needed, then send it")
            return .look
        }
        // Words that went into the wrong field leave the message itself empty. Said once, as it may be meant
        if gate?.kind == .send, !hollow, let body = now.controls.first(where: { ["field", "text area"].contains($0.role) && $0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && ["message", "body", "message body", "message text"].contains($0.label.lowercased()) }) {
            hollow = true
            steps.append(step)
            history.append("\(n). Not sent yet: “\(body.label)” is still empty. If the words went into another field, such as the subject, put that field back as it was and write them in “\(body.label)”. If it is meant to be empty, send it")
            rethink = true
            return .look
        }
        // Pressing Send again with nothing new written: the app may only be slow
        // A shortcut that was only guessed at may have done nothing: the message is still in front some time later
        let unmoved = sentBy.map { $0.window == now.front && Date().timeIntervalSince($0.at) > 2 && a.action != .key } ?? false
        if gate?.kind == .send, !unmoved, let at = sentAt, !steps.dropFirst(at + 1).contains(where: { [.type, .fill, .menu, .drag].contains($0.action.action) || ($0.action.action == .key && $0.action.text?.lowercased() == "cmd+v") }), !approved.contains(.send) {
            steps.append(step)
            history.append("\(n). Not done yet, because something was already sent and nothing new was written since: \(a.summary)")
            answer = ""
            try await ask("I already sent something. Send again?", as: .approval)
            if Gate.yes(answer) == true { approved.insert(.send) } else { refused.insert(.send) }
            return .look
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
            return .look
        }
        if a.action != .wait { acted = true }
        if ![.wait, .use].contains(a.action) { erase { $0.shape != .note } }  // The screen is about to change under them
        phase = .acting  // Set before the click, so the island can get out of its way.
        let t = Date()
        let place = c == nil ? (try? Hands.point(a)).map { " in \(world.name(at: $0))" } ?? "" : " in \(now.front)"
        history.append("\(n). \(a.summary)\(place)")
        defer { if phase == .acting { phase = .thinking } }
        do {
            let done: Outcome
            switch a.action {
            case .menu: done = try await world.choose(a.text ?? "")
            case .drag: done = try await world.drag(from: c.map(Place.on) ?? .at(Hands.point(a)), to: try spot(a.to ?? "", in: now.controls))
            default: done = try await world.act(a, on: c)
            }
            if let gate { approved.remove(gate.kind); carried.insert(gate.kind); if gate.kind == .send { sentAt = steps.count; sentBy = a.action == .key ? (now.front, Date()) : nil } }  // One yes, one time
            let confirmed = (done.proof == .confirmed || [.use, .window].contains(a.action)) && !done.note.contains(Self.stays)
            if confirmed { history[history.count - 1] += " (confirmed\(done.note.isEmpty ? "" : ": " + done.note))" } else if !done.note.isEmpty { history[history.count - 1] += " (\(done.note))" }
            if ![.use, .wait].contains(a.action) { _ = await world.settle(max: Double(max(settle, 50)) / 1000) }
            step.act = Date().timeIntervalSince(t)
            steps.append(step)
            return .did(confirmed: confirmed)
        } catch {
            step.act = Date().timeIntervalSince(t)
            steps.append(step)
            history[history.count - 1] += Task.isCancelled ? " (interrupted)" : " (failed: \(error.localizedDescription))"
            try Task.checkCancellation()
            guard error is ModelError else { throw error }
            balked = true
            rethink = true  // Tell the model and let it find another way.
            return .look
        }
    }

    /// Counts the stops, so nothing decided before one starts after it.
    private var halt = 0
    static let stays = "it is still open. It may be asking about unsaved work, which is for the user to answer"

    private var isQuestion: Bool {
        let t = (said.last ?? "").lowercased()
        return t.hasSuffix("?") || ["what", "when", "who", "where", "which", "how", "is ", "are ", "do i", "does", "did", "tell me", "read "].contains { t.hasPrefix($0) }
    }

    /// Every number in an answer, and some of its words, are on screen or were read.
    private func grounded(_ say: String, in now: Look) -> Bool {
        func words(_ s: String) -> [String] { s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) }
        let seen = Set(words((said + now.controls.map { $0.label + " " + $0.value } + now.names + pages.all.flatMap(\.lines) + history + turns.flatMap { [$0.request, $0.outcome] + $0.steps } + memory.facts).joined(separator: " ")))
        let w = words(say), numbers = w.filter { $0.contains(where: \.isNumber) }, names = w.filter { $0.count > 4 && seen.contains($0) }
        return numbers.allSatisfy(seen.contains) && !(numbers.isEmpty && names.isEmpty)
    }

    /// Where something is dragged to: a control's number, or "x,y".
    private func spot(_ s: String, in controls: [Control]) throws -> Place {
        // “8 of clubs 512,300”: the place is what comes last
        let n = (s.firstMatch(of: /(\d+)\s*,\s*(\d+)\D*$/).map { [$0.1, $0.2] } ?? s.split(whereSeparator: { !$0.isNumber })).compactMap { Int($0) }
        if let id = Int(s.trimmingCharacters(in: CharacterSet(charactersIn: " #id"))), controls.indices.contains(id - 1) { return .on(controls[id - 1]) }
        if n.count == 1, s.lowercased().hasPrefix("id"), controls.indices.contains(n[0] - 1) { return .on(controls[n[0] - 1]) }
        guard n.count == 2, n.allSatisfy((0...1000).contains) else { throw ModelError("to must be a control's id, or a name and x,y") }
        return .at(CGPoint(x: Screen.frame.minX + Double(n[0]) / 1000 * Screen.frame.width, y: Screen.frame.minY + Double(n[1]) / 1000 * Screen.frame.height))
    }

    /// Menu commands that sound like the task, so they needn't be hunted for.
    private func commands() async -> [String] {
        let dull: Set<String> = ["the", "and", "for", "with", "this", "that", "from", "into", "file", "edit", "view", "window", "help", "open", "about", "please", "can", "you", "all", "my"]
        func words(_ s: String) -> Set<String> { Set(s.lowercased().split { !$0.isLetter }.map(String.init).filter { $0.count > 2 && !dull.contains($0) }) }
        let want = words(said.suffix(2).joined(separator: " "))
        guard !want.isEmpty else { return [] }
        // Reading every menu of a big app can take a second, so what isn't ready in time is there for the next look
        var all: [Command]?
        Task { all = await world.menus() }
        let end = Date().addingTimeInterval(0.25)
        while all == nil, Date() < end { try? await Task.sleep(for: .milliseconds(5)) }
        return (all ?? []).filter(\.enabled).map { ($0, words($0.path.components(separatedBy: " > ").dropFirst().joined(separator: " ")).intersection(want).count) }
            .filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.prefix(8).map(\.0.line)
    }

    /// It is often too sure of itself, so being finished has to be proved: by what macOS and the apps report if they can, otherwise by a second look at the screen.
    private func finish(_ plan: Plan, from old: Look, to now: Look, sure: Bool) async throws -> Ending? {
        let say = plan.say
        // A plain command answered with words alone is looked at properly, whatever it calls that
        if plan.talk, let say, steps.isEmpty, let s = said.last, Wake.meant(s) != .yes { return Ending(text: say, finished: true) }
        // Asked to send, and nothing it did looks like sending: it may have stopped at a draft, so look properly.
        let unsent = Gate.asked(.send, in: said) && !carried.contains(.send) && !steps.contains { $0.action.action == .draw }
        // Asked to point at something, and nothing was drawn. Drawing harms nothing, so it can simply be told to.
        if !pointed, let s = said.last, Gate.wantsMarks(s), !steps.contains(where: { $0.action.action == .draw }) {
            pointed = true
            history.append("The user asked to be shown on the screen, and nothing has been drawn yet. Draw it now, on the window as it is")
            rethink = true
            return nil
        }
        // What a page says while it is still arriving is the old page's. Once, as some never stop.
        if !waited, now.controls.contains(where: \.loading) {
            waited = true
            status = "Waiting for the page…"
            let end = Date().addingTimeInterval(5)
            while Date() < end {
                try await Task.sleep(for: .milliseconds(150))
                if await !world.controls().contains(where: \.loading) { break }
            }
            try await hush()
            history.append("The page was still loading, so look at what is there now")
            return nil
        }
        if await world.putAway() {
            history.append("Closed the small panel that was changed, as the app may only keep the change then. Look at whether it did")
            return nil
        }
        // A result worked out before the steps ran may not be what the screen says.
        let numbers = say.map { !$0.contains(where: \.isNumber) || grounded($0, in: now) } ?? true
        // Every step visibly did something, or this follows a fresh look after steps that did, or it answers a question with what is there to read.
        // Its own marks are never in the pictures it gets, but it knows whether it drew them
        let drew = plan.steps.isEmpty && steps.last?.action.action == .draw && history.last?.contains(" drawn: ") == true
        let endless = Self.goesOn(said.joined(separator: " "))  // Every move of a game works, which says nothing about its being over
        let proven = doubts == 0 && !endless && (!plan.hurried || drew) && !balked && !unsent && numbers && (plan.steps.isEmpty ? worked || drew || (steps.isEmpty && isQuestion && say.map { grounded($0, in: now) } == true) : sure)
        if proven, let say {
            if combed < 3, !steps.isEmpty, Self.severalThings(said.joined(separator: " ")) {  // Easily taken for finished after the first of them
                status = "Checking nothing was left out…"
                checking = true
                defer { checking = false }
                let left = (try? await Model(effort: "off").leftOut(of: task, steps: history, say: say, showing: now.controls.filter { $0.role != "text" && !$0.label.isEmpty }.prefix(80).map { "\($0.role) “\($0.label.prefix(60))”" + ($0.value.isEmpty ? "" : " = \($0.value.prefix(40))") })) ?? []
                try Task.checkCancellation()
                try await hush()
                status = latest
                if !left.isEmpty {
                    combed += 1
                    history.append("Not finished yet. Still to do: \(left.joined(separator: "; "))")
                    rethink = true
                    return nil
                }
            }
            return Ending(text: say, finished: true)
        }

        status = "Checking it worked…"
        checking = true
        defer { checking = false }
        let shot = plan.steps.isEmpty ? try await old.picture!.value : try await world.capture(width: width)
        let v = try await Model(effort: "low").check(task: task, earlier: turns, steps: history, claim: say ?? "Nothing is left to do.", window: now.said, controls: now.controls,
                                                     start: (first ?? shot).jpeg, before: ((plan.steps.isEmpty ? previous : before) ?? shot).jpeg, now: shot.jpeg)
        try await hush()
        status = latest
        switch v.status {
        case .done: return Ending(text: say ?? v.say, finished: true)
        case .impossible: return Ending(text: v.say, finished: false)
        case .not_done:
            if steps.count - doubted > (endless && worked ? 0 : 6) { doubts = 0 }  // Much has been done since, so this is not the same doubt again
            (doubts, doubted) = (doubts + 1, steps.count)
            if doubts > 2 { return Ending(text: "I couldn't finish this. Still missing: \(v.missing)", finished: false) }
            history.append("Checked the screen: probably not done. \(v.evidence) Still missing: \(v.missing)")
            rethink = true
            checking = false
            if v.committed { try await ask("\(v.say) Try again?") }  // Trying again could send or buy it twice.
            return nil
        }
    }

    /// What went wrong with a click on a row, if something else is selected now than was meant. What follows, like Archive, would hit that.
    static func mischosen(_ a: Action, _ on: Control?, from old: [Control], to new: [Control]) -> String? {
        func lit(_ all: [Control]) -> [Control] { all.filter { $0.role == "row" && $0.value.hasPrefix("selected") } }
        let was = lit(old), now = lit(new)
        // Select all, in a list rather than in text. Not every list does it
        if a.action == .key, a.text?.lowercased().replacingOccurrences(of: " ", with: "") == "cmd+a", !was.isEmpty, !old.contains(where: { $0.focused && ["field", "text area"].contains($0.role) }), now.count <= was.count, old.filter({ $0.role == "row" }).count > was.count {
            return "Stopped: cmd+a did not select the rows. Selected now: \(Self.names(now)). Pick them one by one instead."
        }
        guard a.action == .click, let on, on.role == "row" else { return nil }
        let mine = on.find(in: new)
        if let mine, !mine.value.hasPrefix("selected"), !was.contains(where: { $0.label == on.label }), let other = now.first(where: { n in n.label != on.label && !was.contains { $0.label == n.label } }) {
            return "Stopped: that click selected “\(other.label.prefix(60))”, not “\(on.label.prefix(60))”. Select the right one before doing anything to it."
        }
        guard a.held == .maskCommand, let lost = was.first(where: { w in w.label != on.label && w.find(in: new).map { !$0.value.hasPrefix("selected") } == true }) else { return nil }
        return "Stopped: “\(lost.label.prefix(60))” is no longer selected. This list keeps only one row selected at a time, and now that is “\(on.label.prefix(60))”, so don't act before you have clicked the right one. Do them one by one: click a row the Task wants done, act on it, then the next."
    }
    private static func names(_ rows: [Control]) -> String { rows.prefix(12).map { "“\($0.label.prefix(40))”" }.joined(separator: ", ") }

    /// Whether most of what can be pressed is new.
    static func moved(from old: [Control], to new: [Control]) -> Bool {
        let was = Set(old.map { "\($0.role)|\($0.label)" }), can = new.filter { !["text", "row", "scroll area"].contains($0.role) && !$0.label.isEmpty }
        let came = can.filter { !was.contains("\($0.role)|\($0.label)") }.count
        return came >= 4 && came * 3 >= can.count
    }

    /// Whether a request is for something that has no natural last step, like a game.
    nonisolated static func goesOn(_ s: String) -> Bool {
        s.range(of: #"\b(keep|keeps|continue|carry on|go on|until|till|nonstop|non-stop|don't stop|forever|as long as|as far as|play(?!\w)(?! (?:it|this|that|some|the|a|my)? ?(?:next |last )?(?:music|song|track|album|video|playlist|podcast|movie|episode)))\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Whether a request is about a whole group of things, as in “archive everything except …”.
    static func takesMany(_ s: String) -> Bool {
        s.range(of: #"\b(all|every|everything|each|both|except|the rest|the others|these|those|any)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Whether a request names more than one thing to do.
    static func severalThings(_ s: String) -> Bool {
        s.split(separator: " ").count > 5 && s.range(of: #"\b(and|then|also|all|every|everything|each|both|except|but|two|three|four|five|six|seven|eight|nine|ten)\b|[,;.] \w"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// What the front window holds. Web pages and apps that were covered hand over their contents a moment late, and at first only their title.
    private func contents(of window: String) async -> [Control] {
        var found = await world.controls()
        guard found.count < 4, world is Sim, !bare.contains(window) else { return found }
        for _ in 0..<12 {
            try? await Task.sleep(for: .milliseconds(120))
            let next = await world.controls()
            if next.count > 3, next.count == found.count { return next }
            found = next
        }
        if found.count < 4 { bare.insert(window) }  // It really is that empty, so don't wait again
        return found
    }

    /// What a step would send, pay, delete or run, whatever the model calls it.
    private func consequence(of a: Action, in controls: [Control], window: String) -> (kind: Gate.Kind, question: String)? {
        var kind: Gate.Kind?
        switch a.action {
        case .use: return world.consequence(a)
        case .click, .double_click:
            let p = try? Hands.point(a)
            let under = controls.filter { c in p.map(c.frame.contains) ?? false }.min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
            if let under { if !["row", "field", "tab"].contains(under.role) { kind = Gate.kind(label: under.label) } }
            if kind == nil, under.map({ !["row", "text", "field", "tab"].contains($0.role) }) ?? true { kind = Gate.kind(label: a.target) }
        case .menu: kind = Gate.kind(label: (a.text ?? "").components(separatedBy: ">").last ?? "")
        case .key where ["return", "enter", "space"].contains(a.text?.lowercased()) && controls.contains { $0.onReturn && Gate.kind(label: $0.label) != nil }:
            kind = controls.first { $0.onReturn && Gate.kind(label: $0.label) != nil }.flatMap { Gate.kind(label: $0.label) }
        case .key: kind = Gate.kind(key: a.text ?? "", window: window, typed: [.type, .fill].contains(steps.last?.action.action))
        case .type, .fill: kind = Gate.sendsByTyping(a.text ?? "", window: window) ? .send : nil
        default: break
        }
        if kind == .delete, window.hasPrefix("Calculator") { return nil }  // Its Delete takes back a digit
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
        defer { asking = false; removeNotes { $0.lasting && !$0.drawn } }
        if speak { mouth.speak(question) }
        // Sending, paying and deleting need a yes in words: a nod can be an accident. Shaking your head always counts.
        let careful = kind == .approval || Gate.kind(asking: question) != nil
        if !practice, NodSpotter.answers(question) {
            Gaze.shared.awaitSign { [weak self] sign in
                guard let self, waiting else { return }
                if sign == .yes, careful { status = question + " Say or type yes to this one." } else { submit(sign == .yes ? "Yes" : "No") }
            }
        }
        defer { if !practice { Gaze.shared.stopSigns() } }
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
        guard !note.lasting, !note.kept else { return }
        Task {
            try? await Task.sleep(for: .seconds(note.readingTime))
            removeNotes { $0.id == note.id }
        }
    }

    func clearNotes(answers: Bool = true) { ink = []; removeNotes { answers || !$0.kept } }

    /// Draws over the user's apps, in place of what was drawn before.
    func draw(_ new: [Ink]) {
        erase { _ in true }
        for var i in new {
            if let words = i.label {
                var n = Note(words, at: .beside(i.keepClear), lasting: true)
                n.drawn = true
                i.note = n.id
                notes.append(n)
            }
            ink.append(i)
        }
        world.drew(ink)
    }

    private func erase(where gone: (Ink) -> Bool) {
        let words = Set(ink.filter(gone).compactMap(\.note))
        guard ink.contains(where: gone) else { return }
        ink.removeAll(where: gone)
        removeNotes { words.contains($0.id) }
    }

    /// Esc clears the marks. Pressing the marked thing clears its mark, and scrolling moves everything out from under them.
    private func tidy(_ e: NSEvent) {
        if e.type == .keyDown, e.keyCode == 53, !running { dismissAnswer() }
        guard !ink.isEmpty, !running else { return }
        switch e.type {
        case .keyDown where e.keyCode == 53: erase { _ in true }
        case .scrollWheel: erase { $0.shape != .note }
        case .leftMouseDown:
            let p = NSEvent.mouseLocation, top = NSScreen.screens.first?.frame.maxY ?? 0
            erase { $0.rect.insetBy(dx: -8, dy: -8).contains(CGPoint(x: p.x, y: top - p.y)) }
        default: break
        }
    }

    private func dismissAnswer() {
        guard notes.contains(where: \.kept) else { return }
        mouth.stop()
        removeNotes { $0.kept }
    }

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
                guard let self, !synthetic else { return }
                self.tidy(e)
                guard self.running else { return }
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
        dismissAnswer()
        removeNotes { !$0.lasting }
        erase { _ in true }
        if Date().timeIntervalSince(lastEscape) < 1 { stop("Stopped") }
        lastEscape = Date()
    }

    func userDid(_ type: NSEvent.EventType, moved: Double = 0) {
        guard running, consulting == nil, Date() > ignoreUserUntil else { return }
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
