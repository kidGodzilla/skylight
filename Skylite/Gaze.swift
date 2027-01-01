import AppKit

/// What the eyes and head are used for. All are off until switched on, and the camera is only on while one of them is.
@MainActor final class Gaze {
    static let shared = Gaze()
    enum Use: String, CaseIterable { case scroll = "eyeScroll", contact = "eyeContact", nod = "headNods" }
    /// Where they looked while speaking. The camera sits in the notch, so looking there is looking at Skylight.
    enum Glance { case unknown, notch, screen, away }

    var problem: (String) -> Void = { _ in }
    var listening: () -> Bool = { false }
    var busy: () -> Bool = { false }  // A task is running: it does its own scrolling
    private let camera = EyeCamera()
    private var guess = Guess(), creep = Creep(), owner = Yield(), watch: Any?, scrolledAt = 0.0, carry = 0.0, target = Double?.none, seenAt = 0.0
    private var glances: [(at: Double, where: Glance)] = [], turn = 0
    private var timer: Timer?, awake: NSObjectProtocol?, pane: CGRect?, screen = CGRect.zero, panedAt = 0.0, ticks = 0, held = ""
    private let motion = HeadMotion()
    private var signed: ((NodSpotter.Sign) -> Void)?, byAir = NodSpotter(), bySight = NodSpotter(least: 0.13), airAt = 0.0, lookForNods = false

    func isOn(_ u: Use) -> Bool { UserDefaults.standard.bool(forKey: u.rawValue) }
    func toggle(_ u: Use) {
        if u == .scroll, !isOn(.scroll), !isSetUp { return setUp() }  // Only the first time; after that there's a button
        UserDefaults.standard.set(!isOn(u), forKey: u.rawValue)
        follow()
    }

    /// Scrolling is on only once it knows how these eyes look at this screen from this seat.
    var isSetUp: Bool { fit != nil }
    func setUp() {
        guard aim == nil else { return }
        let a = EyeSetup()
        aim = a
        follow()
        Task {
            for _ in 0..<40 where !seeing { try? await Task.sleep(for: .milliseconds(100)) }
            var got: (Fit?, String?) = (nil, nil)
            if seeing, let s = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main { got = await a.run(on: s) }
            aim = nil
            if let f = got.0 {
                (fit, place, across) = (f, 0, nil)
                UserDefaults.standard.set(try? JSONEncoder().encode(f), forKey: "eyeFit")
            }
            UserDefaults.standard.set(got.0 != nil, forKey: Use.scroll.rawValue)
            follow()
            changed()
            if let why = got.1 { problem(why) }
        }
    }
    private var aim: EyeSetup?, place = 0.0, placed = 0.0, seeing = false
    private lazy var fit = UserDefaults.standard.data(forKey: "eyeFit").flatMap { try? JSONDecoder().decode(Fit.self, from: $0) }
    var changed: () -> Void = {}

