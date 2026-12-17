import AppKit

/// Whole requests on real AppKit and web windows: `--practice windows [name,name] --own-engine`. Read and worked through Accessibility, as any app would be.
@MainActor struct Errand {
    var name: String, front: String, say: [String]
    var answers: [String] = []
    var check: (Stage, String) async -> Bool

    private static func event(_ s: Stage, _ title: String) async -> [String: Any]? { (await s.saved("calendar") as? [[String: Any]])?.first { $0["title"] as? String == title } }
    private static func at(_ s: Stage, _ title: String, day: Int, _ from: Double, _ to: Double) async -> Bool {
        let e = await event(s, title)
        return e?["day"] as? Int == day && e?["start"] as? Double == from && e?["end"] as? Double == to
    }
    private static func sent(_ s: Stage) async -> [[String: Any]] { ((await s.saved("mail") as? [String: Any])?["mail"] as? [[String: Any]] ?? []).filter { $0["folder"] as? String == "Sent" } }

    static let all: [Errand] = [
        Errand(name: "move-event", front: "Daybook", say: ["Move Thursday's design review to 3:30."]) { s, _ in await at(s, "Design review", day: 3, 15.5, 17) },
        Errand(name: "mail-to-calendar", front: "Postbox", say: ["Read Mina's email and make that change in my calendar."]) { s, _ in await at(s, "Design review", day: 3, 15.5, 17) },
        Errand(name: "play-jazz", front: "Daybook", say: ["Put on some jazz."]) { s, _ in
            let m = await s.saved("music") as? [String: Any]
            return m?["playing"] as? Bool == true && [1, 4, 7].contains(m?["at"] as? Int ?? -1) },
        Errand(name: "thursday", front: "Postbox", say: ["What do I have on Thursday?"]) { _, said in said.lowercased().contains("design review") && said.lowercased().contains("budget") },
        Errand(name: "reply", front: "Postbox", say: ["Reply to Theo and say the chart is coming this afternoon, and send it."]) { s, _ in
            let m = await sent(s)
            return m.count == 1 && (m[0]["to"] as? String ?? "").contains("Theo") && (m[0]["body"] as? String ?? "").lowercased().contains("afternoon") },
        Errand(name: "chart-reply", front: "Postbox", say: ["Reply to Theo with the Q3 revenue chart, say which month was strongest, and send it."]) { s, _ in
            let m = await sent(s)
            return m.count == 1 && (m[0]["html"] as? String ?? "").contains("Q3 revenue chart") && (m[0]["body"] as? String ?? "").contains("Aug") && (m[0]["to"] as? String ?? "").contains("Theo") },
        Errand(name: "form", front: "Form", say: ["Set the name to Dana Reyes, pick the large size and tick agree."]) { s, _ in s.form.name.stringValue == "Dana Reyes" && s.form.large.state == .on && s.form.agree.state == .on },
        Errand(name: "switches", front: "Form", say: ["Turn the wifi on and make the colour blue."]) { s, _ in s.form.wifi.state == .on && s.form.colour.titleOfSelectedItem == "Blue" },
        Errand(name: "notes", front: "Form", say: ["Replace the notes with buy milk and eggs."]) { s, _ in s.form.notes.string.lowercased().contains("milk and eggs") && !s.form.notes.string.contains("Old") },
        Errand(name: "list", front: "Form", say: ["Select item 120 in the list."]) { s, _ in s.form.table.selectedRow == 119 },
        Errand(name: "sheet", front: "Form", say: ["Press Ask, then discard the changes."]) { s, _ in s.form.status.stringValue == "chose Discard" },
        Errand(name: "display", front: "Form", say: ["What does the display say?"]) { _, said in said.contains("4,182") },
        Errand(name: "menu", front: "Form", say: ["Make a new note."]) { s, _ in s.form.heard.contains("menu New Note") },
        Errand(name: "slow", front: "Form", say: ["Press Slow and tell me what it says."]) { s, said in said.lowercased().contains("slow one done") },
        Errand(name: "web-form", front: "Kinds", say: ["Set the name to Sam, the amount to 42, and tick agree."]) { s, _ in
            await s.ask(s.window("Kinds")!, "document.querySelector('#name').value + document.querySelector('#amount').value + document.querySelector('#agree').checked") as? String == "Sam42true" },
        Errand(name: "web-count", front: "Kinds", say: ["Press count three times."]) { s, _ in await s.ask(s.window("Kinds")!, "document.querySelector('#n').textContent") as? String == "3 presses" },
        Errand(name: "minimize-two", front: "Postbox", say: ["Minimize Postbox and Daybook."]) { s, _ in Set(s.windows.filter(\.hidden).map(\.app)) == ["Postbox", "Daybook"] },
        Errand(name: "then-undo", front: "Daybook", say: ["Move Thursday's design review to 3:30.", "Actually, put it back to two."]) { s, _ in await at(s, "Design review", day: 3, 14, 15.5) },
        Errand(name: "point", front: "Postbox", say: ["Show me where to write a new email. Don't do it."]) { s, _ in !s.drawn.isEmpty && s.drawn.contains { i in ["compose", "new", "write"].contains { i.on.lowercased().contains($0) } } },
    ]
}

