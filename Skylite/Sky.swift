import AppKit
import Combine
import ServiceManagement
import SwiftUI

/// Where the notch is on the main display, the one the agent acts on.
struct Notch: Equatable {
    var screen = CGRect(x: 0, y: 0, width: 1512, height: 982)  // AppKit frame
    var midX: CGFloat = 756
    var gap: CGFloat = 0       // Width hidden by the physical notch
    var bar: CGFloat = 28      // Height of the row beside it
    var real = false

    /// With no notch, a small lip on the top edge stands in for it.
    var closed: CGSize { real ? CGSize(width: gap, height: bar) : CGSize(width: 132, height: 7) }

    static func read() -> Notch {
        guard let s = NSScreen.screens.first else { return Notch() }
        var n = Notch(screen: s.frame, midX: s.frame.midX)
        if s.safeAreaInsets.top > 0, let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea, r.minX > l.maxX {
            (n.gap, n.bar, n.midX, n.real) = (r.minX - l.maxX, s.safeAreaInsets.top, (l.maxX + r.minX) / 2, true)
        } else {
            let menu = s.frame.maxY - s.visibleFrame.maxY
            n.bar = menu > 20 && menu < 60 ? menu : 28
        }
        return n
    }
}

enum Scene { case closed, ready, standby, listening, thinking, acting, paused, asking, approval, done, error }
enum Drawer { case steps, settings }

/// Takes typing without activating, so the app being driven keeps focus.
final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }

    /// Paste and the like normally come from the Edit menu of the active app, which this never is.
    static let edits: [(title: String, key: String, act: Selector)] = [
        ("Undo", "z", Selector(("undo:"))), ("Redo", "Z", Selector(("redo:"))), ("Cut", "x", #selector(NSText.cut(_:))),
        ("Copy", "c", #selector(NSText.copy(_:))), ("Paste", "v", #selector(NSText.paste(_:))), ("Select All", "a", #selector(NSText.selectAll(_:)))]

    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        let held = e.modifierFlags.intersection([.command, .shift, .option, .control])
        if e.type == .keyDown, held == .command || held == [.command, .shift], let text = firstResponder as? NSTextView,
           let typed = e.characters(byApplyingModifiers: held)?.lowercased(),
           let edit = Self.edits.first(where: { $0.key.lowercased() == typed && ($0.key != typed) == held.contains(.shift) }),
           text.tryToPerform(edit.act, with: nil) { return true }
        return super.performKeyEquivalent(with: e)
    }
}

/// Reports the pointer, also while another app is active.
final class Host<V: View>: NSHostingView<V> {
    var onHover: (Bool) -> Void = { _ in }
    var choices: () -> NSMenu? = { nil }
    private var area: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(a)
        area = a
    }

    override func mouseEntered(with e: NSEvent) { onHover(true) }
    override func mouseExited(with e: NSEvent) { onHover(false) }
    override func rightMouseDown(with e: NSEvent) { if let m = choices() { NSMenu.popUpContextMenu(m, with: e, for: self) } }
    override func mouseDown(with e: NSEvent) { e.modifierFlags.contains(.control) ? rightMouseDown(with: e) : super.mouseDown(with: e) }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
}

