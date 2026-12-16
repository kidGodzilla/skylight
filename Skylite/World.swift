import AppKit

/// Something on screen that can be named: a button, field, row or link.
struct Control {
    var role: String
    var label: String
    var value = ""
    var frame: CGRect  // Screen points, top-left based
    var focused = false

    /// What a step changed, in names: the clearest proof there is of what it did.
    static func change(from old: [Control], to new: [Control]) -> String {
        guard !old.isEmpty, !new.isEmpty else { return "" }
        func key(_ c: Control) -> String { c.role + "|" + c.label }
        func say(_ c: Control) -> String { c.role + " “" + c.label.prefix(c.role == "text" ? 220 : 60).replacingOccurrences(of: "\n", with: " ") + "”" }
        let before = Dictionary(old.map { (key($0), $0) }, uniquingKeysWith: { a, _ in a }), after = Dictionary(new.map { (key($0), $0) }, uniquingKeysWith: { a, _ in a })
        let gone = old.filter { !$0.label.isEmpty && after[key($0)] == nil }, came = new.filter { !$0.label.isEmpty && before[key($0)] == nil }
        let set = new.filter { c in before[key(c)].map { $0.value != c.value } ?? false }
        func list(_ title: String, _ c: [String]) -> String { c.isEmpty ? "" : "; \(title): " + c.prefix(4).joined(separator: ", ") + (c.count > 4 ? " and \(c.count - 4) more" : "") }
        return list("gone", gone.map(say)) + list("new", came.map(say)) + list("now", set.map { say($0) + " = " + ($0.value.isEmpty ? "empty" : String($0.value.prefix(60)).replacingOccurrences(of: "\n", with: " ")) })
            + (new.first { $0.focused }.flatMap { f in old.first { $0.focused }.map { key($0) == key(f) } ?? false ? nil : "; typing now goes to: " + say(f) } ?? "")
    }

    var line: String {
        var s = role + " " + (label.isEmpty ? "unnamed" : "\"\(label.prefix(role == "text" ? 160 : 70).replacingOccurrences(of: "\n", with: " "))\"")
        if !value.isEmpty { s += " = " + value.prefix(focused || value.contains("\n") ? 1500 : 120).replacingOccurrences(of: "\n", with: " / ") }
        return focused ? s + " (typing goes here)" : s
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
    /// What a tool step would do to others or for good.
    func consequence(_ a: Action) -> (kind: Gate.Kind, question: String)?
    var now: Date { get }
    var demo: Bool { get }  // The demo apps are on screen
}

extension World {
    func name(at p: CGPoint? = nil) -> String { names(at: p).first ?? "none" }
}

@MainActor final class Mac: World {
    private let screen = Screen(), tools = Tools(memory: .shared)
    var now: Date { Date() }
    var demo: Bool { Windows.names().contains { $0 == "Skylight Demo" || $0.hasPrefix("Skylight Demo “") } }
    func consequence(_ a: Action) -> (kind: Gate.Kind, question: String)? { tools.consequence(a) }
    func prepare() async throws { try await screen.prepare() }
    func capture(width: Int) async throws -> Shot { try await screen.capture(width: width) }
    func names(at p: CGPoint?) -> [String] { Windows.names(at: p) }
    func minimized() async -> [String] { await Desk.items().filter(\.minimized).map(\.name) }
    func controls() async -> [Control] { await Labels.front() }
    func perform(_ a: Action) async throws -> String? { a.action == .use ? try await tools.use(a) : try await Hands.perform(a) }
}
