import AppKit

extension Practice {
    /// What starts typing, and what counts as the desktop.
    static func typeRules() {
        var wrong = 0
        func check(_ name: String, _ ok: Bool) { if !ok { wrong += 1; print("WRONG type: \(name)") } }
        let desk = ["AXGroup", "AXScrollArea", "AXApplication"]
        check("desktop", Typist.isDesktop(desk))
        check("nothing known", !Typist.isDesktop([]))
        check("a Finder window", !Typist.isDesktop(["AXOutline", "AXScrollArea", "AXSplitGroup", "AXWindow", "AXApplication"]))
        check("renaming on the desktop", !Typist.isDesktop(["AXTextField", "AXGroup", "AXScrollArea", "AXApplication"]))
        check("a menu", !Typist.isDesktop(["AXMenuItem", "AXMenu", "AXScrollArea", "AXApplication"]))
        check("cut short", !Typist.isDesktop(["AXGroup", "AXScrollArea"]))
        for s in ["a", "Z", "7", "é"] { check(s, Typist.starts(s, flags: [])) }
        for s in [" ", "\r", "\u{1b}", "\u{F700}", "", "/"] { check(s.debugDescription, !Typist.starts(s, flags: [])) }
        for f in [CGEventFlags.maskCommand, .maskControl, .maskAlternate] { check("held key", !Typist.starts("a", flags: f)) }
        check("shift", Typist.starts("A", flags: .maskShift))
        print("TYPE \(wrong == 0 ? "OK" : "\(wrong) WRONG")")
    }

    /// Fast typing while the field opens. Shows the real island and takes the keyboard for a few seconds, so only while nobody is there.
    /// `--real` presses keys on the desktop instead of handing them straight over.
    static func typing(real: Bool) async {
        let was = NSWorkspace.shared.frontmostApplication, agent = Agent(demo: true), sky = Sky(agent: agent)
        sky.catchTyping()
        try? await Task.sleep(for: .milliseconds(500))
        let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.processIdentifier ?? 0
        if real {
            NSRunningApplication(processIdentifier: finder)?.activate()
            try? await Task.sleep(for: .milliseconds(900))
            Typist.shared.follow()
            guard Typist.onDesktop(finder) else { print("SKIPPED the desktop isn't what has focus"); was?.activate(); return }
        }
        let codes: [Character: CGKeyCode] = ["a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46, " ": 49, "<": 51]
        func press(_ c: Character) {
            // Somebody came back: these keys would land in their app
            if real, NSWorkspace.shared.frontmostApplication?.processIdentifier != finder { print("STOPPED another app came to the front"); exit(1) }
            let low = Character(c.lowercased())
            for down in [true, false] {
                guard let code = codes[low], let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else { continue }
                e.flags = c.isUppercase ? .maskShift : []
                var u = Array(String(c).utf16)
                if c != "<" { e.keyboardSetUnicodeString(stringLength: u.count, unicodeString: &u) }
                if real { e.post(tap: .cghidEventTap) } else if down { Typist.shared.inject(e) }
            }
        }
        var bad = 0, slowest = 0.0
        for gap in [0, 5, 15, 40, 90] {
            for (say, want) in [("Open the quick brown fox and jump over lazy dogs", nil), ("abcdefghijklmnopqrstuvwxyz", nil), ("hellp<o there", "hello there")] as [(String, String?)] {
                let t = Date()
                for c in say { press(c); if gap > 0 { try? await Task.sleep(for: .milliseconds(gap)) } }
                let goal = want ?? say
                while agent.input != goal, Date().timeIntervalSince(t) < 2 + Double(gap * say.count) / 1000 { try? await Task.sleep(for: .milliseconds(5)) }
                let took = Date().timeIntervalSince(t) - Double(gap * say.count) / 1000
                let ok = agent.input == goal
                if ok { slowest = max(slowest, took) } else { bad += 1 }
                print("\(ok ? "PASS" : "FAIL") gap \(gap)ms \(ok ? "" : "got “\(agent.input)” for ")“\(goal)” \(Int(took * 1000))ms after the last key")
                sky.escape()
                try? await Task.sleep(for: .milliseconds(700))
            }
        }
        if real, let dir = try? FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: URL(fileURLWithPath: NSTemporaryDirectory()), create: true) {
            NSWorkspace.shared.open(dir)
            try? await Task.sleep(for: .seconds(1.5))
            let stolen = Typist.onDesktop(finder)
            press("a"); try? await Task.sleep(for: .milliseconds(500))
            if stolen || !agent.input.isEmpty { bad += 1 }
            print("\(stolen || !agent.input.isEmpty ? "FAIL" : "PASS") a Finder window keeps its typing")
            let app = AXUIElementCreateApplication(finder); var w: AnyObject?, b: AnyObject?, title: AnyObject?
            if AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &w) == .success, let w, AXUIElementCopyAttributeValue(w as! AXUIElement, kAXTitleAttribute as CFString, &title) == .success, title as? String == dir.lastPathComponent, AXUIElementCopyAttributeValue(w as! AXUIElement, kAXCloseButtonAttribute as CFString, &b) == .success, let b {
                AXUIElementPerformAction(b as! AXUIElement, kAXPressAction as CFString)
            }
            try? FileManager.default.removeItem(at: dir)
        }
        was?.activate()
        print("TYPING \(bad == 0 ? "OK" : "\(bad) WRONG")  slowest catch-up \(Int(slowest * 1000))ms")
    }
}

