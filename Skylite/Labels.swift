import AppKit
import ApplicationServices

/// Reads the names of things in the front window through Accessibility, so they can be picked instead of aimed at.
enum Labels {
    private static let roles: [String: String] = [
        "AXButton": "button", "AXMenuButton": "menu button", "AXPopUpButton": "menu button", "AXCheckBox": "checkbox", "AXRadioButton": "option",
        "AXTextField": "field", "AXTextArea": "field", "AXSearchField": "field", "AXComboBox": "field", "AXLink": "link", "AXRow": "row", "AXCell": "row",
        "AXStaticText": "text", "AXHeading": "text", "AXSlider": "slider", "AXDisclosureTriangle": "button", "AXSwitch": "switch", "AXMenuItem": "menu item",
    ]
    private static let wanted = [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXPositionAttribute,
                                 kAXSizeAttribute, kAXChildrenAttribute, kAXEnabledAttribute, kAXFocusedAttribute, kAXSelectedAttribute, kAXPlaceholderValueAttribute, kAXHelpAttribute] as [String]

    @MainActor private static var asked: Set<pid_t> = []

    @MainActor static func front() async -> [Control] {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return [] }
        let pid = app.processIdentifier, screen = CGDisplayBounds(CGMainDisplayID())
        let first = asked.insert(pid).inserted
        return await Task.detached {
            let root = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(root, 0.25)
            // Electron apps keep their names to themselves until asked.
            if first { AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue) }
            return read(root, in: screen)
        }.value
    }

    /// Walks the front window, nearest things first, for a fraction of a second at most.
    static func read(_ app: AXUIElement, in screen: CGRect, budget: Double = 0.35) -> [Control] {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &v) == .success || AXUIElementCopyAttributeValue(app, kAXMainWindowAttribute as CFString, &v) == .success,
              let window = v, CFGetTypeID(window) == AXUIElementGetTypeID() else { return [] }
        let end = Date().addingTimeInterval(budget)
        var out: [Control] = [], texts = 0
        var queue: [(AXUIElement, CGRect, Bool)] = [(window as! AXUIElement, screen, false)], at = 0  // Element, what is visible, inside a row
        while at < queue.count, at < 3000, out.count < 140, Date() < end {
            let (e, clip, inRow) = queue[at]; at += 1
            let a = attributes(e)
            guard let role = a[kAXRoleAttribute] as? String else { continue }
            let frame = rect(a), visible = frame.map { $0.intersection(clip) } ?? clip
            if let frame, frame.width > 0, frame.height > 0, visible.isNull || visible.width < 3 || visible.height < 3 { continue }
            var row = inRow
            if let kind = roles[role], let frame, frame.width > 3, frame.height > 3, a[kAXEnabledAttribute] as? Bool != false {
                let secret = a[kAXSubroleAttribute] as? String == "AXSecureTextField"
                var label = name(a)
                var value = secret ? "" : text(a[kAXValueAttribute])
                if role == "AXRow" || (role == "AXCell" && !inRow) { row = true; label = words(e, end).joined(separator: ", ") }
                if kind == "text" { (label, value) = (label.isEmpty ? value : label, "") }
                if ["checkbox", "switch", "option"].contains(kind) { value = value == "1" ? "on" : value == "0" ? "off" : "" }
                if a[kAXSelectedAttribute] as? Bool == true, kind == "row" { value = "selected" }
                let skip = kind == "text" && (inRow || texts >= 30) || kind == "row" && inRow || (label.isEmpty && kind != "field")
                if !skip {
                    if kind == "text" { texts += 1 }
                    out.append(Control(role: kind, label: label, value: value, frame: visible, focused: a[kAXFocusedAttribute] as? Bool == true && kind == "field"))
                }
            }
            // Only containers that cut off their contents narrow what is visible.
            let inner = ["AXScrollArea", "AXWindow", "AXSheet", "AXWebArea"].contains(role) && !visible.isNull ? visible : clip
            for c in a[kAXChildrenAttribute] as? [AXUIElement] ?? [] { queue.append((c, inner, row)) }
        }
        return out
    }

    private static func attributes(_ e: AXUIElement) -> [String: Any] {
        var v: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(e, wanted as CFArray, AXCopyMultipleAttributeOptions(), &v) == .success, let list = v as? [Any] else { return [:] }
        return Dictionary(uniqueKeysWithValues: zip(wanted, list))
    }

    private static func rect(_ a: [String: Any]) -> CGRect? {
        var p = CGPoint.zero, s = CGSize.zero
        guard let pv = a[kAXPositionAttribute] as CFTypeRef?, CFGetTypeID(pv) == AXValueGetTypeID(), AXValueGetValue(pv as! AXValue, .cgPoint, &p),
              let sv = a[kAXSizeAttribute] as CFTypeRef?, CFGetTypeID(sv) == AXValueGetTypeID(), AXValueGetValue(sv as! AXValue, .cgSize, &s) else { return nil }
        return CGRect(origin: p, size: s)
    }

    private static func name(_ a: [String: Any]) -> String {
        for k in [kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute, kAXHelpAttribute] as [String] { let s = text(a[k]); if !s.isEmpty { return s } }
        return ""
    }

    private static func text(_ v: Any?) -> String {
        if let s = v as? String { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let n = v as? NSNumber { return n.stringValue }
        return ""
    }

    /// The words inside a row, which rarely has a name of its own.
    private static func words(_ e: AXUIElement, _ end: Date) -> [String] {
        var out: [String] = [], queue = [(e, 0)], at = 0
        while at < queue.count, at < 40, out.count < 5, Date() < end {
            let (x, depth) = queue[at]; at += 1
            let a = attributes(x), role = a[kAXRoleAttribute] as? String
            if role == "AXStaticText" || role == "AXTextField" { let s = text(a[kAXValueAttribute]); if !s.isEmpty { out.append(String(s.prefix(80))) } }
            if depth < 5 { for c in a[kAXChildrenAttribute] as? [AXUIElement] ?? [] { queue.append((c, depth + 1)) } }
        }
        return out
    }
}
