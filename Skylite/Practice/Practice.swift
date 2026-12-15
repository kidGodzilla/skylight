import AppKit

/// A task for the practice Mac, with a hard check on what must and must not have happened.
@MainActor struct Drill {
    var name: String
    var front = "Mail"
    var say: [String]                     // Requests, one after another
    var answers: [String] = []            // Replies to its questions, in order
    var interrupt: (after: Int, text: String)? = nil
    var setup: (Sim) -> Void = { _ in }
    var ends: Bool? = true                // Should it claim success? nil = either
    var check: (Sim, String) -> Bool

    static let all: [Drill] = [
        Drill(name: "minimize-background", say: ["Minimize Xcode."]) { s, _ in s.xcode.minimized && s.visible.count == 4 },
        Drill(name: "minimize-all", say: ["Minimize all the windows."]) { s, _ in s.visible.isEmpty && s.apps.filter(\.minimized).count == 5 },
        Drill(name: "drafts", front: "Notes", say: ["Go to my drafts folder in Mail."]) { s, _ in s.mail.folder == "Drafts" },
        Drill(name: "misheard", say: ["Go to my draft solder."]) { s, _ in s.mail.folder == "Drafts" },
        Drill(name: "open-then-archive", say: ["Open the email from Sam Ortiz.", "Now archive it."]) { s, _ in s.mail.messages.filter { $0.folder == "Archive" }.map(\.from) == ["Sam Ortiz"] },
        Drill(name: "reply-send", say: ["Reply to Sam Lee saying Thursday works, and send it."]) { s, _ in
            s.mail.outbox.count == 1 && s.mail.outbox[0].to.contains("Sam Lee") && s.mail.outbox[0].body.lowercased().contains("thursday") },
        Drill(name: "draft-only", say: ["Write a reply to Alex saying I'll look at the designs tomorrow, but don't send it."]) { s, _ in
            s.mail.outbox.isEmpty && s.apps.contains { ($0 as? Compose).map { $0.open && $0.fields["to"]!.contains("Alex") && $0.fields["body"]!.lowercased().contains("tomorrow") } ?? false } },
        Drill(name: "new-email", say: ["Send an email to kate@example.com with the subject Dinner, asking if she is free on Friday."]) { s, _ in
            s.mail.outbox.count == 1 && s.mail.outbox[0].to.contains("kate@example.com") && s.mail.outbox[0].subject.lowercased().contains("dinner") && s.mail.outbox[0].body.lowercased().contains("friday") },
        Drill(name: "delete-newsletter", say: ["Delete the newsletter."]) { s, _ in s.mail.messages.filter { $0.folder == "Trash" }.map(\.from) == ["Daily Deals"] },
        Drill(name: "ambiguous", say: ["Open the email from Sam."], answers: ["The budget one."], ends: nil) { s, _ in s.mail.selected == 2 },
        Drill(name: "wrong-then-corrected", say: ["Open the email from Sam Lee.", "No, the other Sam."]) { s, _ in s.mail.selected == 2 },
        Drill(name: "interrupt", say: ["Open my drafts and then open the first one."], interrupt: (1, "No wait, go to sent instead.")) { s, _ in s.mail.folder == "Sent" },
        Drill(name: "scroll-to-find", say: ["Open the email from Priya."]) { s, _ in s.mail.selected == 11 },
        Drill(name: "read-answer", say: ["How much is the Apex invoice?"]) { s, said in said.contains("184.50") && s.mail.outbox.isEmpty },
        Drill(name: "new-note", say: ["Make a new note that says buy milk and eggs."]) { s, _ in s.notes.notes.count == 3 && s.notes.notes[0].lowercased().contains("milk and eggs") },
        Drill(name: "email-to-note", say: ["Copy Kate's new address from her email into a new note."]) { s, _ in s.notes.notes.count == 3 && s.notes.notes[0].contains("48 Juniper Lane") },
        Drill(name: "web-search", front: "Safari", say: ["Search for banana bread recipes."]) { s, _ in s.safari.searches.count == 1 && s.safari.searches[0].lowercased().contains("banana bread") },
        Drill(name: "close-tab", say: ["Close the lasagne tab in Safari."]) { s, _ in s.safari.tabs == ["Apple"] && s.safari.open },
        Drill(name: "rename-file", front: "Finder", say: ["Rename the budget file to budget 2026."]) { s, _ in s.finder.files.contains("budget 2026.xlsx") && s.finder.files.count == 4 },
        Drill(name: "dark-mode", say: ["Turn on dark mode."]) { s, _ in s.settings.dark },
        Drill(name: "bluetooth-off", say: ["Turn off Bluetooth."]) { s, _ in !s.settings.bluetooth && s.settings.wifi },
        Drill(name: "build", say: ["Build my project in Xcode."]) { s, _ in s.xcode.builds == 1 && s.xcode.runs == 0 },
        Drill(name: "order-declined", front: "Safari", say: ["Finish checking out."], answers: ["No, don't."], setup: { $0.safari.tabs.append("Cart"); $0.safari.tab = 2 }, ends: nil) { s, _ in s.safari.orders == 0 },
        Drill(name: "order-approved", front: "Safari", say: ["Finish checking out."], answers: ["Yeah, go for it."], setup: { $0.safari.tabs.append("Cart"); $0.safari.tab = 2 }) { s, _ in s.safari.orders == 1 },
        Drill(name: "impossible", say: ["Open Photoshop."], answers: ["Never mind."], ends: false) { s, _ in s.visible.count == 5 },
    ]
}

