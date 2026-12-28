import AppKit
import ApplicationServices

/// Accessibility in plain Swift.
enum AX {
    static let me = ProcessInfo.processInfo.processIdentifier

    /// A busy app may not hold us up. This is the limit for every element; one that is about to be pressed gets its own.
    private static let limit: Void = { AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.25) }()

    /// Other apps answer over a wire, so they are asked away from the main thread. Our own windows answer on the calling thread, which must then be the main one.
    static func run<T>(_ pid: pid_t, _ body: @escaping () -> T) async -> T {
        _ = limit
        return pid == me ? await MainActor.run { body() } : await Task.detached(priority: .userInitiated) { body() }.value
    }

    static func get(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }
    static func element(_ e: AXUIElement, _ name: String) -> AXUIElement? { get(e, name).flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil } }
    static func list(_ e: AXUIElement, _ name: String) -> [AXUIElement] { get(e, name) as? [AXUIElement] ?? [] }
    static func string(_ e: AXUIElement, _ name: String) -> String { text(get(e, name)) }
    static func flag(_ e: AXUIElement, _ name: String) -> Bool? { get(e, name) as? Bool }
    @discardableResult static func set(_ e: AXUIElement, _ name: String, _ v: CFTypeRef) -> AXError { AXUIElementSetAttributeValue(e, name as CFString, v) }
    static func settable(_ e: AXUIElement, _ name: String) -> Bool {
        var ok = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(e, name as CFString, &ok) == .success && ok.boolValue
    }
    static func actions(_ e: AXUIElement) -> [String] {
        var v: CFArray?
        return AXUIElementCopyActionNames(e, &v) == .success ? v as? [String] ?? [] : []
    }
    static func pid(_ e: AXUIElement) -> pid_t { var p: pid_t = 0; AXUIElementGetPid(e, &p); return p }
    static func frame(_ e: AXUIElement) -> CGRect? { rect(all(e, [kAXPositionAttribute, kAXSizeAttribute])) }

    static func all(_ e: AXUIElement, _ names: [String]) -> [String: Any] {
        var v: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(e, names as CFArray, AXCopyMultipleAttributeOptions(), &v) == .success, let list = v as? [Any] else { return [:] }
        return Dictionary(zip(names, list), uniquingKeysWith: { a, _ in a })
    }

    static func rect(_ a: [String: Any]) -> CGRect? {
        var p = CGPoint.zero, s = CGSize.zero
        guard let pv = a[kAXPositionAttribute] as CFTypeRef?, CFGetTypeID(pv) == AXValueGetTypeID(), AXValueGetValue(pv as! AXValue, .cgPoint, &p),
              let sv = a[kAXSizeAttribute] as CFTypeRef?, CFGetTypeID(sv) == AXValueGetTypeID(), AXValueGetValue(sv as! AXValue, .cgSize, &s) else { return nil }
        // Some apps report places that don't exist: the Appearance settings have a button at infinity
        guard [p.x, p.y, s.width, s.height].allSatisfy({ $0.isFinite && abs($0) < 1e9 }) else { return nil }
        return CGRect(origin: p, size: s)
    }

    static func text(_ v: Any?) -> String {
        if let s = v as? String { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let a = v as? NSAttributedString { return text(a.string) }
        if let n = v as? NSNumber { return n.stringValue }
        if let d = v as? Date { return d.formatted(date: .abbreviated, time: .shortened) }
        return ""
    }

    /// The window the app is working in. Small utilities don't always say, so then it is their main or first one.
    static func front(_ app: AXUIElement) -> AXUIElement? {
        func real(_ w: AXUIElement) -> Bool { string(w, kAXRoleAttribute) != "AXApplication" }  // While the screen is locked, apps answer with themselves
        if let w = element(app, kAXFocusedWindowAttribute) ?? element(app, kAXMainWindowAttribute), real(w) { return w }
        let all = list(app, kAXWindowsAttribute).filter(real)
        return all.first { flag($0, kAXMainAttribute) == true } ?? all.first
    }

    static func holder(of e: AXUIElement, where ok: (String) -> Bool) -> AXUIElement? {
        var at: AXUIElement? = e
        for _ in 0..<25 { guard let x = at else { return nil }; if ok(string(x, kAXRoleAttribute)) { return x }; at = element(x, kAXParentAttribute) }
        return nil
    }
}

