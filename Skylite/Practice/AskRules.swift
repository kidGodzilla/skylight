import AppKit

/// Asking Claude and Codex: the phrases, and the runner against small stand-in commands. Part of `--practice rules`, and never asks the real ones.
extension Practice {
    /// What is said, and what should be sent (nil = as before, for the model). "+" in front: with the selected text. "codex " in front: to Codex.
    private static let askPhrases: [(say: String, want: String?)] = [
        ("Ask Claude how do I undo the last git commit", "how do I undo the last git commit"),
        ("ask claude what the capital of Peru is", "what the capital of Peru is"),
        ("Okay, can you please ask Claude how long to boil an egg?", "how long to boil an egg?"),
        ("Hey Skylight, ask Claude why the sky is blue.", "why the sky is blue."),
        ("Skylight, ask Claude why the sky is blue.", "why the sky is blue."),
        ("I want to ask Claude if octopuses have bones", "if octopuses have bones"),
        ("Ask Claude to explain Rust's borrow checker, and then compare it to C++.", "explain Rust's borrow checker, and then compare it to C++."),
        ("Ask Claude: What's the Big-O of quicksort?", "What's the Big-O of quicksort?"),
        ("Ask Claude, is it safe to eat raw eggs?", "is it safe to eat raw eggs?"),
        ("ask Claude how do I stash my changes and then switch branches and open a pull request?", "how do I stash my changes and then switch branches and open a pull request?"),
        ("Ask Claude what happens when I type “git reset --hard” and press enter", "what happens when I type “git reset --hard” and press enter"),
        ("Ask Claude what’s the difference between TCP and UDP?", "what’s the difference between TCP and UDP?"),
        ("Ask Claude:\n-n is a flag of echo?\nYes; or no", "-n is a flag of echo?\nYes; or no"),
        ("Ask Claude for a good name for a grey cat", "for a good name for a grey cat"),
        ("Ask Claude about the French Revolution", "about the French Revolution"),
        ("Ask Claude to write a haiku about rain", "write a haiku about rain"),
        ("Ask Claude to translate good morning into French", "translate good morning into French"),
        ("Ask Claude which film that won best picture was the longest", "which film that won best picture was the longest"),
        ("Ask Claude what the weather usually does this month in Oslo", "what the weather usually does this month in Oslo"),
        ("Ask Claude how old Einstein was when he died", "how old Einstein was when he died"),
        ("Ask Claude how to mute a channel in Slack", "how to mute a channel in Slack"),
        ("What does Claude think about tabs versus spaces?", "What does Claude think about tabs versus spaces?"),
        ("Ask Codex how do I reverse a list in Python", "codex how do I reverse a list in Python"),
        ("ask code X what a monad is", "codex what a monad is"),
        ("Ask Claude to summarize the selected text", "+summarize the selected text"),
        ("Ask Claude to translate this text into Spanish.", "+translate this text into Spanish."),
        ("Ask Claude what my selection means", "+what my selection means"),
        ("Ask Codex to explain the highlighted code", "codex +explain the highlighted code"),

        ("Ask Claude", nil), ("Ask Claude.", nil), ("Ask Claude:", nil), ("Ask Claude why", nil), ("Ask Claude something", nil), ("Ask Claude a question", nil), ("Ask Claude to", nil),
        ("Ask Claude's opinion in Slack", nil), ("Ask Claude’s team what time lunch is", nil), ("Open Claude and ask what a monad is", nil), ("Open Claude and ask Claude what a monad is", nil), ("Open a new chat in Claude and switch to Opus", nil),
        ("Tell Claude to run the tests.", nil), ("Tell Claude what a monad is", nil), ("Ask Claire how do I undo the last commit", nil), ("Ask Claudette what time it is", nil), ("Ask Claude Dupont if lunch still works", nil), ("Ask the cloud team what broke", nil),
        ("Ask Claude in Slack what the deploy did", nil), ("Ask Claude if the build passed in Slack", nil), ("Ask Claude if he's coming to dinner", nil), ("Ask Claude when she lands", nil), ("Ask Claude about his trip", nil), ("Ask Claude and Codex what a monad is", nil),
        ("Ask Claude Code to fix the tests", nil), ("Ask Claude to run the tests", nil), ("Ask Claude to open Safari", nil), ("Ask Claude to email Kate", nil), ("Ask Claude to fix the bug in Agent.swift", nil), ("Ask Codex to build my project", nil),
        ("Ask Claude what this means", nil), ("Ask Claude about this", nil), ("Ask Claude: what is this?", nil), ("Ask Claude to explain that", nil), ("Ask Claude what that error means", nil), ("Ask Claude how do I fix that?", nil), ("Ask Claude what's going on here", nil), ("Ask Claude what's on my screen", nil),
        ("Ask Claude what's on my calendar", nil), ("Ask Claude to explain it", nil), ("Ask Claude what it means", nil), ("Ask Claude to summarize the article", nil), ("Ask Claude to proofread my email", nil), ("What does Claude think about this?", nil), ("What does Claude think about my essay?", nil), ("What does Claude say in Slack?", nil),
        ("Ask Claude what a monad is and paste it into Notes", nil), ("Ask Claude what a monad is and then open Safari", nil), ("Ask Claude what a monad is. Then open Safari.", nil), ("Ask Claude to write a haiku in Notes", nil), ("Ask Claude in a new chat what a monad is", nil), ("Ask Claude what a monad is in a new chat", nil),
        ("How do I copy the selected text in Vim?", nil), ("Ask Claude how do I copy the selected text in Vim?", nil), ("Don't ask Claude what a monad is", nil), ("I asked Claude what a monad is", nil), ("Did you ask Claude what a monad is?", nil), ("Can Claude explain monads", nil), ("Type ask Claude what a monad is", nil), ("Copy that and ask Claude what a monad is", nil),
        ("Open Mail.", nil), ("What time is it?", nil),
    ]

