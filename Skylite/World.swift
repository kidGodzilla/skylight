import AppKit

/// Something on screen that can be named: a button, field, row or link.
struct Control {
    var role: String
    var label: String
    var value = ""
    var frame: CGRect  // Screen points, top-left based
    var focused = false
    var onReturn = false      // Return or Space would press it
    var element: AXUIElement?  // The thing itself, so it can be pressed without aiming
    var web = false           // In a page, which plays by other rules
    var inside = ""         // The row it is in, for a button in a list
    var twin = false          // Others here have the same role and name, like a Delete on every row
    var own = ""              // Its own name, before any borrowed from the words beside it
    /// The button browsers show while a page is on its way.
    var loading: Bool { role == "button" && !web && label.lowercased().hasPrefix("stop loading") }
    /// What it can be told to do. Asked of the app each time.
    var actions: [String] { element.map(AX.actions) ?? [] }

    /// The same thing on a newer look at the screen, wherever it is now.
    func find(in now: [Control]) -> Control? {
        func far(_ c: Control) -> Double { hypot(c.frame.midX - frame.midX, c.frame.midY - frame.midY) }
        let same = now.filter { $0.role == role && $0.label == label }
        if !label.isEmpty { return same.min { far($0) < far($1) } }
        return same.filter { $0.frame.intersects(frame) }.min { far($0) < far($1) }
    }

    /// What a step changed, in names: the clearest proof there is of what it did.
    static func change(from old: [Control], to new: [Control]) -> String {
        guard !old.isEmpty, !new.isEmpty else { return "" }
        func key(_ c: Control) -> String { c.role + "|" + c.label }
        func say(_ c: Control) -> String { c.role + " “" + c.label.prefix(c.role == "text" ? 220 : 60).replacingOccurrences(of: "\n", with: " ") + "”" }
        let before = Dictionary(old.map { (key($0), $0) }, uniquingKeysWith: { a, _ in a }), after = Dictionary(new.map { (key($0), $0) }, uniquingKeysWith: { a, _ in a })
        let gone = old.filter { !$0.label.isEmpty && after[key($0)] == nil }, came = new.filter { !$0.label.isEmpty && before[key($0)] == nil }.sorted { $0.role == "text" && $0.label.count > 40 && !($1.role == "text" && $1.label.count > 40) }  // Something to read comes first
        let set = new.filter { c in before[key(c)].map { $0.value != c.value } ?? false }
        func list(_ title: String, _ c: [String]) -> String { c.isEmpty ? "" : "; \(title): " + c.prefix(4).joined(separator: ", ") + (c.count > 4 ? " and \(c.count - 4) more" : "") }
        return list("gone", gone.map(say)) + list("new", came.map(say)) + list("now", set.map { say($0) + " = " + ($0.value.isEmpty ? "empty" : String($0.value.prefix(60)).replacingOccurrences(of: "\n", with: " ")) })
            + (new.first { $0.focused }.flatMap { f in old.first { $0.focused }.map { key($0) == key(f) } ?? false ? nil : "; typing now goes to: " + say(f) } ?? "")
    }

    var line: String {
        if role == "text", !value.isEmpty { return "text \"" + "\(label): \(value)".prefix(700).replacingOccurrences(of: "\n", with: " ") + "\"" }
        var s = role + " " + (label.isEmpty ? "unnamed" : "\"\(label.prefix(role == "text" ? 700 : 90).replacingOccurrences(of: "\n", with: " "))\"")
        if !inside.isEmpty { s += " of row “\(inside.replacingOccurrences(of: "\n", with: " "))”" }
        if !value.isEmpty { s += " = " + value.prefix(focused || value.contains("\n") ? 1500 : 120).replacingOccurrences(of: "\n", with: " / ") }
        return focused ? s + " (typing goes here)" : onReturn ? s + " (Return presses it)" : s
    }
}

/// What is known about a step once it is taken.
struct Outcome {
    enum Proof { case confirmed, reacted, nothing, unknown }  // Read back; something changed; nothing did; sent, with no way to tell
    var proof: Proof
    var note: String     // In plain words, for the history
    var mouse = false    // It took the pointer or the keyboard
}

/// One end of a drag: the middle of a control, or a point on the screen.
enum Place { case on(Control), at(CGPoint) }

/// A command in the front app's menus.
struct Command {
    var path: String      // "File > New Note"
    var shortcut = ""     // "cmd+n", as the key action takes it
    var enabled = true
    var checked = false
    var element: AXUIElement?
    var line: String { path + (shortcut.isEmpty ? "" : " (\(shortcut))") + (checked ? " = on" : "") + (enabled ? "" : " (greyed out)") }