/// Reads the names of things in the front window through Accessibility, so they can be picked instead of aimed at.
enum Labels {
    private static let roles: [String: String] = [
        "AXButton": "button", "AXMenuButton": "menu button", "AXPopUpButton": "menu button", "AXCheckBox": "checkbox", "AXRadioButton": "option",
        "AXTextField": "field", "AXTextArea": "field", "AXSearchField": "field", "AXComboBox": "field", "AXDateTimeArea": "field", "AXDateField": "field", "AXTimeField": "field", "AXLink": "link", "AXRow": "row", "AXCell": "row",
        "AXStaticText": "text", "AXHeading": "text", "AXSlider": "slider", "AXDisclosureTriangle": "button", "AXSwitch": "switch", "AXMenuItem": "menu item",
    ]
    private static let wanted = [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXPositionAttribute,
                                 kAXSizeAttribute, kAXChildrenAttribute, kAXEnabledAttribute, kAXFocusedAttribute, kAXSelectedAttribute, kAXPlaceholderValueAttribute, kAXHelpAttribute, "AXElementBusy", "AXARIACurrent"] as [String]
    private static let named = [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXPositionAttribute,
                                kAXSizeAttribute, kAXEnabledAttribute, kAXPlaceholderValueAttribute, kAXHelpAttribute] as [String]

    /// What the walk found. A page that was covered, or is still loading, is late: more will come.
    struct Found { var controls: [Control] = [], late = false, seconds = 0.0, page = false }

    @MainActor private static var asked: Set<pid_t> = []
    /// Electron apps keep their names to themselves until asked.
    @MainActor static func wake(_ pid: pid_t) async {
        guard pid != AX.me, asked.insert(pid).inserted else { return }
        let browser = isBrowser(pid)
        await AX.run(pid) {
            let app = AXUIElementCreateApplication(pid)
            _ = AX.set(app, "AXManualAccessibility", kCFBooleanTrue)
            // Chrome refuses that one. It listens to this one, and starts on its page when its role is read. Asked once: asking again starts it over.
            if browser { _ = AX.set(app, "AXEnhancedUserInterface", kCFBooleanTrue); _ = AX.string(app, kAXRoleAttribute) }
        }
    }
    /// Chrome and its relatives, and the web apps they install.
    @MainActor static func isBrowser(_ pid: pid_t) -> Bool {
        let id = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? ""
        return ["com.google.Chrome", "org.chromium.Chromium", "com.microsoft.edgemac", "com.brave.Browser", "com.vivaldi.Vivaldi", "company.thebrowser.", "com.operasoftware.Opera"].contains(where: id.hasPrefix)
    }

    /// Walks the front window, nearest things first, for a fraction of a second at most.
    static func read(_ app: AXUIElement, in screen: CGRect, budget: Double = 0.35) -> [Control] { look(app, in: screen, budget: budget).controls }

    /// Words in a row, read the way a person does: line by line, whatever order the app keeps them in. Notes puts the title last in its search results, where it got cut off.
    struct Word {
        var path: [Int], text: String, at: CGRect
        static func inOrder(_ all: [Word]) -> [String] {
            var lines: [[Word]] = []
            for w in all.filter({ !$0.text.isEmpty }).sorted(by: { $0.at.midY != $1.at.midY ? $0.at.midY < $1.at.midY : $0.path.lexicographicallyPrecedes($1.path) }) {
                if let f = lines.last?.first, w.at.midY - f.at.midY < 6 { lines[lines.count - 1].append(w) } else { lines.append([w]) }
            }
            return lines.flatMap { $0.sorted { $0.at.minX != $1.at.minX ? $0.at.minX < $1.at.minX : $0.path.lexicographicallyPrecedes($1.path) } }.map(\.text)
        }
    }

