import AppKit

/// Synthetic mouse and keyboard. Events are tagged so real user input can be told apart.
enum Hands {
    static let tag: Int64 = 0x534B594C

    static func point(_ a: Action) throws -> CGPoint {
        guard let x = a.x, let y = a.y, (0...1000).contains(x), (0...1000).contains(y) else {
            throw ModelError("\(a.action.rawValue) without valid coordinates")
        }
        let b = Screen.frame
        return CGPoint(x: b.minX + Double(x) / 1000 * b.width, y: b.minY + Double(y) / 1000 * b.height)
    }

    static func perform(_ a: Action) async throws -> String? {
        switch a.action {
        case .click: try await click(try point(a), held: a.held)
        case .double_click: try await click(try point(a), count: 2)
        case .right_click: try await click(try point(a), right: true)
        case .type: try await type(a.text ?? "")
        case .key: try key(a.text ?? "")
        case .scroll:
            mouse(.mouseMoved, try point(a))
            let up = a.text?.lowercased() == "up"
            post(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: up ? 10 : -10, wheel2: 0, wheel3: 0))
        case .open_app:
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            p.arguments = ["-a", a.text ?? ""]
            let code: Int32 = try await withCheckedThrowingContinuation { c in
                p.terminationHandler = { c.resume(returning: $0.terminationStatus) }
                do { try p.run() } catch { p.terminationHandler = nil; c.resume(throwing: error) }
            }
            if code != 0 { throw ModelError("no app called “\(a.text ?? "")” is installed on this Mac") }
        case .window: return try await Desk.perform(a.text ?? "", on: a.target)
        case .wait: try await Task.sleep(for: .milliseconds(500))
        case .fill, .ask, .done, .use, .draw, .menu, .drag: break  // The agent splits fill into a click, select all and typing
        }
        return nil
    }

    private static func post(_ e: CGEvent?) {
        e?.setIntegerValueField(.eventSourceUserData, value: tag)
        e?.post(tap: .cghidEventTap)
    }

    /// Corners can be set to lock the screen or show the desktop, so the pointer never goes into one.
    static func clear(_ p: CGPoint, of displays: [CGRect]) -> CGPoint {
        let gap = 8.0
        guard let d = displays.first(where: { $0.insetBy(dx: -1, dy: -1).contains(p) }),
              min(p.x - d.minX, d.maxX - p.x) < gap, min(p.y - d.minY, d.maxY - p.y) < gap else { return p }
        return CGPoint(x: min(max(p.x, d.minX + gap), d.maxX - gap), y: min(max(p.y, d.minY + gap), d.maxY - gap))
    }
    private static var displays: [CGRect] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &n)
        return ids.prefix(Int(n)).map(CGDisplayBounds)
    }

    private static func mouse(_ t: CGEventType, _ p: CGPoint, button: CGMouseButton = .left, count: Int = 1, held: CGEventFlags = []) {
        let p = clear(p, of: displays)
        let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: button)
        e?.flags = held
        if t != .mouseMoved { e?.setIntegerValueField(.mouseEventClickState, value: Int64(count)) }
        post(e)
    }

    static func click(_ p: CGPoint, count: Int = 1, right: Bool = false, held: CGEventFlags = []) async throws {
        if !Outside.boxes().contains(where: { $0.frame.contains(p) }) { try await Desk.bringForward(at: p) }  // Bringing up what is under an open menu would close it
        mouse(.mouseMoved, p)
        try await Task.sleep(for: .milliseconds(20))
        for n in 1...count {
            mouse(right ? .rightMouseDown : .leftMouseDown, p, button: right ? .right : .left, count: n, held: held)
            mouse(right ? .rightMouseUp : .leftMouseUp, p, button: right ? .right : .left, count: n, held: held)
        }
    }

    static func type(_ text: String, gap: Double = 0.004) async throws {
        // One character per event: some apps drop longer strings.
        for ch in text {
            try Task.checkCancellation()
            if ch == "\n" { press(36, []); continue }
            let units = Array(String(ch).utf16)
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
                e?.flags = []
                e?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                post(e)
            }
            try await Task.sleep(for: .seconds(gap))
        }
    }

    private static func press(_ code: CGKeyCode, _ flags: CGEventFlags) {
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
            e?.flags = flags
            post(e)
        }
    }

    static func wheel(at p: CGPoint, by pixels: Int) {
        mouse(.mouseMoved, p)
        post(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(-pixels), wheel2: 0, wheel3: 0))
    }

    /// Presses, moves there in small steps, as apps expect, and always lets go.
    static func drag(from a: CGPoint, to b: CGPoint) async throws {
        try await Desk.bringForward(at: a)
        mouse(.mouseMoved, a)
        try await Task.sleep(for: .milliseconds(20))
        mouse(.leftMouseDown, a)
        var at = a
        defer { mouse(.leftMouseUp, at) }
        try await Task.sleep(for: .milliseconds(60))
        for p in path(a, b) { at = p; mouse(.leftMouseDragged, p); try await Task.sleep(for: .milliseconds(12)) }
        try await Task.sleep(for: .milliseconds(80))  // Some targets only open up once the pointer rests on them
    }
    static func path(_ a: CGPoint, _ b: CGPoint) -> [CGPoint] {
        let n = max(8, min(24, Int(hypot(b.x - a.x, b.y - a.y) / 20)))
        return (1...n).map { i in let t = Double(i) / Double(n), k = t * t * (3 - 2 * t); return CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k) }
    }

    /// “arrow_left”, “Left Arrow” and “page_down” by the names used here.
    static func plain(_ combo: String) -> String {
        combo.split(separator: "+").map { part in
            let p = part.trimmingCharacters(in: .whitespaces).lowercased()
            guard codes[p] == nil else { return p }
            let bare = p.replacingOccurrences(of: "arrow", with: "").replacingOccurrences(of: "bar", with: "").filter(\.isLetter)
            return codes[bare] != nil ? bare : p
        }.joined(separator: "+")
    }

    static func key(_ combo: String) throws {
        var flags: CGEventFlags = []
        var code: CGKeyCode?
        for part in combo.lowercased().split(separator: "+").map({ $0.trimmingCharacters(in: .whitespaces) }) {
            switch part {
            case "cmd", "command": flags.insert(.maskCommand)
            case "shift": flags.insert(.maskShift)
            case "alt", "option", "opt": flags.insert(.maskAlternate)
            case "ctrl", "control": flags.insert(.maskControl)
            default: code = codes[part]
            }
        }
        guard let code else { throw ModelError("Unknown key “\(combo)”") }
        press(code, flags)
    }

    // US layout.
    static let codes: [String: CGKeyCode] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13,
        "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25,
        "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "l": 37, "j": 38,
        "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "`": 50,
        "return": 36, "enter": 36, "tab": 48, "space": 49, "delete": 51, "backspace": 51, "escape": 53, "esc": 53,
        "left": 123, "right": 124, "down": 125, "up": 126, "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
    ]
}

/// The last resort: a pointer and a keyboard. The practice windows bring their own.
@MainActor protocol Touch {
    func click(_ p: CGPoint, count: Int, right: Bool, held: CGEventFlags) async throws
    func type(_ text: String, slowly: Bool) async throws
    func key(_ combo: String) throws
    func wheel(at p: CGPoint, by pixels: Int)
    func drag(from a: CGPoint, to b: CGPoint) async throws
    var opensMenus: Bool { get }
}

extension Touch {
    func click(_ p: CGPoint, count: Int, right: Bool) async throws { try await click(p, count: count, right: right, held: []) }
}

struct RealTouch: Touch {
    func click(_ p: CGPoint, count: Int, right: Bool, held: CGEventFlags) async throws { try await Hands.click(p, count: count, right: right, held: held) }
    func type(_ text: String, slowly: Bool) async throws { try await Hands.type(text, gap: slowly ? 0.008 : 0.001) }
    func key(_ combo: String) throws { try Hands.key(combo) }
    func wheel(at p: CGPoint, by pixels: Int) { Hands.wheel(at: p, by: pixels) }
    func drag(from a: CGPoint, to b: CGPoint) async throws { try await Hands.drag(from: a, to: b) }
    var opensMenus: Bool { true }
}

/// Hears when an app's interface changes.
@MainActor final class Watch {
    private static let strong = [kAXValueChangedNotification, kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification, kAXWindowCreatedNotification,
                                 kAXTitleChangedNotification, kAXSheetCreatedNotification, kAXMenuOpenedNotification, kAXMenuClosedNotification, kAXSelectedRowsChangedNotification,
                                 kAXSelectedChildrenChangedNotification, kAXRowCountChangedNotification, kAXRowExpandedNotification, kAXRowCollapsedNotification, kAXWindowMiniaturizedNotification,
                                 "AXLoadComplete", "AXExpandedChanged", "AXLiveRegionChanged", "AXInvalidStatusChanged"] as [String]
    private static let weak = [kAXFocusedUIElementChangedNotification, kAXCreatedNotification, kAXUIElementDestroyedNotification, "AXLayoutComplete", "AXLayoutChanged"] as [String]  // Pressing anything moves the focus and redraws something, so these only say it is worth looking

    private var observer: AXObserver?
    private(set) var pid: pid_t = 0
    private(set) var count = 0, hints = 0, last = Date.distantPast
    private(set) var names: [String: Int] = [:]  // What has been heard, for the tests

    func follow(_ new: pid_t) async {
        guard new != pid else { return }
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        (observer, pid) = (nil, new)
        if new == AX.me { return }  // Listening to our own windows can lock up while one of them is being pressed. Looking often enough does instead
        let me = Unmanaged.passUnretained(self).toOpaque()
        let made: AXObserver? = await AX.run(new) {
            var o: AXObserver?
            guard AXObserverCreate(new, { _, _, name, info in
                guard let info else { return }
                let watch = Unmanaged<Watch>.fromOpaque(info).takeUnretainedValue(), name = name as String
                MainActor.assumeIsolated { watch.hear(name) }
            }, &o) == .success, let o else { return nil }
            let app = AXUIElementCreateApplication(new)
            for n in Self.strong + Self.weak where AXObserverAddNotification(o, app, n as CFString, me) == .cannotComplete { return nil }  // Too busy to ask now
            return o
        }
        guard pid == new else { return }
        guard let made else { pid = 0; return }  // Try again next time
        observer = made
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(made), .commonModes)
    }

    private func hear(_ name: String) {
        names[name, default: 0] += 1
        if Self.weak.contains(name) { hints += 1 } else { count += 1; last = Date() }
    }

    /// Waits for the next thing to be heard.
    func next(within seconds: Double) async -> Bool {
        let was = count + hints, end = Date().addingTimeInterval(seconds)
        while count + hints == was { if Date() > end || Task.isCancelled { return false }; try? await Task.sleep(for: .milliseconds(5)) }
        return true
    }

    deinit { if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) } }
}

/// Works controls directly through Accessibility, reads back what happened, and reaches for the pointer only when an app won't listen.
@MainActor final class Reach {
    private let touch: Touch
    let watch = Watch()
    /// Where controls may be, for finding one again.
    var room = CGRect.zero
    private var marked = Date.distantPast, before = Shape(), heardBefore = 0, known = false  // As things were just before the last step, and whether it is already known to have worked
    private var ignored = ""        // The control that did nothing last time
    private var opened: Target?  // The menu button pressed last
    private var bare: Set<String> = []
    private var commands: [pid_t: (list: [Command], at: Date)] = [:]
    private(set) var lastRead = 0.0
    private(set) var pageless = false  // A browser that hasn't handed over its page

    init(touch: Touch? = nil) { self.touch = touch ?? RealTouch() }

    // MARK: Looking

    var said = ""                        // What the user wants
    private var idle: Set<CGWindowID> = [], raised: Set<CGWindowID> = []  // Menus and panels already there before the last step, and those that steps brought up
    private func popped() -> Bool { Outside.boxes().contains { !idle.contains($0.id) } }

    /// Whatever can be reached now: an open menu first, then the front window, then icons on the desktop or in the menu bar if they are meant.
    func controls(of pid: pid_t?, in room: CGRect) async -> [Control] {
        self.room = room
        if pid == nil { pageless = false }
        var out = pid == nil ? [] : await inside(of: pid!, in: room)
        let open = Outside.boxes()
        raised.formUnion(open.map(\.id).filter { !idle.contains($0) }); raised.formIntersection(open.map(\.id))
        if !out.contains(where: { $0.role == "menu item" }) {
            var over: [Control] = []
            for b in open where b.menu || raised.contains(b.id) { over += await Outside.contents(of: b, in: room) }
            if over.isEmpty, open.contains(where: \.menu) { pageless = true }  // Open, but it can't be read: show the picture
            out = over + out
        }
        guard !said.isEmpty else { return out }
        async let icons = Outside.icons(), desk = Outside.desktop(in: room)
        return await out + Outside.wanted(icons + desk, by: said).prefix(60)
    }

    /// What the front window holds. A page that hands over its contents late is waited for, once.
    private func inside(of pid: pid_t, in room: CGRect) async -> [Control] {
        await Labels.wake(pid)
        await watch.follow(pid)
        let app = AXUIElementCreateApplication(pid)
        let browser = Labels.isBrowser(pid)
        func look() async -> Labels.Found {
            var f = await AX.run(pid) { Labels.look(app, in: room) }
            pageless = browser && !f.page
            if pageless { f.late = true }  // Its buttons come long before its page
            return f
        }
        var found = await look()
        lastRead = found.seconds
        guard found.late else { return found.controls }
        let key = "\(pid) " + (await AX.run(pid) { AX.front(app).map { AX.string($0, kAXTitleAttribute) } ?? "" })
        guard !bare.contains(key) else { return found.controls }
        let end = Date().addingTimeInterval(1.5)
        while found.late, Date() < end, !Task.isCancelled {
            if await watch.next(within: 0.1) { try? await Task.sleep(for: .milliseconds(15)) }  // Some apps never say, so look anyway
            found = await look()
        }
        if found.late { bare.insert(key) }  // It really is that empty
        return found.controls
    }

    // MARK: Waiting

    /// A picture of the front window in numbers: enough to tell that something changed. If time ran out only the nearest part counts.
    private struct Shape {
        var near = 0, all = 0
        func differs(from o: Shape) -> Bool { all != 0 && o.all != 0 ? all != o.all : near != 0 && o.near != 0 && near != o.near }
    }
    private nonisolated static func shape(_ pid: pid_t) -> Shape {
        var h = Hasher(), n = 0, out = Shape()
        let app = AXUIElementCreateApplication(pid), end = Date().addingTimeInterval(0.05)
        guard let w = AX.front(app) else { return out }
        h.combine(AX.list(app, kAXWindowsAttribute).count)
        var queue = [w]
        while n < queue.count, n < 300 {
            if Date() > end { return out }
            let a = AX.all(queue[n], [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXValueAttribute, kAXChildrenAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXSelectedAttribute, kAXEnabledAttribute]); n += 1
            var kids = a[kAXChildrenAttribute] as? [AXUIElement] ?? []
            let role = AX.text(a[kAXRoleAttribute])
            if role == "AXTable" || role == "AXOutline" { let seen = AX.list(queue[n - 1], kAXVisibleRowsAttribute); if !seen.isEmpty { kids = seen } }
            if ["AXCloseButton", "AXMinimizeButton", "AXZoomButton", "AXFullScreenButton"].contains(a[kAXSubroleAttribute] as? String ?? "") { continue }  // These come and go by themselves
            for k in [kAXRoleAttribute, kAXTitleAttribute, kAXValueAttribute] { h.combine(AX.text(a[k])) }
            h.combine(kids.count); h.combine(a[kAXSelectedAttribute] as? Bool); h.combine(a[kAXEnabledAttribute] as? Bool)
            if let r = AX.rect(a) { h.combine(Int(r.minX)); h.combine(Int(r.minY)); h.combine(Int(r.width)); h.combine(Int(r.height)) }
            queue += kids.prefix(60)
            if n == 40 { out.near = h.finalize(); h = Hasher(); h.combine(out.near) }
        }
        out.all = h.finalize()
        return out
    }

    /// Remembers how things are, just before a step.
    func mark(_ pid: pid_t?) async {
        let open = Set(Outside.boxes().map(\.id))
        raised.formUnion(open.subtracting(idle)); raised.formIntersection(open)
        idle = open
        guard let pid else { (marked, before, known) = (Date(), Shape(), false); return }
        await watch.follow(pid)
        before = await AX.run(pid) { Self.shape(pid) }
        (marked, heardBefore, known) = (Date(), watch.count, false)
    }

    private func changed(_ pid: pid_t) async -> Bool {
        if watch.count != heardBefore || popped() { return true }
        let now = await AX.run(pid) { Self.shape(pid) }
        return now.differs(from: before)
    }

    /// Waits up to `seconds` for a first sign that the last step did something.
    private func reacts(_ pid: pid_t, within seconds: Double) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        repeat {
            if await changed(pid) { return true }
            for _ in 0..<5 where watch.count == heardBefore { try? await Task.sleep(for: .milliseconds(6)) }
        } while Date() < end && !Task.isCancelled
        return await changed(pid)
    }

    /// Back as soon as something has changed and then nothing more has for a moment. Things that never rest, like a playing video, are waited for no longer than 0.4 seconds.
    func settle(max: Double, quiet: Double = 0.06, front: () -> pid_t?) async -> Bool {
        let start = Date(), was = watch.pid
        var reacted = known ? start : watch.count != heardBefore ? start : nil as Date?
        var latest = reacted.map { _ in Swift.max(watch.last, marked) } ?? .distantPast, shape = before, heard = watch.count
        while !Task.isCancelled {
            let now = Date()
            if let pid = front(), pid != was, reacted == nil || watch.pid != pid {  // Another app came forward
                await watch.follow(pid)
                (reacted, latest, heard, shape) = (reacted ?? now, now, watch.count, Shape())
            }
            if watch.count != heard { heard = watch.count; latest = watch.last; reacted = reacted ?? now }
            if let r = reacted, now.timeIntervalSince(latest) >= quiet || now.timeIntervalSince(r) > 0.4 { return true }
            if now.timeIntervalSince(start) >= max { return reacted != nil }
            if reacted == nil, watch.pid != 0 {
                let pid = watch.pid, s = await AX.run(pid) { Self.shape(pid) }
                if s.differs(from: shape) { (reacted, latest) = (Date(), Date()) }
            }
            // Looks again at once when told something moved, and now and then when not.
            let hints = watch.hints
            for _ in 0..<(reacted == nil ? 6 : 1) where watch.hints == hints && watch.count == heard { try? await Task.sleep(for: .milliseconds(7)) }
        }
        return reacted != nil
    }

    // MARK: Acting

    func act(_ a: Action, on c: Control?) async throws -> Outcome {
        if a.action == .key, a.text?.lowercased() == "escape", panel != nil, await putAway() { return Outcome(proof: .reacted, note: "closed the panel, keeping what was changed in it", mouse: true) }
        guard let c, c.element != nil, [.click, .double_click, .right_click, .fill, .type, .scroll, .key].contains(a.action) else {
            let note = try await perform(a)
            return Outcome(proof: a.action == .window ? .confirmed : .unknown, note: note ?? "", mouse: ![.window, .open_app, .wait].contains(a.action))
        }
        if a.action == .scroll { return try await scroll(c, a.text ?? "down") }
        let t = try await find(c), again = ignored == Self.key(c)
        ignored = ""
        var out: Outcome
        switch a.action {
        case .right_click: out = try await menu(t)
        case .double_click:
            if t.actions.contains("AXOpen") { out = try await press(t, "AXOpen", verb: "opened") } else { out = try await click(t, count: 2) }
        case .fill:
            out = try await fill(t, a.text ?? "")
            // A page of writing is one field. Filling in its body after its title leaves only the body
            let was = Self.plain(t.live.value), now = Self.plain(a.text ?? "")
            if t.live.role == "AXTextArea", !t.live.secret, was.count > 2, !now.isEmpty, wrote == was, !Reach.loose(now).contains(Reach.loose(was)) {
                out = Outcome(proof: .unknown, note: out.note + ". This replaced “\(was.prefix(120))”, typed there a moment ago, which is gone now. If that belongs there too, fill in all of it together", mouse: out.mouse)
            }
            wrote = now
        case .type: out = try await type(t, a.text ?? "")
        case .key:
            _ = await focus(t)
            try await forward(t)
            try touch.key(a.text ?? "")
            out = Outcome(proof: .unknown, note: "pressed \(a.text ?? "")", mouse: true)
        default:
            if !a.held.isEmpty { out = try await extend(t, a.held) } else if again { out = try await click(t) } else {
                switch c.role {
                case "field": out = try await enter(t)
                case "row": out = try await select(t)
                default:
                    if c.role == "menu button", !touch.opensMenus { throw ModelError("menus don't open in practice windows. Use fill with the name of the option") }
                    let verb = t.actions.contains(kAXPressAction) ? kAXPressAction : t.actions.contains(kAXPickAction) ? kAXPickAction : nil
                    let from = c.role == "menu item" ? await chooser(offering: t) : nil
                    out = if let verb { try await press(t, verb, verb: "pressed") } else { try await click(t) }
                    if c.role == "menu button" { opened = t }
                    if let from { out = try await chosen(t, from: from, out) }
                }
            }
        }
        if out.proof == .nothing { ignored = Self.key(c) }
        else if !t.web, a.action == .fill || ["checkbox", "switch", "option", "slider"].contains(c.role) {
            let e = t.e
            if let p = await AX.run(t.pid, { AX.holder(of: e, where: { $0 == "AXPopover" }) }) { panel = (p, t.pid) }
        }
        known = out.proof == .confirmed || out.proof == .reacted
        return out
    }

    /// What it last filled in, to notice when it writes over its own words.
    private var wrote = ""
    /// A small panel something was changed in. Some apps keep the change only once it closes.
    private var panel: (e: AXUIElement, pid: pid_t)?
    /// Closes that panel, if it is still open. True if it did.
    func putAway() async -> Bool {
        guard let p = panel else { return false }
        panel = nil
        func open() -> Bool { AX.frame(p.e).map { $0.width > 0 } ?? false }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == p.pid, await AX.run(p.pid, open) else { return false }
        // Escape would throw away what was typed. Clicking beside it keeps it, so this looks for a bare spot along the top of the window
        let app = AXUIElementCreateApplication(p.pid)
        let spot = await AX.run(p.pid) { () -> CGPoint? in
            guard let w = AX.holder(of: p.e, where: { $0 == "AXWindow" }).flatMap(AX.frame) ?? AX.front(app).flatMap(AX.frame), let box = AX.frame(p.e) else { return nil }
            for y in [12.0, 26] { for part in [0.5, 0.4, 0.6, 0.3, 0.7, 0.25] {
                let at = CGPoint(x: w.minX + w.width * part, y: w.minY + y)
                var hit: AXUIElement?
                guard !box.insetBy(dx: -8, dy: -8).contains(at), AXUIElementCopyElementAtPosition(app, Float(at.x), Float(at.y), &hit) == .success, let hit else { continue }
                if ["AXWindow", "AXToolbar", "AXGroup", "AXSplitGroup", "AXStaticText", "AXPopover"].contains(AX.string(hit, kAXRoleAttribute)) { return at }
            } }
            return nil
        }
        guard let spot, (try? await touch.click(spot, count: 1, right: false)) != nil else { return false }
        return await wait(p.pid, 0.8) { !open() }
    }

    private func perform(_ a: Action) async throws -> String? {
        try Task.checkCancellation()
        switch a.action {
        case .click: try await touch.click(Hands.point(a), count: 1, right: false, held: a.held)
        case .double_click: try await touch.click(Hands.point(a), count: 2, right: false)
        case .right_click: try await touch.click(Hands.point(a), count: 1, right: true)
        case .type: try await touch.type(a.text ?? "", slowly: false)
        case .key: try touch.key(a.text ?? "")
        case .scroll: let p = try Hands.point(a); touch.wheel(at: p, by: a.text?.lowercased() == "up" ? -400 : 400)
        case .fill:
            try await touch.click(Hands.point(a), count: 1, right: false)
            try await Task.sleep(for: .milliseconds(60))
            try touch.key("cmd+a")
            if let t = a.text, !t.isEmpty { try await touch.type(t, slowly: false) } else { try touch.key("delete") }
        default: return try await Hands.perform(a)
        }
        return nil
    }

    private static func key(_ c: Control) -> String { "\(c.role)|\(c.label)" }

    /// A control that was checked a moment ago.
    private struct Target {
        var c: Control, e: AXUIElement, pid: pid_t, live: Labels.Live, actions: [String], web: Bool
        var name: String { (c.label.isEmpty ? "the \(c.role)" : "“\(c.label.prefix(60))”") + (c.inside.isEmpty ? "" : " of “\(c.inside)”") }
    }

    /// Makes sure it is still the same thing, finding it again if the app has redrawn it. Throws before anything is pressed.
    private func find(_ c: Control) async throws -> Target {
        let pid = AX.pid(c.element!), room = room
        if Outside.holds(c) {  // Known by the thing itself: a battery's name changes as it drains
            let e = c.element!
            guard let frame = await AX.run(pid, { AX.frame(e) }) else { throw ModelError("“\(c.label.prefix(60))” is no longer there, so nothing was pressed") }
            return Target(c: c, e: e, pid: pid, live: Labels.Live(frame: frame, value: c.value, enabled: true, role: c.role, secret: false), actions: await AX.run(pid) { c.actions }, web: false)
        }
        func check(_ c: Control) async -> Labels.Still { await AX.run(pid) { Labels.check(c, c.element!) } }
        func ready(_ c: Control, _ l: Labels.Live) async throws -> Target {
            let target = Target(c: c, e: c.element!, pid: pid, live: l, actions: await AX.run(pid) { c.actions }, web: c.web)
            if !l.enabled { throw ModelError("\(target.name) is greyed out, so nothing was pressed") }
            try Task.checkCancellation()  // They may have said stop while the app was answering
            return target
        }
        var still = await check(c)
        if case .silent = still { try await Task.sleep(for: .milliseconds(300)); still = await check(c) }
        switch still {
        case .here(let l): return try await ready(c, l)
        case .silent: throw ModelError("the app isn't answering, so nothing was pressed")
        case .gone, .changed: break
        }
        let fresh = await AX.run(pid) { Labels.look(AXUIElementCreateApplication(pid), in: room).controls }
        let same = fresh.filter { $0.role == c.role && $0.label == c.label && $0.element != nil }
        func far(_ x: Control) -> CGFloat { hypot(x.frame.midX - c.frame.midX, x.frame.midY - c.frame.midY) }
        let name = c.label.isEmpty ? "the \(c.role)" : "“\(c.label.prefix(60))”"
        // Each row had its own, and this one's is gone. The one there now belongs to another row.
        if c.twin { throw ModelError("\(name) is gone, and the others with that name belong to other things, so nothing was pressed") }
        guard let best = same.count == 1 ? same[0] : same.filter({ far($0) < 8 }).first else {
            if same.count > 1 { throw ModelError("\(name) is gone and \(same.count) others have that name now, so nothing was pressed") }
            let now = fresh.filter { $0.role == c.role && far($0) < 8 }.first.map { " “\($0.label.prefix(60))” is there now." } ?? ""
            throw ModelError("\(name) is no longer there, so nothing was pressed.\(now)")
        }
        guard case .here(let l) = await check(best) else { throw ModelError("\(name) keeps changing, so nothing was pressed") }
        return try await ready(best, l)
    }

    /// Waits for something that should be true within moments.
    private func wait(_ pid: pid_t, _ seconds: Double, _ ok: @escaping () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !(await AX.run(pid, ok)) { if Date() > end || Task.isCancelled { return false }; try? await Task.sleep(for: .milliseconds(6)) }
        return true
    }

    private func press(_ t: Target, _ action: String, verb: String) async throws -> Outcome {
        final class Reply { var error: AXError? }
        let reply = Reply(), e = t.e
        // Some apps only answer once the menu or dialog this opens is closed again, so don't wait for them if something is already happening.
        let going = Task { let r = await AX.run(t.pid) { AXUIElementSetMessagingTimeout(e, 1.5); return AXUIElementPerformAction(e, action as CFString) }; reply.error = r }
        var beats = 0
        while reply.error == nil { beats += 1; if watch.count != heardBefore || (beats % 6 == 0 && popped()) { try? await Task.sleep(for: .milliseconds(20)); break }; try? await Task.sleep(for: .milliseconds(3)) }
        _ = going
        let toggles = ["checkbox", "switch", "option", "tab"].contains(t.c.role), old = t.live.value
        if toggles, await wait(t.pid, 0.2, { AX.text(AX.get(e, kAXValueAttribute)) != old }) {
            let v = await AX.run(t.pid) { AX.text(AX.get(e, kAXValueAttribute)) }
            return Outcome(proof: .confirmed, note: "\(t.name) is now \(t.c.role == "tab" || t.c.role == "option" ? "selected" : v == "1" ? "on" : v == "0" ? "off" : v == "2" ? "partly on" : "changed")")
        }
        if await reacts(t.pid, within: 0.25) { return Outcome(proof: .reacted, note: "\(verb) \(t.name)") }
        // Only a plain refusal earns a real click. Anything else may have gone through, and twice could send it twice.
        if let r = reply.error, [.actionUnsupported, .notImplemented, .attributeUnsupported, .illegalArgument, .invalidUIElement].contains(r) { return try await click(t) }
        if toggles, old == "1", t.c.role != "checkbox", t.c.role != "switch" { return Outcome(proof: .confirmed, note: "\(t.name) was already selected") }
        return Outcome(proof: .nothing, note: "\(verb) \(t.name), but nothing has reacted yet")
    }

    /// Where it can be touched: its own box, less whatever a scroll area or the window cuts off.
    private func middle(_ t: Target) async throws -> CGPoint {
        func seen() async -> CGRect? {
            await AX.run(t.pid) {
                guard var r = AX.frame(t.e) else { return nil }
                var at = AX.element(t.e, kAXParentAttribute)
                for _ in 0..<25 {
                    guard let x = at else { break }
                    let role = AX.string(x, kAXRoleAttribute)
                    if ["AXScrollArea", "AXWebArea", "AXWindow"].contains(role), let f = AX.frame(x) { r = r.intersection(f); if r.isNull { return nil } }
                    if ["AXWindow", "AXSheet", "AXPopover"].contains(role) { break }
                    at = AX.element(x, kAXParentAttribute)
                }
                return r.width > 2 && r.height > 2 ? r : nil
            }
        }
        if let r = await seen() { return CGPoint(x: r.midX, y: r.midY) }
        await AX.run(t.pid) { _ = AXUIElementPerformAction(t.e, "AXScrollToVisible" as CFString) }
        try await Task.sleep(for: .milliseconds(60))
        guard let r = await seen() else { throw ModelError("\(t.name) is out of sight, so nothing was pressed") }
        return CGPoint(x: r.midX, y: r.midY)
    }

    private func click(_ t: Target, count: Int = 1, right: Bool = false) async throws -> Outcome {
        if t.c.role == Outside.desk, t.c.value == Outside.covered { throw ModelError("\(t.name) is under a window, so nothing was pressed. right_click and double_click reach it, or minimize the window first") }
        try await touch.click(middle(t), count: count, right: right)
        let ok = await reacts(t.pid, within: 0.25)
        return Outcome(proof: ok ? .reacted : .nothing, note: "\(right ? "right-clicked" : count > 1 ? "double-clicked" : "clicked") \(t.name)\(ok ? "" : ", but nothing has reacted yet")", mouse: true)
    }

    private func menu(_ t: Target) async throws -> Outcome {
        guard touch.opensMenus else { throw ModelError("menus don't open in practice windows") }
        guard t.actions.contains(kAXShowMenuAction) else { return try await click(t, right: true) }
        let out = try await press(t, kAXShowMenuAction, verb: "opened the menu of")
        return out.proof == .nothing ? try await click(t, right: true) : out
    }

    /// Adds to what is selected, or takes from it. Only a real click with the key held does that everywhere.
    private func extend(_ t: Target, _ held: CGEventFlags) async throws -> Outcome {
        let e = t.e
        func on() -> Bool { AX.flag(e, kAXSelectedAttribute) == true }
        let was = await AX.run(t.pid, on)
        try await touch.click(middle(t), count: 1, right: false, held: held)
        if await wait(t.pid, 0.25, { on() != was }) { return Outcome(proof: .confirmed, note: was ? "\(t.name) is no longer selected" : "\(t.name) is selected too", mouse: true) }
        return Outcome(proof: .unknown, note: "clicked \(t.name) with \(held.contains(.maskShift) ? "shift" : "cmd") held", mouse: true)
    }

    private func select(_ t: Target) async throws -> Outcome {
        let e = t.e
        func on() -> Bool { AX.flag(e, kAXSelectedAttribute) == true }
        if await AX.run(t.pid, on) { return Outcome(proof: .confirmed, note: "\(t.name) was already selected") }
        let may = await AX.run(t.pid) { AX.settable(e, kAXSelectedAttribute) }
        if may {
            await AX.run(t.pid) { _ = AX.set(e, kAXSelectedAttribute, kCFBooleanTrue) }
            if await wait(t.pid, 0.12, on) { return Outcome(proof: .confirmed, note: "\(t.name) is selected") }
        }
        if await AX.run(t.pid, { AX.element(e, kAXParentAttribute).map { AX.set($0, kAXSelectedRowsAttribute, [e] as CFArray) == .success } ?? false }), await wait(t.pid, 0.12, on) {
            return Outcome(proof: .confirmed, note: "\(t.name) is selected")
        }
        return t.actions.contains(kAXPressAction) ? try await press(t, kAXPressAction, verb: "pressed") : try await click(t)
    }

    /// Puts typing there. The app's own word for where typing goes is the proof.
    private func focus(_ t: Target) async -> Bool {
        let e = t.e, app = AXUIElementCreateApplication(t.pid)
        func on() -> Bool { AX.flag(e, kAXFocusedAttribute) == true || AX.element(app, kAXFocusedUIElementAttribute).map { CFEqual($0, e) } ?? false }
        if await AX.run(t.pid, on) { return true }
        await AX.run(t.pid) { _ = AX.set(e, kAXFocusedAttribute, kCFBooleanTrue) }
        let active = t.pid == AX.me || NSWorkspace.shared.frontmostApplication?.processIdentifier == t.pid  // An app in the background never admits to having the keyboard
        return await wait(t.pid, active || t.web ? 0.15 : 0, on)
    }
    private func focused(_ t: Target) async throws -> Bool {
        if await focus(t) { return true }
        try await touch.click(middle(t), count: 1, right: false)
        let e = t.e
        func here() -> Bool { AX.flag(e, kAXFocusedAttribute) == true }
        if await wait(t.pid, 0.25, here) { return true }
        guard t.web else { return false }
        if await wait(t.pid, 0.75, here) { return true }  // A busy page can take the click and be slow to say so
        try Task.checkCancellation()
        return await focus(t)
    }

    private func enter(_ t: Target) async throws -> Outcome {
        if await focus(t) { return Outcome(proof: .confirmed, note: "typing now goes to \(t.name)") }
        let ok = try await focused(t)
        return Outcome(proof: ok ? .confirmed : .unknown, note: ok ? "typing now goes to \(t.name)" : "clicked \(t.name)", mouse: true)
    }

    /// Keys go to whatever is in front, so make sure that is the right app.
    private func forward(_ t: Target) async throws {
        try Task.checkCancellation()
        guard t.pid != AX.me else { return }
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == t.pid {  // The right app, but keys go to whichever of its windows has them
            let e = t.e, app = AXUIElementCreateApplication(t.pid)
            func here() -> Bool {
                guard let w = AX.element(e, kAXWindowAttribute), let f = AX.element(app, kAXFocusedWindowAttribute) else { return true }
                return CFEqual(w, f) || AX.string(f, kAXRoleAttribute) != kAXWindowRole
            }
            if await AX.run(t.pid, here) { return }
            await AX.run(t.pid) { if let w = AX.element(e, kAXWindowAttribute) { AXUIElementPerformAction(w, kAXRaiseAction as CFString); _ = AX.set(w, kAXMainAttribute, kCFBooleanTrue) } }
            if await wait(t.pid, 0.5, here) { return }
            throw ModelError("the window with \(t.name) would not come forward, so nothing was typed")
        }
        await AX.run(t.pid) { if let w = AX.element(t.e, kAXWindowAttribute) { AXUIElementPerformAction(w, kAXRaiseAction as CFString) } }
        NSRunningApplication(processIdentifier: t.pid)?.activate()
        for _ in 0..<50 { if NSWorkspace.shared.frontmostApplication?.processIdentifier == t.pid { return }; try await Task.sleep(for: .milliseconds(10)) }
        throw ModelError("the window with \(t.name) would not come forward, so nothing was typed")
    }

    nonisolated static func plain(_ s: String) -> String { s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\u{a0}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines) }
    private func holds(_ t: Target) async -> String { let e = t.e; return await AX.run(t.pid) { AX.text(AX.get(e, kAXValueAttribute)) } }

    /// Replaces what a control holds and reads it back.
    private func fill(_ t: Target, _ text: String) async throws -> Outcome {
        let e = t.e
        switch t.c.role {
        case "menu button": return try await pick(t, text)
        case "checkbox", "switch":
            let on = ["on", "yes", "true", "1", "checked"].contains(text.lowercased()), off = ["off", "no", "false", "0", "unchecked", ""].contains(text.lowercased())
            guard on || off else { throw ModelError("\(t.name) can only be on or off") }
            if (t.live.value == "1") == on { return Outcome(proof: .confirmed, note: "\(t.name) was already \(on ? "on" : "off")") }
            return try await press(t, kAXPressAction, verb: "pressed")
        case "slider":
            guard let n = Double(text.filter { $0.isNumber || $0 == "." || $0 == "-" }) else { throw ModelError("\(t.name) takes a number") }
            func at() -> Double { Double(AX.text(AX.get(e, kAXValueAttribute))) ?? .infinity }
            await AX.run(t.pid) { _ = AX.set(e, kAXValueAttribute, n as CFNumber) }
            if !(await wait(t.pid, 0.06, { abs(at() - n) < 0.01 })), t.actions.contains(kAXIncrementAction) {  // Pages ignore that, but take steps
                for _ in 0..<200 {
                    let was = await AX.run(t.pid, at)
                    if abs(was - n) < 0.0001 { break }
                    await AX.run(t.pid) { _ = AXUIElementPerformAction(e, (was < n ? kAXIncrementAction : kAXDecrementAction) as CFString) }
                    guard await wait(t.pid, 0.1, { at() != was }) else { break }
                    if await AX.run(t.pid, { (at() - n) * (was - n) <= 0 }) { break }  // As near as its steps allow
                }
            }
            let now = await holds(t)
            return Outcome(proof: now == t.live.value && Double(now) != n ? .nothing : .confirmed, note: "\(t.name) is at \(now)")
        default: break
        }
        guard t.c.role == "field" else { throw ModelError("\(t.name) can't be filled in") }
        if DateBox.roles.contains(t.live.role), let o = try await date(t, text) { return o }
        // Web pages write into whatever is focused, whichever field was named, so there the focus has to be certain.
        let ready = t.web ? try await focused(t) : await focus(t)
        guard ready || !t.web else { throw ModelError("\(t.name) would not take the keyboard, so nothing was typed") }
        let want = Self.plain(text), old = Self.plain(t.live.value), lines = text.contains("\n") && t.live.role != "AXTextArea"
        enum Landed { case yes(Outcome), no, silent }
        var cut: String?  // All it held, when the end of the words went missing
        /// What the field holds once it has stopped changing. Pages take a moment, and for an instant hold nothing.
        func landed(_ mouse: Bool) async -> Landed {
            let began = Date(), limit = t.web ? 0.6 : 0.12
            var last: String?, since = began
            while true {
                let secret = t.live.secret, now = await AX.run(t.pid) { () -> String? in
                    guard let v = AX.get(e, kAXValueAttribute) else { return nil }
                    return secret ? String(repeating: "•", count: AX.get(e, kAXNumberOfCharactersAttribute) as? Int ?? AX.text(v).count) : Self.plain(AX.text(v))
                }
                if let now {
                    if secret ? now.count == text.count : now == want { return .yes(Outcome(proof: .confirmed, note: secret ? "\(t.name) now holds \(text.count) hidden characters" : want.isEmpty ? "\(t.name) is now empty" : "\(t.name) now holds “\(want.prefix(200))”", mouse: mouse)) }
                    if now != last { (last, since) = (now, Date()) }
                    // It tidies what it is given, like a phone number.
                    cut = !secret && now != old && !now.isEmpty && want.hasPrefix(now) ? now : nil
                    if !secret, cut == nil, now != old, !now.isEmpty, Date().timeIntervalSince(since) > (mouse ? 0.5 : 0.15) { return .yes(Outcome(proof: .confirmed, note: "\(t.name) now holds “\(now.prefix(200))”, which is not exactly what was typed", mouse: mouse)) }
                }
                if Date().timeIntervalSince(began) > limit, last == nil || Date().timeIntervalSince(since) > (mouse && cut != nil ? 0.5 : 0.1) { return last == nil ? .silent : .no }
                if Task.isCancelled { return .silent }
                try? await Task.sleep(for: .milliseconds(6))
            }
        }
        let unsure = Outcome(proof: .unknown, note: "filled in \(t.name), but the app isn't answering, so look before going on")
        if !lines, !(t.web && t.live.secret) {  // A page isn't told when a password is set directly. Return inside a one-line field has to be a real key
            // The small panels of apps show words put there directly and then forget them, so the last letter goes in with a real key
            if !t.web, ready, text.count > 1, await AX.run(t.pid, { AX.string(e, kAXIdentifierAttribute) == "saveAsNameTextField" || AX.holder(of: e, where: { $0 == "AXPopover" }) != nil }) {
                let most = await AX.run(t.pid) { () -> Bool in
                    var all = CFRange(location: 0, length: AX.get(e, kAXNumberOfCharactersAttribute) as? Int ?? 0)
                    guard AX.settable(e, kAXSelectedTextAttribute), let r = AXValueCreate(.cfRange, &all), AX.set(e, kAXSelectedTextRangeAttribute, r) == .success else { return false }
                    return AX.set(e, kAXSelectedTextAttribute, String(text.dropLast()) as CFString) == .success
                }
                if most {
                    try await forward(t)
                    try await touch.type(String(text.suffix(1)), slowly: false)
                    if case .yes(let o) = await landed(true) { return o }
                }
            }
            for way in t.web ? [0] : [1, 0] {
                let tried = await AX.run(t.pid) { () -> Bool in
                    if way == 0 { return AX.set(e, kAXValueAttribute, text as CFString) == .success }
                    var all = CFRange(location: 0, length: AX.get(e, kAXNumberOfCharactersAttribute) as? Int ?? 0)
                    guard AX.settable(e, kAXSelectedTextAttribute), let r = AXValueCreate(.cfRange, &all), AX.set(e, kAXSelectedTextRangeAttribute, r) == .success else { return false }
                    return AX.set(e, kAXSelectedTextAttribute, text as CFString) == .success  // Goes in as if typed, so the app hears about it
                }
                for again in t.web ? [false, true] : [false] where tried {
                    // The page may not have moved its focus yet when it was told.
                    if again { await AX.run(t.pid) { _ = AX.set(e, kAXFocusedAttribute, kCFBooleanTrue); _ = AX.set(e, kAXValueAttribute, text as CFString) } }
                    switch await landed(false) { case .yes(let o): return o; case .silent: return unsure; case .no: break }  // Typing as well could leave it there twice
                }
            }
        }
        for slowly in [false, true] {
            try await forward(t)
            guard try await focused(t) else { break }
            try touch.key("cmd+a")
            if text.isEmpty { try touch.key("delete") } else { try await touch.type(text, slowly: slowly) }
            if lines { return Outcome(proof: .unknown, note: "typed into \(t.name)", mouse: true) }
            switch await landed(true) { case .yes(let o): if slowly || !o.note.contains("not exactly") { return o }; case .silent: return unsure; case .no: break }
        }
        if want == old { return Outcome(proof: .confirmed, note: "\(t.name) holds “\(want.prefix(200))”", mouse: true) }
        if let cut { throw ModelError("\(t.name) only took “\(cut.prefix(200))”, so the end is missing") }
        return Outcome(proof: .nothing, note: "\(t.name) still holds “\(old.prefix(200))”", mouse: true)
    }

    /// Fills in a date or time box, part by part. Nil when it has no parts and won't take a date either.
    private func date(_ t: Target, _ text: String) async throws -> Outcome? {
        let e = t.e, want = DateBox.read(text), empty = text.trimmingCharacters(in: .whitespaces).isEmpty
        guard !DateBox.ambiguous(text) else { throw ModelError("“\(text)” could be two dates, so nothing was typed. Write it year first, like 2027-03-09") }
        let parts = await AX.run(t.pid) { DateBox.parts(e) }
        func holds() async -> String { await AX.run(t.pid) { DateBox.holds(e) ?? AX.text(AX.get(e, kAXValueAttribute)) } }
        guard !parts.isEmpty else {  // An app's own date picker takes a whole date
            var c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: await AX.run(t.pid) { AX.get(e, kAXValueAttribute) as? Date } ?? Date())
            for (u, k) in [(DateBox.Unit.year, \DateComponents.year), (.month, \.month), (.day, \.day), (.hour, \.hour), (.minute, \.minute)] { if let n = want[u] { c[keyPath: k] = n } }
            guard !want.isEmpty, let d = Calendar.current.date(from: c), await AX.run(t.pid, { AX.settable(e, kAXValueAttribute) && AX.set(e, kAXValueAttribute, d as CFDate) == .success }) else { return nil }
            let ok = await wait(t.pid, 0.3) { (AX.get(e, kAXValueAttribute) as? Date).map { abs($0.timeIntervalSince(d)) < 60 } ?? false }
            return Outcome(proof: ok ? .confirmed : .nothing, note: "\(t.name) now holds “\(await holds())”")
        }
        let units = Set(parts.map(\.unit)).subtracting([.half])
        guard empty || units.isSubset(of: want.keys) else { throw ModelError("\(t.name) takes \(units.contains(.hour) ? units.contains(.day) ? "a date and time, like 2027-03-09 14:30" : "a time, like 14:30" : units.contains(.day) ? "a date, like 2027-03-09" : "a month, like 2027-03"), so nothing was typed") }
        for p in parts {
            try await forward(t)
            let x = p.element
            func on() -> Bool { AX.flag(x, kAXFocusedAttribute) == true }
            await AX.run(t.pid) { _ = AX.set(x, kAXFocusedAttribute, kCFBooleanTrue) }
            if !(await wait(t.pid, 0.3, on)) {
                guard let f = await AX.run(t.pid, { AX.frame(x) }), f.width > 0 else { throw ModelError("\(t.name) would not take the keyboard, so nothing was typed") }
                try await touch.click(CGPoint(x: f.midX, y: f.midY), count: 1, right: false)
                guard await wait(t.pid, 0.75, on) else { throw ModelError("the \(p.unit.rawValue) of \(t.name) would not take the keyboard") }
            }
            if empty { try touch.key("delete"); continue }
            let h = want[.hour] ?? 0, twelve = parts.contains { $0.unit == .half }
            let n = p.unit == .half ? (h >= 12 ? 1 : 0) : p.unit == .hour && twelve ? (h % 12 == 0 ? 12 : h % 12) : want[p.unit] ?? 0
            try await touch.type(p.unit == .half ? (n == 1 ? "p" : "a") : String(format: p.unit == .year ? "%04d" : "%02d", n), slowly: false)
            if !(await wait(t.pid, 0.4) { p.value == n }), p.unit == .half { try touch.key("up"); _ = await wait(t.pid, 0.3) { p.value == n } }  // Pages can take a letter typed soon after another for one word
        }
        let now = await holds(), got = DateBox.read(now)
        let ok = empty ? now.isEmpty : units.allSatisfy { got[$0] == want[$0] }
        return Outcome(proof: ok ? .confirmed : .unknown, note: "\(t.name) \(now.isEmpty ? "is now empty" : "now holds “\(now)”")\(ok ? "" : ", which is not what was asked for")", mouse: true)
    }

    /// Adds to what is there.
    private func type(_ t: Target, _ text: String) async throws -> Outcome {
        if DateBox.roles.contains(t.live.role), let o = try await date(t, text) { return o }
        let e = t.e, had = await AX.run(t.pid) { AX.flag(e, kAXFocusedAttribute) == true }, plain = t.live.role == "AXTextField"
        if !had, t.web, plain, t.c.role == "field", !t.live.secret, !text.contains("\n") { return try await fill(t, t.live.value + text) }  // Pages put the caret where they like
        if !had, t.c.role == "field" {  // Coming into a field selects all of it, and typing would then replace it
            guard try await focused(t) else { throw ModelError("\(t.name) would not take the keyboard, so nothing was typed") }
            await AX.run(t.pid) {
                var end = CFRange(location: AX.get(e, kAXNumberOfCharactersAttribute) as? Int ?? 0, length: 0)
                if let r = AXValueCreate(.cfRange, &end) { AX.set(e, kAXSelectedTextRangeAttribute, r) }
            }
            _ = await wait(t.pid, 0.15) {
                var r = CFRange()
                return AX.get(e, kAXSelectedTextRangeAttribute).map { CFGetTypeID($0) == AXValueGetTypeID() && AXValueGetValue($0 as! AXValue, .cfRange, &r) } ?? false && r.length == 0 && r.location == AX.get(e, kAXNumberOfCharactersAttribute) as? Int
            }
        }
        if !had, t.web, !plain, t.c.role == "field", !t.live.value.isEmpty { try touch.key("cmd+down") }  // It may hold links and quotes, which writing it all again would lose
        let old = await holds(t)
        func came() async -> Bool { await wait(t.pid, 0.15) { let v = AX.text(AX.get(e, kAXValueAttribute)); return v != old && Self.plain(v).contains(Self.plain(text)) } }
        func out(_ mouse: Bool) async -> Outcome { Outcome(proof: .confirmed, note: t.live.secret ? "typed into \(t.name)" : "\(t.name) now holds “\(await holds(t).prefix(200))”", mouse: mouse) }
        if !t.web, !text.contains("\n"), t.c.role == "field" {
            let ok = await AX.run(t.pid) { AX.settable(e, kAXSelectedTextAttribute) && AX.set(e, kAXSelectedTextAttribute, text as CFString) == .success }
            if ok, await came() { return await out(false) }
        }
        try await forward(t)
        try await touch.type(text, slowly: false)
        // Keys are only posted by now. The app may still be working through them, and pressing Send then would send half a message.
        let end = Date().addingTimeInterval(1.5 + Double(text.count) * 0.02), want = Self.loose(text)
        var last = old, since = Date()
        while Date() < end, !Task.isCancelled {
            let now = await holds(t)
            if now != last { (last, since) = (now, Date()) }
            if t.live.secret ? now.count >= old.count + text.count : (now != old && Self.loose(now).contains(want)) { return await out(true) }
            if Date().timeIntervalSince(since) > (last == old ? 1.5 : 0.8) { break }  // A busy page can take a second to start
            try? await Task.sleep(for: .milliseconds(12))
        }
        return Outcome(proof: .unknown, note: last == old ? "typed into \(t.name), but it doesn't say what it holds" : "\(t.name) now holds “\(last.prefix(300))”, which is not all of what was typed", mouse: true)
    }
    /// Editors turn ' into ’, and tidy spaces.
    nonisolated static func loose(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }

    /// The menu button that was pressed to show this item, if it is one that says which of its items is chosen. Menus that do things instead don't count: choosing twice there would do it twice.
    private func chooser(offering item: Target) async -> Target? {
        guard let b = opened, b.pid == item.pid else { return nil }
        opened = nil
        let ok = await AX.run(b.pid) { () -> Bool in
            let all = Self.items(of: b.e).map(\.1), now = AX.string(b.e, kAXValueAttribute)
            return all.contains(now) && all.contains(item.c.label)
        }
        return ok ? b : nil
    }

    /// Safari sometimes closes the menu without taking the choice, so read it back, and choose once more if it was lost.
    private func chosen(_ item: Target, from b: Target, _ out: Outcome) async throws -> Outcome {
        let want = item.c.label, name = b.name
        func took() -> Bool { AX.string(b.e, kAXValueAttribute) == want }
        if await wait(b.pid, 0.8, took) { return Outcome(proof: .confirmed, note: "\(name) is now “\(want)”", mouse: out.mouse) }
        try Task.checkCancellation()
        if let o = try? await pick(b, want), o.proof == .confirmed { return o }
        let still = await AX.run(b.pid) { AX.string(b.e, kAXValueAttribute) }
        return Outcome(proof: .nothing, note: "chose “\(want)”, but \(name) still says “\(still)”. Use fill on \(name) with “\(want)”", mouse: out.mouse)
    }

    private nonisolated static func items(of e: AXUIElement) -> [(AXUIElement, String)] {
        func menu(_ all: [AXUIElement]) -> [(AXUIElement, String)] {
            all.first { AX.string($0, kAXRoleAttribute) == "AXMenu" }.map { AX.list($0, kAXChildrenAttribute).map { ($0, AX.string($0, kAXTitleAttribute)) }.filter { !$0.1.isEmpty } } ?? []
        }
        let own = menu(AX.list(e, kAXChildrenAttribute) + [AX.element(e, "AXShownMenuUIElement")].compactMap { $0 })
        if !own.isEmpty { return own }
        // Safari hangs it from a group above the page instead. It is this one's if it offers what this one says now.
        let now = AX.string(e, kAXValueAttribute)
        var at = AX.element(e, kAXParentAttribute)
        for _ in 0..<25 {
            guard let x = at, AX.string(x, kAXRoleAttribute) != "AXApplication" else { break }
            let far = menu(AX.list(x, kAXChildrenAttribute))
            if far.contains(where: { $0.1 == now }) { return far }
            at = AX.element(x, kAXParentAttribute)
        }
        return []
    }

    /// Chooses from a menu button.
    private func pick(_ t: Target, _ text: String) async throws -> Outcome {
        let e = t.e, want = text.lowercased().trimmingCharacters(in: .whitespaces)
        func items() -> [(AXUIElement, String)] { Self.items(of: e) }
        if t.live.value.lowercased() == want { return Outcome(proof: .confirmed, note: "\(t.name) was already “\(t.live.value)”") }
        var all = await AX.run(t.pid, items)
        if all.isEmpty {
            guard touch.opensMenus else { throw ModelError("menus don't open in practice windows") }
            Task { await AX.run(t.pid) { AXUIElementSetMessagingTimeout(e, 1.5); _ = AXUIElementPerformAction(e, kAXPressAction as CFString) } }
            _ = await wait(t.pid, 0.8) { !items().isEmpty }
            all = await AX.run(t.pid, items)
        }
        guard let hit = all.first(where: { $0.1.lowercased() == want }) ?? (all.filter { $0.1.lowercased().contains(want) }.count == 1 ? all.first { $0.1.lowercased().contains(want) } : nil) else {
            if let one = all.first { await AX.run(t.pid) { if let m = AX.element(one.0, kAXParentAttribute) { AXUIElementPerformAction(m, kAXCancelAction as CFString) } } }
            throw ModelError(all.isEmpty ? "the menu of \(t.name) would not open" : "\(t.name) has no “\(text)”. It offers: \(all.prefix(20).map(\.1).joined(separator: ", "))")
        }
        try Task.checkCancellation()
        await AX.run(t.pid) { if AXUIElementPerformAction(hit.0, kAXPressAction as CFString) != .success { AXUIElementPerformAction(hit.0, kAXPickAction as CFString) } }
        let ok = await wait(t.pid, 0.9) { AX.string(e, kAXValueAttribute) == hit.1 || AX.string(e, kAXTitleAttribute) == hit.1 }
        return Outcome(proof: ok ? .confirmed : .unknown, note: ok ? "\(t.name) is now “\(hit.1)”" : "chose “\(hit.1)” from \(t.name)")
    }

    // MARK: Scrolling and dragging

    /// Brings words somewhere in a list or page into view, however far away they are.
    private func reveal(_ words: String, near c: Control) async throws -> Outcome {
        guard let e = c.element else { throw ModelError("there is nothing to scroll there") }
        let pid = AX.pid(e)
        struct Hit { var e: AXUIElement, text: String }
        func area() -> AXUIElement? { AX.holder(of: e) { $0 == "AXScrollArea" } }
        func inView(_ h: Hit) -> Bool {
            guard let a = area(), let f = AX.frame(a), let r = AX.frame(h.e) else { return false }
            return r.midY > f.minY && r.midY < f.maxY && r.height > 0
        }
        var moved = false, wheeled = false
        func done(_ h: Hit, _ mouse: Bool) -> Outcome {
            moved ? Outcome(proof: .confirmed, note: "“\(h.text.prefix(80))” is now in view", mouse: mouse || wheeled)
                : Outcome(proof: .nothing, note: "“\(h.text.prefix(80))” was already in view, so nothing moved. Scrolling to it again won't help: use what is listed, or scroll down", mouse: false)
        }
        /// Where it is in the visible part, 0 at the top and 1 at the bottom, and whether there is more below.
        func spot(_ h: Hit) -> (at: Double, below: Bool)? {
            guard let a = area(), let f = AX.frame(a), let r = AX.frame(h.e), f.height > 0 else { return nil }
            let inside = AX.list(a, kAXChildrenAttribute).first { AX.string($0, kAXRoleAttribute) != "AXScrollBar" }.flatMap(AX.frame)
            return ((r.midY - f.minY) / f.height, (inside?.maxY ?? 0) > f.maxY + 4)
        }
        func look() async -> Hit? { await AX.run(pid) { area().flatMap { Labels.find(words, in: $0) }.map { Hit(e: $0.0, text: $0.1) } } }
        func show(_ h: Hit) async -> Bool {
            let was = await AX.run(pid) { spot(h) }, seen = await AX.run(pid) { inView(h) }
            // Words at the very bottom are in view, but what belongs to them, such as the field under its name, is not.
            if seen, !((was?.at ?? 0) > 0.6 && was?.below == true) { return true }
            func shifted() -> Bool { abs((spot(h)?.at ?? 0) - (was?.at ?? 0)) > 0.02 }
            let set = await AX.run(pid) { () -> Bool in
                guard let a = area(), let f = AX.frame(a), let r = AX.frame(h.e), r.height > 0, let inside = AX.list(a, kAXChildrenAttribute).first(where: { AX.string($0, kAXRoleAttribute) != "AXScrollBar" }), let i = AX.frame(inside), i.height > f.height,
                      let bar = AX.element(a, kAXVerticalScrollBarAttribute), AX.settable(bar, kAXValueAttribute) else { return false }
                return AX.set(bar, kAXValueAttribute, min(1, max(0, (r.midY - i.minY - f.height / 2) / (i.height - f.height))) as CFNumber) == .success
            }
            if set, await wait(pid, 0.25, { inView(h) && shifted() }) { moved = true; return true }
            if seen {
                wheeled = (try? await scroll(c, "down"))?.mouse ?? false
                moved = await wait(pid, 0.3, shifted)
                if await AX.run(pid, { inView(h) }) { return true }
            }
            await AX.run(pid) { _ = AXUIElementPerformAction(h.e, "AXScrollToVisible" as CFString) }
            guard await wait(pid, 0.3, { inView(h) }) else { return false }
            moved = true
            return true
        }
        if let h = await look(), await show(h) { return done(h, false) }
        // Some lists only hold what is near, so go through them a page at a time: down to the end, then from the top.
        let end = Date().addingTimeInterval(6)
        for way in ["down", "top"] {
            var mouse = false
            if way == "top" { mouse = try await scroll(c, "top").mouse }
            while Date() < end {
                try Task.checkCancellation()
                if let h = await look(), await show(h) { return done(h, mouse) }
                let o = try await scroll(c, "down")
                mouse = mouse || o.mouse
                moved = true
                if o.proof == .nothing || o.note.hasPrefix("already") { break }
                if o.mouse { try? await Task.sleep(for: .milliseconds(60)) }
            }
        }
        return Outcome(proof: .confirmed, note: "“\(words.prefix(60))” isn't in there; looked from top to end", mouse: true)
    }

    /// A page at a time ("up", "down"), all the way ("top", "bottom"), or to some words.
    func scroll(_ c: Control, _ how: String) async throws -> Outcome {
        if !["up", "down", "top", "bottom", ""].contains(how.lowercased().trimmingCharacters(in: .whitespaces)) { return try await reveal(how, near: c) }
        guard let e = c.element else { throw ModelError("there is nothing to scroll there") }
        let pid = AX.pid(e), how = how.lowercased().trimmingCharacters(in: .whitespaces), up = ["up", "top"].contains(how), far = ["top", "bottom"].contains(how)
        guard up || ["down", "bottom", ""].contains(how) else { throw ModelError("scroll text must be one of up, down, top, bottom") }
        struct Room { var area: AXUIElement, frame: CGRect, above: CGFloat, below: CGFloat }
        func measure() -> Room? {
            guard let a = AX.holder(of: e, where: { $0 == "AXScrollArea" }), let f = AX.frame(a), let inside = AX.list(a, kAXChildrenAttribute).first(where: { AX.string($0, kAXRoleAttribute) != "AXScrollBar" }), let i = AX.frame(inside) else { return nil }
            return Room(area: a, frame: f, above: f.minY - i.minY, below: i.maxY - f.maxY)
        }
        let start = await AX.run(pid, measure)
        func left(_ r: Room) -> CGFloat { up ? r.above : r.below }
        func say(_ r: Room, _ mouse: Bool) -> Outcome {
            let more = Labels.more(above: r.above, below: r.below)
            return Outcome(proof: .confirmed, note: left(r) < 12 ? "scrolled to the \(up ? "top" : "end")" : "scrolled \(up ? "up" : "down"); \(more)", mouse: mouse)
        }
        if let r = start, r.above > 12 || r.below > 12 {
            if left(r) < 12 { return Outcome(proof: .confirmed, note: "already at the \(up ? "top" : "end"), nothing more \(up ? "above" : "below")") }
            let tried = await AX.run(pid) { () -> Bool in
                guard let bar = AX.element(r.area, kAXVerticalScrollBarAttribute), AX.settable(bar, kAXValueAttribute) else { return false }
                let all = r.above + r.below, to = far ? (up ? 0 : 1) : min(1, max(0, (r.above + (up ? -0.9 : 0.9) * r.frame.height) / all))
                return AX.set(bar, kAXValueAttribute, to as CFNumber) == .success
            }
            if tried, await wait(pid, 0.2, { measure().map { abs($0.above - r.above) > 4 } ?? false }), let now = await AX.run(pid, measure) { return say(now, false) }
        }
        // The pointer has to be over it: the wheel goes to whatever is under it.
        var f = c.frame
        if let now = await AX.run(pid, { AX.frame(e) }) { f = now.intersection(start?.frame ?? now) }
        guard !f.isNull, f.width > 2, f.height > 2 else { throw ModelError("“\(c.label.prefix(60))” is out of sight") }
        let p = CGPoint(x: f.midX, y: f.midY), step = Int((start?.frame.height ?? 500) * 0.85)
        var moved = false
        for _ in 0..<(far ? 40 : 1) {
            await mark(pid)
            touch.wheel(at: p, by: up ? -step : step)
            let ok = await reacts(pid, within: 0.25)
            moved = moved || ok
            if !ok { break }
        }
        known = moved
        return Outcome(proof: moved ? .reacted : .nothing, note: moved ? "scrolled \(up ? "up" : "down")\(far ? " as far as it goes" : "")" : "nothing moved, so this is probably the \(up ? "top" : "end")", mouse: true)
    }

    func drag(from a: Place, to b: Place) async throws -> Outcome {
        func point(_ p: Place) async throws -> (CGPoint, String) {
            switch p {
            case .at(let p): return (p, "that point")
            case .on(let c):
                guard c.element != nil else { return (CGPoint(x: c.frame.midX, y: c.frame.midY), "“\(c.label.prefix(60))”") }
                let t = try await find(c)
                return (try await middle(t), t.name)
            }
        }
        let from = try await point(a), to = try await point(b)
        try await touch.drag(from: from.0, to: to.0)
        let ok = watch.pid == 0 ? false : await reacts(watch.pid, within: 0.3)
        known = ok
        return Outcome(proof: ok ? .reacted : .nothing, note: "dragged \(from.1) to \(to.1)\(ok ? "" : ", but nothing has reacted yet")", mouse: true)
    }

    // MARK: Menus

    /// Every command in the menu bar, read without opening a menu. Kept for a while, since a big app has hundreds.
    func menus(of pid: pid_t, fresh: Bool = false) async -> [Command] {
        if !fresh, let c = commands[pid], Date().timeIntervalSince(c.at) < 30 { return c.list }
        let list = await AX.run(pid) { () -> [Command] in
            guard let bar = AX.element(AXUIElementCreateApplication(pid), kAXMenuBarAttribute) else { return [] }
            let names = [kAXTitleAttribute, kAXChildrenAttribute, kAXEnabledAttribute, kAXMenuItemCmdCharAttribute, kAXMenuItemCmdModifiersAttribute, kAXMenuItemCmdVirtualKeyAttribute, kAXMenuItemMarkCharAttribute] as [String]
            var out: [Command] = []
            let end = Date().addingTimeInterval(1.5)
            func walk(_ e: AXUIElement, _ path: String, _ depth: Int) {
                for menu in AX.list(e, kAXChildrenAttribute) {
                    for x in AX.list(menu, kAXChildrenAttribute) where Date() < end && out.count < 1200 {
                        let a = AX.all(x, names), title = AX.text(a[kAXTitleAttribute])
                        guard !title.isEmpty, title != "Services" else { continue }
                        let here = path + " > " + title
                        if depth < 3, (a[kAXChildrenAttribute] as? [AXUIElement])?.isEmpty == false { walk(x, here, depth + 1); continue }
                        out.append(Command(path: here, shortcut: Self.shortcut(a), enabled: a[kAXEnabledAttribute] as? Bool != false, checked: !AX.text(a[kAXMenuItemMarkCharAttribute]).isEmpty, element: x))
                    }
                }
            }
            for top in AX.list(bar, kAXChildrenAttribute) {
                let title = AX.string(top, kAXTitleAttribute)
                if !title.isEmpty, title != "Apple" { walk(top, title, 0) }
            }
            return out
        }
        commands[pid] = (list, Date())
        return list
    }

    /// "cmd+shift+n", from the odd way macOS keeps it.
    nonisolated static func shortcut(char: String, modifiers m: Int, virtual: Int?) -> String {
        let named = ["\u{1b}": "escape", "\r": "return", "\t": "tab", "\u{8}": "delete", "\u{7f}": "delete", " ": "space"]
        let same: [String] = virtual.map { v in Hands.codes.filter { Int($0.value) == v && $0.key.count > 2 }.map(\.key) } ?? []  // Arrows and such have no letter
        let key = same.min() ?? named[char] ?? char.lowercased().trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty, m & 16 == 0 else { return "" }  // 16 is the globe key, which can't be pressed for anyone
        var parts: [String] = m & 8 == 0 ? ["cmd"] : []
        for (bit, name) in [(4, "ctrl"), (2, "alt"), (1, "shift")] where m & bit != 0 { parts.append(name) }
        return (parts + [key]).joined(separator: "+")
    }
    private nonisolated static func shortcut(_ a: [String: Any]) -> String {
        shortcut(char: a[kAXMenuItemCmdCharAttribute] as? String ?? "", modifiers: a[kAXMenuItemCmdModifiersAttribute] as? Int ?? 0, virtual: a[kAXMenuItemCmdVirtualKeyAttribute] as? Int)
    }

    func choose(_ path: String, in pid: pid_t) async throws -> Outcome {
        let split = "that starts split screen, which waits for a second window and can get stuck. Use window with text left or right instead, once for each window"
        if Desk.splits(path) { throw ModelError(split) }
        var hit = Command.find(path, in: await menus(of: pid))
        let gone = await AX.run(pid) { hit?.element.map { AX.string($0, kAXTitleAttribute).isEmpty } ?? true }
        if gone { hit = Command.find(path, in: await menus(of: pid, fresh: true)) }
        guard let hit, let e = hit.element else {
            let word = path.split(separator: ">").last.map { $0.trimmingCharacters(in: .whitespaces).lowercased() } ?? ""
            let near = (commands[pid]?.list ?? []).filter { !word.isEmpty && $0.path.lowercased().contains(word) }.prefix(6).map(\.path)
            throw ModelError("no menu command “\(path)”\(near.isEmpty ? "" : ". Close: \(near.joined(separator: ", "))")")
        }
        if Desk.splits(hit.path) { throw ModelError(split) }
        guard await AX.run(pid, { AX.flag(e, kAXEnabledAttribute) != false }) else { throw ModelError("“\(hit.path)” is greyed out right now") }
        await mark(pid)
        try Task.checkCancellation()
        let c = Control(role: "menu item", label: hit.path, frame: .zero, element: e)
        let out = try await press(Target(c: c, e: e, pid: pid, live: .init(frame: .zero, value: "", enabled: true, role: "AXMenuItem", secret: false), actions: [], web: false), kAXPressAction, verb: "chose")
        known = out.proof == .reacted
        return out
    }
}
