import AppKit

/// The part of the screen that scrolls under the pointer: a web page without the browser's bars, or a list without its toolbar.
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

    /// Asks the app under the pointer, so not on the main thread. Top left is zero, as in all of accessibility.
    static func under(_ p: CGPoint, on screen: CGRect) -> CGRect? {
        guard screen.contains(p) else { return nil }
        // Whose window it is comes from the window list, and only that app is asked. Never this one: asking about its own
        // views away from the main thread locks it up for good.
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        func bounds(_ w: [String: Any]) -> CGRect? { (w[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }
        guard let top = list.first(where: { $0[kCGWindowLayer as String] as? Int == 0 && bounds($0)?.contains(p) == true }),
              let owner = top[kCGWindowOwnerPID as String] as? pid_t, owner != getpid(), let window = bounds(top) else { return nil }
        let app = AXUIElementCreateApplication(owner)
        AXUIElementSetMessagingTimeout(app, 0.3)
        var hit: AXUIElement?
        var found: CGRect?
        if AXUIElementCopyElementAtPosition(app, Float(p.x), Float(p.y), &hit) == .success {
            var at = hit
            for _ in 0..<40 {
                guard let e = at else { break }
                let role = value(e, kAXRoleAttribute) as? String ?? ""
                if ["AXScrollArea", "AXWebArea"].contains(role), let f = frame(e), f.height > 120 {
                    // A page inside a scroll area is as long as the whole page, so the outer one is the one to go by
                    if found == nil || role == "AXScrollArea" && value(e, kAXChildrenAttribute) != nil && found!.height > f.height { found = f }
                }
                if role == "AXWindow" || role == "AXSheet" { break }
                at = value(e, kAXParentAttribute).map { $0 as! AXUIElement }
            }
        }
        // Without a word from the app, a window less its title bar and toolbar
        let pane = found ?? CGRect(x: window.minX, y: window.minY + 80, width: window.width, height: window.height - 80)
        return pane.intersection(window).intersection(screen)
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