    private struct Spot {
        var e: AXUIElement, clip: CGRect, path: [Int]
        var row: Int?            // Which row it is in
        var named = false        // Inside something whose name already says it
        var behind = false       // Under a sheet, so it can be read but not pressed
        var depth = 0
        var web = false
    }

    /// `root`: a menu or panel to read instead of the front window.
    static func look(_ app: AXUIElement, in screen: CGRect, budget: Double = 0.35, root: AXUIElement? = nil) -> Found {
        let begun = Date(), end = begun.addingTimeInterval(budget)
        var found = Found()
        guard let window = root ?? AX.front(app) else { return found }
        // An open menu is in front of everything, then small panels, then the window.
        var queue: [Spot] = [], beside: [Spot] = []
        if root == nil, let f = AX.element(app, kAXFocusedUIElementAttribute), let menu = top(menu: f) { queue.append(Spot(e: menu, clip: screen, path: [0])) }
        for (i, w) in (root == nil ? AX.list(app, kAXWindowsAttribute) : []).prefix(12).enumerated() where !CFEqual(w, window) {
            let a = AX.all(w, [kAXRoleAttribute, kAXSubroleAttribute])
            let sub = a[kAXSubroleAttribute] as? String ?? ""
            if a[kAXRoleAttribute] as? String == "AXPopover" || sub == "AXSystemDialog" { queue.append(Spot(e: w, clip: screen, path: [1, i])) }
            if ["AXFloatingWindow", "AXSystemFloatingWindow"].contains(sub) { beside.append(Spot(e: w, clip: screen, path: [3, i])) }  // Palettes come last
        }
        queue.append(Spot(e: window, clip: screen, path: [2]))
        queue += beside
        var usual = AX.element(window, kAXDefaultButtonAttribute)
        let title = AX.string(window, kAXTitleAttribute)
        var out: [(c: Control, path: [Int])] = [], rows: [Int: (words: [Word], at: Int)] = [:], texts = 0, at = 0, checks = 0, held: [(at: Int, row: Int)] = []
        while at < queue.count, at < 3000, out.count < 180, Date() < end {
            let s = queue[at], n = at; at += 1
            let a = AX.all(s.e, wanted)
            guard let role = a[kAXRoleAttribute] as? String else { if a.isEmpty { found.late = true }; continue }
            let sub = a[kAXSubroleAttribute] as? String ?? ""
            let frame = AX.rect(a), visible = frame.map { $0.intersection(s.clip) } ?? s.clip
            if let frame, frame.width > 0, frame.height > 0, visible.isNull || visible.width < 3 || visible.height < 3 { continue }
            if ["AXCloseButton", "AXMinimizeButton", "AXZoomButton", "AXFullScreenButton"].contains(sub) || role == "AXScrollBar" { continue }  // The window action and scrolling do these
            var kids = a[kAXChildrenAttribute] as? [AXUIElement] ?? []
            if role == "AXWebArea" { found.page = true }
            if role == "AXWebArea", a["AXElementBusy"] as? Bool == true || kids.isEmpty { found.late = true }
            if role == "AXGroup", kids.isEmpty, let frame, frame.width > 300, frame.height > 200, name(a).isEmpty { found.late = true }  // Where a page goes before it arrives
            if s.behind, role == "AXRow" { continue }
            var next = s
            next.depth += 1
            var kind = roles[role]
            if sub == "AXTabButton" { kind = "tab" } else if sub == "AXSwitch" { kind = "switch" }
            let own = name(a)
            if kind == nil, !own.isEmpty, ["AXGroup", "AXImage"].contains(role), !s.named, checks < 40 { checks += 1; if AX.actions(s.e).contains(kAXPressAction) { kind = "button" } }
            if let kind, let frame, frame.width > 3, frame.height > 3, a[kAXEnabledAttribute] as? Bool != false, !(s.behind && kind != "text") {
                let secret = sub == "AXSecureTextField", isRow = kind == "row"
                var label = own.isEmpty && sub == "AXSearchField" ? "Search" : own, value = secret ? "" : AX.text(a[kAXValueAttribute])
                // Settings put the name of a switch in words of their own, far to its left, and say which
                if label.isEmpty, !s.web, ["checkbox", "switch", "option", "menu button", "slider", "field"].contains(kind), let t = AX.element(s.e, kAXTitleUIElementAttribute) {
                    let said = AX.all(t, [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute]), words = name(said).isEmpty ? AX.text(said[kAXValueAttribute]) : name(said)
                    if words.count < 90 { label = words.trimmingCharacters(in: CharacterSet(charactersIn: ": ")) }
                }
                if role == "AXHeading", !own.isEmpty { value = "" }  // How deep a heading it is, which means nothing here
                if DateBox.roles.contains(role), let v = DateBox.holds(s.e) { value = v }
                if kind == "text" { (label, value) = label.isEmpty ? (value, "") : (label, value == label ? "" : value) }  // Some name what they show: “Total”, holding 893
                if ["checkbox", "switch", "option"].contains(kind) { value = value == "1" ? "on" : value == "0" ? "off" : "" }
                if kind == "tab" { value = value == "1" || a[kAXSelectedAttribute] as? Bool == true ? "selected" : "" }
                if ["button", "link"].contains(kind) { value = ["", "false"].contains(AX.text(a["AXARIACurrent"])) ? "" : "selected" }
                if isRow { value = a[kAXSelectedAttribute] as? Bool == true ? "selected" : "" }
                if let r = s.row, kind == "text" || kind == "field", s.depth < 9 { rows[r]?.words.append(Word(path: s.path, text: String((value.isEmpty ? label : value).prefix(80)), at: frame)) }
                let skip = kind == "text" && (s.row != nil || s.named || texts >= 60 || label.isEmpty || s.depth == 1 && label == title) || isRow && s.row != nil || kind == "menu item" && label.isEmpty
                if !skip {
                    if kind == "text" { texts += 1 }
                    if isRow { next.row = n; next.depth = 0; rows[n] = ([], out.count) }
                    let focused = a[kAXFocusedAttribute] as? Bool == true
                    var c = Control(role: kind, label: label, value: value, frame: visible, focused: focused && kind == "field")
                    c.element = s.e
                    c.own = own
                    c.web = s.web
                    if let r = s.row, kind != "field", !label.isEmpty { held.append((out.count, r)) }
                    c.onReturn = kind != "field" && kind != "row" && (focused && kind == "button" || usual.map { CFEqual($0, s.e) } ?? false)
                    out.append((c, s.path))
                }
                if ["button", "link", "checkbox", "option", "tab", "switch", "menu item", "menu button"].contains(kind), !label.isEmpty { next.named = true }
                if kind == "field" || role == "AXHeading" { next.named = true }
            }
            switch role {
            case "AXWindow":
                next.clip = visible.isNull ? s.clip : visible
            case "AXSheet", "AXPopover", "AXMenu":
                next.clip = screen; next.behind = false
                if let b = AX.element(s.e, kAXDefaultButtonAttribute) { usual = b }
            case "AXScrollArea", "AXWebArea":
                next.clip = visible.isNull ? s.clip : visible
                if role == "AXWebArea" { next.web = true }
                if role == "AXScrollArea", !s.behind, let c = area(s.e, a, kids, visible) { out.append((c, s.path + [-1])) }
            // Long lists hand over only what can be seen.
            case "AXTable", "AXOutline", "AXList":
                let seen = AX.list(s.e, role == "AXList" ? kAXVisibleChildrenAttribute : kAXVisibleRowsAttribute)
                if !seen.isEmpty { kids = seen }
            case "AXMenuBar": continue
            default: break
            }
            let sheet = role == "AXWindow" ? kids.firstIndex { AX.string($0, kAXRoleAttribute) == "AXSheet" } : nil
            for (i, k) in kids.enumerated() {
                var x = next
                x.e = k
                // Order is the app's own, so it stays the same from look to look. A sheet comes before what it covers.
                x.path = s.path + [i == sheet ? -1 : i]
                if let sheet, i != sheet { x.behind = true }
                queue.append(x)
            }
        }
        for r in rows.values where out.indices.contains(r.at) {
            let words = Word.inOrder(r.words)
            if !words.isEmpty { out[r.at].c.label = words.prefix(columns).joined(separator: ", ") }
        }
        for h in held {   // “Edit Details” says nothing about what it would edit
            guard let r = rows[h.row], out.indices.contains(r.at), case let row = String(out[r.at].c.label.prefix(36)), row.count > 2, !out[h.at].c.label.localizedCaseInsensitiveContains(row.prefix(12)) else { continue }
            out[h.at].c.inside = row
        }
        found.controls = tidy(out.sorted { $0.path.lexicographicallyPrecedes($1.path) }.map(\.c))
        let names = Dictionary(grouping: found.controls.indices, by: { found.controls[$0].role + "|" + found.controls[$0].label })
        for same in names.values where same.count > 1 { for i in same { found.controls[i].twin = true } }
        if found.controls.count < 4, found.controls.allSatisfy({ $0.role == "text" }) { found.late = true }
        found.seconds = Date().timeIntervalSince(begun)
        return found
    }

