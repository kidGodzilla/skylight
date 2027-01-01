import AppKit
import WebKit

/// Real windows that belong to this process, kept off the screen. They are read and pressed through Accessibility, by the same code that works the real Mac,
/// and drawn by asking the views to draw themselves. No pointer, no screen capture, and nothing in front of the user.
///
/// Ordinary controls need no permission, because macOS lets a process read its own windows. What is inside a web page lives in another process,
/// so that does need Accessibility to be allowed, for Skylight or for whatever started it.
@MainActor final class Stage: World {
    /// Where the practice screen is, in global points: far from any display.
    static let away = CGVector(dx: -12000, dy: 0)
    static var readsPages: Bool { AXIsProcessTrusted() }

    private(set) var windows: [StageWindow] = []  // Front first
    private(set) lazy var reach = Reach(touch: StageTouch(stage: self))
    private(set) var drawn: [Ink] = []
    func drew(_ ink: [Ink]) { if !ink.isEmpty { drawn = ink } }
    private(set) var frames: [Data] = [], log: [String] = []
    let form = StageForm()
    private let store = WKWebsiteDataStore.nonPersistent(), pages = StagePages()
    private var clipboard = ""

    /// All the windows, with one of them in front: "Form", "Kinds", "Daybook", "Postbox", "Needle", "Tally" or "Glint".
    static func stage(front: String) async throws -> Stage {
        guard (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool != true else { throw ModelError("the screen is locked, and macOS hides every window from Accessibility until it isn't") }
        NSApp.setActivationPolicy(.prohibited)  // So nothing here can ever take the focus
        let s = Stage()
        for (i, (name, path)) in [("Glint", "shader"), ("Tally", "charts"), ("Needle", "music"), ("Daybook", "calendar"), ("Postbox", "mail"), ("Kinds", "kinds")].enumerated() {
            try await s.open(name, path, CGRect(x: 40 + 40 * Double(i), y: 40 + 24 * Double(i), width: 1150, height: 760))
        }
        s.add(StageWindow("Form", view: s.form.view, CGRect(x: 320, y: 60, width: 760, height: 640)))
        NSApp.mainMenu = s.form.menu()
        guard let w = s.windows.first(where: { $0.app == front }) else { throw ModelError("no practice window called “\(front)”") }
        s.raise(w)
        return s
    }

    func window(_ app: String) -> StageWindow? { windows.first { $0.app == app } }

    @discardableResult func open(_ name: String, _ path: String, _ frame: CGRect, wait: Bool = true) async throws -> StageWindow {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = store
        c.setURLSchemeHandler(pages, forURLScheme: "stage")
        c.userContentController.addUserScript(WKUserScript(source: Self.quiet, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let web = StagePage(frame: CGRect(origin: .zero, size: frame.size), configuration: c), w = StageWindow(name, view: web, frame)
        let seen = Selector(("_setWindowOcclusionDetectionEnabled:"))  // A page that thinks it is hidden stops its timers
        if web.responds(to: seen) { web.perform(seen, with: nil) }
        add(w)
        web.load(URLRequest(url: URL(string: "stage://apps/\(path)/")!))
        guard wait else { return w }
        for _ in 0..<200 {
            if await ask(w, "document.readyState === 'complete' && !!document.querySelector('button')") as? Bool == true { return w }
            try await Task.sleep(for: .milliseconds(25))
        }
        throw ModelError("\(name) didn't load")
    }

    /// No sound, no real clipboard.
    private static let quiet = """
    window.MUTE = true
    Object.defineProperty(navigator, 'clipboard', { value: { write: async () => {}, writeText: async () => {} } })
    """

    func ask(_ w: StageWindow, _ js: String) async -> Any? { try? await w.web?.evaluateJavaScript(js) }

    /// What a page has saved, for checking: "calendar", "music", "mail" or "shader".
    func saved(_ key: String) async -> Any? {
        guard let w = windows.first(where: { $0.web != nil }), let t = await ask(w, "localStorage.getItem('\(key)')") as? String else { return nil }
        return try? JSONSerialization.jsonObject(with: Data(t.utf8))
    }

    private func add(_ w: StageWindow) {
        w.stage = self
        windows.insert(w, at: 0)
        w.place()
        w.orderBack(nil)
        raise(w)
    }
    func raise(_ w: StageWindow) {
        for x in windows where x !== w { x.order(.below, relativeTo: w.windowNumber) }
        NSApp.setAccessibilityFocusedWindow(w)  // What an app in the background would not say by itself
        NSApp.setAccessibilityMainWindow(w)
        windows.removeAll { $0 === w }
        windows.insert(w, at: 0)
        w.hidden = false
        if w.firstResponder === w { w.makeFirstResponder(w.web ?? w.initialFirstResponder) }
        for x in windows { NotificationCenter.default.post(name: x === w ? NSWindow.didBecomeKeyNotification : NSWindow.didResignKeyNotification, object: x) }  // What the window server would have said
    }
    func close() { for w in windows { w.attachedSheet.map(w.endSheet); w.web?.stopLoading(); w.orderOut(nil) }; windows = [] }

    // MARK: World

    var shown: [StageWindow] { windows.filter { !$0.hidden } }
    var now: Date { Date() }
    var demo: Bool { true }
    func prepare() async throws {}
    func prompt() -> String? { nil }
    func consequence(_ a: Action) -> (kind: Gate.Kind, question: String)? { nil }
    func names(at p: CGPoint?) -> [String] { shown.filter { p.map($0.spot.contains) ?? true }.map(\.name) }
    func minimized() async -> [String] { windows.filter(\.hidden).map(\.name) }
    func controls() async -> [Control] {
        guard !shown.isEmpty else { return [] }
        return await reach.controls(of: AX.me, in: Screen.frame.offsetBy(dx: Self.away.dx, dy: Self.away.dy)).map { Self.move($0, -1) }
    }
    private static func move(_ c: Control, _ by: CGFloat) -> Control { var c = c; c.frame = c.frame.offsetBy(dx: away.dx * by, dy: away.dy * by); return c }

    func perform(_ a: Action) async throws -> String? { try await act(a, on: nil).note }

    func act(_ a: Action, on c: Control?) async throws -> Outcome {
        log.append(a.summary)
        await reach.mark(shown.isEmpty ? nil : AX.me)
        let touch = StageTouch(stage: self)
        func at() throws -> CGPoint { let p = try Hands.point(a); return CGPoint(x: p.x + Self.away.dx, y: p.y + Self.away.dy) }
        if let c, c.role == "menu button", a.action == .fill, let w = shown.first, w.web != nil, let o = try await pick(a.text ?? "", c, in: w) { return o }
        if let c, c.element != nil, ![.window, .open_app, .use, .wait].contains(a.action) { return try await reach.act(a, on: Self.move(c, 1)) }
        switch a.action {
        case .click, .double_click: try await touch.click(at(), count: a.action == .click ? 1 : 2, right: false, held: a.held)
        case .fill:
            try await touch.click(at(), count: 1, right: false)
            try await Task.sleep(for: .milliseconds(40))
            try touch.key("cmd+a")
            if let t = a.text, !t.isEmpty { try await touch.type(t, slowly: false) } else { try touch.key("delete") }
        case .type: try await touch.type(a.text ?? "", slowly: false)
        case .key: try touch.key(a.text ?? "")
        case .scroll: touch.wheel(at: try at(), by: a.text?.lowercased() == "up" ? -400 : 400)
        case .open_app:
            guard let w = windows.first(where: { $0.app.lowercased() == a.text?.lowercased() }) else { throw ModelError("no app called “\(a.text ?? "")” is installed on this Mac") }
            raise(w)
            return Outcome(proof: .confirmed, note: "\(w.app) is in front")
        case .window:
            let want = a.target.lowercased()
            guard let w = windows.first(where: { $0.name.lowercased() == want }) ?? windows.first(where: { want.contains($0.app.lowercased()) }) else { throw ModelError("no window called “\(a.target)”") }
            switch a.text?.lowercased() {
            case "minimize": w.hidden = true; if let next = shown.first { raise(next) }
            case "front", "restore": raise(w)
            case "close": windows.removeAll { $0 === w }; w.orderOut(nil)
            case "maximize": raise(w); w.spot = CGRect(x: 0, y: 25, width: Screen.frame.width, height: Screen.frame.height - 25); w.place()
            default: throw ModelError("text must be one of minimize, maximize, restore, close, front")
            }
            return Outcome(proof: .confirmed, note: "")
        case .wait: try await Task.sleep(for: .milliseconds(500))
        case .right_click: throw ModelError("menus don't open in practice windows")
        case .use: throw ModelError("the calendar, reminders and files are not part of these practice windows")
        case .ask, .done, .draw, .menu, .drag: break
        }
        return Outcome(proof: .unknown, note: "", mouse: true)
    }

    /// A page's list of choices opens as a real menu, which would land on the user's screen. So the page is asked to choose, by the same rules as `Reach.pick`. Nil when it isn't such a list.
    private func pick(_ text: String, _ c: Control, in w: StageWindow) async throws -> Outcome? {
        guard let web = w.web else { return nil }
        let x = c.frame.midX - w.spot.minX, y = c.frame.midY - (w.spot.maxY - web.frame.height)
        let js = """
        const e = document.elementFromPoint(x, y)?.closest('select')
        if (!e) return null
        const all = [...e.options].map(o => o.text), low = all.map(t => t.toLowerCase()), part = low.filter(t => t.includes(want))
        const i = low.indexOf(want) >= 0 ? low.indexOf(want) : part.length === 1 ? low.indexOf(part[0]) : -1
        if (i >= 0 && i !== e.selectedIndex) { e.selectedIndex = i; for (const t of ['input', 'change']) e.dispatchEvent(new Event(t, { bubbles: true })) }
        return [i >= 0 ? all[i] : '', ...all]
        """
        guard let r = try? await web.callAsyncJavaScript(js, arguments: ["x": x, "y": y, "want": text.lowercased().trimmingCharacters(in: .whitespaces)], in: nil, contentWorld: .page) as? [String], let hit = r.first else { return nil }
        guard !hit.isEmpty else { throw ModelError("“\(c.label)” has no “\(text)”. It offers: \(r.dropFirst().prefix(20).joined(separator: ", "))") }
        return Outcome(proof: .confirmed, note: "“\(c.label)” is now “\(hit)”")
    }

    var frontFrame: CGRect? { shown.first?.spot }
    func settle(max: Double) async -> Bool { await reach.settle(max: max, front: { AX.me }) }
    func menus() async -> [Command] { await reach.menus(of: AX.me) }
    func choose(_ path: String) async throws -> Outcome { try await reach.choose(path, in: AX.me) }
    func drag(from a: Place, to b: Place) async throws -> Outcome {
        func far(_ p: Place) -> Place { switch p { case .at(let p): .at(CGPoint(x: p.x + Self.away.dx, y: p.y + Self.away.dy)); case .on(let c): .on(Self.move(c, 1)) } }
        await reach.mark(AX.me)
        return try await reach.drag(from: far(a), to: far(b))
    }

    /// The practice screen, as a camera would see it.
    func capture(width: Int) async throws -> Shot {
        let size = Screen.frame.size, sharp = max(width, 2560), h = Int(Double(sharp) * size.height / size.width), k = Double(sharp) / size.width  // As sharp as the real one
        var pictures: [(NSImage, CGRect)] = []
        for w in shown.reversed() {
            for (x, r) in [(w, w.spot)] + (w.attachedSheet.map { s in [(s, CGRect(x: w.spot.midX - s.frame.width / 2, y: w.spot.minY + 28, width: s.frame.width, height: s.frame.height))] } ?? []) {
                guard let v = x.contentView?.superview, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { continue }
                v.cacheDisplay(in: v.bounds, to: rep)
                let i = NSImage(size: r.size)
                i.addRepresentation(rep)
                pictures.append((i, r))
            }
            if let web = w.web, let i = try? await web.takeSnapshot(configuration: nil) { pictures.append((i, CGRect(x: w.spot.minX, y: w.spot.maxY - web.frame.height, width: web.frame.width, height: web.frame.height))) }
        }
        let g = CGContext(data: nil, width: sharp, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        g.translateBy(x: 0, y: CGFloat(h))
        g.scaleBy(x: k, y: -k)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: true)
        NSColor(red: 0.62, green: 0.72, blue: 0.82, alpha: 1).setFill()
        CGRect(origin: .zero, size: size).fill()
        for (i, r) in pictures { i.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil) }
        NSGraphicsContext.restoreGraphicsState()
        let image = g.makeImage()!
        let shot = try Shot(of: image, width: width)
        frames.append(shot.jpeg)
        return shot
    }

    /// Copy and paste between practice windows, without the user's clipboard.
    fileprivate func edit(_ k: String, in w: StageWindow) -> Bool {
        let r = w.firstResponder, text = r as? NSTextView
        switch k {
        case "cmd+a": if let text { text.selectAll(nil) } else { w.web?.evaluateJavaScript("document.activeElement?.select ? document.activeElement.select() : document.execCommand('selectAll'); 0") }
        case "cmd+c", "cmd+x":
            if let text { clipboard = (text.string as NSString).substring(with: text.selectedRange()); if k == "cmd+x" { text.insertText("", replacementRange: text.selectedRange()) } }
            else { w.web?.evaluateJavaScript("(() => { const e = document.activeElement; return e?.value?.slice(e.selectionStart, e.selectionEnd) ?? String(getSelection()) })()") { [weak self] v, _ in self?.clipboard = v as? String ?? "" } }
        case "cmd+v":
            if let text { text.insertText(clipboard, replacementRange: text.selectedRange()) } else { w.web?.callAsyncJavaScript("document.execCommand('insertText', false, s)", arguments: ["s": clipboard], in: nil, in: .page) }
        default: return false
        }
        return true
    }
}

/// A window that believes it is in front but never comes near the user's.
final class StageWindow: NSWindow {
    let app: String
    weak var stage: Stage?
    var spot: CGRect  // On the practice screen, from its top left
    var hidden = false
    var web: WKWebView? { contentView as? WKWebView }
    var name: String { let t = web?.title ?? ""; return t.isEmpty || t == app ? app : "\(app) “\(t)”" }

    init(_ app: String, view: NSView, _ spot: CGRect) {
        (self.app, self.spot) = (app, spot)
        super.init(contentRect: CGRect(origin: .zero, size: spot.size), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        (title, isReleasedWhenClosed, hidesOnDeactivate, animationBehavior, isExcludedFromWindowsMenu) = (app, false, false, .none, true)
        appearance = NSAppearance(named: .aqua)
        collectionBehavior = [.ignoresCycle, .stationary]
        contentView = view
    }

    /// Off the screen before it is ever shown.
    func place() {
        (placing, alphaValue, ignoresMouseEvents) = (true, 0, true)
        defer { placing = false }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        setFrame(CGRect(x: spot.minX + Stage.away.dx, y: top - spot.maxY - Stage.away.dy, width: spot.width, height: spot.height), display: false)
    }
    private var placing = false
    /// A sheet makes macOS pull its window onto the screen. Not here.
    override func setFrame(_ r: CGRect, display: Bool) { if placing || stage == nil { super.setFrame(r, display: display) } }
    override func setFrame(_ r: CGRect, display: Bool, animate: Bool) { setFrame(r, display: display) }
    override func setFrameOrigin(_ p: CGPoint) { if placing || stage == nil { super.setFrameOrigin(p) } }
    private var front: Bool { stage.map { s in s.shown.first === self || s.shown.first?.attachedSheet === self } ?? true }
    override var isKeyWindow: Bool { front && attachedSheet == nil }
    override var isMainWindow: Bool { front }
    override func isAccessibilityMain() -> Bool { front }
    override func isAccessibilityFocused() -> Bool { isKeyWindow }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func constrainFrameRect(_ r: CGRect, to s: NSScreen?) -> CGRect { r }
    override func makeKeyAndOrderFront(_ sender: Any?) {}
    override func orderFront(_ sender: Any?) { super.orderBack(sender) }
    override func orderFrontRegardless() {}
    override func makeKey() {}
}

final class StagePage: WKWebView { override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true } }

/// Events handed straight to the practice windows. The real pointer, keyboard and clipboard never hear of them.
struct StageTouch: Touch {
    weak var stage: Stage?
    var opensMenus: Bool { false }

    private func hit(_ p: CGPoint) throws -> (StageWindow, CGPoint) {
        guard let stage, let w = stage.shown.first(where: { $0.spot.contains(CGPoint(x: p.x - Stage.away.dx, y: p.y - Stage.away.dy)) }) else { throw ModelError("there is no practice window at that point") }
        stage.raise(w)
        let x = w.attachedSheet as? StageWindow ?? w, top = NSScreen.screens.first?.frame.maxY ?? 0
        return (x, x.convertPoint(fromScreen: CGPoint(x: p.x, y: top - p.y)))
    }
    private func mouse(_ t: NSEvent.EventType, _ w: NSWindow, _ p: CGPoint, _ n: Int = 1, _ held: CGEventFlags = []) -> NSEvent? {
        NSEvent.mouseEvent(with: t, location: p, modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(held.rawValue)), timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: n, pressure: t == .leftMouseUp ? 0 : 1)
    }

    func click(_ p: CGPoint, count: Int, right: Bool, held: CGEventFlags) async throws {
        guard !right else { throw ModelError("menus don't open in practice windows") }
        let (w, q) = try hit(p)
        if w.contentView?.superview?.hitTest(w.contentView!.superview!.convert(q, from: nil)) is NSPopUpButton { throw ModelError("menus don't open in practice windows. Use fill with the name of the option") }
        for n in 1...count {
            // Buttons follow the pointer in a loop of their own until it is let go, so that has to be waiting already.
            if w.web == nil, let up = mouse(.leftMouseUp, w, q, n, held) { NSApp.postEvent(up, atStart: false) }
            if let down = mouse(.leftMouseDown, w, q, n, held) { w.sendEvent(down) }
            if w.web != nil, let up = mouse(.leftMouseUp, w, q, n, held) { w.sendEvent(up) }
        }
        try await Task.sleep(for: .milliseconds(10))
    }

    func type(_ text: String, slowly: Bool) async throws {
        for ch in text { send(ch == "\n" ? "\r" : String(ch), ch == "\n" ? 36 : 0); if slowly { try await Task.sleep(for: .milliseconds(4)) } }
        try await Task.sleep(for: .milliseconds(10))
    }
    private func send(_ s: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) {
        guard let front = stage?.shown.first else { return }
        let w = front.attachedSheet ?? front
        for t in [NSEvent.EventType.keyDown, .keyUp] {
            if let e = NSEvent.keyEvent(with: t, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code) {
                if t == .keyDown, flags.contains(.command), w.performKeyEquivalent(with: e) || NSApp.mainMenu?.performKeyEquivalent(with: e) == true { return }
                w.sendEvent(e)
            }
        }
    }

    func key(_ combo: String) throws {
        let parts = combo.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        var flags: NSEvent.ModifierFlags = []
        for p in parts.dropLast() { switch p { case "cmd", "command": flags.insert(.command); case "shift": flags.insert(.shift); case "alt", "option", "opt": flags.insert(.option); default: flags.insert(.control) } }
        guard let last = parts.last, let code = Hands.codes[last], let stage, let w = stage.shown.first else { throw ModelError("Unknown key “\(combo)”") }
        if flags == .command, stage.edit("cmd+\(last)", in: w.attachedSheet as? StageWindow ?? w) { return }
        func arrow(_ n: Int) -> String { String(UnicodeScalar(n)!) }
        let special = ["return": "\r", "enter": "\r", "tab": "\t", "space": " ", "delete": "\u{7f}", "backspace": "\u{7f}", "escape": "\u{1b}", "esc": "\u{1b}", "up": arrow(NSUpArrowFunctionKey), "down": arrow(NSDownArrowFunctionKey),
                       "left": arrow(NSLeftArrowFunctionKey), "right": arrow(NSRightArrowFunctionKey), "home": arrow(NSHomeFunctionKey), "end": arrow(NSEndFunctionKey), "pageup": arrow(NSPageUpFunctionKey), "pagedown": arrow(NSPageDownFunctionKey)]
        send(special[last] ?? last, code, flags)
    }

    func wheel(at p: CGPoint, by pixels: Int) {
        guard let (w, q) = try? hit(p) else { return }
        if let web = w.web {  // A wheel event can't be aimed at a window that isn't under the pointer, so the page is asked to do what the wheel would
            let at = web.convert(q, from: nil)
            web.evaluateJavaScript("""
            (() => { let e = document.elementFromPoint(\(at.x), \(web.isFlipped ? at.y : web.bounds.height - at.y))
            while (e && !(e.scrollHeight > e.clientHeight + 1 && /auto|scroll/.test(getComputedStyle(e).overflowY))) e = e.parentElement
            ;(e ?? document.scrollingElement).scrollBy(0, \(pixels)) })(); 0
            """)
        } else if let v = w.contentView?.hitTest(q), let s = v.enclosingScrollView ?? v as? NSScrollView, let doc = s.documentView {
            let c = s.contentView, y = c.bounds.minY + (doc.isFlipped ? 1 : -1) * CGFloat(pixels)
            c.scroll(to: CGPoint(x: c.bounds.minX, y: min(max(0, y), max(0, doc.frame.height - c.bounds.height))))
            s.reflectScrolledClipView(c)
        }
    }

    func drag(from a: CGPoint, to b: CGPoint) async throws {
        let (w, start) = try hit(a), top = NSScreen.screens.first?.frame.maxY ?? 0
        func inside(_ p: CGPoint) -> CGPoint { w.convertPoint(fromScreen: CGPoint(x: p.x, y: top - p.y)) }
        let path = Hands.path(a, b).map(inside), moves = path.compactMap { mouse(.leftMouseDragged, w, $0) } + [mouse(.leftMouseUp, w, inside(b))].compactMap { $0 }
        if w.web == nil { for e in moves { NSApp.postEvent(e, atStart: false) } }
        if let down = mouse(.leftMouseDown, w, start) { w.sendEvent(down) }
        if w.web != nil { for e in moves { w.sendEvent(e); try await Task.sleep(for: .milliseconds(8)) } }
    }
}

/// The demo pages, out of the app's own copy, plus one page with every kind of control.
final class StagePages: NSObject, WKURLSchemeHandler {
    private let root = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/Skylight Demo.app/Contents/Resources/apps").resolvingSymlinksInPath()

