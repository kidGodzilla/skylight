import AppKit

extension Practice {
    /// `--practice outside [disk]`: finds menu bar and desktop icons on the real Mac and opens their menus. Picks nothing, except Eject for the disk named.
    static func outside(_ disk: String?) async {
        let mac = Mac()
        var right = 0, total = 0
        func check(_ what: String, _ ok: Bool, _ detail: String = "") { total += 1; if ok { right += 1 }; print("\(ok ? "PASS" : "FAIL") \(what)\(ok || detail.isEmpty ? "" : " | " + detail.prefix(500))") }
        func ms(_ d: Date) -> Int { Int(Date().timeIntervalSince(d) * 1000) }
        func act(_ kind: Action.Kind, _ c: Control) async -> (Outcome?, String) {
            let s = Screen.frame
            let a = Action(left: "", action: kind, target: c.label, risky: false, x: Int(((c.frame.midX - s.minX) / s.width * 1000).rounded()), y: Int(((c.frame.midY - s.minY) / s.height * 1000).rounded()))
            do { return (try await mac.act(a, on: c), "") } catch { return (nil, error.localizedDescription) }
        }
        func escape() async { for _ in 0..<3 where Outside.boxes().contains(where: \.menu) { _ = try? await mac.perform(Action(left: "", action: .key, target: "", risky: false, text: "escape")); try? await Task.sleep(for: .milliseconds(250)) } }
        try? await mac.prepare()
        var t = Date()
        await Outside.warm().value; print("TIME getting ready to read: \(ms(t)) ms"); t = Date()
        let icons = await Outside.icons(); print("TIME menu bar, first: \(ms(t)) ms"); t = Date()
        _ = await Outside.icons(); print("TIME menu bar, again: \(ms(t)) ms"); t = Date()
        let desk = await Outside.desktop(in: Screen.frame); print("TIME desktop: \(ms(t)) ms")
        for c in icons + desk { print("  \(c.line) \(c.frame)") }
        check("menu bar icons are found", icons.contains { $0.label.contains("Clock") } && icons.contains { $0.label.contains("Battery") })
        check("asked about something else, they stay out of the way", Outside.wanted(icons + desk, by: "Reply to Sam and send it.").isEmpty)
        for (words, role) in [("Right click the battery in the menu bar", Outside.bar)] + (desk.first.map { [("right click \($0.label) on the desktop", Outside.desk)] } ?? []) {
            mac.seek(words)
            let all = await mac.controls()
            guard let c = all.last(where: { $0.role == role && (role == Outside.desk ? $0.label == desk[0].label : $0.label.contains("Battery")) }) else { check("listed for “\(words)”", false); continue }
            t = Date()
            let (o, problem) = await act(.right_click, c)
            print("TIME menu of \(c.label): \(ms(t)) ms, \(o.map { "\($0)" } ?? problem)"); t = Date()
            check("right-click on the \(role) is seen to work", o?.proof == .reacted || o?.proof == .confirmed, problem)
            let menu = await mac.controls().filter { $0.role == "menu item" }
            print("TIME reading it: \(ms(t)) ms"); for m in menu { print("  \(m.line) \(m.frame.integral)") }
            check("its menu can be read", menu.count > 2)
            check("the menu is still open", Outside.boxes().contains(where: \.menu))
            if role == Outside.bar, let b = Outside.boxes().first(where: \.menu) {  // Its app names them too, so the reading can be marked
                t = Date()
                let read = await Outside.contents(of: b, in: Screen.frame, looking: true)
                print("TIME reading the words instead: \(ms(t)) ms")
                func far(_ m: Control) -> Double { read.filter { Reach.loose($0.label) == Reach.loose(m.label) }.map { abs($0.frame.midY - m.frame.midY) }.min() ?? 999 }
                let lost = menu.filter { $0.role == "menu item" && far($0) > 5 }
                check("words read from the picture are where the app says", lost.count <= menu.count / 8, lost.map { "\($0.label) \(far($0))" }.joined(separator: ", "))
            }
            await escape()
            check("escape closes it", !Outside.boxes().contains(where: \.menu))
        }
        if let disk {
            mac.seek("right click \(disk) on the desktop and eject it")
            guard let c = await mac.controls().last(where: { $0.role == Outside.desk && $0.label == disk }) else { check("\(disk) is on the desktop", false); return print("OUTSIDE \(right)/\(total)") }
            _ = await act(.right_click, c)
            let menu = await mac.controls().filter { $0.role == "menu item" }
            if let e = menu.first(where: { $0.label.hasPrefix("Eject") }) {
                print("  open: \(Outside.boxes())"); for m in menu { print("  \(m.line) \(m.frame.integral)") }
                let (o, problem) = await act(.click, e); print("  clicked: \(o.map { "\($0)" } ?? problem), pointer \(CGEvent(source: nil)?.location ?? .zero)")
                try? await Task.sleep(for: .milliseconds(300)); print("  then: \(Outside.boxes())")
                for _ in 0..<60 where Disks.all().contains(where: { $0.name == disk }) { try? await Task.sleep(for: .milliseconds(100)) }
                check("picking Eject in its menu ejects it", !Disks.all().contains { $0.name == disk }, problem)
            } else { check("Eject is in its menu", false, menu.map(\.label).joined(separator: ", ")); await escape() }
        }
        print("OUTSIDE \(right)/\(total)")
    }
}