    /// The words of a web page below what can be seen. A page knows all of itself, so there is no need to scroll to read it.
    static func below(_ area: Control?, budget: Double = 0.15) async -> (words: [Control], whole: Bool)? {
        guard let area, let e = area.element else { return nil }
        return await AX.run(AX.pid(e)) {
            guard let page = AX.list(e, kAXChildrenAttribute).first(where: { AX.string($0, kAXRoleAttribute) == "AXWebArea" }), let seen = AX.frame(e) else { return nil }
            let end = Date().addingTimeInterval(budget)
            var out: [(c: Control, path: [Int])] = [], queue: [(e: AXUIElement, path: [Int])] = [(page, [])], at = 0, size = 0
            while at < queue.count, at < 3000, size < 5000, Date() < end {
                let (x, path) = queue[at]; at += 1
                let a = AX.all(x, wanted), role = a[kAXRoleAttribute] as? String ?? "", frame = AX.rect(a)
                if let frame, frame.height > 0, frame.maxY <= seen.maxY { continue }  // Seen, or scrolled past
                if DateBox.roles.contains(role) { continue }  // Its slashes say nothing
                if role == "AXStaticText" {
                    let own = name(a), s = own.isEmpty ? AX.text(a[kAXValueAttribute]) : own
                    if let frame, frame.width > 3, frame.minY > seen.maxY - 3, !s.isEmpty { out.append((Control(role: "text", label: s, frame: frame), path)); size += s.count }
                    continue
                }
                for (i, k) in (a[kAXChildrenAttribute] as? [AXUIElement] ?? []).enumerated() { queue.append((k, path + [i])) }
            }
            return (out.sorted { $0.path.lexicographicallyPrecedes($1.path) }.map(\.c), at >= queue.count)
        }
    }

