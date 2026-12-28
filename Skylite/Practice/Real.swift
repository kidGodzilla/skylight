import AppKit

/// The real Mac, writing down everything the model is given.
@MainActor final class Watched: World {
    private let mac = Mac()
    private let start = Date()
    private var t: String { String(format: "%5.1fs", Date().timeIntervalSince(start)) }
    var now: Date { mac.now }
    var demo: Bool { mac.demo }
    var pageless: Bool { mac.pageless }
    var frontFrame: CGRect? { mac.frontFrame }
    var frontFile: String? { mac.frontFile }
    func seek(_ said: String) { mac.seek(said) }
    func typist() -> String? { mac.typist() }
    func putAway() async -> Bool { let did = await mac.putAway(); if did { print("\(t) closed the panel it changed") }; return did }
    private var told = ""
    func named(in said: String) async -> String {
        let began = Date(), s = await mac.named(in: said)
        if told != said { told = said; print("\(t) named in \(Int(Date().timeIntervalSince(began) * 1000)) ms: \(s.isEmpty ? "nothing" : s)") }
        return s
    }
    func prepare() async throws { try await mac.prepare() }
    func prompt() -> String? { mac.prompt() }
    func drew(_ ink: [Ink]) { print("\(t) drew " + ink.map(\.summary).joined(separator: "; ")) }
    func capture(width: Int) async throws -> Shot { try await mac.capture(width: width) }
    func names(at p: CGPoint?) -> [String] { mac.names(at: p) }
    func minimized() async -> [String] { await mac.minimized() }
    func controls() async -> [Control] {
        let c = await mac.controls()
        print("\(t) sees \(mac.name()): \(c.count) controls" + c.map { "\n          " + $0.line.prefix(240) }.joined())
        return c
    }
    func perform(_ a: Action) async throws -> String? {
        print("\(t) does \(a.summary) | left: \(a.left)")
        do { let s = try await mac.perform(a); print("\(t) result \(s ?? "ok")"); return s } catch { print("\(t) failed \(error.localizedDescription)"); throw error }
    }
    func act(_ a: Action, on c: Control?) async throws -> Outcome {
        print("\(t) does \(a.summary)")
        do { let o = try await mac.act(a, on: c); print("\(t) result \(o)"); return o } catch { print("\(t) failed \(error.localizedDescription)"); throw error }
    }
    func settle(max: Double) async -> Bool { await mac.settle(max: max) }
    func menus() async -> [Command] { await mac.menus() }
    func choose(_ path: String) async throws -> Outcome { print("\(t) menu \(path)"); return try await mac.choose(path) }
    func drag(from: Place, to: Place) async throws -> Outcome { try await mac.drag(from: from, to: to) }
    func consequence(_ a: Action) -> (kind: Gate.Kind, question: String)? { mac.consequence(a) }
}

/// `--practice real "request" ["request"…]`: the real agent on real windows. It uses the mouse, so it waits for a quiet moment and stops as soon as anyone touches theirs.
extension Practice {
    static func real(_ requests: [String]) async {
        setvbuf(stdout, nil, _IOLBF, 0)
        var last = Date(), agent: Agent?
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .rightMouseDown, .scrollWheel, .keyDown]
        let watch = NSEvent.addGlobalMonitorForEvents(matching: mask) { e in
            let ours = e.cgEvent?.getIntegerValueField(.eventSourceUserData) == Hands.tag, small = e.type == .mouseMoved && hypot(e.deltaX, e.deltaY) < 3
            MainActor.assumeIsolated {
                guard !ours, !small else { return }
                last = Date()
                if let agent, agent.running { print("STOPPED: someone is using this Mac"); agent.stop("Stopped") }
            }
        }
        defer { if let watch { NSEvent.removeMonitor(watch) } }
        let begun = Date()
        while Date().timeIntervalSince(last) < 8 { if Date().timeIntervalSince(begun) > 400 { return print("The Mac was never idle") }; try? await Task.sleep(for: .milliseconds(200)) }
        let plain = CommandLine.arguments.contains("--plain")  // Leaves the screen as it is, without the demo windows
        if !plain { Companion.open(); try? await Task.sleep(for: .seconds(3)) }
        let a = Agent(world: Watched(), memory: Memory(file: nil))
        agent = a
        // `--go file`: something else keeps the clock. It writes the file to start, and this writes `<file>.done` at the end.
        let go = CommandLine.arguments.firstIndex(of: "--go").flatMap { CommandLine.arguments.indices.contains($0 + 1) ? CommandLine.arguments[$0 + 1] : nil }
        defer { if let go { FileManager.default.createFile(atPath: go + ".done", contents: nil) } }
        if let go {
            print("READY")
            while !FileManager.default.fileExists(atPath: go) { try? await Task.sleep(for: .milliseconds(10)) }
        }
        for r in requests {
            print("> \(r)")
            let t = Date()
            a.submit(r)
            while a.running {
                try? await Task.sleep(for: .milliseconds(50))
                if a.waiting { print("? \(a.status)"); a.stop("It asked") }
                if Date().timeIntervalSince(t) > (go != nil ? 600 : plain ? 900 : 120) { a.stop("Timed out") }
            }
            print(a.history.map { "   " + $0 }.joined(separator: "\n"))
            print("= \(a.phase == .done ? "done" : "NOT DONE") \(Int(Date().timeIntervalSince(t)))s \(a.steps.count) steps: \(a.status)")
        }
        if !plain { Companion.close() }
    }
}
