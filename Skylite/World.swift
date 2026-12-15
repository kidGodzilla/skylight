import AppKit

/// Something on screen that can be named: a button, field, row or link.
struct Control {
    var role: String
    var label: String
    var value = ""
    var frame: CGRect  // Screen points, top-left based
    var focused = false

    var line: String {
        var s = role + " " + (label.isEmpty ? "unnamed" : "\"\(label.prefix(role == "text" ? 160 : 70).replacingOccurrences(of: "\n", with: " "))\"")
        if !value.isEmpty { s += " = " + value.prefix(120).replacingOccurrences(of: "\n", with: " / ") }
        return focused ? s + " (typing goes here)" : s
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
    func perform(_ a: Action) async throws
}

extension World {
    func name(at p: CGPoint? = nil) -> String { names(at: p).first ?? "none" }
}

@MainActor final class Mac: World {
    private let screen = Screen()
    func prepare() async throws { try await screen.prepare() }
    func capture(width: Int) async throws -> Shot { try await screen.capture(width: width) }
    func names(at p: CGPoint?) -> [String] { Windows.names(at: p) }
    func minimized() async -> [String] { await Desk.items().filter(\.minimized).map(\.name) }
    func controls() async -> [Control] { await Labels.front() }
    func perform(_ a: Action) async throws { try await Hands.perform(a) }
}