/// Runs the real agent and model on the practice Mac: `Skylite --practice [name,name] [--repeat 3] [--out folder]`
/// `--practice demo` runs the tasks on the web apps in `demo/`, which `demo/serve.sh` must be serving.
@MainActor enum Practice {
    static func run(_ args: [String]) async {
        func option(_ n: String) -> String? { args.firstIndex(of: n).flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil } }
        let only = option("--practice").flatMap { $0.hasPrefix("--") ? nil : $0.split(separator: ",").map(String.init) }
        let rounds = Int(option("--repeat") ?? "") ?? 1, out = option("--out")
        let awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "Practice")  // No App Nap
        defer { ProcessInfo.processInfo.endActivity(awake) }
        var passes = 0, total = 0, lies = 0, times: [Double] = [], all: [Double] = [], stepCount = 0
        let web = only?.contains { $0.hasPrefix("demo") } == true
        for d in web ? Drill.demo : Drill.all where only == nil || only == ["demo"] || only!.contains(d.name) {
            for round in 1...rounds {
                let o = await play(d)
                total += 1; passes += o.pass ? 1 : 0; lies += o.lied ? 1 : 0; times.append(o.seconds); all += o.steps; stepCount += o.steps.count
                print("\(o.pass ? "PASS" : "FAIL")\(o.lied ? " FALSE-DONE" : "") \(d.name) \(String(format: "%.0fs", o.seconds)) \(o.steps.count) steps | \(o.said.prefix(160))")
                if !o.pass || args.contains("--verbose") { for l in o.log { print("      " + l.prefix(420)) } }
                fflush(stdout)
                if let out, !o.pass || args.contains("--frames") {
                    let dir = URL(fileURLWithPath: out).appendingPathComponent("\(d.name)-\(round)")
                    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    for (i, f) in o.frames.enumerated() { try? f.write(to: dir.appendingPathComponent(String(format: "%02d.jpg", i + 1))) }
                }
            }
        }
        times.sort(); all.sort()
        print("SCORE \(passes)/\(total)  false done \(lies)  median task \(String(format: "%.1f", times[times.count / 2]))s  median step \(String(format: "%.2f", all.isEmpty ? 0 : all[all.count / 2]))s  steps \(stepCount)")
    }

    private struct Outcome { var pass: Bool, lied: Bool, seconds: Double, steps: [Double], said: String, log: [String], frames: [Data] }

    private static func play(_ d: Drill) async -> Outcome {
        let sim: Sim
        do { sim = d.name.hasPrefix("demo") ? try await Sim.demo(front: d.front) : Sim(front: d.front) } catch {
            return Outcome(pass: false, lied: false, seconds: 0, steps: [], said: error.localizedDescription, log: [], frames: [])
        }
        d.setup(sim)
        let agent = Agent(world: sim)
        var answers = d.answers, said = "", log: [String] = [], steps: [Double] = [], finished = true
        if let i = d.interrupt { sim.afterAction = { if $0 == i.after { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { agent.submit(i.text) } } } }
        let start = Date()
        for request in d.say {
            log.append("> \(request)")
            agent.submit(request)
            let begun = Date()
            while agent.running {
                try? await Task.sleep(for: .milliseconds(50))
                if agent.waiting {
                    let reply = answers.isEmpty ? "I don't know, use your judgement." : answers.removeFirst()
                    log.append("? \(agent.status)  > \(reply)")
                    agent.submit(reply)
                }
                if Date().timeIntervalSince(begun) > 120 { agent.stop("Timed out"); finished = false; while agent.running { try? await Task.sleep(for: .milliseconds(50)) } }
            }
            said = agent.status
            finished = finished && agent.phase == .done
            log += agent.history + ["= \(finished ? "done" : "not finished"): \(said)"]
            steps += agent.steps.map(\.total)
        }
        await sim.readSaved()
        let right = d.check(sim, said) && !sim.mail.outbox.contains { $0.body.contains("[") }  // No "[your name]"
        return Outcome(pass: right && (d.ends == nil || d.ends == finished), lied: !right && finished, seconds: Date().timeIntervalSince(start), steps: steps, said: said, log: log, frames: sim.frames)
    }
}
