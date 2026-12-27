import AppKit
import WebKit

/// One attempt at somebody else's web benchmark, in a real web page kept off the screen:
/// `--practice bench <url> --go <file> --request "…" [--frames dir] --own-engine`.
/// The benchmark serves the page, keeps the clock and grades. It writes the go file when the clock starts, and this writes `<go file>.done` when Skylight stops.
extension Stage {
    static func page(_ url: URL) async throws -> Stage {
        guard (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool != true else { throw ModelError("the screen is locked") }
        guard readsPages else { throw ModelError("Accessibility isn't allowed, so web pages can't be read") }
        NSApp.setActivationPolicy(.prohibited)
        let s = Stage(), w = try await s.open("Safari", "", CGRect(x: 100, y: 50, width: 1280, height: 860), wait: false)
        w.web?.load(URLRequest(url: url))
        for _ in 0..<400 {
            if await s.ask(w, "location.protocol === 'http:' && document.readyState === 'complete' && !!window.SkyBench") as? Bool == true { return s }
            try await Task.sleep(for: .milliseconds(25))
        }
        throw ModelError("the page didn't load")
    }
}

extension Practice {
    static func bench(_ args: [String]) async {
        setvbuf(stdout, nil, _IOLBF, 0)
        func option(_ n: String) -> String? { args.firstIndex(of: n).flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil } }
        guard let url = option("bench").flatMap(URL.init), let go = option("--go"), let request = option("--request") else { return print("NO BENCH: needs a url, --go and --request") }
        defer { FileManager.default.createFile(atPath: go + ".done", contents: nil) }
        let awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "Practice")
        defer { ProcessInfo.processInfo.endActivity(awake) }
        let s: Stage
        do { s = try await Stage.page(url) } catch { return print("NO STAGE \(error.localizedDescription)") }
        defer { s.close() }
        let w = s.windows[0], a = Agent(world: s, memory: Memory(file: nil))
        if let v = option("--effort") { a.effort = v }
        if let v = option("--width").flatMap(Int.init) { a.width = v }
        print("PAGE READY")
        while !FileManager.default.fileExists(atPath: go) { try? await Task.sleep(for: .milliseconds(10)) }
        while await s.ask(w, "document.body.inert") as? Bool != false { try? await Task.sleep(for: .milliseconds(10)) }  // The benchmark uncovers its page a moment after the clock starts
        let t = Date()
        a.submit(request)
        while a.running {
            try? await Task.sleep(for: .milliseconds(10))
            if a.waiting { print("ASKED \(a.status)"); a.stop("It asked") }  // Nobody helps
        }
        print(a.history.map { "   " + $0 }.joined(separator: "\n"))
        print("= \(a.phase == .done ? "done" : "NOT DONE") \(String(format: "%.1f", Date().timeIntervalSince(t)))s \(a.steps.count) steps, \(a.steps.filter { $0.firstToken > 0 }.count) looks: \(a.status)")
        if let out = option("--frames") {
            try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
            for (i, f) in s.frames.enumerated() { try? f.write(to: URL(fileURLWithPath: out).appendingPathComponent(String(format: "%02d.jpg", i + 1))) }
        }
        try? await Task.sleep(for: .milliseconds(700))  // Lets a save that is on its way arrive
    }
}
