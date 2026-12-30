import AppKit

/// Typing with only the desktop in front goes to the island. Letters are kept from Finder and handed over in order,
/// however fast they come while the field is still opening. Off whenever any other app is in front.
final class Typist: @unchecked Sendable {
    static let shared = Typist()
    static let setting = "typeOnDesktop"

    private let lock = NSLock()
    private var pending: [CGEvent] = [], open = false, until = Date.distantPast  // Behind the lock
    private var tap: CFMachPort?
    private var finder: pid_t = 0
    private let me = ProcessInfo.processInfo.processIdentifier
    @MainActor private var field: ((_ opened: Bool) -> NSTextView?)?, busy: () -> Bool = { false }, late: (String) -> Void = { _ in }
    @MainActor private var draining = false

    /// `field` opens the box when told to, and returns its editor once that takes keys. `late` gets the text if it never does.
    @MainActor func install(field: @escaping (Bool) -> NSTextView?, busy: @escaping () -> Bool, late: @escaping (String) -> Void) {
        (self.field, self.busy, self.late) = (field, busy, late)
        guard tap == nil else { return }
        // Annotated: each event says which process it is on its way to, so Spotlight over the desktop keeps its typing
        tap = CGEvent.tapCreate(tap: .cgAnnotatedSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: 1 << CGEventType.keyDown.rawValue,
                                callback: { _, type, e, _ in Typist.shared.see(type, e) ? nil : Unmanaged.passUnretained(e) }, userInfo: nil)
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        // Its own thread, so a busy app never holds up the keyboard
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        nonisolated(unsafe) let loopSource = source
        Thread.detachNewThread {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), loopSource, .commonModes)
            CFRunLoopRun()
        }
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { Typist.shared.follow() } }
        follow()
    }

    @MainActor static var on: Bool {
        get { UserDefaults.standard.object(forKey: setting) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: setting); shared.follow() }
    }

    /// Listens only while Finder is in front.
    @MainActor func follow() {
        guard let tap else { return }
        let front = NSWorkspace.shared.frontmostApplication, isFinder = front?.bundleIdentifier == "com.apple.finder"
        if isFinder, let front { lock.withLock { finder = front.processIdentifier } }
        CGEvent.tapEnable(tap: tap, enable: isFinder && Self.on)
    }

    /// The field closed: the next letter starts afresh.
    func closed() { lock.withLock { until = .distantPast } }

    // MARK: On the tap's thread

    private func see(_ type: CGEventType, _ e: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout { DispatchQueue.main.async { MainActor.assumeIsolated { self.follow() } }; return false }
        guard type == .keyDown, e.getIntegerValueField(.eventSourceUserData) != Hands.tag else { return false }
        let to = pid_t(e.getIntegerValueField(.eventTargetUnixProcessID)), command = !e.flags.isDisjoint(with: [.maskCommand, .maskControl])
        guard let copy = e.copy() else { return false }
        let taken: Bool? = lock.withLock {
            guard to == finder || to == me else { return false }
            if command { return false }
            // Being handed over: everything goes the same way until the field has caught up, or letters would change places
            if open || !pending.isEmpty || (to == finder && Date() < until) { pending.append(copy); return true }
            return to == finder ? nil : false
        }
        if taken == false { return false }
        if taken == nil {
            guard e.getIntegerValueField(.keyboardEventAutorepeat) == 0, Self.starts(Self.text(e), flags: e.flags) else { return false }
            guard Self.onDesktop(finder) else { note("left to Finder: \(Self.seen)"); return false }
            note("caught on the desktop")
            lock.withLock { open = true; pending.append(copy) }
        }
        DispatchQueue.main.async { MainActor.assumeIsolated { self.drain() } }
        return true
    }

    /// For finding out why typing wasn't caught, only with `gazeLog` set. What had focus, never what was typed.
    nonisolated(unsafe) static var seen = ""  // Only on the tap's thread
    private func note(_ s: String) {
        guard let dir = UserDefaults.standard.string(forKey: "gazeLog") else { return }
        let u = URL(fileURLWithPath: dir).appendingPathComponent("typing.txt"), old = (try? String(contentsOf: u, encoding: .utf8)) ?? ""
        try? (old.suffix(20_000) + "\(Date()) \(s)\n").write(to: u, atomically: true, encoding: .utf8)
    }

    static func text(_ e: CGEvent) -> String {
        var n = 0, buffer = [UniChar](repeating: 0, count: 8)
        e.keyboardGetUnicodeString(maxStringLength: 8, actualStringLength: &n, unicodeString: &buffer)
        return String(utf16CodeUnits: buffer, count: n)
    }

    /// A letter or a digit. Space, arrows, Return and shortcuts stay Finder's.
    static func starts(_ s: String, flags: CGEventFlags) -> Bool {
        flags.isDisjoint(with: [.maskCommand, .maskControl, .maskAlternate]) && s.count == 1 && s.first.map { $0.isLetter || $0.isNumber } == true
    }

    /// Nothing but the desktop has the keyboard: no Finder window, no name being edited, no menu open.
    static func onDesktop(_ finder: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(finder)
        AXUIElementSetMessagingTimeout(app, 0.15)
        func get(_ e: AXUIElement, _ key: String) -> AnyObject? { var v: AnyObject?; return AXUIElementCopyAttributeValue(e, key as CFString, &v) == .success ? v : nil }
        var roles: [String] = [], at = get(app, kAXFocusedUIElementAttribute)
        while let x = at, CFGetTypeID(x) == AXUIElementGetTypeID(), roles.count < 12 {
            let e = x as! AXUIElement
            AXUIElementSetMessagingTimeout(e, 0.15)
            roles.append(get(e, kAXRoleAttribute) as? String ?? "?")
            at = get(e, kAXParentAttribute)
        }
        seen = roles.joined(separator: " in ")
        guard isDesktop(roles) else { return false }
        let shown = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return !shown.contains { ($0[kCGWindowOwnerPID as String] as? pid_t) == finder && ($0[kCGWindowLayer as String] as? Int) == Int(CGWindowLevelForKey(.popUpMenuWindow)) }
    }

    /// From what has focus, outwards. The desktop is a scroll area right under the app, with no window around it.
    static func isDesktop(_ roles: [String]) -> Bool {
        guard let first = roles.first, roles.last == "AXApplication", roles.dropLast().last == "AXScrollArea" else { return false }
        return !["AXTextField", "AXTextArea", "AXComboBox"].contains(first) && !roles.contains { $0 == "AXWindow" || $0 == "AXSheet" || $0.hasPrefix("AXMenu") }
    }

    // MARK: On the main thread

    /// For tests: as if caught by the tap.
    func inject(_ e: CGEvent) {
        lock.withLock { open = true; pending.append(e) }
        DispatchQueue.main.async { MainActor.assumeIsolated { self.drain() } }
    }

    @MainActor private func drain() {
        guard !draining, let field else { return }
        draining = true
        Task { @MainActor in
            defer { draining = false }
            if busy() { note("dropped: busy"); return lock.withLock { pending = []; open = false } }  // A task is running: a stray letter is dropped, not acted on
            var editor = field(true)
            defer { note(editor == nil ? "the box never took the keyboard" : "handed to the box") }
            let end = Date().addingTimeInterval(1.2)
            while editor == nil, Date() < end { try? await Task.sleep(for: .milliseconds(8)); editor = field(false) }
            if editor != nil { try? await Task.sleep(for: .milliseconds(30)); editor = field(false) ?? editor }  // SwiftUI may select everything once more
            if let editor { editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0)) }
            while true {
                let next: CGEvent? = lock.withLock {
                    if pending.isEmpty { open = false; until = Date().addingTimeInterval(1); return nil }  // Keys may still be sent to Finder for a moment
                    return pending.removeFirst()
                }
                guard let next else { return }
                if let editor, editor.window != nil, let e = NSEvent(cgEvent: next) { editor.window?.sendEvent(e) } else { late(Self.text(next).filter { !$0.isNewline && $0.asciiValue.map { $0 >= 32 && $0 != 127 } ?? true }) }
            }
        }
    }
}