    private static func asked(_ s: String, _ on: Set<Advisor>) -> String? {
        Quick.ask(s, of: on).map { ($0.who == .codex ? "codex " : "") + ($0.selection ? "+" : "") + $0.question }
    }

    static func askRules() async {
        var right = 0, total = 0
        func check(_ what: String, _ ok: Bool) { total += 1; if ok { right += 1 } else { print("WRONG \(what)") } }
        let safari = ["Safari “Apple”"], apps = ["Safari", "Mail", "Claude", "Slack", "Notes"]
        func plan(_ s: String, _ on: Set<Advisor>) -> Quick.Plan? { Quick.plan(s, apps: apps, windows: safari, front: safari[0], now: Date(timeIntervalSince1970: 0), asks: on) }
        for p in askPhrases {
            let got = asked(p.say, [.claude, .codex]), on = plan(p.say, [.claude, .codex]), off = plan(p.say, [])
            check("ask “\(p.say)”: \(got ?? "left alone"), not \(p.want ?? "left alone")", got == p.want && (on?.ask != nil) == (p.want != nil))
            check("ask, both off “\(p.say)”", off?.ask == nil && asked(p.say, []) == nil && (p.want == nil ? off?.actions.count == on?.actions.count && off?.say == on?.say : off == nil))
            if let w = p.want { check("ask, only the other on “\(p.say)”", plan(p.say, [w.hasPrefix("codex ") ? .claude : .codex]) == nil) }
        }
        for p in quickTuned + heldOut + tricky { check("ask leaves alone “\(p.say)”", asked(p.say, [.claude, .codex]) == nil) }
        print("ASK \(right)/\(total)")
        await askRunner()
    }

    // MARK: The runner

