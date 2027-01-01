import AppKit

/// One thing drawn in a practice window. Frames are in window points, top-left based.
struct El {
    enum Kind { case text, button, primary, danger, field, row, link, tab, toggle, icon }
    var id: String
    var kind: Kind
    var label: String
    var frame: CGRect
    var value = ""
    var on = false
    var named = true  // Whether accessibility would report it
}

@MainActor class SimApp {
    let app: String
    var title: String { "" }
    var frame: CGRect
    var minimized = false, open = true
    var focus: String?
    weak var sim: Sim!
    private var small: CGRect?
    private(set) var side: String?  // The half of the screen it was put in
    func put(_ half: String) {
        if small == nil { small = frame }
        (frame, side) = (Desk.part(half, of: CGRect(x: 0, y: 25, width: sim.size.width, height: sim.size.height - 25)), half)
    }
    /// Full screen, or back to the size it was. The green button and a double-click on the title bar flip it, as on a real Mac.
    var big: Bool {
        get { small != nil }
        set { side = nil; if newValue, small == nil { small = frame; frame = CGRect(x: 0, y: 25, width: sim.size.width, height: sim.size.height - 25) } else if !newValue, let s = small { (frame, small) = (s, nil) } }
    }

    init(_ app: String, _ frame: CGRect) { (self.app, self.frame) = (app, frame) }
    var name: String { title.isEmpty ? app : "\(app) “\(title)”" }
    func els() -> [El] { [] }
    /// Lists with more in them than shows, as accessibility reports them.
    func areas() -> [(label: String, more: String, frame: CGRect)] { [] }
    var held: CGEventFlags = []  // Keys down during the click being handled
    func click(_ id: String, count: Int, right: Bool) {}
    func text(_ s: String) {}
    func key(_ combo: String) {}
    func scroll(up: Bool) {}
    func tap(_ p: CGPoint, count: Int, right: Bool) {
        if let e = els().last(where: { $0.kind != .text && $0.frame.contains(p) }) { click(e.id, count: count, right: right) } else { focus = nil }
    }
    func wheel(_ p: CGPoint, up: Bool) { scroll(up: up) }
    func close() { open = false }
}

/// A small pretend Mac, drawn in memory. Nothing here touches the real screen, mouse or files.
@MainActor final class Sim: World {
    let size = CGSize(width: 1512, height: 982)
    var apps: [SimApp] = []  // Front first
    var log: [String] = []
    var saved: [String: Any] = [:]
    var afterAction: ((Int) -> Void)?
    private weak var lastFront: SimApp?
    private var frontSince = Date.distantPast
    private(set) var actions = 0
    let tools = SimTools()
    private(set) var drawn: [Ink] = []
    func drew(_ ink: [Ink]) { if !ink.isEmpty { drawn = ink } }
    var demo: Bool { visible.contains { $0 is Site } }
    let now = When.parse("2026-12-15 17:40")!.date
    func consequence(_ a: Action) -> (kind: Gate.Kind, question: String)? { tools.consequence(a) }
    private(set) var frames: [Data] = []

    let mail = Mail(), safari = Safari(), notes = NotesApp(), finder = Finder(), settings = SystemSettings(), xcode = Xcode()

    init(front: String) {
        apps = [mail, safari, notes, finder, settings, xcode]
        for a in apps { a.sim = self }
        settings.open = false
        tools.sim = self
        raise(apps.first { $0.app == front }!)
    }

    var visible: [SimApp] { apps.filter { $0.open && !$0.minimized } }
    func raise(_ a: SimApp) { a.open = true; a.minimized = false; apps.removeAll { $0 === a }; apps.insert(a, at: 0) }
    func add(_ a: SimApp) { a.sim = self; apps.insert(a, at: 0) }

    // MARK: World

    func prepare() async throws {}
    var splitting = false, jammed = false  // Split screen is waiting for a second window, and whether Escape gets out of it
    func names(at p: CGPoint?) -> [String] { (splitting && p == nil ? ["Dock “\(Desk.chooser)”"] : []) + visible.filter { p.map($0.frame.contains) ?? true }.map(\.name) }
    func minimized() async -> [String] { apps.filter { $0.open && $0.minimized }.map(\.name) }