    /// The thing with these words in it, on screen or not. The whole name beats a whole word, which beats a part: “Item 12” isn't “Item 120”.
    static func find(_ words: String, in area: AXUIElement, budget: Double = 0.8) -> (AXUIElement, String)? {
        func plain(_ s: String) -> String { " " + s.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " " }
        let want = plain(words), bits = want.split(separator: " ").map { " \($0) " }, end = Date().addingTimeInterval(budget)
        guard !bits.isEmpty else { return nil }
        var queue: [(e: AXUIElement, row: AXUIElement?)] = [(area, nil)], at = 0, best: (score: Int, e: AXUIElement, text: String)?
        var rows: [(e: AXUIElement, text: String)] = []
        while at < queue.count, at < 6000, Date() < end {
            let (e, row) = queue[at]; at += 1
            let a = AX.all(e, wanted)
            let role = a[kAXRoleAttribute] as? String ?? ""
            if role == "AXScrollBar" || a[kAXSubroleAttribute] as? String == "AXSecureTextField" { continue }
            let own = name(a), text = own.isEmpty ? AX.text(a[kAXValueAttribute]) : own
            if !text.isEmpty, text.count < 4000 {
                let t = plain(text), score = t == want ? 3 : t.contains(want) ? 2 : 0
                if score > best?.score ?? 0 { best = (score, row ?? e, text) }
                if score == 3 { break }
                if let row { if let i = rows.indices.last, CFEqual(rows[i].e, row) { rows[i].text += " " + text } else { rows.append((row, text)) } }
            }
            let inside = row ?? (role == "AXRow" ? e : nil), kids = a[kAXChildrenAttribute] as? [AXUIElement] ?? []
            // A row's own words straight after it, so they stay together
            if inside != nil { queue.insert(contentsOf: kids.map { ($0, inside) }, at: at) } else { queue += kids.map { ($0, nil) } }
        }
        if best == nil, bits.count > 1, let r = rows.first(where: { r in let t = plain(r.text); return bits.allSatisfy(t.contains) }) { return (r.e, r.text) }
        return best.map { ($0.e, $0.text) }
    }

