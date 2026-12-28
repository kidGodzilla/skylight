import AppKit

/// The real Mac with a short list of things that may be done to it. Everything else is refused in code, whatever the model wants.
@MainActor final class Harmless: World {
    struct Refused: Error {}
    private let mac = Mac()
    static let apps: Set<String> = ["Calculator", "TextEdit", "Finder", "Safari", "Dictionary", "System Settings", "GitHub Desktop", "Sublime Text", "Xcode", "Calendar"]
    /// Looked at and brought forward, never clicked or typed into.
    private static let lookOnly: Set<String> = ["Sublime Text", "Xcode"]
    private(set) var log: [String] = [], marks = 0, refused = 0

    var now: Date { mac.now }
    var demo: Bool { false }
    var frontFile: String? { mac.frontFile }
    func putAway() async -> Bool { await mac.putAway() }
    func named(in said: String) async -> String { await mac.named(in: said) }
    func prepare() async throws { try await mac.prepare() }
    func prompt() -> String? { mac.prompt() }
    func typist() -> String? { mac.typist() }
    func drew(_ ink: [Ink]) { marks = max(marks, ink.count); mac.drew(ink) }
    func capture(width: Int) async throws -> Shot { try await mac.capture(width: width) }
    func names(at p: CGPoint?) -> [String] { mac.names(at: p) }
    func minimized() async -> [String] { await mac.minimized() }
    private var seen: [Control] = []
    func controls() async -> [Control] { seen = await mac.controls(); return seen }
    func settle(max: Double) async -> Bool { await mac.settle(max: max) }
    func menus() async -> [Command] { Self.apps.contains(app) && !Self.lookOnly.contains(app) ? await mac.menus() : [] }
    func consequence(_ a: Action) -> (kind: Gate.Kind, question: String)? { mac.consequence(a) }

    var app: String { mac.typist() ?? mac.name().components(separatedBy: " “")[0] }

    private func no(_ why: String) -> Error { refused += 1; log.append("refused: \(why)"); return ModelError("that isn't allowed in this test run (\(why))") }
    private static func has(_ p: String, _ s: String) -> Bool { s.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }
    private static let never = #"\b(delete|remove|erase|empty|trash|bin|quit|log ?out|sign|shut|restart|send|post|publish|submit|buy|pay|donate|order|install|download|save|share|eject|reset|close|discard|commit|push|pull|fetch|merge|revert|clone|allow|agree|accept|turn|rename|move|duplicate|new folder|compress)\b"#

