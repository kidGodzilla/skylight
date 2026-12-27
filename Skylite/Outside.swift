import AppKit
import ScreenCaptureKit
import Vision

/// What isn't in the front window: menu bar icons, desktop icons, and menus or panels that some other app has open.
enum Outside {
    static let bar = "menu bar icon", desk = "desktop icon"
    static func holds(_ c: Control) -> Bool { c.role == bar || c.role == desk }

    // MARK: Which of them a request is about

    /// Listed only when they may be needed: every line costs reading time.
    static func wanted(_ all: [Control], by said: String) -> [Control] {
        let s = said.lowercased()
        func has(_ p: String) -> Bool { s.range(of: p, options: .regularExpression) != nil }
        let click = has(#"\b(click|press|icon|item|menu)"#)
        let bars = has(#"menu ?bar|status bar|\btray\b"#), desks = has(#"\bdesktop\b"#), disks = has(#"\b(eject|unmount|drive|disk|volume|dmg)\b"#)
        let dull: Set<String> = ["the", "and", "for", "with", "this", "that", "from", "into", "open", "click", "right", "double", "press", "icon", "item", "menu", "bar", "app", "please", "can", "you", "all", "new", "turn", "off", "drive", "disk", "volume"]
        func words(_ s: String) -> Set<String> { Set(s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 2 && !dull.contains($0) }) }
        let want = words(s)
        return all.filter { c in
            let named = !words(c.label).isDisjoint(with: want)
            return c.role == bar ? bars || click && named : desks || (click || disks) && named
        }
    }

    // MARK: Finding them

    private static let lock = NSLock()
    nonisolated(unsafe) private static var asked: [pid_t: (has: Bool, at: Date)] = [:]

    /// Icons on the right of the menu bar. Asking every app takes a while the first time, so the ones that have any are remembered.
    static func icons() async -> [Control] {
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy != .prohibited && $0.processIdentifier != AX.me }.map { ($0.processIdentifier, $0.localizedName ?? "") }
        let known = lock.withLock { asked }
        let ask = apps.filter { known[$0.0].map { $0.has || Date().timeIntervalSince($0.at) > 60 } ?? true }
        return await withTaskGroup(of: [Control].self) { group in
            for (pid, app) in ask {
                group.addTask {
                    let found = items(of: pid).map { icon($0, app: app) }
                    lock.withLock { asked[pid] = (!found.isEmpty, Date()) }
                    return found.compactMap { $0 }
                }
            }
            return await group.reduce(into: []) { $0 += $1 }.sorted { $0.frame.minX < $1.frame.minX }
        }
    }
    private static func items(of pid: pid_t) -> [AXUIElement] {
        guard let bar = AX.element(AXUIElementCreateApplication(pid), "AXExtrasMenuBar") else { return [] }
        return AX.list(bar, kAXChildrenAttribute).flatMap { e in AX.string(e, kAXRoleAttribute) == "AXMenuBarItem" ? [e] : AX.list(e, kAXChildrenAttribute).filter { AX.string($0, kAXRoleAttribute) == "AXMenuBarItem" } }
    }
    private static func icon(_ e: AXUIElement, app: String) -> Control? {
        let a = AX.all(e, [kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute, kAXHelpAttribute, kAXValueAttribute, kAXPositionAttribute, kAXSizeAttribute])
        guard let frame = AX.rect(a), frame.width > 2, frame.height > 2 else { return nil }
        let own = Labels.name(a), said = own.split(separator: " ").joined(separator: " ")
        var c = Control(role: bar, label: said.isEmpty ? app : app == "MenuBarAgent" || said.contains(app) ? said : "\(app): \(said)", value: AX.text(a[kAXValueAttribute]), frame: frame)
        (c.element, c.own) = (e, own)
        return c
    }

    /// Icons on the desktop, whether or not a window covers them.
    static func desktop(in screen: CGRect) async -> [Control] {
        guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.processIdentifier else { return [] }
        let windows = Windows.frames()
        return await AX.run(finder) {
            let area = AX.list(AXUIElementCreateApplication(finder), kAXChildrenAttribute).first { AX.string($0, kAXRoleAttribute) == "AXScrollArea" }
            let icons = area.map { AX.list($0, kAXChildrenAttribute).flatMap { AX.list($0, kAXChildrenAttribute) } } ?? []
            return icons.prefix(150).compactMap { e -> Control? in
                let a = AX.all(e, [kAXRoleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXPositionAttribute, kAXSizeAttribute])
                guard a[kAXRoleAttribute] as? String == "AXImage", let f = AX.rect(a), screen.intersects(f) else { return nil }
                let own = Labels.name(a)
                guard !own.isEmpty else { return nil }
                var c = Control(role: desk, label: own, value: windows.contains { $0.contains(CGPoint(x: f.midX, y: f.midY)) } ? covered : "", frame: f)
                (c.element, c.own) = (e, own)
                return c
            }.sorted { ($0.frame.minX, $0.frame.minY) < ($1.frame.minX, $1.frame.minY) }
        }
    }
    static let covered = "under a window; right_click and double_click still reach it"

