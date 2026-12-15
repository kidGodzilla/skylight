import AppKit
import SwiftUI

struct Step: Identifiable {
    let id: Int
    var action: Action
    var capture = 0.0, firstToken = 0.0, generate = 0.0, act = 0.0
    var total: Double { capture + firstToken + generate + act }
}

/// The baseline loop: screenshot, think, act, settle, repeat.
@MainActor final class Agent: ObservableObject {
    @Published var input = ""
    @Published var status = "Ready"
    @Published var steps: [Step] = []
    @Published var running = false
    @Published var pending: Action?
    @Published var listening = false { didSet { listening ? ears.start() : ears.stop() } }

    @AppStorage("width") var width = 1024
    @AppStorage("effort") var effort = "off"
    @AppStorage("settle") var settle = 250
    @AppStorage("speak") var speak = true
    @AppStorage("dryRun") var dryRun = false

    var beforeRun: () -> Void = {}

    private let screen = Screen(), ears = Ears(), mouth = Mouth(), ring = Ring()
    private var work: Task<Void, Never>?
    private var approval: CheckedContinuation<Bool, Never>?
    private var task = ""
    private var monitors: [Any] = []
    private var ignoreUserUntil = Date.distantPast
    private var travel = 0.0
    private var lastEscape = Date.distantPast
    private let maxSteps = 25

    init() {
        ears.onPartial = { [weak self] in self?.input = $0 }
        ears.onUtterance = { [weak self] in self?.submit($0) }
        ears.onStatus = { [weak self] in if self?.running == false { self?.status = $0 } }
        ears.onError = { [weak self] in self?.listening = false; self?.status = $0 }
        watchUser()
    }

    var median: Double? {
        let t = steps.map(\.total).sorted()
        return t.isEmpty ? nil : t[t.count / 2]
    }

    func submit(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        input = ""
        guard !text.isEmpty else { return }
        if text.lowercased().trimmingCharacters(in: .punctuationCharacters) == "stop" { return stop("Stopped") }
        if running {  // Change direction mid-task.
            task += "\nUpdate from user: \(text)"
            return
        }
        guard permitted() else { return }
        start(text)
    }

    func stop(_ why: String) {
        answer(false)
        mouth.stop()
        guard running else { return }
        work?.cancel()
        status = why
    }

    func answer(_ ok: Bool) {
        pending = nil
        ignoreUserUntil = Date().addingTimeInterval(0.8)
        approval?.resume(returning: ok)
        approval = nil
    }

    private func permitted() -> Bool {
        if !CGPreflightScreenCaptureAccess() {
            CGRequestScreenCaptureAccess()
            status = "Allow Screen Recording, then reopen Skylite"
            return false
        }
        let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if !dryRun, !AXIsProcessTrustedWithOptions(prompt) {
            status = "Allow Accessibility, then try again"
            return false
        }
        return true
    }

    private func start(_ text: String) {
        task = text
        steps = []
        running = true
        status = text
        travel = 0
        ignoreUserUntil = Date().addingTimeInterval(0.8)
        if speak { mouth.load() }
        beforeRun()
        work = Task {
            var final = ""
            do { final = try await loop() } catch {
                if !Task.isCancelled { status = error.localizedDescription }
            }
            ring.hide()
            running = false
            guard !final.isEmpty else { return }
            status = final
            if speak { await say(final) }
        }
    }

    private func say(_ text: String) async {
        let wasListening = listening
        if wasListening { ears.stop() }  // Don't transcribe ourselves.
        do { try await mouth.speak(text) } catch { status = "\(text) (voice: \(error.localizedDescription))" }
        if wasListening, listening { ears.start() }
    }

    private func loop() async throws -> String {
        try await screen.prepare()
        var history: [String] = []
        var before: Shot?
        for n in 1...maxSteps {
            var t = Date()
            func lap() -> Double { defer { t = Date() }; return Date().timeIntervalSince(t) }

            let shot = try await screen.capture(width: width)
            if let before, !history.isEmpty {
                history[history.count - 1] += shot.differs(from: before) ? " (screen changed)" : " (no visible change)"
            }
            before = shot
            let capture = lap()

            let reply = try await Model(effort: effort).next(task: task, steps: history, jpeg: shot.jpeg)
            let a = reply.action
            var step = Step(id: n, action: a, capture: capture, firstToken: reply.firstToken,
                            generate: reply.total - reply.firstToken)
            if a.action == .done { steps.append(step); return a.say ?? "Done." }

            if [.click, .double_click, .right_click, .scroll].contains(a.action), (try? Hands.point(a)) == nil {
                steps.append(step)
                history.append("\(n). \(a.action.rawValue) failed: x and y are required")
                continue
            }
            if a.x != nil, let p = try? Hands.point(a) { ring.show(at: p) }
            if a.needsApproval, !dryRun {
                pending = a
                let ok = await withCheckedContinuation { approval = $0 }
                try Task.checkCancellation()
                guard ok else { return "Okay, I didn't do that." }
                try await Task.sleep(for: .milliseconds(150))
            }
            t = Date()
            if dryRun { steps.append(step); return "Dry run: \(a.summary)" }
            try await Hands.perform(a)
            step.act = lap()
            steps.append(step)
            history.append("\(n). \(a.summary)")

            let recent = steps.suffix(4)
            if recent.count == 4, a.action != .scroll, recent.allSatisfy({ $0.action == a }) {
                return "I'm stuck repeating the same step."
            }
            try await Task.sleep(for: .milliseconds(settle))
        }
        return "I stopped after \(maxSteps) steps."
    }

    /// Real mouse or keyboard input takes over. Esc twice always stops.
    private func watchUser() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .rightMouseDown, .keyDown]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] e in
            MainActor.assumeIsolated { self?.userDid(e) }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            MainActor.assumeIsolated { self?.checkEscape(e) }
            return e
        }) { monitors.append(m) }
    }

    private func checkEscape(_ e: NSEvent) {
        guard e.keyCode == 53 else { return }
        if Date().timeIntervalSince(lastEscape) < 1 { stop("Stopped") }
        lastEscape = Date()
    }

    private func userDid(_ e: NSEvent) {
        guard running, e.cgEvent?.getIntegerValueField(.eventSourceUserData) != Hands.tag else { return }
        if e.type == .keyDown { checkEscape(e) }
        guard pending == nil, Date() > ignoreUserUntil else { return }
        if e.type == .mouseMoved {
            travel += hypot(e.deltaX, e.deltaY)
            guard travel > 60 else { return }
        }
        if e.type == .keyDown, e.keyCode == 53 { return }
        stop("You took over")
    }
}

/// Click-through ring showing where the next click lands.
@MainActor final class Ring {
    private lazy var window: NSWindow = {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 44, height: 44), styleMask: .borderless, backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.ignoresMouseEvents = true
        w.level = .screenSaver
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        w.contentView = NSHostingView(rootView: Circle().strokeBorder(.tint, lineWidth: 4))
        return w
    }()

    func show(at p: CGPoint) {  // p is top-left based, AppKit is bottom-left based.
        window.setFrameOrigin(NSPoint(x: p.x - 22, y: CGDisplayBounds(CGMainDisplayID()).height - p.y - 22))
        window.orderFrontRegardless()
    }

    func hide() { window.orderOut(nil) }
}
