import AppKit

/// The part of the screen being read: a web page without the browser's bars, or a list without its toolbar.
/// "Near the bottom" means the bottom of this, wherever its window is.
enum Pane {
    /// Where on it someone looks, -1 at its top and 1 at its bottom. `place` is -1 to 1 on the whole screen, as the setup taught it.
    /// Nothing when they look well past it: that's something else they're looking at.
    static func place(_ place: Double, on screen: CGRect, in pane: CGRect) -> Double? {
        // The setup's words sat a little inside the edges
        let y = screen.midY + place * (screen.height / 2 - (place < 0 ? 62 : 84)), slack = screen.height * 0.2
        guard pane.height > 120, y > pane.minY - slack, y < pane.maxY + slack else { return nil }
        return max(-1.6, min(1.6, (y - pane.midY) / (pane.height / 2)))
    }

    /// What to scroll, and a point on it to scroll at.
    struct Spot: Sendable { var frame: CGRect, at: CGPoint }

    /// The page being read: the biggest one in the window.
    /// The pointer is often up in the browser's bars or on a sidebar, and nobody should have to click a page to read it.
    /// Asks other apps, so not on the main thread. Top left is zero, as in all of accessibility.
    static func find(pointer p: CGPoint, front: pid_t?, on screen: CGRect) -> Spot? {
        let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).filter { $0[kCGWindowLayer as String] as? Int == 0 }
        func bounds(_ w: [String: Any]) -> CGRect? { (w[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }
        func owner(_ w: [String: Any]) -> pid_t? { w[kCGWindowOwnerPID as String] as? pid_t }
        func number(_ w: [String: Any]) -> Int? { w[kCGWindowNumber as String] as? Int }
        func top(at p: CGPoint) -> [String: Any]? { list.first { bounds($0)?.contains(p) == true } }
        // Never this app: asking about its own views away from the main thread locks it up for good
        func readable(_ w: [String: Any]) -> Bool { owner(w) != getpid() && (bounds(w)?.height ?? 0) > 200 }
        // The window the pointer is on, as with any scroll wheel, or else the one in front. Never by which part of it: a
        // pointer left on a sidebar says nothing about what is being read
        guard let w = (screen.contains(p) ? top(at: p) : nil).flatMap({ readable($0) ? $0 : nil }) ?? list.first(where: { owner($0) == front && readable($0) }),
              let pid = owner(w), let f = bounds(w) else { return nil }
        var best: Spot?
        for (x, y) in [(0.5, 0.6), (0.5, 0.85), (0.75, 0.5), (0.25, 0.5)] {
            let q = CGPoint(x: f.minX + f.width * x, y: f.minY + f.height * y)
            guard screen.contains(q), let over = top(at: q), number(over) == number(w), let found = area(at: q, of: pid, in: f, on: screen), isPage(found, in: f) else { continue }
            if best.map({ found.width * found.height > $0.frame.width * $0.frame.height * 1.1 }) ?? true { best = Spot(frame: found, at: q) }
        }
        if let best { return best }
        // Without a word from the app, the window less its title bar and toolbar
        let rest = CGRect(x: f.minX, y: f.minY + 80, width: f.width, height: f.height - 80).intersection(screen), q = CGPoint(x: rest.midX, y: rest.midY)
        guard isPage(rest, in: f), number(top(at: q) ?? [:]) == number(w) else { return nil }
        return Spot(frame: rest, at: q)
    }

    /// Tall enough to be what someone reads, not a row of tabs or bookmarks.
    static func isPage(_ r: CGRect, in window: CGRect) -> Bool { !r.isNull && r.width > 150 && r.height > max(160, window.height * 0.35) }

    private static func area(at p: CGPoint, of pid: pid_t, in window: CGRect, on screen: CGRect) -> CGRect? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        var hit: AXUIElement?, found: CGRect?
        guard AXUIElementCopyElementAtPosition(app, Float(p.x), Float(p.y), &hit) == .success else { return nil }
        for _ in 0..<40 {
            guard let e = hit else { break }
            let role = value(e, kAXRoleAttribute) as? String ?? ""
            if ["AXScrollArea", "AXWebArea"].contains(role), let f = frame(e), f.height > 120 {
                // A page inside a scroll area is as long as the whole page, so the outer one is the one to go by
                if found == nil || role == "AXScrollArea" && found!.height > f.height { found = f }
            }
            if role == "AXWindow" || role == "AXSheet" { break }
            hit = value(e, kAXParentAttribute).map { $0 as! AXUIElement }
        }
        return found?.intersection(window).intersection(screen)
    }

    private static func value(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }
    private static func frame(_ e: AXUIElement) -> CGRect? {
        guard let p = value(e, kAXPositionAttribute), let s = value(e, kAXSizeAttribute) else { return nil }
        var at = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &at), AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: at, size: size)
    }
}