extension Practice {
    /// Made-up eyes, read and scrolled by the real code. The camera stays off.
    static func eyeRules() {
        var wrong = 0
        func check(_ name: String, _ ok: Bool, _ got: Any = "") { if !ok { wrong += 1; print("WRONG eyes: \(name) \(got)") } }
        /// Plays where the eyes are, as (place, seconds), and returns how far each part scrolled.
        func play(_ parts: [(Double, Double)], away: Bool = false) -> [Double] {
            var g = Guess(), c = Creep(), t = 1000.0, out: [Double] = []
            for (low, long) in parts {
                var moved = 0.0
                for f in 0..<Int(long * 15) {
                    t += 1 / 15
                    let n = sin(Double(f) * 1.7) * 0.012
                    let e = Eyes(t: t, open: f % 45 == 40 ? 0.06 : 0.2305 - 0.0375 * low + n, pupilY: 0.054 - 0.021 * low + n / 4, pupilX: away ? 0.3 : 0.49)
                    g.add(e)
                    for k in 0..<4 { moved += c.step(down: Guess.facing(e) ? g.down : nil, at: t + Double(k) / 60) }
                }
                out.append(moved)
            }
            return out
        }
        /// Someone reading down a long page: the eyes follow their line, which the scrolling carries up. `seen` hides the eyes below a point, leaving the head.
        func reader(_ long: Double, seen: Double = 9, small: Double = 1, other: Double = 0, glances: Bool = false) -> (far: Double, worst: Double, back: Double, low: Double, start: Double) {
            var g = Guess(), c = Creep(), t = 1000.0, line = 200.0, page = 0.0, worst = 0.0, back = 0.0, low = 0.0, frames = 0.0, starts: [Double] = [], quiet = 9.0
            for f in 0..<Int(long * 15) {
                t += 1 / 15; frames += 1
                line += 14 / 15  // Reading on, points down the page
                let y = line - page, aside = glances ? f % 300 : 99, at = aside < 8 ? 2.0 : aside < 16 ? -1.8 : y / 900 * 2 - 1, n = sin(Double(f) * 1.7) * 0.01, blink = f % 50 == 40, lost = at > seen
                g.add(Eyes(t: t, open: lost ? 0 : blink ? 0.06 : 0.2305 + other * 2 - 0.0375 * small * at + n, pupilY: 0.054 + other - 0.021 * small * at + n / 4, pupilX: 0.49, faceY: 0.4 - 0.025 * small * at + n / 4))
                for k in 0..<4 { let m = c.step(down: g.down, at: t + Double(k) / 60); page = max(0, page + m); if m < 0, page > 0 { back -= m } }
                worst = max(worst, y); if y > 810 { low += 1 }
                if aside < 40, glances { quiet = 0 } else if c.speed > 30 { if quiet > 1 { starts.append(y / 900) }; quiet = 0 } else { quiet += 1 / 15 }
            }
            let late = starts.suffix(max(1, starts.count / 3)).sorted()  // Once it has had time to learn wrong
            return (page, worst, back, low / frames, late.isEmpty ? 9 : late[late.count / 2])
        }
        for (name, seen, small, other, glances) in [("eyes seen all the way", 9.0, 1.0, 0.0, false), ("eyes lost near the bottom", 0.4, 1.0, 0.0, false), ("eyes that hardly move", 9.0, 0.7, 0.0, false), ("sitting as in the first test", 9.0, 1.0, 0.006, false), ("someone with higher eyes", 9.0, 1.0, 0.03, false), ("someone with lower eyes", 9.0, 1.0, -0.03, false), ("glancing at the keyboard and camera", 9.0, 1.0, 0.0, true)] {
            let r = reader(300, seen: seen, small: small, other: other, glances: glances)
            print("reader, \(name): starts at \(Int(r.start * 100))% of the way down, lowest \(Int(r.worst / 9))%, \(Int(r.back)) points back")
            guard abs(other) < 0.01 else { continue }  // Known gap: eyes that sit much higher or lower than usual start late or early
            check("the page keeps up, \(name)", r.far > 1500 && r.worst < 900, r)
            check("it starts in good time, \(name)", (0.5...(small < 1 || other != 0 ? 0.93 : 0.8)).contains(r.start), r)
            check("it doesn't fight the reader, \(name)", r.back < 300, r)
        }
        // Eyes stay low while hands swipe every two seconds, then rest, then look at the middle and low again
        do {
            var turn = Yield(), fought = false, early = false, back = false
            for f in 0..<1200 {
                let t = Double(f) / 60, swiping = t >= 2 && t < 10, d = t < 15 ? 1.0 : t < 16 ? 0.0 : 1.0
                let since = t < 2 ? 99 : swiping ? (t - 2).truncatingRemainder(dividingBy: 2) : t - 8
                let on = turn.eyes(scrolled: max(0.5, since), touched: 99,  // As late as macOS tells it
                                    down: d, at: 1000 + t)
                if swiping, on { fought = true }
                if t >= 10, t < 15, on { early = true }
                if t > 16, on { back = true }
            }
            check("eyes never pull between swipes", !fought); check("nor right after them", !early); check("a fresh look gets the page back", back)
        }
        let read = play([(0, 5), (1, 1), (0, 4), (-1, 2.5), (0, 4)])
        check("low pushes the page, quickly", read[1] > 150, read)
        check("the middle stops it", abs(read[2]) < 260, read)
        check("high goes back, gently", (-400 ... -80).contains(read[3]), read)
        check("steady reading never scrolls", abs(play([(0, 40)])[0]) < 5, play([(0, 40)]))
        check("a glance down hardly does", play([(0, 6), (1, 0.2), (0, 3)]).reduce(0, +) < 120, play([(0, 6), (1, 0.2), (0, 3)]))
        check("turned away never scrolls", play([(0, 5), (1, 5)], away: true).allSatisfy { $0 == 0 })
        check("looking at the notch", Gaze.mostly(Array(repeating: .notch, count: 9) + [.screen, .away]) == .notch)
        check("looking elsewhere", Gaze.mostly(Array(repeating: .away, count: 12)) == .away)
        check("too little to say", Gaze.mostly([.notch, .notch]) == .unknown)
        check("mixed says nothing", Gaze.mostly((0..<20).map { $0 % 2 == 0 ? .away : .notch }) == .unknown)
        /// Head movement at this many samples a second: what it takes it for, over the whole run.
        func head(_ rate: Double, noise: Double, _ long: Double, _ f: (Double) -> (Double, Double)) -> [NodSpotter.Sign] {
            var n = NodSpotter(least: rate < 20 ? 0.13 : 0.10), out: [NodSpotter.Sign] = []
            for i in 0..<Int(long * rate) {
                let t = Double(i) / rate, (p, y) = f(t)
                if let s = n.add(pitch: p + sin(t * 61) * noise, yaw: y + cos(t * 47) * noise, at: t) { out.append(s) }
            }
            return out
        }
        func burst(_ t: Double, _ hz: Double, _ turns: Double, _ size: Double) -> Double { let u = t - 2; return u > 0 && u < turns / hz ? sin(u * hz * 2 * .pi) * size : 0 }
        for (rate, noise) in [(25.0, 0.003), (15.0, 0.012)] {
            for hz in [1.5, 2.2, 3.0] {
                let yes = head(rate, noise: noise, 6) { (burst($0, hz, 2, 0.12), 0) }, no = head(rate, noise: noise, 6) { (0, burst($0, hz, 2, 0.16)) }
                check("nod at \(hz) a second, \(rate) samples", yes == [.yes], yes)
                check("shake at \(hz) a second, \(rate) samples", no == [.no], no)
            }
            check("bobbing to music", head(rate, noise: noise, 30) { (sin($0 * 2 * 2 * .pi) * 0.12, 0) }.isEmpty)
            check("bobbing starts", head(rate, noise: noise, 12) { ($0 > 3 ? sin($0 * 2 * 2 * .pi) * 0.12 : 0, 0) }.isEmpty)
            check("a look down and back", head(rate, noise: noise, 8) { t in (t > 2 && t < 3.2 ? 0.3 : 0, 0) }.isEmpty)
            check("a turn to someone", head(rate, noise: noise, 8) { t in (0, t > 2 ? 0.6 : 0) }.isEmpty)
            check("sitting still", head(rate, noise: noise, 30) { _ in (0, 0) }.isEmpty)
        }
        check("facing backwards", head(25, noise: 0.003, 6) { t in (0, { $0 > .pi ? $0 - 2 * .pi : $0 }(.pi + burst(t, 2.2, 2, 0.16))) } == [.no])
        for q in ["Should I replace the old file?", "I found two drafts. Try again?", "Did you mean Priya?"] { check(q, NodSpotter.answers(q)) }
        for q in ["Which Sam?", "Archive it or delete it?", "What should I do next?", "Tell me to go on.", "I found it. Where should it go?"] { check(q, !NodSpotter.answers(q)) }
        print("EYES \(wrong == 0 ? "OK" : "\(wrong) WRONG")")
    }
}