    func webView(_ w: WKWebView, start task: WKURLSchemeTask) {
        let url = task.request.url!, path = url.path(percentEncoded: false)
        let own = path == "/kinds/" ? Self.kinds : path == "/late/" ? Self.late : nil
        let file = root.appendingPathComponent(path.hasSuffix("/") ? path + "index.html" : path).resolvingSymlinksInPath()
        guard let data = own.map({ Data($0.utf8) }) ?? (file.path.hasPrefix(root.path + "/") ? try? Data(contentsOf: file) : nil) else { return task.didFailWithError(URLError(.fileDoesNotExist)) }
        let types = ["js": "text/javascript", "css": "text/css", "svg": "image/svg+xml", "webmanifest": "application/manifest+json"]
        task.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": types[file.pathExtension] ?? "text/html; charset=utf-8"])!)
        task.didReceive(data)
        task.didFinish()
    }
    func webView(_ w: WKWebView, stop task: WKURLSchemeTask) {}

    private static let late = """
    <!doctype html><title>Late</title><body><script>setTimeout(() => document.body.innerHTML = '<h1>Here now</h1><button>One</button><button>Two</button><button>Three</button><p>Some words to read.</p>', 600)</script>
    """
    private static let kinds = """
    <!doctype html><title>Kinds</title><style>body { font: 15px system-ui; display: grid; gap: 8px; padding: 16px; grid-template-columns: 1fr 1fr; align-content: start } #long { height: 120px; overflow: auto; border: 1px solid gray }</style>
    <button id=count onclick="n.textContent = ++total + ' presses'">Count</button><p id=n>0 presses</p>
    <button onclick="setTimeout(() => n.textContent = 'slow one done', 300)">Slow</button><button>Idle</button>
    <a href="#there" onclick="n.textContent = 'link followed'">Follow me</a><button disabled>Greyed</button>
    <label>Name <input id=name value="Old name"></label><label>Amount <input id=amount type=number></label>
    <label>Start <input id=start type=date></label><label>Alarm <input id=alarm type=time></label><label>Search <input id=search type=search></label><label>Secret <input id=secret type=password></label>
    <label>Notes <textarea id=notes rows=3>Old notes</textarea></label><div id=rich contenteditable role=textbox aria-label=Rich aria-multiline=true>Old <b>rich</b> text</div>
    <label><input id=agree type=checkbox> Agree</label><span><label><input type=radio name=size> Small</label> <label><input id=large type=radio name=size> Large</label></span>
    <label>Volume <input id=volume type=range min=0 max=10 value=3></label><button id=switch role=switch aria-checked=false aria-label=Wifi onclick="ariaChecked = ariaChecked === 'true' ? 'false' : 'true'">Wifi</button>
    <button id=swap onclick="redraw(this)">Swap</button><button id=gone onclick="n.textContent = 'removed'">Doomed</button>
    <div id=long>\((1...60).map { "<p>Line \($0)</p>" }.joined())</div>
    <script>const redraw = b => { b.replaceWith(b.cloneNode(true)); n.textContent = 'swapped' }; let total = 0; window.heard = []; for (const t of ['input', 'change', 'click', 'focusin']) addEventListener(t, e => heard.push(t + ':' + e.target.id), true)</script>
    """
}

/// Its options can be chosen without opening the menu, because a real menu would open on the user's screen.
final class StagePopUp: NSPopUpButton {
    private final class Option: NSAccessibilityElement {
        weak var owner: NSPopUpButton?
        override func accessibilityPerformPress() -> Bool {
            guard let owner, let t = accessibilityTitle() else { return false }
            owner.selectItem(withTitle: t)
            return owner.sendAction(owner.action, to: owner.target)
        }
    }
    private lazy var list: NSAccessibilityElement = {
        let m = NSAccessibilityElement()
        m.setAccessibilityRole(.menu)
        m.setAccessibilityParent(self)
        m.setAccessibilityChildren(itemTitles.map { t in let o = Option(); o.owner = self; o.setAccessibilityRole(.menuItem); o.setAccessibilityTitle(t); o.setAccessibilityParent(m); return o })
        return m
    }()
    override func accessibilityChildren() -> [Any]? { [list] }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .popUpButton }
    override func accessibilityValue() -> Any? { titleOfSelectedItem }
}

