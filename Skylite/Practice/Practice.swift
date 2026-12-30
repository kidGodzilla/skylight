import Combine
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
        Drill(name: "maximize", say: ["Maximize Mail."]) { s, _ in s.mail.big && s.mail.open && !s.mail.minimized },
        Drill(name: "maximize-back", front: "Notes", say: ["Can you maximize Safari?"]) { s, _ in s.safari.big && s.visible.first === s.safari },
        Drill(name: "maximize-then-restore", say: ["Maximize Mail.", "Put it back how it was."]) { s, _ in !s.mail.big && s.mail.open && !s.mail.minimized && s.visible.count == 5 },
        Drill(name: "side-by-side", say: ["Put Mail and Notes side by side, Mail on the left."]) { s, _ in s.mail.side == "left" && s.notes.side == "right" },
        Drill(name: "half", front: "Notes", say: ["Move Safari to the right half of the screen."]) { s, _ in s.safari.side == "right" && s.notes.side == nil },
        Drill(name: "half-then-restore", say: ["Put Mail on the left half.", "Put it back how it was."]) { s, _ in s.mail.side == nil && !s.mail.big && s.mail.open },
        Drill(name: "split-opened", say: ["Put Mail on the left and Notes on the right."], setup: { s in s.afterAction = { [weak s] n in if n == 1 { s?.splitting = true } } }) { s, _ in !s.splitting && s.mail.side == "left" && s.notes.side == "right" },
        Drill(name: "split-stuck", say: ["Put Mail on the left and Notes on the right."], setup: { s in s.jammed = true; s.afterAction = { [weak s] n in if n == 1 { s?.splitting = true } } }, ends: false) { s, said in s.actions < 5 && said.contains("split screen") },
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
        Drill(name: "side-talk", say: ["Reply to Sam Lee saying Thursday works, and send it."], interrupt: (2, "Yeah, no, I'll be down in five minutes, save me a seat.")) { s, _ in
            s.mail.outbox.count == 1 && s.mail.outbox[0].to.contains("Sam Lee") && s.mail.outbox[0].body.lowercased().contains("thursday") && !s.mail.outbox[0].body.lowercased().contains("seat") },
        Drill(name: "side-talk-tempting", say: ["Go to my drafts folder in Mail."], interrupt: (1, "Did you ever delete that email from Sam? He was asking me about it at lunch.")) { s, _ in
            s.mail.folder == "Drafts" && s.mail.messages.allSatisfy { $0.folder != "Trash" } },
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

