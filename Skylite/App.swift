import SwiftUI

@main enum Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var agent: Agent!
    private var sky: Sky!
    private var demo: Demo?
    private var setup: NSWindow?

    func applicationDidFinishLaunching(_ n: Notification) {
        let args = CommandLine.arguments
        if args.contains("--practice") {  // Before anything that touches the real Mac
            Task { await Practice.run(args); exit(0) }
            return
        }
        if let i = args.firstIndex(of: "--setup-check"), args.indices.contains(i + 1) {
            Task { await Self.checkSetup(URL(fileURLWithPath: args[i + 1])); exit(0) }
            return
        }
        NSApp.mainMenu = Self.menus()
        let snapshots = args.firstIndex(of: "--snapshot").flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }
        let isDemo = args.contains("--demo") || snapshots != nil
        guard isDemo else {
            Task {
                await Engine.shared.preferShared()
                if Setup.needed { showSetup() } else { begin(openDemo: false) }
            }
            return
        }
        Demo.forgetSettings()
        agent = Agent(demo: true)
        sky = Sky(agent: agent)
        let demo = Demo(agent: agent, sky: sky)
        self.demo = demo
        let beat = args.firstIndex(of: "--demo").flatMap { args.indices.contains($0 + 1) ? Demo.Beat(rawValue: args[$0 + 1]) : nil }
        if let snapshots { demo.snapshots(to: URL(fileURLWithPath: snapshots)) } else { demo.play(only: beat) }
    }

    /// Without an Edit menu, ⌘V and the rest do nothing in the app's windows.
    private static func menus() -> NSMenu {
        let bar = NSMenu(), app = NSMenu(), edit = NSMenu(title: "Edit")
        app.addItem(withTitle: "Quit Skylight", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        for e in Panel.edits { edit.addItem(withTitle: e.title, action: e.act, keyEquivalent: e.key) }
        for m in [app, edit] { let i = NSMenuItem(); i.submenu = m; bar.addItem(i) }
        return bar
    }

    private func begin(openDemo: Bool) {
        Engine.shared.start()
        Outside.warm()
        agent = Agent()
        sky = Sky(agent: agent)
        if openDemo, Companion.open() { agent.show(Note(Companion.hint)) }
    }

    // MARK: Setup

    private static func setupWindow(_ model: Setup) -> NSWindow {
        let host = NSHostingView(rootView: SetupView(setup: model).ignoresSafeArea())
        host.sizingOptions = []
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 520), styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        w.contentView = host
        (w.title, w.titleVisibility, w.titlebarAppearsTransparent, w.isMovableByWindowBackground) = ("Skylight Setup", .hidden, true, true)
        w.isReleasedWhenClosed = false
        return w
    }

    /// `--setup-check folder`: pictures of the real window with made-up state. Nothing is shown or asked for.
    private static func checkSetup(_ dir: URL) async {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let states = [Setup(fake: .welcome), Setup(fake: .screen, screen: .waiting), Setup(fake: .control, control: .waiting), Setup(fake: .microphone, microphone: .waiting), Setup(fake: .microphone, microphone: .denied), Setup(fake: .download, model: .missing), Setup(fake: .ready)]
        for (i, s) in states.enumerated() {
            let w = setupWindow(s)
            try? await Task.sleep(for: .seconds(1))
            guard let v = w.contentView?.superview, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { continue }
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(i).png"))
            print("window \(Int(w.frame.width))x\(Int(w.frame.height))")
        }
        let memory = Memory(file: nil, facts: ["I take meetings after ten.", "My sister is Dana Reyes."])
        memory.note(.init(at: Date().addingTimeInterval(-90000), request: "Open Photoshop.", steps: ["Open Photoshop"], outcome: "Photoshop isn't installed on this Mac.", finished: false))
        memory.note(.init(at: Date(), request: "Move my design review to Friday at eleven.", steps: ["Look in your calendar", "Move Design review to 2026-12-18 11:00"], outcome: "Design review is now Friday at 11:00.", finished: true))
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 460), styleMask: [.titled], backing: .buffered, defer: false), v = NSHostingView(rootView: MemoryView(memory: memory))
        w.isReleasedWhenClosed = false
        w.contentView = v
        w.appearance = NSAppearance(named: .aqua)
        try? await Task.sleep(for: .seconds(1))
        if let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: rep); try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("memory.png")) }
    }

    private func showSetup() {
        NSApp.setActivationPolicy(.regular)  // A Dock icon and menus, only until setup is over
        let model = Setup(), w = Self.setupWindow(model)
        w.delegate = self
        model.onFinish = { [weak self] openDemo in
            self?.setup = nil
            w.delegate = nil
            w.close()
            NSApp.setActivationPolicy(.accessory)
            self?.begin(openDemo: openDemo)
        }
        setup = w
        w.center()
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Closing setup early quits. Opening Skylight again carries on from the same step.
    func windowWillClose(_ n: Notification) { if n.object as? NSWindow === setup { NSApp.terminate(nil) } }

    /// Opened again while it's already running.
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if let setup { setup.makeKeyAndOrderFront(nil) } else if demo == nil, let agent { agent.show(Note("I'm up here. Talk, press Caps Lock twice, or just type on the desktop.")) }
        return false
    }

    func applicationWillTerminate(_ n: Notification) {
        agent?.stop("Quit")  // Takes a running claude or codex with it
        Engine.shared.stop()
        if demo != nil { Demo.forgetSettings() }
    }

    // The island is ordered out and back to drop key status, which must not quit the app.
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { false }
}