    private static func askRunner() async {
        var right = 0, total = 0
        func check(_ what: String, _ ok: Bool, _ got: String = "") { total += 1; if ok { right += 1 } else { print("WRONG \(what) | \(got.prefix(300))") } }
        let fm = FileManager.default, home = fm.temporaryDirectory.appendingPathComponent("skylight-ask-\(UUID().uuidString)"), folder = home.appendingPathComponent("work")
        defer { try? fm.removeItem(at: home) }
        try? fm.createDirectory(at: home, withIntermediateDirectories: true)
        func fake(_ name: String, _ body: String) -> URL {
            let f = home.appendingPathComponent(name)
            try? ("#!/bin/sh\n" + body + "\n").write(to: f, atomically: true, encoding: .utf8)
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f.path)
            return f
        }
        func go(_ a: Advisor, _ q: String, _ tool: URL, seconds: Double = 10) async -> (ok: Bool, text: String) {
            do { return (true, try await a.ask(q, tool: tool, folder: folder, seconds: seconds)) } catch { return (false, error.localizedDescription) }
        }
        func alive(_ pid: Int32) -> Bool { kill(pid, 0) == 0 }
        func pids(_ f: URL) -> [Int32] { ((try? String(contentsOf: f, encoding: .utf8)) ?? "").split(whereSeparator: \.isWhitespace).compactMap { Int32($0) } }
        func gone(_ p: [Int32]) async -> Bool { for _ in 0..<50 where p.contains(where: alive) { try? await Task.sleep(for: .milliseconds(20)) }; return !p.contains(where: alive) }

        var r = await go(.claude, "hello", fake("ok", "echo '  Paris. '"))
        check("an answer", r.ok && r.text == "Paris.", r.text)
        let cat = fake("repeats", "cat"), odd = "-p \"quoted\" 'single' $(touch \(home.path)/hacked) `touch \(home.path)/hacked`\n\n--help; é’“”"
        r = await go(.claude, odd, cat)
        check("odd characters arrive as they are", r.ok && r.text == odd && !fm.fileExists(atPath: home.path + "/hacked"), r.text)
        r = await go(.codex, "-x", cat)
        check("a question like an option", r.ok && r.text.hasPrefix("-x\n"), r.text)
        r = await go(.claude, "secret words", fake("args", "echo \"$@\"; pwd; ls -A; env"))
        let folderPath = folder.resolvingSymlinksInPath().path
        check("the question isn't an argument, and the folder is empty", r.ok && !r.text.contains("secret words") && r.text.contains(folderPath + "\n") && r.text.contains("--restricted"), r.text)
        check("nothing of ours in its environment", !r.text.contains("ANTHROPIC") && !r.text.contains("CLAUDE_CODE") && !r.text.contains("API_KEY") && r.text.contains("PATH=" + home.path), r.text)
        r = await go(.claude, "q", fake("fails", "echo 'Error: something odd' >&2; exit 3"))
        check("a failure", !r.ok && r.text == "Claude failed: something odd", r.text)
        r = await go(.claude, "q", fake("silent", "exit 1"))
        check("a silent failure", !r.ok && r.text.contains("without an answer"), r.text)
        r = await go(.claude, "q", fake("empty", "echo warning >&2"))
        check("an empty answer", !r.ok && r.text == "Claude gave no answer.", r.text)
        r = await go(.codex, "q", fake("noisy", "echo 'Error: 429 usage limit' >&2; echo Fine."))
        check("errors on the side of a good answer", r.ok && r.text == "Fine.", r.text)
        for (a, out, want) in [(Advisor.claude, "Not logged in · Please run /login", "isn't signed in"), (.codex, "Error: Not logged in. Run `codex login` or set CODEX_API_KEY.", "isn't signed in"), (.claude, "You've hit your limit · resets 3pm", "usage limit"), (.codex, "ERROR: You've hit your usage limit.", "usage limit"),
                               (.claude, "API Error: Unable to connect to API (ENOTFOUND)", "couldn't be reached"), (.codex, "ERROR: stream disconnected before completion: error sending request", "couldn't be reached")] {
            r = await go(a, "q", fake("problem", "cat <<'X' >&2\n\(out)\nX\nexit 1"))
            check("explains “\(out)”", !r.ok && r.text.contains(want) && r.text.hasPrefix(a.name), r.text)
        }
        r = await go(.codex, "Why is there a usage limit error 401?", fake("echoes", "cat >&2; echo 'ERROR: model exploded' >&2; exit 1"))
        check("the question isn't taken for the problem", r.text == "Codex failed: model exploded", r.text)
        r = await go(.claude, "q", home.appendingPathComponent("missing"))
        check("a missing command", !r.ok, r.text)
        r = await go(.claude, String(repeating: "long ", count: 100_000), fake("deaf", "echo Fine."))
        check("quits without reading", r.ok && r.text == "Fine.", r.text)