    /// Matches the camera to the settings.
    func follow() {
        turn += 1
        if fit == nil { UserDefaults.standard.set(false, forKey: Use.scroll.rawValue) }
        let now = turn, wanted = isOn(.scroll) || isOn(.contact) || lookForNods || aim != nil
        if !isOn(.scroll) { timer?.invalidate(); timer = nil; awake.map(ProcessInfo.processInfo.endActivity); awake = nil; watch.map(NSEvent.removeMonitor); watch = nil }
        guard wanted else { camera.stop(); seeing = false; (glances, target) = ([], nil); return }
        camera.seen = { [weak self] in self?.see($0) }
        Task {
            let why = await camera.start()
            guard now == turn else { return }
            if let why {
                for u in Use.allCases { UserDefaults.standard.set(false, forKey: u.rawValue) }
                return problem(why)
            }
            if isOn(.scroll), timer == nil {
                // The system's own count of idle time comes half a second late, long enough to feel like a fight
                watch = NSEvent.addGlobalMonitorForEvents(matching: [.scrollWheel]) { e in
                    guard e.cgEvent?.getIntegerValueField(.eventSourceUserData) != Hands.tag else { return }
                    MainActor.assumeIsolated { Gaze.shared.scrolledAt = Date().timeIntervalSince1970 }
                }
                // With the microphone off macOS takes the app for idle, and runs the timer about once a second
                awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "Scrolling with the eyes")
                timer = Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { _ in MainActor.assumeIsolated { Gaze.shared.move() } }
            }
        }
    }

    private func see(_ s: EyeCamera.Sight) {
        let now = Date().timeIntervalSince1970
        var g = Glance.away
        seeing = true
        target = nil
        if case .eyes(let e) = s {
            if signed != nil, now - airAt > 1, let up = e.noseY, let side = e.noseX, let sign = bySight.add(pitch: up, yaw: side, at: e.t) { return give(sign) }
            aim?.add(e)
            let usual = guess.usual
            guess.add(e)
            if Guess.facing(e) {
                g = guess.down < -0.8 ? .notch : .screen
                if let fit, e.open > usual * 0.5 {  // Not a blink
                    place += (fit.place(e) - place) * (1 - exp(-min(0.3, max(0, now - placed)) / 0.2))
                    if let x = fit.across(e) { across = across.map { $0 + (x - $0) * (1 - exp(-min(0.3, max(0, now - placed)) / 0.3)) } ?? x }
                    placed = now
                }
                (target, seenAt) = (fit == nil ? nil : onPane(), now)
            }
        } else if case .hidden(let e) = s, abs(e.yaw) < 0.45 {  // Hair, glare, or lids lowered far down
            g = .unknown
            if let p = onPane(), p > 0.6, now - placed < 2 { (target, seenAt) = (p, now) }
        }
        log(s, at: now)
        glances.append((now, g))
        glances.removeAll { now - $0.at > 12 }
    }

    /// For tuning only: with `gazeLog` set to a folder, keeps the numbers. Never a picture.
    private struct Line: Codable { var ticks: Int, held: String, mic: Bool, on: Double?, top: Double?, bottom: Double?, t: Double, kind: String, eyes: Eyes?, down: Double, speed: Double, wheel: Double, wide: Double, tall: Double }
    private var lines: [Line] = []
    private func log(_ s: EyeCamera.Sight, at now: Double) {
        guard let dir = UserDefaults.standard.string(forKey: "gazeLog") else { return }
        let (kind, e): (String, Eyes?) = switch s { case .eyes(let e): ("eyes", e); case .hidden(let e): ("hidden", e); case .nobody: ("nobody", nil) }
        lines.append(Line(ticks: ticks, held: held, mic: listening(), on: target, top: pane.map { $0.minY }, bottom: pane.map { $0.maxY }, t: now, kind: kind, eyes: e, down: place, speed: creep.speed, wheel: min(now - scrolledAt, CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .scrollWheel)), wide: camera.view.width, tall: camera.view.height))
        if lines.count % 75 == 0 { try? JSONEncoder().encode(lines).write(to: URL(fileURLWithPath: dir).appendingPathComponent("live-\(Int(lines[0].t)).json")) }
        if lines.count > 9000 { lines = [] }  // Ten minutes a file
    }

    /// Where they mostly looked over the last seconds. Needs a clear majority, or it says nothing.
    func glance(over seconds: Double) -> Glance {
        guard isOn(.contact), !camera.shared else { return .unknown }
        let now = Date().timeIntervalSince1970
        return Self.mostly(glances.filter { now - $0.at < max(1.5, min(seconds, 10)) }.map(\.where))
    }
    static func mostly(_ v: [Glance]) -> Glance {
        guard v.count >= 8 else { return .unknown }
        func share(_ g: Glance) -> Double { Double(v.filter { $0 == g }.count) / Double(v.count) }
        return share(.away) > 0.7 ? .away : share(.notch) > 0.5 ? .notch : share(.notch) + share(.screen) > 0.7 ? .screen : .unknown
    }

    // MARK: Nods

    /// Watches for one nod or shake while a question waits. AirPods first; the camera only if they say nothing.
    func awaitSign(_ done: @escaping (NodSpotter.Sign) -> Void) {
        guard isOn(.nod) else { return }
        (signed, byAir, bySight, airAt) = (done, NodSpotter(), NodSpotter(least: 0.13), 0)
        motion.start { [weak self] pitch, yaw, t in
            guard let self, signed != nil else { return }
            airAt = Date().timeIntervalSince1970
            if let sign = byAir.add(pitch: pitch, yaw: yaw, at: t) { give(sign) }
        }
        Task {
            try? await Task.sleep(for: .seconds(1))
            guard signed != nil, airAt == 0 else { return }
            lookForNods = true
            follow()
        }
    }
    func stopSigns() {
        signed = nil
        motion.stop()
        if lookForNods { lookForNods = false; follow() }
    }
    private func give(_ s: NodSpotter.Sign) { signed?(s) }

    // MARK: Scrolling

    private var spot: CGPoint?
    /// Where the pointer was before it had to go to the page. A scroll takes it along, so it goes back once the page rests,
    /// unless a hand has moved it since.
    private var parked: CGPoint?, movedAt = 0.0
    private var aimed: CGPoint?  // Held for a whole scroll, so it can't jump to another column halfway
    private var across: Double?
    private var looked: CGPoint? { across.map { CGPoint(x: min(screen.maxX - 2, max(screen.minX + 2, screen.midX + $0 * screen.width / 2)), y: min(screen.maxY - 90, max(screen.minY + 90, screen.midY + place * screen.height * 0.4))) } }
    /// Where to scroll: the column they look at. The pointer's own place if that's about there already.
    private func column(from p: CGPoint) -> CGPoint? { pane.flatMap { f in spot.flatMap { Self.column(pointer: p, eyes: looked?.x, page: f, spot: $0, screen: screen) } } }
    static func column(pointer p: CGPoint, eyes x: CGFloat?, page: CGRect, spot: CGPoint, screen: CGRect) -> CGPoint? {
        guard let x else { return page.contains(p) && p.x > page.minX + page.width * 0.25 ? nil : spot }
        if page.contains(p), abs(p.x - x) < screen.width * 0.2 { return nil }
        return CGPoint(x: min(page.maxX - 30, max(page.minX + 30, x)), y: spot.y)
    }
    private func unpark(back: Bool) {
        aimed = nil
        guard let p = parked else { return }
        parked = nil
        guard back, let e = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left) else { return }
        e.setIntegerValueField(.eventSourceUserData, value: Hands.tag)
        e.post(tap: .cgSessionEventTap)
    }
    private func onPane() -> Double? { pane.flatMap { Pane.place(place, on: screen, in: $0) } }

    /// Twice a second is enough: panes move only when windows do.
    private func findPane(_ now: Double) {
        guard now - panedAt > 0.5, let at = parked ?? CGEvent(source: nil)?.location, let main = NSScreen.screens.first else { return }
        panedAt = now
        let s = (NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? main).frame  // The one the setup ran on
        screen = CGRect(x: s.minX, y: main.frame.maxY - s.maxY, width: s.width, height: s.height)
        let p = looked ?? at  // The window they look at, once it knows left from right. Until then the pointer's
        let on = screen, front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        Task.detached(priority: .userInitiated) {
            let found = Pane.find(pointer: p, front: front, on: on)
            await MainActor.run { (Gaze.shared.pane, Gaze.shared.spot) = (found?.frame, found?.at) }
        }
    }

    /// Moves the page being read, as a scroll wheel over it would. Hands on the mouse or keys always win.
    private func move() {
        let now = Date().timeIntervalSince1970
        func idle(_ t: CGEventType) -> Double { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: t) }
        let touched = [.keyDown, .leftMouseDown, .rightMouseDown, .mouseMoved, .leftMouseDragged].map(idle).min()!
        let eyes = owner.eyes(scrolled: min(now - scrolledAt, idle(.scrollWheel)), touched: touched, down: target, at: now)
        ticks += 1
        findPane(now)
        held = !eyes ? "hands" : busy() ? "busy" : now - seenAt > 0.25 ? "unseen" : ""
        if touched < 0.6 { unpark(back: false) } else if now - movedAt > 0.35 { unpark(back: true) }
        guard eyes, !busy(), aim == nil else { (creep, carry) = (Creep(), 0); return }  // At once, with no coasting
        carry += creep.step(down: now - seenAt < 0.25 ? target : nil, tune: .saved, tall: pane.map { Double($0.height) } ?? 800, at: now)
        let whole = carry.rounded(.towardZero)
        guard whole != 0 else { return }
        carry -= whole
        guard let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(-whole), wheel2: 0, wheel3: 0) else { return }
        e.setIntegerValueField(.eventSourceUserData, value: Hands.tag)
        if aimed == nil { aimed = column(from: e.location) ?? e.location; if aimed != e.location { parked = e.location } }
        if parked != nil, let aimed { e.location = aimed }
        movedAt = now
        e.post(tap: .cgSessionEventTap)  // Below the hardware, so it isn't taken for a hand on the wheel
    }
}