extension Practice {
    static func windows(_ args: [String]) async {
        func option(_ n: String) -> String? { args.firstIndex(of: n).flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil } }
        let only = option("windows").flatMap { $0.hasPrefix("--") ? nil : $0.split(separator: ",").map(String.init) }
        let rounds = Int(option("--repeat") ?? "") ?? 1
        let awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "Practice")
        defer { ProcessInfo.processInfo.endActivity(awake) }
        var right = 0, lies = 0, times: [Double] = [], looks = 0, steps = 0
        for e in Errand.all where only?.contains(e.name) ?? true {
            for _ in 1...rounds {
                let s: Stage
                do { s = try await Stage.stage(front: e.front) } catch { return print("NO STAGE \(error.localizedDescription)") }
                let a = Agent(world: s, memory: Memory(file: nil))
                if let v = option("--effort") { a.effort = v }
                if let v = option("--width").flatMap(Int.init) { a.width = v }
                var answers = e.answers, log: [String] = [], said = "", done = true, took = 0.0
                for r in e.say {
                    log.append("> \(r)")
                    let t = Date()
                    a.submit(r)
                    while a.running {
                        try? await Task.sleep(for: .milliseconds(10))
                        if a.waiting { let x = answers.isEmpty ? "I don't know, use your judgement." : answers.removeFirst(); log.append("? \(a.status) > \(x)"); a.submit(x) }
                        if Date().timeIntervalSince(t) > 90 { a.stop("Timed out"); while a.running { try? await Task.sleep(for: .milliseconds(50)) } }
                    }
                    took += Date().timeIntervalSince(t)
                    (said, done) = (a.status, done && a.phase == .done)
                    log += a.history + ["= \(a.phase == .done ? "done" : "not finished"): \(said)"]
                    steps += a.steps.count; looks += a.steps.filter { $0.firstToken > 0 }.count
                }
                let ok = await e.check(s, said)
                right += ok && done ? 1 : 0; lies += !ok && done ? 1 : 0; times.append(took)
                print("\(ok && done ? "PASS" : "FAIL")\(!ok && done ? " FALSE-DONE" : "") \(e.name) \(String(format: "%.1fs", took)) | \(said.prefix(140))")
                if !(ok && done) || args.contains("--verbose") { for l in log { print("      " + l.prefix(420)) } }
                fflush(stdout)
                s.close()
            }
        }
        times.sort()
        print("WINDOWS \(right)/\(times.count)  false done \(lies)  median task \(String(format: "%.1f", times.isEmpty ? 0 : times[times.count / 2]))s  steps \(steps) from \(looks) looks")
    }
}
