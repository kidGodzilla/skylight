import AppKit
import WebKit

/// One attempt at somebody else's web benchmark, in a real web page kept off the screen:
/// `--practice bench <url> --go <file> --request "…" [--frames dir] --own-engine`. With `--any`, any page: `--for` seconds, `--begin` and `--score` run in the page.
/// The benchmark serves the page, keeps the clock and grades. It writes the go file when the clock starts, and this writes `<go file>.done` when Skylight stops.
extension Stage {
    static func page(_ url: URL) async throws -> Stage {
        guard (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool != true else { throw ModelError("the screen is locked") }
        guard readsPages else { throw ModelError("Accessibility isn't allowed, so web pages can't be read") }
        NSApp.setActivationPolicy(.prohibited)
        let args = CommandLine.arguments, at = args.firstIndex(of: "--frame").flatMap { args.indices.contains($0 + 1) ? args[$0 + 1].split(separator: ",").compactMap { Double($0) } : nil } ?? []
        let s = Stage(), w = try await s.open("Safari", "", at.count == 4 ? CGRect(x: at[0], y: at[1], width: at[2], height: at[3]) : CGRect(x: 100, y: 50, width: 1280, height: 860), wait: false)
        w.web?.load(URLRequest(url: url))
        for _ in 0..<400 {
            if await s.ask(w, "location.protocol === 'http:' && document.readyState === 'complete' && !!window.SkyBench") as? Bool == true { return s }
            if CommandLine.arguments.contains("--any"), await s.ask(w, "location.protocol.startsWith('http') && document.readyState === 'complete'") as? Bool == true { try await Task.sleep(for: .seconds(4)); return s }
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
        let any = args.contains("--any"), limit = Double(option("--for") ?? "") ?? .infinity
        while !any, !FileManager.default.fileExists(atPath: go) { try? await Task.sleep(for: .milliseconds(10)) }
        while !any, await s.ask(w, "document.body.inert") as? Bool != false { try? await Task.sleep(for: .milliseconds(10)) }  // The benchmark uncovers its page a moment after the clock starts
        if let js = option("--begin") { _ = await s.ask(w, js); try? await Task.sleep(for: .seconds(3)) }
        // `--drags "x,y>x,y …"`: only these, to test the hand itself
        if let all = option("--drags") {
            func place(_ s: Substring) -> Place { let n = s.split(separator: ",").compactMap { Double($0) }; return .at(CGPoint(x: Screen.frame.minX + n[0] / 1000 * Screen.frame.width, y: Screen.frame.minY + n[1] / 1000 * Screen.frame.height)) }
            for d in all.split(separator: " ") {
                let e = d.split(separator: ">")
                do { print("DRAG \(d): \(try await s.drag(from: place(e[0]), to: place(e[1])).note)") } catch { print("DRAG \(d): \(error.localizedDescription)") }
                try? await Task.sleep(for: .seconds(1))
                if let js = option("--score") { print("SCORE \(await s.ask(w, js).map { "\($0)" } ?? "none")") }
            }
            return
        }
        var counted = -1
        func score() async { if counted != a.steps.count, let js = option("--score") { counted = a.steps.count; print("SCORE \(counted) \(await s.ask(w, js).map { "\($0)" } ?? "none")") } }
        let t = Date()
        a.submit(request)
        while a.running {
            try? await Task.sleep(for: .milliseconds(10))
            await score()
            if Date().timeIntervalSince(t) > limit { a.stop("Out of time") }
            if a.waiting { print("ASKED \(a.status)"); a.stop("It asked") }  // Nobody helps
        }
        try? await Task.sleep(for: .seconds(option("--score") == nil ? 0 : 1)); counted = -1; await score()
        print(a.history.map { "   " + $0 }.joined(separator: "\n"))
        print("= \(a.phase == .done ? "done" : "NOT DONE") \(String(format: "%.1f", Date().timeIntervalSince(t)))s \(a.steps.count) steps, \(a.steps.filter { $0.firstToken > 0 }.count) looks: \(a.status)")
        if let out = option("--frames") {
            try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
            for (i, f) in s.frames.enumerated() { try? f.write(to: URL(fileURLWithPath: out).appendingPathComponent(String(format: "%02d.jpg", i + 1))) }
        }
        try? await Task.sleep(for: .milliseconds(700))  // Lets a save that is on its way arrive
    }
}