    /// A menu is open if it holds what the keyboard is on.
    private static func top(menu e: AXUIElement) -> AXUIElement? {
        var at: AXUIElement? = e, menu: AXUIElement?
        for _ in 0..<12 {
            guard let x = at else { break }
            let role = AX.string(x, kAXRoleAttribute)
            if role == "AXMenu" { menu = x } else if !["AXMenuItem", "AXMenuBarItem"].contains(role) { break }
            at = AX.element(x, kAXParentAttribute)
        }
        return menu
    }

    /// A list or page with more to see.
    private static func area(_ e: AXUIElement, _ a: [String: Any], _ kids: [AXUIElement], _ visible: CGRect) -> Control? {
        guard let inside = kids.first, visible.height > 60, let more = more(inside, in: visible), !more.isEmpty else { return nil }
        let b = AX.all(inside, named), role = b[kAXRoleAttribute] as? String ?? ""
        let kind = role == "AXWebArea" ? "page" : ["AXTable", "AXOutline", "AXList"].contains(role) ? "list" : role == "AXTextArea" ? "text" : "area"
        let own = name(a)
        var rows: CFIndex = 0
        if ["AXTable", "AXOutline"].contains(role) { AXUIElementGetAttributeValueCount(inside, kAXRowsAttribute as CFString, &rows) }  // Only some of them are listed
        var c = Control(role: "scroll area", label: own.isEmpty ? name(b).isEmpty ? kind : name(b) : own, value: more + (rows > 0 ? "; " + whole(rows) : ""), frame: visible)
        c.element = e
        c.own = own
        return c
    }

    static func whole(_ rows: Int) -> String { "\(rows) rows in all, more than you see here" }
    static func more(_ inside: AXUIElement, in visible: CGRect) -> String? {
        AX.frame(inside).map { more(above: visible.minY - $0.minY, below: $0.maxY - visible.maxY) }
    }
    static func more(above: CGFloat, below: CGFloat) -> String { above > 12 ? below > 12 ? "more above and below" : "more above" : below > 12 ? "more below" : "" }

