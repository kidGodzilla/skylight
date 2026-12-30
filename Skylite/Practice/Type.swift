import SwiftUI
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
        /// Eyes looking at a height on the screen, from a head tilted by `tilt` and a person who differs by `other`.
        func eyes(_ at: Double, tilt: Double, other: Double, _ f: Int, _ t: Double) -> Eyes {
            let n = sin(Double(f) * 1.7), m = cos(Double(f) * 2.9)
            return Eyes(t: t, open: 0.2305 + other * 2 - 0.03 * at - 0.08 * tilt + n * 0.01, pupilY: 0.054 + other - 0.016 * at - 0.03 * tilt + m * 0.003, pupilX: 0.49, pitch: tilt + 0.02 * n)
        }
        for (name, other, seat) in [("usual eyes", 0.0, 0.0), ("higher eyes", 0.03, 0.0), ("lower eyes", -0.02, 0.0), ("sitting differently since the setup", 0.0, 0.2), ("leaning back since", 0.0, -0.2)] {
            var rows: [Fit.Row] = []
            for at in [-1.0, 0, 1] { for f in 0..<38 { rows.append(Fit.Row(at: at, eyes: eyes(at, tilt: 0.1 + 0.15 * sin(Double(f) / 5), other: other, f, 0))) } }
            func aside(_ s: Double, _ f: Int) -> Eyes { var e = eyes(0, tilt: 0.1, other: other, f, 0); e.pupilX = 0.49 + s * 0.03 + 0.006 * sin(Double(f) * 2.3); e.yaw = s * -0.19 + 0.045 * cos(Double(f)); return e }
            for s in [-1.0, 1] { for f in 0..<38 { rows.append(Fit.Row(at: 0, side: s, eyes: aside(s, f))) } }
            guard let fit = Fit(rows) else { check("a setup works, \(name)", false); continue }
            /// Plays where the eyes are, as (place, seconds), and returns how far each part scrolled.
            func play(_ parts: [(Double, Double)]) -> [Double] {
                var c = Creep(), t = 1000.0, p = 0.0, out: [Double] = [], n = 0
                for (at, long) in parts {
                    var moved = 0.0
                    for _ in 0..<Int(long * 15) {
                        t += 1 / 15; n += 1
                        p += (fit.place(eyes(at, tilt: 0.1 + seat + 0.06 * sin(t / 2), other: other, n, t)) - p) * (1 - exp(-1 / 15 / 0.2))
                        for k in 0..<4 { moved += c.step(down: p, at: t + Double(k) / 60) }
                    }
                    out.append(moved)
                }
                return out
            }
            let sides = [-1.0, 0, 1].map { s in (0..<30).map { fit.across(aside(s, $0 + 50)) ?? 9 }.reduce(0, +) / 30 }
            check("it knows left from right, \(name)", abs(sides[0] + 0.76) < 0.2 && abs(sides[1]) < 0.2 && abs(sides[2] - 0.76) < 0.2, sides)
            let r = play([(0, 20), (0.05, 10), (-0.35, 10), (1, 4), (0, 10), (-1.1, 4)])
            print("reader, \(name): middle \(Int(r[0])), just below it \(Int(r[1])), upper part \(Int(r[2])), bottom \(Int(r[3] / 4)) a second, back in the middle \(Int(r[4])), very top \(Int(r[5]))")
            check("the middle does nothing, \(name)", abs(r[0]) < 5 && abs(r[1]) < 5 && abs(r[2]) < 5, r)
            check("the bottom moves at a pace to read by, \(name)", (110...216).contains(r[3] / 4), r)
            check("it stops when they leave, \(name)", abs(r[4]) < 80, r)
            check("the top goes back, \(name)", (-860 ... -350).contains(r[5]), r)
        }
        check("no setup from eyes that never move", Fit((0..<114).map { Fit.Row(at: Double($0 / 38 - 1), eyes: eyes(0, tilt: 0.1, other: 0, $0, 0)) }) == nil)
        // Eyes stay low while hands swipe every two seconds, then rest, then look at the middle and low again
        do {
            var turn = Yield(), fought = false, early = false, back = false
            for f in 0..<1200 {
                let t = Double(f) / 60, swiping = t >= 2 && t < 10, d = t < 13 ? 1.0 : t < 14 ? 0.0 : 1.0
                let since = t < 2 ? 99 : swiping ? (t - 2).truncatingRemainder(dividingBy: 2) : t - 8
                let on = turn.eyes(scrolled: max(0.5, since), touched: 99, down: d, at: 1000 + t)  // As late as macOS tells it
                if swiping, on { fought = true }
                if t >= 10, t < 10.5, on { early = true }
                if t > 14, on { back = true }
            }
            check("eyes never pull between swipes", !fought); check("nor right after them", !early); check("a fresh look gets the page back", back)
        }
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982), page = CGRect(x: 0, y: 130, width: 1512, height: 852), small = CGRect(x: 300, y: 100, width: 700, height: 400)
        func on(_ p: Double, _ r: CGRect) -> Double { Pane.place(p, on: screen, in: r) ?? 9 }
        check("the top of a page is under the browser's bars", abs(on(-0.84, page) + 1) < 0.05, on(-0.84, page))
        check("the bottom of a small window is where it ends", (0.9...1.1).contains(on(0.02, small)) && on(-0.45, small) < 0.1, [on(0.02, small), on(-0.45, small)])
        let whole = CGRect(x: 0, y: 33, width: 1512, height: 949), mid = CGPoint(x: 756, y: 600)
        func column(_ x: CGFloat, _ eyes: CGFloat?) -> CGFloat { Gaze.column(pointer: CGPoint(x: x, y: 500), eyes: eyes, page: whole, spot: mid, screen: screen)?.x ?? -1 }
        check("a pointer left on the sidebar doesn't scroll it", column(120, 900) == 900 && column(120, nil) == 756, [column(120, 900), column(120, nil)])
        check("looking at the sidebar does", column(900, 150) == 150)
        check("a pointer on the page stays put", column(800, 900) == -1 && column(800, nil) == -1)
        check("looking well below a small window isn't looking at it", on(1, small) == 9)
        for s in ["Recalibrate.", "Hey Skylight, recalibrate my eyes", "Can you calibrate the scrolling again?", "re calibrate"] { check(s, Wake.recalibrates(s)) }
        for s in ["Calibrate the display", "Open calibration notes", "Scroll down", "What does calibrate mean?"] { check(s, !Wake.recalibrates(s)) }
        do {
            func far(_ tune: Creep.Tune, _ at: Double, _ long: Double) -> Double { var c = Creep(), sum = 0.0; for k in 0..<Int(long * 60) { sum += c.step(down: at, tune: tune, at: 1000 + Double(k) / 60) }; return sum }
            check("a faster setting is faster", far(.init(speed: 200), 1, 3) > 1.8 * far(.init(speed: 90), 1, 3) && far(.init(speed: 60), 1.6, 60) <= 3600)
            check("a larger area starts higher up", far(.init(area: 0.48), 0.1, 2) > 50 && far(.init(area: 0.2), 0.1, 2) == 0 && far(.init(area: 0.2), 0.5, 2) == 0)
            check("a longer wait waits", far(.init(wait: 1), 1, 0.9) == 0 && far(.init(wait: 0), 1, 0.9) > 30)
            // Someone reading down a page, their eyes staying on the line as it moves. The guess is off by up to a tenth of the page
            for (area, off) in [(0.2, 0.0), (0.2, 0.1), (0.2, -0.1), (0.48, 0.1), (0.15, 0.0)] {
                var c = Creep(), y = 0.1, high = 1.0, low = 0.0, moving = 0
                for k in 0..<3600 {
                    let m = c.step(down: 2 * (y + off) - 1, tune: .init(grabs: true, area: area), at: 1000 + Double(k) / 60)
                    y += 0.03 / 60 - m / 800
                    if m != 0 { moving += 1 }
                    (high, low) = (min(high, y), max(low, y))
                }
                print("grab, area \(area), guess off \(off): the line stays between \(Int(high * 100))% and \(Int(low * 100))% down, page moving \(moving / 36)% of the time")
                check("the line being read stays on the page", high > 0.05 && low < 0.98, [high, low])
                check("a grab holds still nearly all the time", moving > 0 && moving < 720, moving)
            }
            var one = Creep(), most = 0.0, far1 = 0.0
            for k in 0..<90 { let m = one.step(down: 1, tune: .init(grabs: true, area: 0.2), at: 1000 + Double(k) / 60); far1 += m; most = max(most, m * 60) }
            check("a grab moves a fifth of the page, slowly enough to follow", abs(far1 - 160) < 2 && most < 330, [far1, most])
            var glancing = Creep(), slipped = 0.0
            for k in 0..<600 { slipped += abs(glancing.step(down: k % 120 < 12 ? 1 : 0, tune: .init(grabs: true), at: 1000 + Double(k) / 60)) }
            check("a glance down doesn't grab", slipped == 0, slipped)
            check("a sidebar's row of tabs is no page", !Pane.isPage(CGRect(x: 0, y: 0, width: 900, height: 40), in: CGRect(x: 0, y: 0, width: 900, height: 900)))
            if let dir = ProcessInfo.processInfo.environment["AIM_OUT"] {
                let v = NSHostingView(rootView: ScrollSliders(dim: .gray).padding(.vertical, 12).frame(width: 440).background(.black).environment(\.colorScheme, .dark)); v.frame = NSRect(x: 0, y: 0, width: 440, height: 144)
                if let b = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: b); try? b.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/sliders.png")) }
            }
        }
        for s in EyeSetup.Spot.allCases {
            let v = NSHostingView(rootView: AimView(aim: EyeSetup(showing: s))); v.frame = NSRect(x: 0, y: 0, width: 900, height: 580)
            if let dir = ProcessInfo.processInfo.environment["AIM_OUT"], let b = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: b); try? b.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/aim-\(s).png")) }
        }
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