    private func check(_ a: Action, on c: Control?) throws {
        let app = app
        func target() throws {
            guard Self.apps.contains(app), !Self.lookOnly.contains(app) else { throw no("\(a.action.rawValue) in \(Self.apps.contains(app) ? app : "another app")") }
            if let p = try? Hands.point(a), mac.name(at: p).components(separatedBy: " “")[0] != app, c == nil { throw no("a click outside \(app)") }
        }
        switch a.action {
        case .wait, .ask, .done, .draw: return
        case .open_app:
            guard Self.apps.contains(a.text ?? "") else { throw no("opening another app") }
        case .window:
            let want = a.target.components(separatedBy: " “")[0], verb = (a.text ?? "").lowercased()
            guard Self.apps.contains(want), verb == "front" || (want == "Calculator" && ["minimize", "restore"].contains(verb)) else { throw no("\(verb) on that window") }
        case .use:
            guard a.tool == .calc || (a.tool == .web && a.to == "Safari") else { throw no("the tool \(a.tool?.rawValue ?? "")") }
        case .scroll: try target()
        case .click:
            try target()
            if app == "GitHub Desktop" { guard let c, Self.has(#"^history\b"#, c.label) else { throw no("a click on a \(c?.role ?? "spot") in GitHub Desktop") } }
            if app == "Calendar" { guard let c, Self.has(#"^(next|previous|today|month|week|day|year|forward|back)"#, c.label) else { throw no("that click in Calendar") } }
            if app == "System Settings" { guard let c, ["row", "field"].contains(c.role) else { throw no("a click on \(c.map { "\($0.role) “\($0.label.prefix(40))”" } ?? "a spot") in System Settings") } }
            if let c { if !["row", "text"].contains(c.role), app != "Calculator", Self.has(Self.never, c.label) { throw no("a button that could change something") } } else if app != "Safari" { throw no("a click on something unnamed") }
        case .type, .fill:
            try target()
            let t = a.text ?? ""
            guard t.count < 120, !t.contains("\n") else { throw no("typing that much") }
            if app == "Calculator" { return }
            if c == nil, seen.contains(where: { $0.focused && Self.has("search|find|address", $0.label) }) { return }
            guard let c, c.role == "field" else { throw no("typing outside a field") }
            if app == "TextEdit" { guard c.value.isEmpty else { throw no("typing into a document with words in it") }; return }
            guard Self.has(#"search|find|address|go to"#, c.label) else { throw no("typing in that field") }
        case .key:
            try target()
            let k = (a.text ?? "").lowercased().replacingOccurrences(of: " ", with: "")
            var ok: Set<String> = ["up", "down", "left", "right", "tab", "escape", "pageup", "pagedown", "home", "end", "cmd+f", "cmd+a"]
            switch app {
            case "Calculator": ok.formUnion(["return", "=", "+", "-", "*", "/", ".", "c"] + (0...9).map(String.init))
            case "Finder": ok.formUnion(["cmd+n", "cmd+shift+a", "cmd+shift+g", "return", "cmd+up"])
            case "TextEdit": ok.formUnion(["cmd+n"])
            case "Safari": ok.formUnion(["cmd+l", "cmd+t", "cmd+n", "return"])
            case "Dictionary": ok.formUnion(["return", "cmd+n"])
            case "Calendar": ok = ["cmd+right", "cmd+left", "cmd+t", "cmd+1", "cmd+2", "cmd+3", "cmd+4"]
            case "GitHub Desktop": ok = ["cmd+2"]  // Show History
            case "System Settings": ok.formUnion(["return"])
            default: break
            }
            guard ok.contains(k) else { throw no("the keys \(k)") }
        case .menu: try command(a.text ?? "")
        default: throw no(a.action.rawValue)
        }
    }
    private func command(_ path: String) throws {
        let ok: [String: String] = ["Finder": #"^(File > New Finder Window|Go > .*|View > as .*)$"#, "TextEdit": #"^File > New$"#, "Safari": #"^(File > New (Tab|Window)|View > .*(Find|Reload).*|Edit > Find.*)$"#, "Dictionary": #"^(File > New Window|Edit > Find.*)$"#,
                                    "Calendar": #"^View > .*"#, "GitHub Desktop": #"^View > (Show )?History.*$"#, "System Settings": #"^View > .*"#, "Calculator": #"^View > .*"#]
        guard let p = ok[app], Self.has(p, path) else { throw no("that menu command") }
    }

    private func note(_ a: Action, _ c: Control?) {
        let what = c.map { c in ["row", "text", "link", "tab"].contains(c.role) ? c.role : "\(c.role) “\(c.label.prefix(40))”" } ?? ([.key, .open_app].contains(a.action) ? a.text ?? "" : a.action == .menu ? a.text ?? "" : a.action == .window ? "\(a.text ?? "") \(a.target.components(separatedBy: " “")[0])" : a.tool?.rawValue ?? "by position")
        log.append("\(a.action.rawValue) \(what) in \(app)")
    }
    private func said(_ o: Outcome) { log[log.count - 1] += " -> \(o.proof)" }

    func perform(_ a: Action) async throws -> String? {
        try check(a, on: nil); note(a, nil)
        do { return try await mac.perform(a) } catch { log[log.count - 1] += " -> failed"; throw error }
    }
    func act(_ a: Action, on c: Control?) async throws -> Outcome {
        try check(a, on: c); note(a, c)
        do { let o = try await mac.act(a, on: c); said(o); return o } catch { log[log.count - 1] += " -> failed"; throw error }
    }
    func choose(_ path: String) async throws -> Outcome {
        try command(path); log.append("menu \(path) in \(app)")
        let o = try await mac.choose(path); said(o); return o
    }
    func drag(from: Place, to: Place) async throws -> Outcome { throw no("dragging") }
    func take() -> [String] { defer { log = []; marks = 0 }; return log }
}

/// `--practice away [names]`: harmless tasks on the user's own apps while they are away. Waits for two quiet minutes, and stops the moment they touch anything.
/// Prints what kind of step was taken and where, never what their windows hold.
extension Practice {
    @MainActor struct Chore {
        var name: String, say: String
        var ok: (Harmless, [Control], String) async -> Bool
    }
    private static func holds(_ c: [Control], _ s: String) -> Bool { c.contains { ($0.label + " " + $0.value).localizedCaseInsensitiveContains(s) } }

    @MainActor static let chores: [Chore] = [
        Chore(name: "calculator", say: "Open Calculator.") { w, _, _ in w.app == "Calculator" },
        Chore(name: "sum", say: "Use the Calculator app to work out 47 times 19.") { w, c, _ in w.app == "Calculator" && c.contains { $0.value == "893" } },
        Chore(name: "sum-next", say: "Now work out 12 times 12 in Calculator.") { w, c, _ in w.app == "Calculator" && c.contains { $0.value == "144" } },
        Chore(name: "minimize", say: "Minimize Calculator.") { w, _, _ in await w.minimized().contains { $0.hasPrefix("Calculator") } },
        Chore(name: "restore", say: "Bring Calculator back.") { w, _, _ in await !w.minimized().contains { $0.hasPrefix("Calculator") } && w.app == "Calculator" },
        Chore(name: "finder", say: "Open a new Finder window and go to the Applications folder.") { w, _, _ in w.name().hasPrefix("Finder “Applications") },
        Chore(name: "finder-select", say: "Find Chess in this folder and select it.") { w, c, _ in w.app == "Finder" && c.contains { $0.value.contains("selected") && $0.label.contains("Chess") } },
        Chore(name: "document", say: "Open TextEdit and start a new document.") { w, c, _ in w.app == "TextEdit" && c.contains { $0.role == "field" && $0.value.isEmpty } },
        Chore(name: "write", say: "Write: hello from Skylight, it's Wednesday.") { w, c, _ in w.app == "TextEdit" && c.contains { $0.role == "field" && Reach.loose($0.value).contains("hellofromskylightitswednesday") } },
        Chore(name: "dictionary", say: "Look up serendipity in the Dictionary app.") { w, c, _ in w.app == "Dictionary" && holds(c, "serendipity") },
        Chore(name: "settings", say: "Open System Settings and go to Displays.") { w, _, _ in w.name().contains("Displays") },
        Chore(name: "web", say: "Open Safari and go to wikipedia.org.") { w, c, _ in w.app == "Safari" && holds(c, "The Free Encyclopedia") },
        Chore(name: "web-search", say: "Search Wikipedia for otter.") { w, _, _ in w.app == "Safari" && w.name().contains("Otter") },
        Chore(name: "web-find", say: "Scroll to the References section.") { w, c, _ in w.app == "Safari" && c.contains { $0.role != "link" && $0.label.hasPrefix("References") } },
        Chore(name: "web-ask", say: "What animal family do otters belong to?") { _, _, said in said.localizedCaseInsensitiveContains("mustelid") || said.localizedCaseInsensitiveContains("weasel") },
        Chore(name: "calendar", say: "Open Calendar and show me next month.") { w, c, _ in w.app == "Calendar" && c.contains { $0.role == "text" && ($0.label + $0.value).hasPrefix("January") } },
        Chore(name: "electron", say: "Switch to GitHub Desktop and show the History tab.") { w, c, _ in w.app == "GitHub Desktop" && c.contains { $0.label.hasPrefix("History") && $0.value.contains("selected") } },
        Chore(name: "switch", say: "Switch to Sublime Text.") { w, _, _ in w.app == "Sublime Text" },
        Chore(name: "show-me", say: "Switch to Xcode and show me where I press to build. Just point at it.") { w, _, _ in w.app == "Xcode" && w.marks > 0 },
    ]

    /// For a failure: everything in apps that hold nothing of theirs, and only the kinds of things in the others.
    private static func peek(_ w: Harmless, _ a: Agent) async {
        let c = await w.controls(), open = ["Calculator", "Dictionary", "Safari", "System Settings"].contains(w.app)
        if open { print("      said: \(a.status.prefix(200))"); for h in a.history.suffix(5) { print("      | \(h.prefix(300))") } }
        for x in c.filter({ open || !["row", "text"].contains($0.role) }).prefix(45) { print("      . " + (open ? String(x.line.prefix(140)) : "\(x.role) “\(x.label.prefix(30))”\(["selected", "on", "off"].contains(x.value) ? " = " + x.value : "")")) }
        print("      . \(c.count) in all: " + Dictionary(grouping: c, by: \.role).map { "\($0.value.count) \($0.key)" }.sorted().joined(separator: ", "))
    }

    static func away(_ names: [String], idle: Double, effort: String) async {
        setvbuf(stdout, nil, _IOLBF, 0)
        func locked() -> Bool { (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true }
        print("ACCESS control \(AXIsProcessTrusted()) screen \(CGPreflightScreenCaptureAccess())")
        guard AXIsProcessTrusted(), CGPreflightScreenCaptureAccess() else { return print("NO ACCESS, nothing was done") }
        var last = Date(), agent: Agent?, broken = false
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .rightMouseDown, .leftMouseDragged, .scrollWheel, .keyDown]
        let watch = NSEvent.addGlobalMonitorForEvents(matching: mask) { e in
            let ours = e.cgEvent?.getIntegerValueField(.eventSourceUserData) == Hands.tag
            MainActor.assumeIsolated {
                guard !ours else { return }
                last = Date()
                if let agent, agent.running { broken = true; agent.stop("Stopped") }
            }
        }
        defer { if let watch { NSEvent.removeMonitor(watch) } }
        let begun = Date()
        func quiet() async -> Bool {
            while Date().timeIntervalSince(last) < idle || locked() { if Date().timeIntervalSince(begun) > 3400 { return false }; try? await Task.sleep(for: .milliseconds(250)) }
            return true
        }
        print("WAITING for \(Int(idle)) quiet seconds")
        guard await quiet() else { return print("NEVER QUIET, nothing was done") }
        let front = NSWorkspace.shared.frontmostApplication, running = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
        let windows = await Desk.items().filter { $0.app == "Finder" }.map(\.element)
        let w = Harmless(), a = Agent(world: w, memory: Memory(file: nil))
        (a.effort, agent) = (effort, a)
        var right = 0, total = 0, falsely = 0
        for c in chores where names.isEmpty || names.contains(c.name) {
            var result = ""
            for attempt in 1...2 {
                guard await quiet() else { break }
                broken = false
                let t = Date()
                a.submit(c.say)
                while a.running {
                    try? await Task.sleep(for: .milliseconds(50))
                    if a.waiting { a.stop("It asked") }
                    if Date().timeIntervalSince(t) > 90 { a.stop("Timed out") }
                }
                let took = Date().timeIntervalSince(t), steps = w.marks, said = a.status
                if broken { print("INTERRUPTED \(c.name), someone is using this Mac"); _ = w.take(); if attempt == 1 { continue } else { break } }
                try? await Task.sleep(for: .milliseconds(400))
                let ok = await c.ok(w, await w.controls(), said), done = a.phase == .done
                total += 1
                if ok, done { right += 1 } else if done { falsely += 1 }
                result = "\(ok && done ? "PASS" : done ? "FAIL FALSE-DONE" : "FAIL") \(c.name) \(String(format: "%.1f", took))s, ends in \(w.app), marks \(steps), model \(String(format: "%.1f", a.steps.map { $0.firstToken + $0.generate }.reduce(0, +)))s look \(String(format: "%.1f", a.steps.map(\.capture).reduce(0, +)))s"
                break
            }
            if !result.isEmpty {
                print(result); for l in w.take() { print("      \(l)") }
                if !result.hasPrefix("PASS") { await peek(w, a) }
            }
        }
        print("AWAY \(right)/\(total) false done \(falsely) refused \(w.refused)")
        // As it was: quits what this opened, closes the Finder windows it added, and goes back to the app they were in.
        guard Date().timeIntervalSince(last) > 5 else { return print("They are back, so everything stays as it is") }
        if let t = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName == "TextEdit" }) {  // Only the note this wrote
            let mine = await Reach().controls(of: t.processIdentifier, in: Screen.frame).first { $0.role == "field" && Reach.loose($0.value) == "hellofromskylightitswednesday" }
            if let e = mine?.element { AX.set(e, kAXValueAttribute, "" as CFString); try? await Task.sleep(for: .milliseconds(500)) }
        }
        for x in NSWorkspace.shared.runningApplications where !running.contains(x.processIdentifier) && Harmless.apps.contains(x.localizedName ?? "") { print("quitting \(x.localizedName ?? "")"); x.terminate() }
        for x in await Desk.items() where x.app == "Finder" && !windows.contains(where: { CFEqual($0, x.element) }) { _ = try? await Desk.perform("close", on: x) }
        front?.activate()
        try? await Task.sleep(for: .seconds(2))
        print("LEFT OPEN: " + NSWorkspace.shared.runningApplications.filter { !running.contains($0.processIdentifier) && $0.activationPolicy == .regular }.compactMap(\.localizedName).joined(separator: ", "))
    }
}