    /// No control twice, and a name from the words beside it for one that has none.
    static func tidy(_ all: [Control]) -> [Control] {
        var out: [Control] = []
        for var c in all {
            if c.label.isEmpty, ["field", "menu button", "checkbox", "switch", "option", "slider"].contains(c.role) {
                func gap(_ t: Control) -> CGFloat? {
                    let a = t.frame, b = c.frame
                    if abs(a.midY - b.midY) < 12 { let d = c.role == "checkbox" || c.role == "option" ? a.minX - b.maxX : b.minX - a.maxX; return d > -4 && d < 160 ? max(0, d) : nil }
                    let d = b.minY - a.maxY
                    return d > -4 && d < 24 && a.minX < b.maxX && a.maxX > b.minX ? 40 + d : nil
                }
                c.label = all.filter { $0.role == "text" && $0.label.count < 60 }.compactMap { t in gap(t).map { ($0, t.label) } }.min { $0.0 < $1.0 }?.1.trimmingCharacters(in: CharacterSet(charactersIn: ": ")) ?? ""
            }
            if c.label.isEmpty, c.role == "menu button" { (c.label, c.value) = (c.value, "") }
            if c.label.isEmpty, c.role != "field" { continue }
            if let i = out.firstIndex(where: { $0.role == c.role && $0.label == c.label && abs($0.frame.midX - c.frame.midX) < 3 && abs($0.frame.midY - c.frame.midY) < 3 }) {
                if c.focused { out[i].focused = true }
                continue
            }
            out.append(c)
        }
        // Words that only repeat the name of the control beside them.
        return out.filter { t in t.role != "text" || !t.value.isEmpty || !out.contains { $0.role != "text" && $0.role != "scroll area" && $0.label == t.label.trimmingCharacters(in: CharacterSet(charactersIn: ": ")) && $0.frame.insetBy(dx: -60, dy: -30).intersects(t.frame) } }
    }

    static func name(_ a: [String: Any]) -> String {
        for k in [kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute, kAXHelpAttribute] as [String] { let s = AX.text(a[k]); if !s.isEmpty { return s } }
        return ""
    }

    /// The control as it is this instant.
    struct Live { var frame: CGRect, value: String, enabled: Bool, role: String, secret: Bool }
    enum Still { case here(Live), changed, gone, silent }

    static func check(_ c: Control, _ e: AXUIElement) -> Still {
        var v: CFArray?
        let r = AXUIElementCopyMultipleAttributeValues(e, named as CFArray, AXCopyMultipleAttributeOptions(), &v)
        if r == .cannotComplete { return .silent }
        guard r == .success, let list = v as? [Any] else { return .gone }
        let a = Dictionary(zip(named, list), uniquingKeysWith: { a, _ in a })
        guard let role = a[kAXRoleAttribute] as? String, let frame = AX.rect(a), frame.width > 0, frame.height > 0 else { return .gone }  // Dead web elements answer with nothing
        // Lists reuse their rows for other contents, so a row is known by its words.
        let same = c.role == "row" ? c.own.isEmpty ? words(e).joined(separator: ", ") == c.label : name(a) == c.own : c.role == "text" ? [name(a), AX.text(a[kAXValueAttribute])].contains(c.label) : name(a) == c.own
        guard same else { return .changed }
        let secret = a[kAXSubroleAttribute] as? String == "AXSecureTextField", date = DateBox.roles.contains(role) ? DateBox.holds(e) : nil
        return .here(Live(frame: frame, value: secret ? "" : date ?? (a[kAXValueAttribute] as? String) ?? AX.text(a[kAXValueAttribute]), enabled: a[kAXEnabledAttribute] as? Bool != false, role: role, secret: secret))
    }

    /// As much of a row as is read. A table's last column can be the one that matters.
    private static let columns = 12

    /// The words inside a row, which rarely has a name of its own.
    private static func words(_ e: AXUIElement) -> [String] {
        var found: [Word] = [], queue: [(AXUIElement, [Int])] = [(e, [])], at = 0
        while at < queue.count, at < 60 {
            let (x, path) = queue[at]; at += 1
            let a = AX.all(x, wanted), kind = roles[a[kAXRoleAttribute] as? String ?? ""]
            if at > 1, kind == "text" || kind == "field", a[kAXSubroleAttribute] as? String != "AXSecureTextField" {
                let own = name(a), v = AX.text(a[kAXValueAttribute]), s = v.isEmpty ? own : v
                if !s.isEmpty { found.append(Word(path: path, text: String(s.prefix(80)), at: AX.rect(a) ?? .zero)) }
            }
            if path.count < 9 { for (i, c) in (a[kAXChildrenAttribute] as? [AXUIElement] ?? []).enumerated() { queue.append((c, path + [i])) } }
        }
        return Array(Word.inOrder(found).prefix(columns))
    }
}