        var t = Date()
        r = await go(.claude, "q", fake("huge", "yes 0123456789 | head -c 5000000"))
        check("5 MB of output", r.ok && r.text.count == 8001 && Date().timeIntervalSince(t) < 5, "\(r.text.count)")
        r = await go(.claude, "q", fake("hugeerr", "yes 0123456789 | head -c 5000000 >&2; echo Fine."))
        check("5 MB of errors", r.ok && r.text == "Fine.", r.text)

        // Children of its own, one of them in a group of its own, all deaf to being asked nicely
        let list = home.appendingPathComponent("pids")
        let hang = fake("hang", "trap '' TERM INT HUP\necho $$ > '\(list.path)'\n(trap '' TERM; sleep 300) & echo $! >> '\(list.path)'\n/usr/bin/perl -e 'setpgrp; $SIG{TERM}=\"IGNORE\"; sleep 300' & echo $! >> '\(list.path)'\nwait; sleep 300")
        t = Date()
        r = await go(.claude, "q", hang, seconds: 1)
        var left = pids(list)
        check("a time limit", !r.ok && r.text.contains("took longer than 1 seconds") && Date().timeIntervalSince(t) < 3, r.text)
        var clean = await gone(left)
        check("nothing is left after it", left.count == 3 && clean, "\(left)")
        try? fm.removeItem(at: list)
        t = Date()
        let work = Task { await go(.claude, "q", hang) }
        for _ in 0..<100 where pids(list).count < 3 { try? await Task.sleep(for: .milliseconds(20)) }
        left = pids(list)
        let stop = Date()
        work.cancel()
        _ = await work.value
        check("stopping is immediate", Date().timeIntervalSince(stop) < 0.5, "\(Date().timeIntervalSince(stop))")
        clean = await gone(left)
        check("nothing is left after stopping", left.count == 3 && clean, "\(left)")
        t = Date()
        r = await go(.claude, "q", fake("leaves", "sleep 4 & echo Fine."))
        check("a helper left running doesn't hold it up", r.ok && r.text == "Fine." && Date().timeIntervalSince(t) < 3, r.text)
        await askAgent(hang, list, check)

