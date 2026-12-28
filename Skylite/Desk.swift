import AppKit
import ApplicationServices

/// Whole-window controls through Accessibility: no small buttons to hit, and macOS confirms the result.
enum Desk {
    struct Item {
        var app: String
        var title: String
        var element: AXUIElement
        var pid: pid_t
        var minimized: Bool
        var name: String { title.isEmpty ? app : "\(app) “\(title.prefix(60))”" }
    }

    /// Windows of ordinary apps, frontmost app first. Off the main thread, since a busy app answers slowly.
    static func items() async -> [Item] {
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let me = ProcessInfo.processInfo.processIdentifier
        let apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != me }
            .map { (pid: $0.processIdentifier, name: $0.localizedName ?? "Unknown") }
            .sorted { ($0.pid == front ? 0 : 1) < ($1.pid == front ? 0 : 1) }
        return await Task.detached { apps.flatMap { windows(of: $0.pid, app: $0.name) } }.value
    }

    static func windows(of pid: pid_t, app: String) -> [Item] {
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 0.3)
        return (read(root, kAXWindowsAttribute) as? [AXUIElement] ?? []).compactMap { w in
            AXUIElementSetMessagingTimeout(w, 1)
            guard read(w, kAXSubroleAttribute) as? String != "AXUnknown" else { return nil }
            return Item(app: app, title: read(w, kAXTitleAttribute) as? String ?? "", element: w, pid: pid,
                        minimized: read(w, kAXMinimizedAttribute) as? Bool ?? false)
        }
    }

    /// The window the model means. Titles change and get shortened, so the app's name alone is enough.
    static func find(_ target: String, in items: [Item], restoring: Bool) -> Item? {
        let want = plain(target)
        if let exact = items.first(where: { plain($0.name) == want && $0.minimized == restoring }) ?? items.first(where: { plain($0.name) == want }) { return exact }
        let same = items.filter { want.contains(plain($0.app)) || (!want.isEmpty && plain($0.app).contains(want)) }
        let titled = items.filter { !$0.title.isEmpty && (want.contains(plain($0.title)) || (want.count > 3 && plain($0.title).contains(want))) }
        let both = titled.filter { t in same.contains { CFEqual($0.element, t.element) } }
        // Another window of the same app is not the one that was named, and may be about to be closed
        if both.isEmpty, titled.isEmpty, let r = target.range(of: #"[“"].+[”"]"#, options: .regularExpression), case let q = plain(String(target[r])), !q.isEmpty {
            let some = (same.isEmpty ? items : same).filter { let t = plain($0.title); return !t.isEmpty && q.count > 2 && (t.contains(q) || q.contains(t)) }
            return some.first { $0.minimized == restoring } ?? some.first
        }
        for group in [both, same, titled] {
            if let hit = group.first(where: { $0.minimized == restoring }) ?? group.first { return hit }
        }
        return nil
    }

    private static func plain(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }

    /// Does it, then checks with macOS that it happened.
    static func perform(_ verb: String, on target: String) async throws -> String? {
        let verb = verb.lowercased().trimmingCharacters(in: .whitespaces)
        let all = await items()
        guard let w = find(target, in: all, restoring: verb == "restore") else { throw ModelError("no window is called \(target) now. The windows are: \(all.prefix(12).map(\.name).joined(separator: "; "))") }
        return try await perform(verb, on: w)
    }

    /// Where windows were before they were maximized, so "restore" can put them back.
    @MainActor private static var sizes: [(window: AXUIElement, frame: CGRect)] = []

    @MainActor @discardableResult static func perform(_ verb: String, on w: Item) async throws -> String? {
        func full() -> Bool { read(w.element, "AXFullScreen") as? Bool ?? false }
        switch verb {
        case "minimize":
            if full() {  // A full-screen window can't be minimized.
                set(w.element, "AXFullScreen", false)
                try await until { !full() }
                try await Task.sleep(for: .milliseconds(700))
            }
            set(w.element, kAXMinimizedAttribute, true)
            try await confirm("\(w.name) would not minimize") { read(w.element, kAXMinimizedAttribute) as? Bool == true }
        case "maximize", "left", "right", "top", "bottom":
            let half = verb != "maximize"
            if full() {
                guard half else { return "it already fills the screen" }
                set(w.element, "AXFullScreen", false)
                try await until { !full() }
                try await Task.sleep(for: .milliseconds(900))
            }
            guard let old = frame(w.element) else { throw ModelError("\(w.name) can't be resized") }
            let top = NSScreen.screens.first?.frame.maxY ?? 0
            func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height) }  // Accessibility counts from the top
            func shared(_ s: NSScreen) -> CGFloat { let i = flip(s.frame).intersection(old); return i.isNull ? 0 : i.width * i.height }
            guard let screen = NSScreen.screens.max(by: { shared($0) < shared($1) }) else { throw ModelError("No main display") }
            let room = part(verb, of: flip(screen.visibleFrame))
            func fills(_ r: CGRect) -> Bool { abs(r.width - room.width) < 24 && abs(r.height - room.height) < 24 && (!half || abs(r.minX - room.minX) < 24 && abs(r.minY - room.minY) < 24) }
            _ = try await perform("front", on: w)
            if fills(old) { return half ? "it was already on the \(verb) half" : "it was already maximized" }
            move(w.element, to: room)
            try await until { frame(w.element).map(fills) ?? false }
            if !half, frame(w.element) == old, sizes.contains(where: { CFEqual($0.window, w.element) }) { return "it was already as big as this window goes" }
            guard let new = frame(w.element), new != old else { throw ModelError("\(w.name) would not change size") }
            if !half || !sizes.contains(where: { CFEqual($0.window, w.element) }) {  // From one half to the other, the size to go back to stays the first one
                sizes.removeAll { CFEqual($0.window, w.element) }
                sizes.append((w.element, old))
            }
            if half { return fills(new) ? "it is on the \(verb) half now" : "it is on the \(verb) side, but this window can't be exactly half the screen" }
            return fills(new) ? "it is maximized now" : "it is as big as this window goes"
        case "restore" where !w.minimized && sizes.contains { CFEqual($0.window, w.element) }:
            let old = sizes.first { CFEqual($0.window, w.element) }!.frame
            sizes.removeAll { CFEqual($0.window, w.element) }
            move(w.element, to: old)
            try await confirm("\(w.name) would not go back to its size") { frame(w.element).map { abs($0.width - old.width) < 24 && abs($0.height - old.height) < 24 } ?? false }
            return "it is back to the size it was"
        case "restore", "front":
            set(w.element, kAXMinimizedAttribute, false)
            AXUIElementPerformAction(w.element, kAXRaiseAction as CFString)
            NSRunningApplication(processIdentifier: w.pid)?.activate()
            try await confirm("\(w.name) would not come back") { read(w.element, kAXMinimizedAttribute) as? Bool != true }
        case "close":
            guard let button = read(w.element, kAXCloseButtonAttribute) else { throw ModelError("\(w.name) has no close button") }
            AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString)
            for _ in 0..<24 { if read(w.element, kAXRoleAttribute) == nil { return "it is closed" }; try await Task.sleep(for: .milliseconds(50)) }
            return Agent.stays
        case "fullscreen", "exit fullscreen":
            let on = verb == "fullscreen"
            if full() == on { return on ? "it was already full screen" : "it was already not full screen" }
            set(w.element, "AXFullScreen", on)
            try await confirm("\(w.name) would not change full screen") { full() == on }
            try await Task.sleep(for: .milliseconds(900))  // The slide to its own space
            return on ? "it is full screen now" : "it is no longer full screen"
        default: throw ModelError("text must be one of minimize, maximize, left, right, top, bottom, restore, close, front, fullscreen, exit fullscreen")
        }
        return nil
    }

    /// The part of the screen a window is put in, measured from the top.
    static func part(_ verb: String, of r: CGRect) -> CGRect {
        let w = (r.width / 2).rounded(.down), h = (r.height / 2).rounded(.down)
        switch verb {
        case "left": return CGRect(x: r.minX, y: r.minY, width: w, height: r.height)
        case "right": return CGRect(x: r.maxX - w, y: r.minY, width: w, height: r.height)
        case "top": return CGRect(x: r.minX, y: r.minY, width: r.width, height: h)
        case "bottom": return CGRect(x: r.minX, y: r.maxY - h, width: r.width, height: h)
        default: return r
        }
    }

    /// macOS's split screen waits for a second window to be picked, with the desktop out of reach until then. Left open, it can take every window with it.
    static let chooser = "half-backdrop"
    static func waits(_ names: [String]) -> Bool { names.contains { $0.hasPrefix("Dock “\(chooser)") } }
    static func splits(_ path: String) -> Bool { path.lowercased().contains("full screen tile") }

    /// The first click on a window at the back often only brings it forward, and the button under it never hears about it. So bring it forward first.
    static func bringForward(at p: CGPoint) async throws {
        let moved = await Task.detached { () -> Bool in
            let system = AXUIElementCreateSystemWide()
            AXUIElementSetMessagingTimeout(system, 0.3)
            var hit: AXUIElement?, pid: pid_t = 0
            guard AXUIElementCopyElementAtPosition(system, Float(p.x), Float(p.y), &hit) == .success, let hit, AXUIElementGetPid(hit, &pid) == .success,
                  pid != ProcessInfo.processInfo.processIdentifier, let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular,
                  let found = read(hit, kAXWindowAttribute), CFGetTypeID(found) == AXUIElementGetTypeID() else { return false }  // Menus, the Dock and the desktop have no window
            let window = found as! AXUIElement, root = AXUIElementCreateApplication(pid)
            guard read(window, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole else { return false }
            AXUIElementSetMessagingTimeout(root, 0.3)
            if app.isActive, let focused = read(root, kAXFocusedWindowAttribute), CFEqual(focused, window) { return false }
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
            app.activate()
            return true
        }.value
        if moved { try await Task.sleep(for: .milliseconds(250)) }
    }

    private static func confirm(_ problem: String, _ ok: () -> Bool) async throws {
        try await until(ok)
        if !ok() { throw ModelError(problem) }
    }

    private static func until(_ ok: () -> Bool) async throws {
        for _ in 0..<20 where !ok() { try await Task.sleep(for: .milliseconds(100)) }
    }

    private static func read(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }

    private static func frame(_ e: AXUIElement) -> CGRect? {
        var p = CGPoint.zero, s = CGSize.zero
        guard let pv = read(e, kAXPositionAttribute), CFGetTypeID(pv) == AXValueGetTypeID(), AXValueGetValue(pv as! AXValue, .cgPoint, &p),
              let sv = read(e, kAXSizeAttribute), CFGetTypeID(sv) == AXValueGetTypeID(), AXValueGetValue(sv as! AXValue, .cgSize, &s) else { return nil }
        return CGRect(origin: p, size: s)
    }

    private static func move(_ e: AXUIElement, to r: CGRect) {
        var p = r.origin, s = r.size
        guard let pv = AXValueCreate(.cgPoint, &p), let sv = AXValueCreate(.cgSize, &s) else { return }
        for _ in 0..<2 {  // macOS limits each change by the other, so the first round can fall short
            AXUIElementSetAttributeValue(e, kAXPositionAttribute as CFString, pv)
            AXUIElementSetAttributeValue(e, kAXSizeAttribute as CFString, sv)
        }
    }

    private static func set(_ e: AXUIElement, _ name: String, _ value: Bool) {
        AXUIElementSetAttributeValue(e, name as CFString, value as CFBoolean)
    }
}