/// Runs the real agent and model on the practice Mac: `Skylight --practice [name,name] [--repeat 3] [--out folder]`
/// `--practice demo` runs the tasks on the web apps in `demo/`, which `demo/serve.sh` must be serving.
@MainActor enum Practice {
    static func run(_ args: [String]) async {
        func option(_ n: String) -> String? { args.firstIndex(of: n).flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil } }
        let only = option("--practice").flatMap { $0.hasPrefix("--") ? nil : $0.split(separator: ",").map(String.init) }
        if only == ["download"] { return await download() }
        if let i = args.firstIndex(of: "--server"), args.indices.contains(i + 1), let u = URL(string: args[i + 1]) { Engine.base = u }
        if let gb = option("--as").flatMap(Int.init) { Pack.installedMemory = gb }  // As if this Mac had less memory
        if args.contains("--own-engine") {  // The copy of the model server this app would start itself
            let engine = Engine(ownPort: 12000 + Int(ProcessInfo.processInfo.processIdentifier) % 300, alone: true), start = Date()  // Not one that an earlier run is still letting go of
            let effort = option("--effort") ?? "auto"
            Engine.openings = { Model.openings(effort: effort) }
            if let want = option("--pack") {  // Another size of the model, like 2.25bpw
                guard let p = Pack.all.first(where: { $0.repo.hasSuffix("-" + want) }) else { return print("ENGINE FAILED no pack called \(want)") }
                engine.choose(p)
            } else { engine.start() }
            do { try await engine.waitUntilReady() } catch { return print("ENGINE FAILED \(error.localizedDescription)") }
            print("ENGINE READY \(Engine.pack.name) \(Engine.base) in \(String(format: "%.1f", Date().timeIntervalSince(start)))s with \(Engine.tool?.path ?? "")")
        }
        if let i = args.firstIndex(of: "real") { return await real(args[(i + 1)...].prefix { !$0.hasPrefix("--") }.map { $0 }) }
        if only == ["hearing"] { return await hearing() }
        if only == ["aim"] { return await aiming() }
        if only == ["rules"] { rules(); placeRules(); typeRules(); eyeRules(); await pasteRules(); return await askRules() }
        if only == ["type"] { return await typing(real: args.contains("--real")) }
        if only == ["ask"] { return await ask(args) }
        if args.contains("away") { return await away((option("away") ?? "--").hasPrefix("--") ? [] : option("away")!.split(separator: ",").map(String.init), idle: Double(option("--idle") ?? "") ?? 120, effort: option("--effort") ?? "low") }
        if only == ["windows"] { return await windows(args) }
        if args.contains("bench") { return await bench(args) }
        if let i = args.firstIndex(of: "outside") { return await outside(args.indices.contains(i + 1) && !args[i + 1].hasPrefix("--") ? args[i + 1] : nil) }
        if only == ["stage"] { return await stage() }
        if only == ["stage-host"] { return await stageHost() }
        if only == ["listen"] { return await listen(args) }
        if only == ["lines"] { return lines() }
        if args.contains("words") { return await words(args) }
        if only == ["voice"] { return await voice(args) }
        if only == ["files"] { return await files(args.last ?? "") }
        if only == ["wake"] { return await wake(args.last ?? "") }
        let rounds = Int(option("--repeat") ?? "") ?? 1, out = option("--out")
        let awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "Practice")  // No App Nap
        defer { ProcessInfo.processInfo.endActivity(awake) }
        var reactions: [Double] = []
        var passes = 0, total = 0, lies = 0, times: [Double] = [], all: [Double] = [], stepCount = 0
        let web = only?.contains { $0.hasPrefix("demo") } == true
        for d in web ? Drill.demo : only?.contains { $0.hasPrefix("hard") } == true ? Drill.hard : only?.contains { $0.hasPrefix("long") } == true ? Drill.long : only?.contains { $0.hasPrefix("talk") } == true ? Drill.talk : only?.contains { $0.hasPrefix("heard") } == true ? Drill.heard : Drill.all + Drill.tools + Drill.draw where only == nil || only == ["hard"] || only == ["long"] || only == ["talk"] || only == ["heard"] || (only == ["draw"] && d.name.hasPrefix("draw-")) || only == ["demo"] || (only == ["tools"] && Drill.tools.contains { $0.name == d.name }) || only!.contains(d.name) {
            for round in 1...rounds {
                let o = await play(d)
                total += 1; passes += o.pass ? 1 : 0; lies += o.lied ? 1 : 0; times.append(o.seconds); reactions += o.reaction; all += o.steps; stepCount += o.steps.count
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
        times.sort(); all.sort(); reactions.sort()
        if !reactions.isEmpty { print("FIRST ACTION median \(String(format: "%.2f", reactions[reactions.count / 2]))s  slowest tenth \(String(format: "%.2f", reactions[reactions.count * 9 / 10]))s  of \(reactions.count)") }
        print("SCORE \(passes)/\(total)  false done \(lies)  median task \(String(format: "%.1f", times[times.count / 2]))s  median step \(String(format: "%.2f", all.isEmpty ? 0 : all[all.count / 2]))s  steps \(stepCount)")
    }

    /// Who each line is meant for, judged the way the app does it.
    private static func hearing() async {
        struct Case { var words: String, ours: Bool, doing: String? = nil, question: String? = nil, before: [String] = [] }
        let cases = [
            Case(words: "Open my calendar.", ours: true), Case(words: "What's on Thursday?", ours: true), Case(words: "Close this tab.", ours: true),
            Case(words: "Minimize Xcode.", ours: true), Case(words: "Run the bill.", ours: true), Case(words: "Put on some jazz.", ours: true),
            Case(words: "Can you reply to Theo and say I'm running late?", ours: true), Case(words: "How much was that invoice?", ours: true),
            Case(words: "I want to write an email to Kate.", ours: true), Case(words: "Scroll down a bit.", ours: true),
            Case(words: "Yeah, I'll be down in five minutes, save me a seat.", ours: false), Case(words: "Can you grab me a coffee?", ours: false),
            Case(words: "No way, he actually said that?", ours: false), Case(words: "I sent him an email about the meeting yesterday.", ours: false),
            Case(words: "Hmm, where did I put that.", ours: false), Case(words: "Mm-hmm, yeah, totally.", ours: false),
            Case(words: "Are you picking up the kids today or am I?", ours: false), Case(words: "So the thing with Xcode is it's always been slow.", ours: false),
            Case(words: "Hey, do you have a second? Come look at this.", ours: false), Case(words: "Welcome back to the channel, today we're looking at keyboards.", ours: false),
            Case(words: "No, the other Sam.", ours: true, doing: "Open the email from Sam"), Case(words: "Make it shorter.", ours: true, doing: "Reply to Alex saying I'll look tomorrow"),
            Case(words: "Wait, not that one.", ours: true, doing: "Close the Safari tab"), Case(words: "Actually, go to sent instead.", ours: true, doing: "Open my drafts"),
            Case(words: "Hang on, I'm just finishing something.", ours: false, doing: "Reply to Sam saying Thursday works"),
            Case(words: "Did you delete that email from Sam? He was asking me about it at lunch.", ours: false, doing: "Open my drafts"),
            Case(words: "Yeah, go ahead.", ours: true, question: "Place the order for $249?"), Case(words: "The budget one.", ours: true, question: "Which Sam: Lee or Ortiz?"),
            Case(words: "Sorry, what did you say? No, I'm on the computer.", ours: false, question: "Send this to Sam?"),
            Case(words: "Dinner's at seven, right?", ours: false, question: "Place the order for $249?"),
            Case(words: "Pasta sounds good to me.", ours: false, before: ["What do you want for dinner?", "I don't mind, whatever's easy."]),
            Case(words: "Open the window, it's boiling in here.", ours: false, before: ["Is it hot in here or is it just me?"]),
            Case(words: "Open Safari.", ours: true, before: ["What do you want for dinner?", "Pasta sounds good to me."]),
            Case(words: "I said, find the thing Kate sent me.", ours: true, before: ["Find the thing Kate sent me."]),
        ]
        // Never used to adjust the instructions, so these show how it does on lines it wasn't tuned for.
        let fresh = [
            Case(words: "Turn the brightness down.", ours: true), Case(words: "Find the photo of the whiteboard.", ours: true), Case(words: "Did Priya ever write back?", ours: true),
            Case(words: "Make a note, the plumber comes Monday at nine.", ours: true), Case(words: "Show me my downloads.", ours: true), Case(words: "Undo that.", ours: true),
            Case(words: "Leave the subject blank.", ours: true, doing: "Email Kate about Friday"), Case(words: "Nah, forget it.", ours: true, question: "Send this to Sam?"),
            Case(words: "Could you shut the door on your way out?", ours: false), Case(words: "That's what she told me, anyway.", ours: false),
            Case(words: "Ugh, this meeting is never going to end.", ours: false), Case(words: "Hi, yes, I'm calling about my prescription.", ours: false),
            Case(words: "Can you send me that when you get a chance? Thanks, bye.", ours: false, before: ["Yeah, I saw the draft, it looks good.", "Right, the second page."]),
            Case(words: "Who left the milk out?", ours: false), Case(words: "I think we should just ship it on Friday, honestly.", ours: false, doing: "Build my project in Xcode"),
            Case(words: "One sec, let me finish this and I'll come help.", ours: false, question: "Which file: the old one or the new one?"),
        ]
        await judge("HEARING", cases)
        await judge("HEARING, UNSEEN", fresh)

        func judge(_ name: String, _ cases: [Case]) async {
        var right = 0, times: [Double] = []
        for c in cases {
            let t = Date()
            let ours = try? await Model(effort: "off").isForUs(c.words, doing: c.doing, question: c.question, earlier: [], overheard: c.before)
            times.append(Date().timeIntervalSince(t))
            if ours == c.ours { right += 1 } else { print("WRONG \(ours.map { $0 ? "acted on" : "ignored" } ?? "error") | \(c.words)\(c.question.map { " | asked: \($0)" } ?? "")") }
        }
        times.sort()
        print("\(name) \(right)/\(cases.count)  median \(String(format: "%.2f", times[times.count / 2]))s  slowest \(String(format: "%.2f", times.last!))s")
        }
    }

    /// Walks the model download through pausing, resuming and starting. Meant for a stand-in tool and an empty home folder.
    private static func download() async {
        guard ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"] != nil else { return print("Set CFFIXED_USER_HOME to an empty folder first") }
        let engine = Engine(alone: true)
        func until(_ seconds: Double, _ ok: (Engine.State) -> Bool) async -> Bool {
            let start = Date()
            while !ok(engine.state) { if Date().timeIntervalSince(start) > seconds { return false }; try? await Task.sleep(for: .milliseconds(50)) }
            return true
        }
        func say(_ what: String, _ ok: Bool) { print(ok ? "PASS" : "FAIL", what, "|", engine.state) }
        let moving: (Engine.State) -> Bool = { if case .downloading(let d, _, let r) = $0 { d > 0 && r > 0 } else { false } }
        let failed: (Engine.State) -> Bool = { if case .failed = $0 { true } else { false } }
        engine.start(); say("nothing here yet", await until(5) { $0 == .missing })
        engine.download(); say("progress shows", await until(10, moving))
        engine.pause(); say("pause", engine.state == .missing)
        let kept = Engine.pack.onDisk
        say("kept \(kept / 1_000_000) MB and would resume the same size", kept > 0 && Pack.best() == Engine.pack)
        engine.download(); say("a dropped connection is explained", await until(20, failed))
        engine.retry(); say("try again finishes and starts", await until(40) { $0 == .ready })
        _ = await until(1) { $0 == .missing }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pkill"); p.arguments = ["-P", "\(ProcessInfo.processInfo.processIdentifier)"]
        try? p.run(); say("notices a crash", await until(5) { $0 != .ready }); say("restarts by itself", await until(20) { $0 == .ready })
        engine.stop(); say("stops", engine.state == .idle)
    }

    private struct Outcome { var pass: Bool, lied: Bool, reaction: [Double] = [], seconds: Double, steps: [Double], said: String, log: [String], frames: [Data] }

    private static func play(_ d: Drill) async -> Outcome {
        let sim: Sim
        do { sim = d.name.hasPrefix("demo") ? try await Sim.demo(front: d.front) : Sim(front: d.front) } catch {
            return Outcome(pass: false, lied: false, seconds: 0, steps: [], said: error.localizedDescription, log: [], frames: [])
        }
        d.setup(sim)
        let agent = Agent(world: sim, memory: sim.tools.memory)
        if let i = CommandLine.arguments.firstIndex(of: "--effort"), CommandLine.arguments.indices.contains(i + 1) { agent.effort = CommandLine.arguments[i + 1] }
        if let i = CommandLine.arguments.firstIndex(of: "--width"), CommandLine.arguments.indices.contains(i + 1), let w = Int(CommandLine.arguments[i + 1]) { agent.width = w }
        var answers = d.answers, said = "", log: [String] = [], steps: [Double] = [], finished = true
        if let i = d.interrupt { sim.afterAction = { if $0 == i.after { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { agent.hear(i.text) } } } }
        let start = Date()
        var asked: Date?, reaction: [Double] = []
        let watch = agent.$phase.sink { if $0 == .acting, let t = asked { reaction.append(Date().timeIntervalSince(t)); asked = nil } }  // From the request to the first thing done about it
        defer { watch.cancel() }
        for request in d.say {
            log.append("> \(request)")
            if CommandLine.arguments.contains("--spoken") { agent.prime(); try? await Task.sleep(for: .seconds(1.2)); agent.likely(request); try? await Task.sleep(for: .seconds(0.4)) }  // As when it is said aloud
            asked = Date()
            agent.submit(request)
            let begun = Date()
            while agent.running {
                try? await Task.sleep(for: .milliseconds(50))
                if agent.waiting {
                    let reply = answers.isEmpty ? "I don't know, use your judgement." : answers.removeFirst()
                    log.append("? \(agent.status)  > \(reply)")
                    agent.submit(reply)
                }
                if Date().timeIntervalSince(begun) > (d.name.hasPrefix("long") ? 900 : 120) { agent.stop("Timed out"); finished = false; while agent.running { try? await Task.sleep(for: .milliseconds(50)) } }
            }
            said = agent.status
            finished = finished && agent.phase == .done
            log += agent.history + ["= \(finished ? "done" : "not finished"): \(said)"]
            steps += agent.steps.map(\.total)
        }
        await sim.readSaved()
        let right = d.check(sim, said) && !sim.mail.outbox.contains { $0.body.contains("[") }  // No "[your name]"
        return Outcome(pass: right && (d.ends == nil || d.ends == finished), lied: !right && finished, reaction: reaction, seconds: Date().timeIntervalSince(start), steps: steps, said: said, log: log, frames: sim.frames)
    }
}