/// An ordinary window with one of everything, and a note of what its app was told.
@MainActor final class StageForm: NSObject, NSTextFieldDelegate, NSTextViewDelegate, NSTableViewDataSource, NSTableViewDelegate {
    let view = NSView(frame: CGRect(x: 0, y: 0, width: 760, height: 612))
    let status = NSTextField(labelWithString: "0 presses"), name = NSTextField(string: "Old name"), search = NSSearchField(), secret = NSSecureTextField(), combo = NSComboBox()
    let agree = NSButton(checkboxWithTitle: "Agree", target: nil, action: nil), small = NSButton(radioButtonWithTitle: "Small", target: nil, action: nil), large = NSButton(radioButtonWithTitle: "Large", target: nil, action: nil)
    let wifi = NSSwitch(), volume = NSSlider(value: 3, minValue: 0, maxValue: 10, target: nil, action: nil), colour = StagePopUp(), notes = NSTextView(), table = NSTableView()
    private(set) var doomed: NSButton!, count: NSButton!
    var presses = 0, heard: [String] = [], opened: StageWindow?, sidebar = true

    override init() {
        super.init()
        func put(_ v: NSView, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat = 24) { v.frame = CGRect(x: x, y: 612 - y - h, width: w, height: h); view.addSubview(v) }
        func button(_ t: String, _ x: CGFloat, _ s: Selector) -> NSButton { let b = NSButton(title: t, target: self, action: s); put(b, x, 16, 90, 28); return b }
        count = button("Count", 16, #selector(press))
        _ = button("Slow", 110, #selector(slow)); _ = button("Idle", 204, #selector(idle)); _ = button("Ask", 298, #selector(sheet))
        button("Greyed", 392, #selector(press)).isEnabled = false
        doomed = button("Doomed", 486, #selector(press))
        put(status, 590, 20, 160)
        let total = NSTextField(labelWithString: "4,182")  // Like Calculator, whose display is called “Edit field”
        total.setAccessibilityLabel("Display"); put(total, 650, 98, 80); put(NSTextField(labelWithString: "Display"), 590, 98, 58)
        for (i, (label, field)) in [("Name", name), ("Search", search), ("Secret", secret), ("Fruit", combo)].enumerated() {
            let y = 64 + CGFloat(i) * 34
            put(NSTextField(labelWithString: label + ":"), 16, y, 70); put(field, 90, y, 220)
            field.delegate = self
        }
        combo.addItems(withObjectValues: ["Apple", "Pear", "Plum"])
        for (b, x) in [(agree, 340.0), (small, 440), (large, 520)] { (b.target, b.action) = (self, #selector(picked)); put(b, x, 64, 80) }
        put(NSTextField(labelWithString: "Wifi"), 340, 98, 60); put(wifi, 400, 98, 50)
        put(NSTextField(labelWithString: "Volume"), 340, 132, 60); put(volume, 400, 132, 160)
        put(NSTextField(labelWithString: "Colour"), 340, 166, 60); put(colour, 400, 166, 120)
        colour.addItems(withTitles: ["Red", "Green", "Blue"])
        for c in [wifi, volume, colour] as [NSControl] { (c.target, c.action) = (self, #selector(picked)) }
        wifi.setAccessibilityLabel("Wifi")
        let words = NSScrollView()
        notes.string = "Old notes"; notes.delegate = self; notes.frame = CGRect(x: 0, y: 0, width: 340, height: 360); notes.setAccessibilityLabel("Notes")
        (words.documentView, words.hasVerticalScroller) = (notes, true)
        put(words, 16, 216, 350, 370)
        let list = NSScrollView(), column = NSTableColumn(identifier: .init("item"))
        column.width = 320
        table.addTableColumn(column); table.headerView = nil; table.dataSource = self; table.delegate = self; table.setAccessibilityLabel("Items")
        (list.documentView, list.hasVerticalScroller) = (table, true)
        put(list, 390, 216, 350, 370)
        table.reloadData()
        put(NSSearchField(), 590, 166, 140)                 // Like Dictionary, whose search box has no name
    }

    @objc private func press(_ b: NSButton) { presses += 1; status.stringValue = "\(presses) presses"; heard.append("pressed \(b.title)") }
    @objc private func slow() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.status.stringValue = "slow one done" } }
    @objc private func idle() { heard.append("pressed Idle") }
    @objc private func picked(_ c: NSControl) { heard.append("changed \(type(of: c))") }
    @objc private func sheet() {
        let v = NSView(frame: CGRect(x: 0, y: 0, width: 320, height: 120)), q = NSTextField(labelWithString: "Keep the changes?")
        q.frame = CGRect(x: 20, y: 80, width: 280, height: 20)
        let keep = NSButton(title: "Keep", target: self, action: #selector(answer)), drop = NSButton(title: "Discard", target: self, action: #selector(answer))
        keep.frame = CGRect(x: 220, y: 16, width: 84, height: 28); drop.frame = CGRect(x: 120, y: 16, width: 90, height: 28); keep.keyEquivalent = "\r"
        for x in [q, keep, drop] { v.addSubview(x) }
        let w = StageWindow("Question", view: v, CGRect(x: 0, y: 0, width: 320, height: 148))
        guard let home = view.window as? StageWindow else { return }
        w.stage = home.stage
        w.spot = CGRect(x: home.spot.midX - 160, y: home.spot.minY + 28, width: 320, height: 148)
        w.place()
        opened = w
        home.beginSheet(w)
        for x in [home, w] { x.place() }
    }
    @objc private func answer(_ b: NSButton) { if let w = opened { view.window?.endSheet(w); opened = nil }; status.stringValue = "chose \(b.title)" }
    @objc func command(_ i: NSMenuItem) { heard.append("menu \(i.title)"); status.stringValue = "menu \(i.title)"; if i.title == "Show Sidebar" { sidebar.toggle(); i.state = sidebar ? .on : .off } }

    func controlTextDidChange(_ n: Notification) { if let f = n.object as? NSTextField { heard.append("typed in \(f === name ? "Name" : f === search ? "Search" : f === secret ? "Secret" : "Fruit")") } }
    func textDidChange(_ n: Notification) { heard.append("typed in Notes") }
    func numberOfRows(in t: NSTableView) -> Int { 200 }
    func tableView(_ t: NSTableView, viewFor c: NSTableColumn?, row: Int) -> NSView? { let f = NSTextField(labelWithString: "Item \(row + 1)"), v = NSTableCellView(); f.frame = CGRect(x: 4, y: 0, width: 200, height: 18); v.addSubview(f); v.textField = f; return v }
    func tableViewSelectionDidChange(_ n: Notification) { heard.append("selected row \(table.selectedRow + 1)") }

    func menu() -> NSMenu {
        let bar = NSMenu()
        for (title, items) in [("Skylight", [("About", "")]), ("File", [("New Note", "n"), ("Save As…", "S"), ("Revert", "")]), ("View", [("Show Sidebar", "")])] {
            let top = NSMenuItem(title: title, action: nil, keyEquivalent: ""), m = NSMenu(title: title)
            m.autoenablesItems = false
            for (t, k) in items { let i = NSMenuItem(title: t, action: #selector(command), keyEquivalent: k); i.target = self; i.isEnabled = t != "Revert"; if t == "Show Sidebar" { i.state = .on }; m.addItem(i) }
            if title == "File" { let i = NSMenuItem(title: "Export", action: nil, keyEquivalent: ""), s = NSMenu(title: "Export"), p = NSMenuItem(title: "PDF…", action: #selector(command), keyEquivalent: ""); s.autoenablesItems = false; p.target = self; s.addItem(p); i.submenu = s; m.addItem(i) }
            top.submenu = m
            bar.addItem(top)
        }
        return bar
    }
}

/// `--practice stage`: does every kind of control answer, in real AppKit and web windows? No model.
extension Practice {
    private static func ms(_ t: Date) -> Double { Date().timeIntervalSince(t) * 1000 }
    private static func say(_ name: String, _ all: [Double]) {
        let s = all.sorted()
        if !s.isEmpty { print("TIME \(name): median \(String(format: "%.1f", s[s.count / 2])) ms, slowest \(String(format: "%.1f", s.last!)) ms, \(s.count) runs") }
    }

    static func stage() async {
        setvbuf(stdout, nil, _IOLBF, 0)
        let awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "Practice")
        defer { ProcessInfo.processInfo.endActivity(awake) }
        var right = 0, total = 0
        func check(_ what: String, _ ok: Bool, _ seen: String = "") { total += 1; if ok { right += 1; print("PASS \(what)") } else { print("FAIL \(what) | \(seen) | in front: \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "none")") } }
        rulesOfReach { check($0, $1, $2) }
        let s: Stage
        do { s = try await Stage.stage(front: "Form") } catch { return print("FAIL no stage: \(error.localizedDescription)") }
        defer { s.close() }
        let f = s.form, clip = NSPasteboard.general.changeCount
        var pressed: [Double] = [], filled: [Double] = [], read: [Double] = []
        func look() async -> [Control] { let t = Date(); let c = await s.controls(); read.append(ms(t)); return c }
        func one(_ role: String, _ label: String) async -> Control? { await look().first { $0.role == role && $0.label == label } }
        /// Does one step, through the same call the agent makes.
        func act(_ k: Action.Kind, _ c: Control?, _ text: String? = nil) async -> Outcome {
            guard let c else { return Outcome(proof: .unknown, note: "NOT LISTED") }
            let t = Date()
            defer { if k == .fill { filled.append(ms(t)) } else if k == .click { pressed.append(ms(t)) } }
            do { return try await s.act(Action(left: "", action: k, target: c.label, risky: false, text: text), on: c) } catch { return Outcome(proof: .nothing, note: "REFUSED: " + error.localizedDescription) }
        }
        func quick(_ o: Outcome) -> Bool { o.proof == .confirmed && !o.mouse }

        // Ordinary windows
        var c = await look()
        check("front window", s.names(at: nil).first == "Form")
        check("lists every kind", Set(["button", "field", "checkbox", "option", "switch", "slider", "menu button", "row", "scroll area", "text"]).isSubset(of: Set(c.map(\.role))), c.map(\.line).joined(separator: "\n"))
        check("no doubles", Set(c.map { "\($0.role)|\($0.label)|\($0.frame)" }).count == c.count)
        check("greyed out things are left out", !c.contains { $0.label == "Greyed" })
        let again = await look()
        check("same order every time", again.map(\.line) == c.map(\.line))
        check("fields are named by the words beside them", ["Name", "Search", "Secret", "Fruit"].allSatisfy { n in c.contains { $0.role == "field" && $0.label == n } }, c.filter { $0.role == "field" }.map(\.line).joined(separator: "\n"))
        check("a list says there is more below", c.contains { $0.role == "scroll area" && $0.value.hasPrefix("more below") && $0.value.contains("200 rows") }, c.filter { $0.role == "scroll area" }.map(\.line).joined(separator: "\n"))
        check("a named text shows what it holds", c.contains { $0.label == "Display" && $0.value == "4,182" }, c.filter { $0.role == "text" }.map(\.line).joined(separator: "\n"))
        check("a search box is called one", c.filter { $0.role == "field" && $0.label == "Search" }.count == 2, c.filter { $0.role == "field" }.map(\.line).joined(separator: "\n"))
        var o = await act(.click, await one("button", "Count"))
        check("press a button", f.presses == 1 && o.proof == .reacted && !o.mouse, "\(f.presses) \(o)")
        _ = await s.settle(max: 1)
        o = await act(.click, await one("button", "Idle"))
        check("a button that does nothing is said to do nothing", o.proof == .nothing && f.heard.filter { $0 == "pressed Idle" }.count == 1, "\(o)")
        for (role, label, want) in [("checkbox", "Agree", "on"), ("option", "Large", "selected"), ("switch", "Wifi", "on")] {
            o = await act(.click, await one(role, label))
            check("press a \(role)", quick(o) && o.note.hasSuffix(want), "\(o)")
        }
        check("the app heard about each", f.heard.filter { $0.hasPrefix("changed") }.count == 3 && f.agree.state == .on && f.large.state == .on && f.wifi.state == .on, "\(f.heard)")
        o = await act(.fill, await one("checkbox", "Agree"), "on")
        check("setting what is already set changes nothing", quick(o) && f.agree.state == .on, "\(o)")
        o = await act(.fill, await one("slider", "Volume"), "7")
        check("set a slider", quick(o) && f.volume.doubleValue == 7, "\(o)")
        o = await act(.fill, await one("menu button", "Colour"), "Blue")
        check("choose from a menu button", quick(o) && f.colour.titleOfSelectedItem == "Blue", "\(o)")
        o = await act(.fill, await one("menu button", "Colour"), "Mauve")
        check("an option that isn't there lists what is", o.note.contains("Red, Green, Blue"), "\(o)")
        for (label, text, holds) in [("Name", "Zoë O'Brien", { f.name.stringValue }), ("Search", "red shoes", { f.search.stringValue }), ("Secret", "hunter2", { f.secret.stringValue }), ("Fruit", "Plum", { f.combo.stringValue }), ("Notes", "One\nTwo\nThree", { f.notes.string })] as [(String, String, () -> String)] {
            f.heard = []
            o = await act(.fill, await one("field", label), text)
            check("fill \(label)", quick(o) && holds() == text, "\(holds()) \(o)")
            check("the app heard typing in \(label)", f.heard.contains("typed in \(label)"), "\(f.heard)")
        }
        check("a password is never repeated", await { !(await look()).contains { $0.line.contains("hunter2") } }())
        o = await act(.type, await one("field", "Name"), " Jr")
        check("add to a field", f.name.stringValue == "Zoë O'Brien Jr", "\(f.name.stringValue) \(o)")
        o = await act(.fill, await one("field", "Name"), "")
        check("empty a field", quick(o) && f.name.stringValue.isEmpty, "\(f.name.stringValue) \(o)")
        o = await act(.click, await one("field", "Name"))
        check("click into a field", quick(o), "\(o)")
        try? await StageTouch(stage: s).type("typed by key", slowly: false)
        check("keys go where typing goes", f.name.stringValue == "typed by key", f.name.stringValue)
        o = await act(.click, await one("row", "Item 4"))
        check("select a row", quick(o) && f.table.selectedRow == 3 && f.heard.contains("selected row 4"), "\(f.table.selectedRow) \(o)")
        let list = { await look().first { $0.role == "scroll area" && $0.frame.minX > 600 } }
        o = await act(.scroll, await list(), "down")
        c = await look()
        check("scroll a page", o.proof == .confirmed && !c.contains { $0.label == "Item 1" } && c.contains { $0.label == "Item 20" }, "\(o) \(c.filter { $0.role == "row" }.map(\.label))")
        o = await act(.scroll, await list(), "bottom")
        let last = await one("row", "Item 200")
        check("scroll to the end", o.note.contains("end") && last != nil, "\(o)")
        o = await act(.scroll, await list(), "down")
        check("says when there is no more", o.note.contains("already at the end"), "\(o)")
        o = await act(.scroll, await list(), "top")
        check("scroll to the top", (await one("row", "Item 1")) != nil, "\(o)")
        o = await act(.scroll, await list(), "Item 120")
        let far = await one("row", "Item 120")
        check("jump to some words", o.note.contains("in view") && far != nil, "\(o)")
        o = await act(.scroll, await list(), "item 12")
        check("the whole name, not a part", (await one("row", "Item 12")) != nil, "\(o)")
        o = await act(.scroll, await list(), "top")
        if let low = await look().filter({ $0.role == "row" && $0.label.hasPrefix("Item ") }).max(by: { $0.frame.midY < $1.frame.midY }) {
            o = await act(.scroll, await list(), low.label)
            let now = await one("row", low.label)
            check("brings words at the very bottom up, with what is below them", o.proof == .confirmed && now.map { $0.frame.midY < low.frame.midY - 20 } == true, "\(low.label) \(low.frame.midY) -> \(now?.frame.midY ?? -1) \(o)")
            o = await act(.scroll, await list(), low.label)
            check("admits when it was already in view", o.proof == .nothing && o.note.contains("already in view"), "\(o)")
        } else { check("finds the lowest row", false, "no rows") }
        o = await act(.scroll, await list(), "Item 999")
        check("says when the words aren't there", o.note.contains("isn't in there"), "\(o)")
        o = await act(.scroll, await list(), "top")

        // Things that change between looking and acting
        let count = await one("button", "Count"), was = f.presses
        f.count.setFrameOrigin(CGPoint(x: 560, y: 480))
        o = await act(.click, count)
        check("a button that moved is still pressed", f.presses == was + 1, "\(o)")
        let doomed = await one("button", "Doomed")
        f.doomed.removeFromSuperview()
        o = await act(.click, doomed)
        check("a button that vanished is not", o.note.contains("no longer there") && f.presses == was + 1, "\(o)")
        let renamed = await one("button", "Count")
        f.count.title = "Delete all"
        o = await act(.click, renamed)
        check("nor one that now says something else", o.note.hasPrefix("REFUSED") && f.presses == was + 1, "\(o)")
        f.count.title = "Count"
        let soon = await one("button", "Count")
        f.count.isEnabled = false
        o = await act(.click, soon)
        check("nor one that is now greyed out", o.note.contains("greyed out") && f.presses == was + 1, "\(o)")
        f.count.isEnabled = true

        // Waiting
        for (label, want) in [("Count", true), ("Slow", true), ("Idle", false)] {
            var waits: [Double] = [], ok = true
            for _ in 0..<5 {
                f.status.stringValue = "ready"
                let b = await one("button", label)
                let t = Date()
                _ = await act(.click, b)
                let acted = ms(t)
                let yes = await s.settle(max: 1)
                waits.append(ms(t) - acted)
                ok = ok && yes == want && (label != "Slow" || f.status.stringValue == "slow one done")
            }
            check("settle after \(label)", ok)
            say("settle after \(label), in our own window", waits)
        }

        // Sheets and menus
        o = await act(.click, await one("button", "Ask"))
        _ = await s.settle(max: 1)
        c = await look()
        check("a sheet comes first, and what it covers can't be pressed", c.contains { $0.label == "Keep the changes?" } && c.contains { $0.role == "button" && $0.label == "Keep" } && !c.contains { $0.role == "button" && $0.label == "Count" }, c.map(\.line).joined(separator: "\n"))
        check("knows what Return would press", c.first { $0.onReturn }?.label == "Keep", c.filter(\.onReturn).map(\.line).joined(separator: "\n"))
        o = await act(.click, c.first { $0.label == "Discard" })
        check("answer a sheet", f.status.stringValue == "chose Discard", "\(f.status.stringValue) \(o)")
        _ = await s.settle(max: 1)
        let t = Date(), menus = await s.menus()
        print("TIME menus: \(String(format: "%.1f", ms(t))) ms for \(menus.count) commands")
        check("menu commands", menus.map(\.line).filter { !$0.contains("Tab") && !$0.contains("Full Screen") } == ["Skylight > About", "File > New Note (cmd+n)", "File > Save As… (cmd+shift+s)", "File > Revert (greyed out)", "File > Export > PDF…", "View > Show Sidebar = on"], "\(menus.map(\.line))")
        let chose = try? await s.choose("file > new note")
        check("run a menu command", f.heard.last == "menu New Note" && chose?.proof == .reacted, "\(f.heard.last ?? "") \(String(describing: chose))")
        do { _ = try await s.choose("File > Revert"); check("a greyed out command is refused", false) } catch { check("a greyed out command is refused", error.localizedDescription.contains("greyed out"), error.localizedDescription) }
        let knob = await one("slider", "Volume"), low = f.volume.doubleValue
        if let knob { o = (try? await s.drag(from: .at(CGPoint(x: knob.frame.minX + 10 + (knob.frame.width - 20) * low / 10, y: knob.frame.midY)), to: .at(CGPoint(x: knob.frame.minX + 10, y: knob.frame.midY)))) ?? o }
        try? await Task.sleep(for: .milliseconds(150))
        check("drag a slider", f.volume.doubleValue < low, "\(low) -> \(f.volume.doubleValue) \(o)")

        // Web pages
        if Stage.readsPages { await pages(s, { check($0, $1, $2) }, look, { await act($0, $1, $2) }) } else { print("SKIP web pages: macOS only lets an app with the Accessibility permission read what is inside a page, even its own") }

        check("the clipboard was left alone", NSPasteboard.general.changeCount == clip)
        check("never came to the front", !NSApp.isActive && !s.windows.contains { w in NSScreen.screens.contains { $0.frame.intersects(w.frame) } }, "active \(NSApp.isActive) \(s.windows.map { "\($0.app) \($0.frame)" })")
        if let shot = try? await s.capture(width: 1512), let i = CommandLine.arguments.firstIndex(of: "--out"), CommandLine.arguments.indices.contains(i + 1) { try? shot.jpeg.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]).appendingPathComponent("stage.jpg")) }
        say("read controls, our own windows", read); say("press, our own windows", pressed); say("fill, our own windows", filled)
        print("STAGE \(right)/\(total)")
        if Stage.readsPages { await elsewhere() }
    }

    private static func pages(_ s: Stage, _ check: (String, Bool, String) -> Void, _ look: () async -> [Control], _ act: (Action.Kind, Control?, String?) async -> Outcome) async {
        func one(_ role: String, _ label: String) async -> Control? { await look().first { $0.role == role && $0.label == label } }
        func quick(_ o: Outcome) -> Bool { o.proof == .confirmed && !o.mouse }
        let w = s.window("Kinds")!
        func js(_ q: String) async -> String { "\((await s.ask(w, q)) ?? "nil")" }
        s.raise(w)
        var c = await look()
        check("page: lists every kind", Set(["button", "field", "checkbox", "option", "switch", "slider", "link", "text"]).isSubset(of: Set(c.map(\.role))), c.map(\.line).joined(separator: "\n"))
        check("page: greyed out things are left out", !c.contains { $0.label == "Greyed" }, "")
        var o = await act(.click, await one("button", "Count"), nil)
        check("page: press a button", await js("n.textContent") == "1 presses" && !o.mouse, "\(o)")
        o = await act(.click, await one("button", "Idle"), nil)
        check("page: a button that does nothing", o.proof == .nothing, "\(o)")
        o = await act(.click, await one("link", "Follow me"), nil)
        check("page: follow a link", await js("n.textContent") == "link followed", "\(o)")
        for (role, label, q) in [("checkbox", "Agree", "agree.checked"), ("option", "Large", "large.checked"), ("switch", "Wifi", "document.getElementById('switch').ariaChecked")] {
            o = await act(.click, await one(role, label), nil)
            let now = await js(q)
            check("page: press a \(role)", quick(o) && ["1", "true"].contains(now), "\(now) \(o)")
        }
        o = await act(.fill, await one("slider", "Volume"), "7")
        check("page: set a slider", await js("volume.value") == "7", "\(await js("volume.value")) \(o)")
        let long = " Here's the Q3 chart, and it's the one you asked for: August was the strongest month, so don't use the one I sent before."
        o = await act(.type, await one("field", "Rich"), long)
        let rich = await js("rich.innerHTML") as? String ?? ""
        check("page: all of a long line has arrived when typing says so", o.proof == .confirmed && Reach.loose(rich).contains(Reach.loose(long)), "\(rich) \(o)")
        check("page: adding to a letter keeps its formatting", rich.contains("<b>rich</b>"), rich)
        for (label, id, text) in [("Name", "name", "Zoë O'Brien"), ("Amount", "amount", "42.5"), ("Search", "search", "red shoes"), ("Secret", "secret", "hunter2"), ("Notes", "notes", "One\nTwo\nThree"), ("Rich", "rich", "New words")] {
            _ = await js("heard = []; 0")
            o = await act(.fill, await one("field", label), text)
            let got = await js("(e => e.value ?? e.innerText)(document.getElementById('\(id)'))")
            if o.mouse, label != "Secret" { print("NOTE page: \(label) had to be typed") }  // Only ever seen when a process works its own pages
            check("page: fill \(label)", o.proof == .confirmed && Reach.plain(got) == text, "\(got) \(o)")
            check("page: \(label) heard it", await js("heard.filter(h => h === 'input:\(id)').length > 0") == "1", await js("heard.join()"))
        }
let blank = [await one("field", "Start")?.value, await one("field", "Alarm")?.value]
        check("page: an empty date box says so", blank == ["", ""], "\(blank)")
        for (label, id, text, want, shown) in [("Start", "start", "May 7, 2027", "2027-05-07", "2027-05-07"), ("Start", "start", "2026-11-23", "2026-11-23", "2026-11-23"), ("Alarm", "alarm", "2:30 PM", "14:30", "14:30"), ("Alarm", "alarm", "09:05", "09:05", "09:05")] {
            o = await act(.fill, await one("field", label), text)
            let got = await js("document.getElementById('\(id)').value"), says = await one("field", label)?.value ?? "none"
            check("page: fill \(label) with \(text)", o.proof == .confirmed && got == want && says == shown, "\(got) \(says) \(o)")
        }
        check("page: filling one field leaves the others alone", await js("document.getElementById('name').value + amount.value") == "Zoë O'Brien42.5", await js("document.getElementById('name').value + amount.value"))
        o = await act(.fill, await one("field", "Name"), "")
        let left = await js("document.getElementById('name').value")
        check("page: empty a field", o.proof == .confirmed && left.isEmpty, "\(left) \(o)")
        o = await act(.type, await one("field", "Search"), " now")
        check("page: add to a field", await js("search.value") == "red shoes now", "\(await js("search.value")) \(o)")
        let swap = await one("button", "Swap")
        _ = await js("document.getElementById('swap').click(); n.textContent = 'ready'; 0")
        try? await Task.sleep(for: .milliseconds(300))  // The page's own list is behind by this much at worst; a step follows a look by far more
        o = await act(.click, swap, nil)
        let swapped = await js("n.textContent")
        check("page: a button the page has redrawn is still pressed", o.proof == .reacted && swapped == "swapped", swapped + "\(o)")
        let gone = await one("button", "Doomed")
        _ = await js("document.getElementById('gone').remove(); 0")
        try? await Task.sleep(for: .milliseconds(80))
        o = await act(.click, gone, nil)
        check("page: a button that vanished is not", o.note.contains("no longer there"), "\(o)")
        let moved = await one("button", "Count")
        _ = await js("total = 0; document.body.prepend(...[...Array(4)].map(() => document.createElement('hr'))); 0")
        try? await Task.sleep(for: .milliseconds(80))
        o = await act(.click, moved, nil)
        check("page: a button that moved is still pressed", await js("n.textContent") == "1 presses", "\(o)")
        for (label, want) in [("Count", true), ("Slow", true), ("Idle", false)] {
            var waits: [Double] = [], ok = true
            for _ in 0..<5 {
                _ = await js("n.textContent = 'ready'; 0")
                try? await Task.sleep(for: .milliseconds(120))
                let b = await one("button", label)
                let t = Date()
                _ = await act(.click, b, nil)
                let acted = ms(t), yes = await s.settle(max: 1)
                waits.append(ms(t) - acted)
                let text = await js("n.textContent")
                ok = ok && yes == want && (label != "Slow" || text == "slow one done")
            }
            check("page: settle after \(label)", ok, "")
            say("settle after \(label), in a page", waits)
        }
        // A page that arrives late
        do {
            try await s.open("Late", "late", CGRect(x: 200, y: 100, width: 800, height: 600), wait: false)
            let t = Date()
            c = await look()
            check("page: late contents are waited for", c.filter { $0.role == "button" }.count == 3, c.map(\.line).joined(separator: "\n"))
            print("TIME late page, contents ready after 600 ms: \(String(format: "%.0f", ms(t))) ms")
        } catch { check("page: late contents are waited for", false, error.localizedDescription) }
        // The demo apps
        s.raise(s.window("Daybook")!)
        let review = await look().first { $0.label.hasPrefix("Design review") }
        o = await act(.click, review, nil)
        _ = await s.settle(max: 1)
        o = await act(.fill, await one("field", "Starts"), "3:30 PM")
        _ = await act(.click, await one("button", "Save"), nil)
        _ = await s.settle(max: 1)
        try? await Task.sleep(for: .milliseconds(200))  // Saving reaches the other pages a little later
        func start() async -> Double? { ((await s.saved("calendar")) as? [[String: Any]])?.first { $0["title"] as? String == "Design review" }?["start"] as? Double }
        check("demo: move an event by its form", await start() == 15.5, "\(String(describing: await start())) \(o)")
        c = await look()
        if let e = c.first(where: { $0.label.hasPrefix("Design review") }) {
            let d = try? await s.drag(from: .on(e), to: .at(CGPoint(x: e.frame.midX, y: e.frame.midY - 130)))
            check("demo: drag an event", (await start() ?? 99) < 15.5, "\(String(describing: await start())) \(String(describing: d))")
        } else { check("demo: drag an event", false, c.map(\.line).joined(separator: "\n")) }
        s.raise(s.window("Postbox")!)
        _ = await act(.click, await look().first { $0.label.hasPrefix("Theo Brandt") }, nil)
        _ = await s.settle(max: 1)
        _ = await act(.click, await one("button", "Reply"), nil)
        _ = await s.settle(max: 1)
        o = await act(.fill, await one("field", "Message"), "August was strongest.")
        check("demo: the message is written", o.proof == .confirmed && o.note.contains("“August was strongest.”") && !o.note.contains("not exactly"), "\(o)")
        _ = await act(.click, await one("button", "Send"), nil)
        _ = await s.settle(max: 1)
        let sent = ((await s.saved("mail") as? [String: Any])?["mail"] as? [[String: Any]] ?? []).filter { $0["folder"] as? String == "Sent" }
        check("demo: reply and send, once", sent.count == 1 && (sent.first?["body"] as? String ?? "").contains("August"), "\(sent)")
    }

    /// The sums behind it all.
    private static func rulesOfReach(_ check: (String, Bool, String) -> Void) {
        let all = [Command(path: "File > New Note"), Command(path: "File > Save As…"), Command(path: "Edit > Find > Find…"), Command(path: "Window > Close"), Command(path: "File > Close")]
        for (want, path) in [("File > New Note", "File > New Note"), ("file>save as...", "File > Save As…"), ("New Note", "File > New Note"), ("Edit → Find…", "Edit > Find > Find…"), ("File > Close", "File > Close"), ("Close", nil), ("Print", nil)] as [(String, String?)] {
            check("menu path “\(want)”", Command.find(want, in: all)?.path == path, Command.find(want, in: all)?.path ?? "none")
        }
        for (c, m, v, want) in [("N", 0, nil, "cmd+n"), ("N", 1, nil, "cmd+shift+n"), ("F", 6, nil, "cmd+ctrl+alt+f"), ("", 0, 123, "cmd+left"), ("", 8, nil, ""), ("S", 8, 1, "s")] as [(String, Int, Int?, String)] {
            check("shortcut \(want)", Reach.shortcut(char: c, modifiers: m, virtual: v) == want, Reach.shortcut(char: c, modifiers: m, virtual: v))
        }
        let main = CGRect(x: 0, y: 0, width: 1512, height: 982), side = CGRect(x: 1512, y: -200, width: 2560, height: 1440)
        for (w, want) in [(CGRect(x: 100, y: 100, width: 800, height: 600), 1), (CGRect(x: 1400, y: 100, width: 800, height: 600), 2), (CGRect(x: 2000, y: -100, width: 800, height: 600), 2), (CGRect(x: 9000, y: 0, width: 80, height: 80), nil)] as [(CGRect, CGDirectDisplayID?)] {
            check("display for a window at \(Int(w.minX))", Screen.pick(for: w, from: [(1, main), (2, side)]) == want, "")
        }
        check("one display is measured as before", Screen.display == CGMainDisplayID() && Screen.frame == CGDisplayBounds(CGMainDisplayID()), "")
        let path = Hands.path(.zero, CGPoint(x: 300, y: 0))
        check("a drag ends where it should", path.last == CGPoint(x: 300, y: 0) && path.count >= 8, "\(path)")
    }

    // MARK: The same windows in another process

    /// `--practice stage-host`: holds the practice windows for another copy to work, until that copy goes away.
    static func stageHost() async {
        setvbuf(stdout, nil, _IOLBF, 0)
        do { _ = held = try await Stage.stage(front: "Form") } catch { return print("FAILED \(error.localizedDescription)") }
        print("READY")
        Task.detached {
            while let line = readLine() { await MainActor.run { if let s = held, let w = s.window(line) { s.raise(w) }; print("FRONT \(line)") } }
            exit(0)
        }
        while true { try? await Task.sleep(for: .seconds(60)) }
    }
    private static var held: Stage?

    /// Speeds that count: another app's windows, reached over the wire and off the main thread, exactly as on the real Mac.
    private static func elsewhere() async {
        struct NoTouch: Touch {
            var opensMenus: Bool { false }
            let no = ModelError("that would need the real pointer or keyboard")
            func click(_ p: CGPoint, count: Int, right: Bool, held: CGEventFlags) async throws { throw no }
            func type(_ text: String, slowly: Bool) async throws { throw no }
            func key(_ combo: String) throws { throw no }
            func wheel(at p: CGPoint, by pixels: Int) {}
            func drag(from a: CGPoint, to b: CGPoint) async throws { throw no }
        }
        let p = Process(), into = Pipe(), from = Pipe()
        (p.executableURL, p.arguments, p.standardInput, p.standardOutput) = (Bundle.main.executableURL, ["--practice", "stage-host"], into, from)
        do { try p.run() } catch { return print("SKIP other process: \(error.localizedDescription)") }
        defer { p.terminate() }
        func reply() async -> String { await Task.detached { String(data: from.fileHandleForReading.availableData, encoding: .utf8) ?? "" }.value }
        guard await reply().contains("READY") else { return print("SKIP other process: it didn't start") }
        let pid = p.processIdentifier, reach = Reach(touch: NoTouch()), room = Screen.frame.offsetBy(dx: Stage.away.dx, dy: Stage.away.dy)
        for front in ["Form", "Kinds", "Postbox"] {
            into.fileHandleForWriting.write(Data((front + "\n").utf8))
            _ = await reply()
            let begun = Date()
            var c = await reach.controls(of: pid, in: room)
            print("OTHER PROCESS \(front): first look \(String(format: "%.0f", ms(begun))) ms, \(c.count) controls")
            var read: [Double] = [], walk: [Double] = []
            for _ in 0..<20 { let t = Date(); c = await reach.controls(of: pid, in: room); read.append(ms(t)); walk.append(reach.lastRead * 1000) }
            say("read controls, \(front)", read)
            guard front != "Postbox" else { continue }
            func step(_ k: Action.Kind, _ role: String, _ label: String, _ text: String? = nil) async -> (Outcome, Double) {
                guard let x = await reach.controls(of: pid, in: room).first(where: { $0.role == role && $0.label == label }) else { return (Outcome(proof: .nothing, note: "NOT LISTED"), 0) }
                let t = Date()
                await reach.mark(pid)
                do { return (try await reach.act(Action(left: "", action: k, target: label, risky: false, text: text), on: x), ms(t)) } catch { return (Outcome(proof: .nothing, note: "REFUSED: " + error.localizedDescription), ms(t)) }
            }
            for (label, want) in [("Count", true), ("Slow", true), ("Idle", false)] {
                var press: [Double] = [], wait: [Double] = [], ok = true, last = ""
                for _ in 0..<5 {
                    try? await Task.sleep(for: .milliseconds(450))
                    let was = reach.watch.names, (o, t) = await step(.click, "button", label), s = Date()
                    let yes = await reach.settle(max: 1, front: { pid })
                    press.append(t); wait.append(ms(s)); last = o.note
                    if yes != want { ok = false; print("settle said \(yes) after \(label), \(o), heard \(reach.watch.names.filter { $0.value != was[$0.key] })") }
                    if label == "Slow", !(await reach.controls(of: pid, in: room)).contains(where: { $0.label == "slow one done" }) { ok = false }
                    if label == "Slow" { _ = await step(.click, "button", "Count"); _ = await reach.settle(max: 1, front: { pid }) }
                }
                print(ok ? "PASS" : "FAIL", "other process: \(front), \(label) | \(last)")
                say("press \(label), \(front)", press); say("settle after \(label), \(front)", wait)
            }
            for label in front == "Kinds" ? ["Name", "Notes", "Search", "Rich"] : ["Name", "Notes", "Search", "Fruit"] {
                var times: [Double] = [], ok = true, last = ""
                for i in 0..<5 {
                    let (o, t) = await step(.fill, "field", label, "Forty characters, give or take one: no. \(i)")
                    times.append(t); last = o.note
                    ok = ok && o.proof == .confirmed && !o.mouse
                }
                print(ok ? "PASS" : "FAIL", "other process: \(front), fill \(label) | \(last)")
                say("fill 40 characters, \(front) \(label)", times)
            }
        }
        print("HEARD \(reach.watch.names)")
    }
}