    /// What accessibility would list: the front window only, and only what can be seen.
    func prompt() -> String? { nil }
    var frontFrame: CGRect? { visible.first?.frame }
    func controls() async -> [Control] {
        guard let w = visible.first else { return [] }
        // Like the real Mac: a page that was covered hands over only its title at first.
        if w !== lastFront { (lastFront, frontSince) = (w, Date()) }
        if w is Site, Date().timeIntervalSince(frontSince) < 0.6 { return [Control(role: "text", label: w.app, frame: w.frame)] }
        await (w as? Site)?.refresh()
        let roles: [El.Kind: String] = [.text: "text", .button: "button", .primary: "button", .danger: "button", .field: "field", .row: "row",
                                        .link: "link", .tab: "tab", .toggle: "switch", .icon: "button"]
        return w.areas().map { Control(role: "scroll area", label: $0.label, value: $0.more, frame: $0.frame.offsetBy(dx: w.frame.minX, dy: w.frame.minY)) } + w.els().filter { $0.named && !$0.label.isEmpty && $0.frame.maxY <= w.frame.height }.map {
            Control(role: roles[$0.kind]!, label: $0.label, value: $0.kind == .toggle ? ($0.on ? "on" : "off") : $0.kind == .field ? $0.value : $0.on ? "selected" : "",
                    frame: $0.frame.offsetBy(dx: w.frame.minX, dy: w.frame.minY), focused: w.focus == $0.id)
        }
    }