/// A menu item that runs a closure.
final class Choice: NSMenuItem {
    private let act: () -> Void
    init(_ title: String, _ key: String, _ act: @escaping () -> Void) {
        self.act = act
        super.init(title: title, action: #selector(run), keyEquivalent: key)
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func run() { act() }
}

/// Owns the island over the notch and the click-through sheet of light and words under it.
@MainActor final class Sky: NSObject, ObservableObject, NSWindowDelegate {
    let agent: Agent

    @Published private(set) var scene = Scene.closed
    @Published private(set) var notch = Notch.read()
    @Published private(set) var size = CGSize.zero        // The island as drawn
    @Published private(set) var hovering = false
    @Published private(set) var focused = false
    @Published private(set) var tucked = false            // Faded, letting a click through
    @Published private(set) var reduceMotion = false
    @Published private(set) var contrast = false
    @Published private(set) var nudged = false            // The pointer touched the notch: a small give
    @Published private(set) var entry = false             // The pointer stayed: the field is open
    @Published var more = false { didSet { if !more { drawer = nil }; refresh() } }
    @Published var drawer: Drawer? { didSet { refresh() } }

    /// The text field shows.
    var expanded: Bool { entry || focused || typed || more }

    private(set) var panel: Panel!
    private(set) var sheet: NSWindow!
    private(set) var light: Light!
    private(set) var notesHost: NSView!
    private var layout = NoteLayout(bounds: .zero, island: .zero)
    private var bag: Set<AnyCancellable> = []
    private var shrink: DispatchWorkItem?
    private var leave: DispatchWorkItem?
    private var dwell: DispatchWorkItem?
    private var typed = false  // Text in the field came from the keyboard
    private var queued = false
    private var natural = CGSize.zero  // Where the island is heading
    private var result = false, resultTurn = 0
    private var heard = false, lastHeard = Date.distantPast
    private var meter: Timer?
    private let margin: CGFloat = 14  // Room for the spring to overshoot

    init(agent: Agent) {
        self.agent = agent
        super.init()
        size = notch.closed
        readAccessibility()

        panel = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)
        panel.delegate = self
        panel.becomesKeyOnlyIfNeeded = true
        style(panel)
        let host = Host(rootView: Island(sky: self, agent: agent))
        host.sizingOptions = []
        host.onHover = { [weak self] in self?.hover($0) }
        host.choices = { [weak self] in self?.menu() }
        panel.contentView = host

        sheet = NSWindow(contentRect: notch.screen, styleMask: .borderless, backing: .buffered, defer: false)
        sheet.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
        sheet.ignoresMouseEvents = true
        style(sheet)
        let root = NSView(frame: CGRect(origin: .zero, size: notch.screen.size))
        light = Light(frame: root.bounds)
        light.level = { [weak agent] in agent?.level ?? 0 }
        light.onDark = { [weak self] in self?.dark() }
        let notes = NSHostingView(rootView: NotesView(sky: self, agent: agent))
        notes.sizingOptions = []
        notesHost = notes
        for v in [light!, notes] {
            v.frame = root.bounds
            v.autoresizingMask = [.width, .height]
            root.addSubview(v)
        }
        sheet.contentView = root

        place()
        panel.orderFrontRegardless()

        // Re-ordering drops key status, so typed text reaches the target app and not the island.
        agent.beforeRun = { [weak self] in self?.dropKey() }
        // The phase arrives just before the click it announces, so this can't wait for the next refresh.
        agent.$phase.sink { [weak self] in self?.tuck(for: $0) }.store(in: &bag)
        agent.objectWillChange.sink { [weak self] in self?.queue() }.store(in: &bag)
        let nc = NotificationCenter.default
        if !agent.demo { HotKey.write = { [weak self] in self?.write() } }
        if !agent.demo {
            catchTyping()
            Gaze.shared.listening = { [weak agent] in agent?.listening ?? false }
            Gaze.shared.busy = { [weak agent] in agent?.running ?? false }
            Gaze.shared.problem = { [weak agent] in agent?.show(Note($0)); agent?.objectWillChange.send() }
            Gaze.shared.changed = { [weak agent] in agent?.objectWillChange.send() }
            Gaze.shared.follow()
        }
        nc.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(accessibilityChanged),
                                                          name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        refresh()
    }

    /// Right-click anywhere on the island.
    private func menu() -> NSMenu {
        let m = NSMenu()
        func add(_ title: String, _ key: String = "", _ act: @escaping () -> Void) { m.addItem(Choice(title, key, act)) }
        let awake = agent.listening && !agent.asleep
        let listen = Choice(awake ? "Stop Listening" : "Start Listening", "s") { [weak self] in self?.agent.toggleListening() }
        listen.keyEquivalentModifierMask = [.option]
        m.addItem(listen)
        if agent.listening { add("Turn Microphone Off") { [weak self] in self?.agent.listening = false } }
        if agent.running { add("Stop Task") { [weak self] in self?.agent.stop("Stopped") } }
        m.addItem(.separator())
        if agent.running || !agent.steps.isEmpty { add("Show Steps") { [weak self] in self?.reveal(.steps) } }
        add("History and Memory") { [weak self] in self?.showMemory() }
        add("Open Demo Apps") { [weak self] in self?.agent.show(Note(Companion.open() ? Companion.hint : "The demo apps are missing. Install Skylight again.")) }
        add("Type on Desktop to Ask") { Typist.on.toggle() }
        m.items.last?.state = Typist.on ? .on : .off
        add("Settings") { [weak self] in self?.reveal(.settings) }
        add("Open at Login") {
            let s = SMAppService.mainApp
            do { if s.status == .enabled { try s.unregister() } else { try s.register() } } catch { NSLog("Open at login: \(error)") }
        }
        m.items.last?.state = SMAppService.mainApp.status == .enabled ? .on : .off
        m.addItem(.separator())
        add("Quit Skylight", "q") { NSApp.terminate(nil) }
        return m
    }

    private var memoryWindow: NSWindow?
    private func showMemory() {
        if memoryWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 620), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            w.title = "Skylight History and Memory"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: MemoryView(memory: agent.memory))
            w.center()
            memoryWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        memoryWindow?.makeKeyAndOrderFront(nil)
    }

    private func reveal(_ d: Drawer) { more = true; drawer = d }

    private func style(_ w: NSWindow) {
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.hidesOnDeactivate = false
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }

    // MARK: Scene

    private func queue() {
        guard !queued else { return }
        queued = true
        DispatchQueue.main.async { [self] in
            queued = false
            refresh()
        }
    }

    private var lastPhase = Phase.idle

    func refresh() {
        if agent.phase != lastPhase {
            lastPhase = agent.phase
            result = agent.phase == .done || agent.phase == .error
            resultTurn += 1
            if result { expire(turn: resultTurn, after: agent.phase == .done ? Note(agent.status).readingTime : 8) }
        }
        if !agent.input.isEmpty { result = false }  // New words replace the last outcome.
        listen()
        if agent.input.isEmpty { typed = false }
        if agent.typing != typed { agent.typing = typed }
        let s: Scene
        if agent.running {
            switch agent.phase {
            case .approval: s = .approval
            case .acting: s = .acting
            case .paused: s = .paused
            case .asking: s = .asking
            default: s = .thinking
            }
        } else if result, agent.phase == .error { s = .error }
        else if result, agent.phase == .done { s = .done }
        else if agent.listening, !agent.asleep { s = heard || !agent.input.isEmpty ? .listening : .standby }
        else { s = expanded ? .ready : .closed }
        if s != scene { scene = s }
        if drawer == .steps, agent.steps.isEmpty, !agent.running { drawer = nil }

        layout.bounds = CGRect(x: 12, y: notch.bar + 10, width: notch.screen.width - 24, height: notch.screen.height - notch.bar - 22)
        layout.keep(Set(agent.notes.map(\.id)))
        shine()
    }

    private func expire(turn: Int, after seconds: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [self] in
            guard turn == resultTurn else { return }
            if hovering { return expire(turn: turn, after: 1) }
            result = false
            refresh()
        }
    }

    /// While Listen is on, a slow poll of the voice level opens the light when someone speaks.
    private func listen() {
        let on = agent.listening && !agent.asleep && !agent.running
        if on, meter == nil {
            meter = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.hear() }
            }
        } else if !on, meter != nil {
            meter?.invalidate()
            (meter, heard) = (nil, false)
        }
    }

    private func hear() {
        let level = agent.level
        if level > 0.12 { lastHeard = Date() }
        let now = Date().timeIntervalSince(lastHeard) < 2
        if now != heard { heard = now; refresh() }
        if level > 0.05, scene == .listening { light.wake() }
    }

    // MARK: Light

    /// The island in the sheet's top-left points.
    private var islandRect: CGRect {
        CGRect(x: notch.midX - notch.screen.minX - size.width / 2, y: 0, width: size.width, height: size.height)
    }

    private var look: Look {
        var l: Look
        switch scene {
        case .closed, .standby: l = expanded ? Look(intensity: 0.5) : agent.notes.isEmpty && agent.ink.isEmpty ? .off : Look(intensity: 0.55)
        case .ready: l = Look(intensity: 0.5)
        case .listening: l = Look(intensity: 0.6, breathes: true)
        case .thinking: l = Look(intensity: 0.85, cloud: 1, tint: Look.overcast, moves: true)
        case .acting: l = Look(intensity: 1, tint: Look.gold, moves: true)
        case .paused: l = Look(intensity: 0, reach: 0)
        case .asking: l = Look(intensity: 0.8)
        case .approval: l = Look(intensity: 1.05, tint: Look.amber)
        case .done: l = Look(intensity: 0.85, bloom: true)
        case .error: l = Look(intensity: 0.6, reach: 0.5, tint: Look.ember)
        }
        if contrast { l.intensity *= 0.6 }
        return l
    }

    /// The click about to happen, or else the newest thing a note explains.
    private var target: CGPoint? {
        if agent.running { return agent.aim }
        for n in agent.notes.reversed() {
            switch n.anchor {
            case .point(let p): return p
            case .beside: if let r = layout.rect(n.id) { return CGPoint(x: r.midX, y: r.midY) }
            case .sky: continue
            }
        }
        return nil
    }

    private func shine() {
        let l = look
        light.reduceMotion = reduceMotion
        if l.intensity > 0 || !agent.notes.isEmpty || !agent.ink.isEmpty, !sheet.isVisible {
            sheet.setFrame(notch.screen, display: false)
            sheet.orderFrontRegardless()
            panel.orderFrontRegardless()
        }
        guard sheet.isVisible else { return }
        light.set(l, slit: islandRect, aim: target)
    }

    private func dark() {
        if agent.notes.isEmpty, agent.ink.isEmpty, look.intensity == 0 { sheet.orderOut(nil) }
    }

    func noteRect(_ n: Note) -> CGRect? {
        layout.island = CGRect(x: islandRect.minX - 10, y: 0, width: islandRect.width + 20, height: max(natural.height, notch.bar) + 4)
        let r = layout.place(n)
        return r == .zero ? nil : r
    }

    // MARK: Island

    /// SwiftUI reports the island's natural size; the window follows and the shape springs to it.
    func measured(_ s: CGSize) {
        natural = s
        guard s != size, s.width > 0 else { return }
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.76)) { size = s }
        place()
        shine()
    }

    private func frame(for s: CGSize) -> CGRect {
        CGRect(x: notch.midX - s.width / 2 - margin, y: notch.screen.maxY - s.height - margin,
               width: s.width + margin * 2, height: s.height + margin)
    }

    /// Grows at once and shrinks after the animation, so the window is never smaller than what is drawn.
    private func place() {
        let want = frame(for: size)
        shrink?.cancel()
        let now = panel.frame.isEmpty ? want : panel.frame.union(want)
        if now != panel.frame { panel.setFrame(now, display: true) }
        guard now != want else { return }
        let work = DispatchWorkItem { [weak self] in self?.panel.setFrame(want, display: true) }
        shrink = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: work)
    }

    /// Stands in for the pointer, without taking the keyboard.
    func demoHover(_ inside: Bool) {
        guard inside != entry else { return }
        (hovering, entry, nudged) = (inside, inside, false)
        if !inside { more = false }
        refresh()
    }

    func demoNudge(_ on: Bool) { if nudged != on { nudged = on } }

    /// Touching the notch nudges it. Staying a moment opens the field, ready to type;
    /// passing through to the menu bar does not.
    private func hover(_ inside: Bool) {
        leave?.cancel()
        dwell?.cancel()
        hovering = inside
        if inside {
            guard !entry else { return }
            nudged = true
            let work = DispatchWorkItem { [weak self] in self?.enter() }
            dwell = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
        } else {
            nudged = false
            let work = DispatchWorkItem { [weak self] in
                guard let self, !self.hovering, !self.typed else { return }
                self.exit()
            }
            leave = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
        }
    }

    /// Opens the field and takes the keyboard. The app in front stays active, so it gets the keys back on exit.
    private func enter() {
        guard hovering, !tucked else { return }
        (entry, nudged) = (true, false)
        panel.makeKey()
        refresh()
    }

    /// Opens the field without the pointer. Asked again, it closes.
    func write() {
        if focused { return exit() }
        guard !tucked else { return }
        beginTyping()
    }

    private func beginTyping() {
        if !typed, !agent.input.isEmpty { agent.input = "" }  // Half-heard speech
        (entry, nudged) = (true, false)
        panel.makeKey()
        refresh()
    }

    /// Letters typed on the bare desktop.
    func catchTyping() {
        Typist.shared.install(field: { [weak self] opened in
            guard let self else { return nil }
            if opened, !focused { beginTyping() }
            return panel.isKeyWindow ? panel.firstResponder as? NSTextView : nil
        }, busy: { [weak self] in self.map { $0.agent.running || $0.tucked } ?? true }, late: { [weak self] in
            guard let self, !$0.isEmpty else { return }
            edited(agent.input + $0)
        })
    }

    /// A real edit, unlike speech arriving in the same field. Only this quiets the mic and pauses the task.
    func edited(_ text: String) {
        guard text != agent.input else { return }
        typed = !text.isEmpty
        agent.typing = typed
        agent.input = text
        if typed, agent.running, agent.phase == .thinking || agent.phase == .acting { agent.userDid(.scrollWheel) }
        refresh()
    }

    /// Closes the field and hands the keyboard back.
    func exit() {
        dwell?.cancel()
        Typist.shared.closed()
        (entry, nudged) = (false, false)
        if drawer == nil { more = false }
        dropKey()
        refresh()
    }

    func escape() {
        agent.input = ""
        exit()
    }

    /// A click aimed under the island must reach what is below it.
    private func tuck(for phase: Phase) {
        if phase == .acting, focused, !typed { exit() }  // Its keystrokes must not land in the field.
        var under = false
        if phase == .acting, let p = agent.aim {
            let f = panel.frame
            under = CGRect(x: f.minX, y: notch.screen.maxY - f.maxY, width: f.width, height: f.height).contains(p)
        }
        guard under != tucked else { return }
        panel.ignoresMouseEvents = under
        tucked = under
    }

    func submit() {
        guard !agent.input.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        agent.submit(agent.input)
        if agent.demo { agent.input = "" }
        exit()
    }

    func dropKey() {
        guard panel.isKeyWindow else { return }
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }

    func windowDidBecomeKey(_ n: Notification) { focused = true; refresh() }
    func windowDidResignKey(_ n: Notification) {
        focused = false
        Typist.shared.closed()
        if !hovering, !typed { entry = false }  // Opened by typing, then left for something else
        refresh()
    }

    // MARK: Environment

    @objc private func screensChanged() {
        notch = Notch.read()
        sheet.setFrame(notch.screen, display: true)
        if scene == .closed { size = notch.closed }
        shrink?.cancel()
        panel.setFrame(frame(for: size), display: true)
        refresh()
    }

    @objc private func accessibilityChanged() {
        readAccessibility()
        refresh()
    }

    private func readAccessibility() {
        reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        contrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    }
}