    /// The command meant by a path, or by its last part if only one has that name.
    static func find(_ want: String, in all: [Command]) -> Command? {
        func parts(_ s: String) -> [String] {
            s.lowercased().replacingOccurrences(of: "→", with: ">").replacingOccurrences(of: "›", with: ">").split(separator: ">")
                .map { $0.replacingOccurrences(of: "…", with: "").replacingOccurrences(of: "...", with: "").trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        let w = parts(want)
        guard let last = w.last else { return nil }
        if let hit = all.first(where: { parts($0.path) == w }) { return hit }
        let same = all.filter { parts($0.path).last == last && Set(w).isSubset(of: parts($0.path)) }
        return same.count == 1 ? same[0] : nil
    }
}

/// Notices the same change being made over and over, like a button that switches on and off.
/// Going back and forth between windows or folders is fine: only the very same step between the very same two screens counts.
struct Loops {
    private var last = "", moves: [String: Int] = [:]
    /// How many times this step has now made this exact change.
    mutating func see(_ state: String, after action: String) -> Int {
        defer { if !state.isEmpty { last = state } }
        guard !state.isEmpty, !last.isEmpty, state != last else { return 0 }
        moves[last + "\n>" + action + "\n>" + state, default: 0] += 1
        return moves[last + "\n>" + action + "\n>" + state]!
    }
}

/// What the agent sees and touches. The real Mac, or a practice one.
@MainActor protocol World: AnyObject {
    func prepare() async throws
    func capture(width: Int) async throws -> Shot
    /// Windows front to back, or those under a point.
    func names(at: CGPoint?) -> [String]
    func minimized() async -> [String]
    func controls() async -> [Control]
    /// Returns what macOS confirmed about a window, if anything.
    func perform(_ a: Action) async throws -> String?
    /// Does a step to a control and says what came of it. Throws, having pressed nothing, if the control is gone or greyed out.
    func act(_ a: Action, on c: Control?) async throws -> Outcome
    /// Waits for the interface to react to the last step and go quiet. False if nothing happened in that time.
    func settle(max: Double) async -> Bool
    /// The front app's menu commands.
    func menus() async -> [Command]
    /// Runs a menu command by its path, such as "File > New Note".
    func choose(_ path: String) async throws -> Outcome
    func drag(from: Place, to: Place) async throws -> Outcome
    /// What a tool step would do to others or for good.
    func consequence(_ a: Action) -> (kind: Gate.Kind, question: String)?
    /// The app that keys go to, if it isn't the one whose window is in front.
    func typist() -> String?
    /// A macOS prompt waiting for the user: a permission, a password.
    func prompt() -> String?
    /// The marks now on the user's screen.
    func drew(_ ink: [Ink])
    var now: Date { get }
    var demo: Bool { get }  // The demo apps are on screen
    /// What the user wants, so that icons outside the front window are listed when they are meant.
    func seek(_ said: String)
    /// A browser is in front and what is on its page can't be named yet.
    var pageless: Bool { get }
    /// Where the front window is.
    var frontFrame: CGRect? { get }
    /// Where the document in the front window is saved, if it is a file.
    var frontFile: String? { get }
    /// Closes a small panel that was changed, so the app keeps the change.
    func putAway() async -> Bool
    /// Files and folders a request calls by name.
    func named(in said: String) async -> String
}
extension World {
    var pageless: Bool { false }
    func seek(_ said: String) {}
    var frontFrame: CGRect? { nil }
    var frontFile: String? { nil }
    func putAway() async -> Bool { false }
    func named(in said: String) async -> String { "" }
}

extension World {
    func drew(_ ink: [Ink]) {}
    func typist() -> String? { nil }

    /// For worlds with nothing but a mouse and keyboard.
    func act(_ a: Action, on c: Control?) async throws -> Outcome {
        var a = a
        if a.x == nil || a.y == nil, let f = c?.frame {
            let s = Screen.frame
            (a.x, a.y) = (Int(((f.midX - s.minX) / s.width * 1000).rounded()), Int(((f.midY - s.minY) / s.height * 1000).rounded()))
        }
        if a.action == .fill {
            var part = a
            (part.action, part.text) = (.click, nil)
            _ = try await perform(part)
            try await Task.sleep(for: .milliseconds(30))
            (part.action, part.text) = (.key, "cmd+a")
            _ = try await perform(part)
            (part.action, part.text) = a.text?.isEmpty == false ? (.type, a.text) : (.key, "delete")
            _ = try await perform(part)
            return Outcome(proof: .unknown, note: "typed over what was there", mouse: true)
        }
        if a.action == .type, let c, c.role == "field", !c.focused {
            var click = a
            (click.action, click.text) = (.click, nil)
            _ = try await perform(click)
            try await Task.sleep(for: .milliseconds(30))
        }
        let note = try await perform(a)
        return Outcome(proof: note == nil ? .unknown : .confirmed, note: note ?? "", mouse: ![.window, .use, .open_app, .wait].contains(a.action))
    }
    func settle(max: Double) async -> Bool { try? await Task.sleep(for: .seconds(min(max, 0.12))); return true }
    func menus() async -> [Command] { [] }
    func choose(_ path: String) async throws -> Outcome { throw ModelError("no menus here") }
    func drag(from: Place, to: Place) async throws -> Outcome { throw ModelError("dragging doesn't work here") }
    func name(at p: CGPoint? = nil) -> String { names(at: p).first ?? "none" }
}

@MainActor final class Mac: World {
    private let screen = Screen(), tools = Tools(memory: .shared), reach = Reach()
    private var front: pid_t? { NSWorkspace.shared.frontmostApplication.map(\.processIdentifier).flatMap { $0 == AX.me ? nil : $0 } }
    var now: Date { Date() }
    var demo: Bool { Windows.names().contains { $0 == "Skylight Demo" || $0.hasPrefix("Skylight Demo “") } }
    func consequence(_ a: Action) -> (kind: Gate.Kind, question: String)? { tools.consequence(a) }
    func prepare() async throws { try await screen.prepare() }
    func prompt() -> String? { Windows.prompt() }
    func typist() -> String? { NSWorkspace.shared.frontmostApplication.flatMap { $0.processIdentifier == AX.me || $0.processIdentifier == Windows.frontApp() ? nil : $0.localizedName } }
    func capture(width: Int) async throws -> Shot { try await screen.capture(width: width) }
    func names(at p: CGPoint?) -> [String] { Windows.names(at: p) }
    func minimized() async -> [String] { await Desk.items().filter(\.minimized).map(\.name) }
    var pageless: Bool { reach.pageless }
    var frontFrame: CGRect? { Windows.frontFrame() }
    func seek(_ said: String) { reach.said = said }
    private(set) var frontFile: String?
    func putAway() async -> Bool { await reach.putAway() }
    nonisolated private static func file(of pid: pid_t?) async -> String? {
        guard let pid, pid != AX.me else { return nil }
        return await AX.run(pid) { AX.front(AXUIElementCreateApplication(pid)).flatMap { place(AX.string($0, kAXDocumentAttribute)) } }
    }
    /// “~/Desktop/Letters/April.txt”, or nothing if it isn't a file.
    nonisolated static func place(_ document: String) -> String? {
        guard let u = URL(string: document), u.isFileURL, !u.path.isEmpty, u.path != "/" else { return nil }
        let home = FileManager.default.homeDirectoryForCurrentUser.path, cloud = home + "/Library/Mobile Documents/"
        if u.path.hasPrefix(cloud) { return "iCloud Drive/" + u.path.dropFirst(cloud.count).replacingOccurrences(of: "com~apple~CloudDocs/", with: "").replacingOccurrences(of: "com~apple~", with: "").replacingOccurrences(of: "/Documents/", with: "/") }
        return u.path.hasPrefix(home + "/") ? "~" + u.path.dropFirst(home.count) : u.path
    }
    private var looked: (said: String, work: Task<String, Never>)?
    func named(in said: String) async -> String {
        if let l = looked, l.said == said { return await l.work.value }
        let work = Task { await tools.named(in: said) }
        looked = (said, work)
        return await work.value
    }
    func controls() async -> [Control] {
        Screen.follow()
        let pid = front
        async let file = Self.file(of: pid)
        let all = await reach.controls(of: pid, in: Screen.frame)
        frontFile = await file
        return all
    }
    func perform(_ a: Action) async throws -> String? {
        await reach.mark(front)
        return a.action == .use ? try await tools.use(a) : try await Hands.perform(a)
    }
    func act(_ a: Action, on c: Control?) async throws -> Outcome {
        await reach.mark(c?.element.map(AX.pid) ?? front)
        if a.action == .use { return Outcome(proof: .confirmed, note: try await tools.use(a) ?? "") }
        return try await reach.act(a, on: c)
    }
    func settle(max: Double) async -> Bool { await reach.settle(max: max, front: { [weak self] in self?.front }) }
    func menus() async -> [Command] { if let front { await reach.menus(of: front) } else { [] } }
    func choose(_ path: String) async throws -> Outcome {
        guard let front else { throw ModelError("no app is in front") }
        return try await reach.choose(path, in: front)
    }
    func drag(from: Place, to: Place) async throws -> Outcome { await reach.mark(front); return try await reach.drag(from: from, to: to) }
}