    func perform(_ a: Action) async throws -> String? {
        var note: String?
        try await Task.sleep(for: .milliseconds(30))
        actions += 1
        func at() throws -> CGPoint {
            guard let x = a.x, let y = a.y else { throw ModelError("no coordinates") }
            return CGPoint(x: Double(x) / 1000 * size.width, y: Double(y) / 1000 * size.height)
        }
        switch a.action {
        case .click: click(try at(), 1, false, a.held)
        case .double_click: click(try at(), 2, false)
        case .right_click: click(try at(), 1, true)
        case .type:
            for (i, line) in (a.text ?? "").components(separatedBy: "\n").enumerated() {
                if i > 0 { visible.first?.key("return") }
                if !line.isEmpty { visible.first?.text(line) }
            }
        case .key where splitting: if !jammed, a.text == "escape" { splitting = false }
        case .key: key((a.text ?? "").lowercased().replacingOccurrences(of: " ", with: ""))
        case .scroll: let p = try at(); if let w = visible.first(where: { $0.frame.contains(p) }) {
            let q = CGPoint(x: p.x - w.frame.minX, y: p.y - w.frame.minY), up = ["up", "top"].contains(a.text?.lowercased())
            func there(_ s: String) -> Bool { w.els().contains { $0.named && $0.frame.maxY <= w.frame.height && $0.label.localizedCaseInsensitiveContains(s) } }
            if let words = a.scrollsTo {
                for _ in 0..<40 where !there(words) { w.wheel(q, up: false) }
                if !there(words) { for _ in 0..<40 { w.wheel(q, up: true) } }
                note = there(words) ? "“\(words)” is now in view" : "“\(words)” isn't in there; looked from top to end"
            } else { for _ in 0..<(["top", "bottom"].contains(a.text?.lowercased()) ? 40 : 1) { w.wheel(q, up: up) } }
        }
        case .open_app:
            let want = (a.text ?? "").lowercased().replacingOccurrences(of: ".app", with: "")
            guard let app = apps.first(where: { $0.app.lowercased() == want }) else { throw ModelError("no app called “\(a.text ?? "")” is installed on this Mac") }
            raise(app)
        case .window:
            let verb = (a.text ?? "").lowercased()
            func plain(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
            let want = plain(a.target), all = apps.filter(\.open)
            guard let w = all.first(where: { plain($0.name) == want }) ?? all.first(where: { want.contains(plain($0.app)) && $0.minimized == (verb == "restore") })
                    ?? all.first(where: { want.contains(plain($0.app)) })
                    ?? all.first(where: { !$0.title.isEmpty && want.contains(plain($0.title)) }) else { throw ModelError("no window called “\(a.target)”") }
            switch verb {
            case "minimize": w.minimized = true
            case "restore" where !w.minimized && w.big: w.big = false; note = "it is back to the size it was"
            case "restore", "front": raise(w)
            case "maximize": note = w.big ? "it was already maximized" : "it is maximized now"; raise(w); w.big = true
            case "left", "right", "top", "bottom": raise(w); w.put(verb); note = "it is on the \(verb) half now"
            case "close": w.close()
            case "fullscreen", "exit fullscreen":
                let on = verb == "fullscreen"
                note = w.big == on ? on ? "it was already full screen" : "it was already not full screen" : on ? "it is full screen now" : "it is no longer full screen"
                raise(w); w.big = on
            default: throw ModelError("text must be one of minimize, maximize, left, right, top, bottom, restore, close, front, fullscreen, exit fullscreen")
            }
        case .wait: try await Task.sleep(for: .milliseconds(500))
        case .use: note = try tools.use(a, now: now)
        case .fill, .ask, .done, .draw, .menu, .drag: break  // The agent splits fill into a click, select all and typing
        }
        log.append(a.summary)
        afterAction?(actions)
        return note
    }

    private func click(_ p: CGPoint, _ count: Int, _ right: Bool, _ held: CGEventFlags = []) {
        guard let w = visible.first(where: { $0.frame.contains(p) }) else { return }
        // `--lost-clicks`: a click on a window at the back only brings it forward, as many Mac apps do.
        if visible.first !== w, CommandLine.arguments.contains("--lost-clicks") { return raise(w) }
        raise(w)
        let q = CGPoint(x: p.x - w.frame.minX, y: p.y - w.frame.minY)
        for (i, x) in [20.0, 40, 60].enumerated() where hypot(q.x - x, q.y - 18) < 8 {
            if i == 0 { w.close() } else if i == 1 { w.minimized = true } else { w.big.toggle() }
            return
        }
        if count == 2, q.y < 30 { return w.big.toggle() }
        w.held = held
        w.tap(q, count: count, right: right)
        w.held = []
    }

    private func key(_ k: String) {
        let k = k.replacingOccurrences(of: "command", with: "cmd").replacingOccurrences(of: "enter", with: "return").replacingOccurrences(of: "backspace", with: "delete")
        guard let w = visible.first else { return }
        switch k {
        case "cmd+m": w.minimized = true
        case "cmd+q": for a in apps where a.app == w.app { a.open = false }
        case "cmd+tab": if visible.count > 1 { raise(visible[1]) }
        default: w.key(k)
        }
    }

    private let bars: [String: [(String, String)]] = [
        "Xcode": [("File > New > Project…", "cmd+shift+n"), ("Product > Run", "cmd+r"), ("Product > Build", "cmd+b"), ("Product > Stop", "cmd+."), ("Product > Clean Build Folder…", "cmd+shift+k")],
        "Safari": [("File > New Tab", "cmd+t"), ("File > Close Tab", "cmd+w"), ("File > New Window", "cmd+n")],
        "Mail": [("File > New Message", "cmd+n"), ("Message > Reply", "cmd+r"), ("Message > Archive", "")], "Notes": [("File > New Note", "cmd+n")],
    ]
    func menus() async -> [Command] { (bars[visible.first?.app ?? ""] ?? []).filter { !$0.1.isEmpty }.map { Command(path: $0.0, shortcut: $0.1) } }
    func choose(_ path: String) async throws -> Outcome {
        guard let c = Command.find(path, in: await menus()) else { throw ModelError("no command “\(path)” in the menus") }
        actions += 1
        key(c.shortcut)
        afterAction?(actions)
        return Outcome(proof: .reacted, note: "")
    }

    // MARK: Drawing

    func capture(width: Int) async throws -> Shot {
        for w in visible { await (w as? Site)?.refresh() }
        let sharp = Int(size.width * 1.5), h = Int(Double(sharp) * size.height / size.width), s = Double(sharp) / size.width
        let g = CGContext(data: nil, width: sharp, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        g.translateBy(x: 0, y: CGFloat(h))
        g.scaleBy(x: s, y: -s)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: true)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        let image = g.makeImage()!
        let shot = try Shot(of: image, width: width)
        frames.append(shot.jpeg)
        return shot
    }

    private func draw() {
        let dark = settings.dark
        NSGradient(starting: dark ? .init(red: 0.08, green: 0.1, blue: 0.2, alpha: 1) : .init(red: 0.55, green: 0.7, blue: 0.85, alpha: 1),
                   ending: dark ? .init(red: 0.2, green: 0.12, blue: 0.25, alpha: 1) : .init(red: 0.85, green: 0.8, blue: 0.75, alpha: 1))!
            .draw(in: CGRect(origin: .zero, size: size), angle: 60)
        for w in visible.reversed() { draw(w, dark) }
        fill(CGRect(x: 0, y: 0, width: size.width, height: 32), NSColor(white: dark ? 0.1 : 0.96, alpha: 0.9), 0)
        write("\(visible.first?.app ?? "Finder")", CGPoint(x: 48, y: 7), 14, .bold, dark ? .white : .black)
        write("Tue Dec 15  5:40 PM", CGPoint(x: 1370, y: 8), 13, .regular, dark ? .white : .black)
    }

    private func draw(_ w: SimApp, _ dark: Bool) {
        let ink: NSColor = dark ? .white : .black, paper = NSColor(white: dark ? 0.16 : 1, alpha: 1)
        let g = NSGraphicsContext.current!.cgContext
        g.saveGState()
        g.setShadow(offset: CGSize(width: 0, height: 8), blur: 24, color: CGColor(gray: 0, alpha: 0.35))
        fill(w.frame, paper, 12)
        g.restoreGState()
        g.saveGState()
        NSBezierPath(roundedRect: w.frame, xRadius: 12, yRadius: 12).addClip()
        g.translateBy(x: w.frame.minX, y: w.frame.minY)
        fill(CGRect(x: 0, y: 0, width: w.frame.width, height: 36), NSColor(white: dark ? 0.22 : 0.93, alpha: 1), 0)
        let front = visible.first === w
        for (x, c) in [(20.0, NSColor.systemRed), (40, .systemYellow), (60, .systemGreen)] {
            fill(CGRect(x: x - 6, y: 12, width: 12, height: 12), front ? c : .lightGray, 6)
        }
        write(w.title.isEmpty ? w.app : w.title, CGPoint(x: 84, y: 10), 13, .semibold, ink)
        if let site = w as? Site {
            site.picture?.draw(in: CGRect(x: 0, y: 36, width: w.frame.width, height: w.frame.height - 36), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        } else { for e in w.els() { draw(e, focused: front && w.focus == e.id, ink: ink, dark: dark) } }
        g.restoreGState()
    }

    private func draw(_ e: El, focused: Bool, ink: NSColor, dark: Bool) {
        let f = e.frame, soft = NSColor(white: dark ? 0.28 : 0.9, alpha: 1), mid = CGPoint(x: f.minX + 10, y: f.midY - 9)
        switch e.kind {
        case .text: write(e.label, f.origin, 14, .regular, ink, in: f.size)
        case .button, .tab: fill(f, e.on ? NSColor(white: dark ? 0.4 : 0.78, alpha: 1) : soft, 6); write(e.label, mid, 13, .medium, ink)
        case .primary: fill(f, .systemBlue, 6); write(e.label, mid, 13, .semibold, .white)
        case .danger: fill(f, .systemRed, 6); write(e.label, mid, 13, .semibold, .white)
        case .link: write(e.label, mid, 14, .medium, dark ? .systemTeal : .linkColor)
        case .row: if e.on { fill(f, .systemBlue.withAlphaComponent(0.85), 6) }; write(e.label, mid, 13, .regular, e.on ? .white : ink, in: CGSize(width: f.width - 16, height: 18))
        case .field:
            fill(f, dark ? NSColor(white: 0.1, alpha: 1) : .white, 5)
            (focused ? NSColor.systemBlue : .lightGray).setStroke()
            let b = NSBezierPath(roundedRect: f, xRadius: 5, yRadius: 5); b.lineWidth = focused ? 3 : 1; b.stroke()
            write(e.value.isEmpty ? (focused ? "|" : e.label) : e.value + (focused ? "|" : ""), CGPoint(x: f.minX + 8, y: f.minY + 7), 14, .regular,
                  e.value.isEmpty && !focused ? .gray : ink, in: CGSize(width: f.width - 16, height: f.height - 8))
        case .toggle:
            write(e.label, CGPoint(x: f.minX, y: f.midY - 9), 14, .regular, ink)
            let t = CGRect(x: f.maxX - 40, y: f.midY - 11, width: 38, height: 22)
            fill(t, e.on ? .systemBlue : .gray, 11); fill(CGRect(x: e.on ? t.maxX - 20 : t.minX + 2, y: t.minY + 2, width: 18, height: 18), .white, 9)
        case .icon:
            fill(f, soft, 6)
            if let i = NSImage(systemSymbolName: e.value, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 14, weight: .medium).applying(.init(paletteColors: [ink]))) {
                i.draw(in: CGRect(x: f.midX - i.size.width / 2, y: f.midY - i.size.height / 2, width: i.size.width, height: i.size.height),
                       from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
        }
    }

    private func fill(_ r: CGRect, _ c: NSColor, _ radius: CGFloat) { c.setFill(); NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill() }
    private func write(_ s: String, _ p: CGPoint, _ size: CGFloat, _ weight: NSFont.Weight, _ c: NSColor, in box: CGSize? = nil) {
        (s as NSString).draw(with: CGRect(origin: p, size: box ?? CGSize(width: 900, height: 20)), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                             attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: c])
    }
}