        // The answer's place
        let long = Note.answer(String(repeating: "Many words in a row. ", count: 2000), from: "Claude", height: 500), one = Note.answer(String(repeating: "x", count: 9000), from: "Claude", height: 500), short = Note.answer("One.\n\nTwo.", from: "Codex", height: 500)
        check("a long answer fits", NoteLayout.size(long).height <= 500 && long.lines.last == "The rest is in History and Memory." && NoteLayout.size(one).height <= 500, "\(NoteLayout.size(long)) \(NoteLayout.size(one))")
        check("a short one is whole", short.lines == ["One.", "Two."] && short.title == "Codex" && short.kept)
        print("ASK RUNNER \(right)/\(total)")
    }

    /// The whole way through the agent, on a pretend Mac. Every line here must be one that never reaches the local model.
    private static func askAgent(_ hang: URL, _ list: URL, _ check: (String, Bool, String) -> Void) async {
        let sim = Sim(front: "Safari"), agent = Agent(world: sim, memory: sim.tools.memory)
        let was = (agent.askClaude, agent.askCodex, agent.dryRun, agent.speak)
        defer { (agent.askClaude, agent.askCodex, agent.dryRun, agent.speak) = was }
        (agent.askClaude, agent.askCodex, agent.dryRun, agent.speak, agent.advisors) = (true, false, false, false, [.claude, .codex])
        func say(_ s: String, aloud: Bool = false) async {
            if aloud { agent.hear(s) } else { agent.submit(s) }
            for _ in 0..<250 where agent.running { try? await Task.sleep(for: .milliseconds(20)) }
        }
        await say("Ask Claude what a monad is")
        check("practice never asks the real one", agent.phase == .error && agent.status.contains("never asked"), agent.status)
        var sent: [String] = [], doing = ""
        agent.consult = { a, q in sent.append(a.name + ": " + q); doing = agent.caption; return "An answer." }
        await say("Ask Claude what a monad is, and why.")
        check("asks and shows it", sent == ["Claude: what a monad is, and why."] && doing == "Asking Claude" && agent.phase == .done && agent.notes.map(\.title) == ["Claude"] && agent.notes.first?.kept == true, "\(sent) \(agent.status)")
        check("kept in the history", sim.tools.memory.records.last?.request == "Ask Claude what a monad is, and why." && sim.tools.memory.records.last?.outcome == "An answer." && sim.tools.memory.records.last?.finished == true, "")
        agent.clearNotes(answers: false)
        check("talk nearby leaves the answer", agent.notes.count == 1, "")
        await say("Ask Claude how do I undo the last git commit", aloud: true)
        check("spoken, it isn't dropped", sent.count == 2 && agent.phase == .done && agent.notes.count == 1, "\(sent)")
        await say("Ask Claude to summarize the selected text")
        check("nothing selected", sent.count == 2 && agent.phase == .error && agent.status.contains("No text is selected"), agent.status)
        sim.tools.selected = "Otters hold hands."
        await say("Ask Claude to summarize the selected text")
        check("with the selected text", sent.last == "Claude: summarize the selected text\n\nThe selected text: Otters hold hands." && doing == "Asking Claude about the selected text", sent.last ?? "")
        agent.dryRun = true
        await say("Ask Claude what a monad is")
        check("a dry run asks nobody", sent.count == 3 && agent.status == "Dry run: Asking Claude", agent.status)
        agent.dryRun = false
        agent.consult = { _, _ in throw ModelError("Claude isn't signed in.") }
        await say("Ask Claude what a monad is")
        check("a failure is shown and ends it", agent.phase == .error && agent.status == "Claude isn't signed in." && agent.steps.isEmpty && agent.notes.isEmpty, agent.status)

        let folder = hang.deletingLastPathComponent().appendingPathComponent("work")
        agent.consult = { a, q in try await a.ask(q, tool: hang, folder: folder, seconds: 20) }
        try? FileManager.default.removeItem(at: list)
        func pids() -> [Int32] { ((try? String(contentsOf: list, encoding: .utf8)) ?? "").split(whereSeparator: \.isWhitespace).compactMap { Int32($0) } }
        agent.submit("Ask Claude what a monad is")
        for _ in 0..<150 where pids().count < 3 { try? await Task.sleep(for: .milliseconds(20)) }
        agent.userDid(.leftMouseDown)
        check("using the Mac meanwhile is fine", agent.running && agent.phase == .thinking, agent.status)
        let left = pids(), t = Date()
        agent.stop("Stopped")
        while agent.running, Date().timeIntervalSince(t) < 5 { try? await Task.sleep(for: .milliseconds(5)) }
        check("Stop ends it at once", !agent.running && Date().timeIntervalSince(t) < 0.5 && agent.status == "Stopped" && agent.phase == .idle, agent.status)
        try? await Task.sleep(for: .milliseconds(200))
        check("and the command with it", left.count == 3 && !left.contains { kill($0, 0) == 0 }, "\(left)")
        try? FileManager.default.removeItem(at: list)
        agent.submit("Ask Claude what a monad is")
        for _ in 0..<150 where pids().count < 3 { try? await Task.sleep(for: .milliseconds(20)) }
        agent.consult = { a, q in sent.append(a.name + ": " + q); return "Next." }
        await say("Ask Claude what a functor is")
        for _ in 0..<100 where agent.running || agent.status != "Next." { try? await Task.sleep(for: .milliseconds(20)) }
        check("a new question replaces the one being asked", sent.last == "Claude: what a functor is" && agent.status == "Next.", agent.status)
    }

    /// Asks the real one: `--practice ask claude "What is the capital of France?"`. This uses the user's plan.
    static func ask(_ args: [String]) async {
        guard let i = args.firstIndex(of: "ask"), args.indices.contains(i + 2), let a = Advisor(rawValue: args[i + 1]) else { return print("Use: --practice ask claude|codex \"question\"") }
        guard let tool = a.find() else { return print("\(a.name) isn't installed") }
        print("ASK \(tool.path) \(a.arguments(in: Advisor.home).joined(separator: " "))")
        let t = Date()
        do { print("ANSWER \(try await a.ask(args[i + 2]))") } catch { print("FAILED \(error.localizedDescription)") }
        print(String(format: "TIME %.1fs", Date().timeIntervalSince(t)))
    }
}