    // MARK: Open menus and panels

    struct Box: Equatable { var id: CGWindowID, pid: pid_t, frame: CGRect, menu: Bool }
    /// Front to back.
    static func boxes() -> [Box] {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return all.compactMap { w in
            guard let layer = w[kCGWindowLayer as String] as? Int, layer > 20, let pid = w[kCGWindowOwnerPID as String] as? Int32, pid != AX.me,
                  w[kCGWindowAlpha as String] as? Double ?? 1 > 0.05, let id = w[kCGWindowNumber as String] as? UInt32,
                  let d = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: d), r.width > 40, r.height > 20 else { return nil }
            let menu = layer == Int(CGWindowLevelForKey(.popUpMenuWindow))
            // A panel hangs from the menu bar. Notices come by themselves.
            guard menu || (r.minY < 60 && r.height > 60 && r.height < 900 && r.width < 900 && !["Notification Center", "Window Server", "Dock"].contains(w[kCGWindowOwnerName as String] as? String ?? "")) else { return nil }
            return Box(id: id, pid: pid, frame: r, menu: menu)
        }
    }

    @MainActor private static var read: [CGWindowID: [Control]] = [:]
    /// What is in it: from its app if it says, otherwise from the words on it.
    @MainActor static func contents(of b: Box, in screen: CGRect, looking: Bool = false) async -> [Control] {
        let told = await AX.run(b.pid) { () -> [Control] in
            let app = AXUIElementCreateApplication(b.pid)
            let menus = items(of: b.pid).flatMap { AX.list($0, kAXChildrenAttribute) }.filter { AX.string($0, kAXRoleAttribute) == "AXMenu" }
            let near = (menus + AX.list(app, kAXWindowsAttribute)).first { AX.frame($0).map { f in let i = f.intersection(b.frame); return !i.isNull && i.width * i.height > 0.8 * f.width * f.height && f.height > 0.5 * b.frame.height } ?? false }
            return near.map { Labels.look(app, in: screen, root: $0).controls } ?? []
        }
        if !looking, told.contains(where: { b.menu ? $0.role == "menu item" : $0.role != "text" }) { return told }
        if b.menu, let r = read[b.id] { return r }
        guard warmed else { return [] }  // The picture will have to do
        // It fades in, so read until two readings agree
        var seen: [Control] = []
        let end = Date().addingTimeInterval(1.5)
        while Date() < end {
            // Not waited for past its time: it can't be stopped once it has begun
            var got: [Control]?
            Task { got = (try? await words(on: b)) ?? [] }
            while got == nil, Date() < end { try? await Task.sleep(for: .milliseconds(5)) }
            guard let next = got else { return [] }
            if !next.isEmpty, next.map(\.label) == seen.map(\.label) { break }
            seen = next
            try? await Task.sleep(for: .milliseconds(40))
        }
        if read.count > 20 { read = [:] }
        if !seen.isEmpty { read[b.id] = seen }
        return seen
    }

    /// Each line of a menu, read from a picture of that menu alone.
    private static func words(on b: Box) async throws -> [Control] {
        guard let w = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true).windows.first(where: { $0.windowID == b.id }) else { return [] }
        let config = SCStreamConfiguration()
        (config.width, config.height, config.showsCursor, config.ignoreShadowsSingleWindow) = (Int(b.frame.width * 2), Int(b.frame.height * 2), false, false)  // With its shadow, as the frame counts it too
        config.includeChildWindows = false  // The desktop and its menu count as one family, and all of it would be squeezed in
        let image = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: w), configuration: config)
        return try await lines(in: image).map { Control(role: b.menu ? "menu item" : "button", label: $0.text, frame: place($0.at, in: b.frame, whole: b.menu)) }
    }
    /// Where a line is on the screen. Vision measures from the bottom left, in parts of the picture.
    static func place(_ r: CGRect, in box: CGRect, whole: Bool) -> CGRect {
        let y = box.minY + (1 - r.maxY) * box.height, h = r.height * box.height
        return whole ? CGRect(x: box.minX + 6, y: y, width: box.width - 12, height: h) : CGRect(x: box.minX + r.minX * box.width, y: y, width: r.width * box.width, height: h)
    }
    static func lines(in image: CGImage) async throws -> [(text: String, at: CGRect)] {
        try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            (request.recognitionLevel, request.usesLanguageCorrection, request.automaticallyDetectsLanguage) = (.accurate, true, false)  // Detecting can load another model on the spot, for ten seconds
            let can = (try? request.supportedRecognitionLanguages()) ?? []
            let mine = Locale.preferredLanguages.prefix(3).compactMap { l in can.first { $0 == l } ?? can.first { $0.prefix(2) == l.prefix(2) } }
            request.recognitionLanguages = mine.contains { $0.hasPrefix("en") } ? mine : mine + ["en-US"]
            try VNImageRequestHandler(cgImage: image).perform([request])
            var rows: [(text: String, at: CGRect)] = []
            // Leftmost first, so the name comes before its shortcut
            for o in (request.results ?? []).sorted(by: { $0.boundingBox.minX < $1.boundingBox.minX }) {
                guard let t = o.topCandidates(1).first, t.confidence > 0.3, t.string.contains(where: \.isLetter) else { continue }
                if rows.contains(where: { abs($0.at.midY - o.boundingBox.midY) < o.boundingBox.height * 0.6 }) { continue }
                rows.append((plain(t.string), o.boundingBox))
            }
            return rows.sorted { $0.at.midY > $1.at.midY }
        }.value
    }

    /// Without what a tick beside it was taken for.
    static func plain(_ s: String) -> String {
        s.replacingOccurrences(of: #"^([^\p{L}\p{N}]+|[vV]\s+(?=\p{Lu}))"#, with: "", options: .regularExpression).replacingOccurrences(of: "...", with: "…")
    }

    @MainActor private(set) static var warmed = false
    /// The first reading loads a model, which can take seconds, and so can asking every app. Done before either is needed.
    @discardableResult static func warm() -> Task<Void, Never> {
        Task.detached(priority: .utility) {
            _ = await icons()
            let c = CGContext(data: nil, width: 64, height: 32, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            if let image = c?.makeImage() { _ = try? await lines(in: image) }
            await MainActor.run { warmed = true }
        }
    }
}

/// Disks that can be ejected.
enum Disks {
    static func all() -> [(name: String, url: URL)] {
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsInternalKey]
        return (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: .skipHiddenVolumes) ?? []).compactMap { u in
            guard u.path != "/", let v = try? u.resourceValues(forKeys: Set(keys)), v.volumeIsEjectable == true || v.volumeIsRemovable == true || v.volumeIsInternal != true else { return nil }
            return (v.volumeName ?? u.lastPathComponent, u)
        }
    }
    /// The one meant: its whole name, or the only one whose name shares a word with what was said.
    static func pick(_ want: String, from names: [String]) -> Int? {
        func words(_ s: String) -> [String] { s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !["the", "my", "drive", "disk", "volume", "dmg", "image", "installer"].contains($0) } }
        let w = words(want)
        guard !w.isEmpty else { return nil }
        if let i = names.firstIndex(where: { words($0) == w }) { return i }
        let near = names.indices.filter { !Set(words(names[$0])).isDisjoint(with: w) }
        return near.count == 1 ? near[0] : nil
    }
    static func eject(_ want: String) async throws -> String {
        let disks = all()
        guard let i = pick(want, from: disks.map(\.name)) else { throw ModelError(disks.isEmpty ? "no disk that can be ejected is connected" : "no single disk matches “\(want)”. These can be ejected: \(disks.map(\.name).joined(separator: ", "))") }
        let d = disks[i]
        do { try await Task.detached { try NSWorkspace.shared.unmountAndEjectDevice(at: d.url) }.value } catch { throw ModelError("“\(d.name)” was not ejected: \(error.localizedDescription)") }
        for _ in 0..<20 where all().contains(where: { $0.url == d.url }) { try await Task.sleep(for: .milliseconds(50)) }
        guard !all().contains(where: { $0.url == d.url }) else { throw ModelError("“\(d.name)” is still there") }
        return "“\(d.name)” is ejected"
    }
}
