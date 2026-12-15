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
        let snapshots = args.firstIndex(of: "--snapshot").flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }
        let isDemo = args.contains("--demo") || snapshots != nil
        guard isDemo else { return Setup.needed ? showSetup() : begin(openDemo: false) }
        Demo.forgetSettings()
        agent = Agent(demo: true)
        sky = Sky(agent: agent)
        let demo = Demo(agent: agent, sky: sky)
        self.demo = demo
        let beat = args.firstIndex(of: "--demo").flatMap { args.indices.contains($0 + 1) ? Demo.Beat(rawValue: args[$0 + 1]) : nil }
        if let snapshots { demo.snapshots(to: URL(fileURLWithPath: snapshots)) } else { demo.play(only: beat) }
    }

    private func begin(openDemo: Bool) {
        Engine.shared.start()
        agent = Agent()
        sky = Sky(agent: agent)
        if openDemo, Companion.open() { agent.show(Note(Companion.hint)) }
    }

    // MARK: Setup

    private func showSetup() {
        NSApp.setActivationPolicy(.regular)  // A Dock icon and menus, only until setup is over
        let bar = NSMenu(), item = NSMenuItem(), menu = NSMenu()
        menu.addItem(withTitle: "Quit Skylight", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.submenu = menu
        bar.addItem(item)
        NSApp.mainMenu = bar
        let model = Setup()
        let w = NSWindow(contentViewController: NSHostingController(rootView: SetupView(setup: model)))
        w.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        (w.title, w.titleVisibility, w.titlebarAppearsTransparent, w.isMovableByWindowBackground) = ("Skylight Setup", .hidden, true, true)
        w.isReleasedWhenClosed = false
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
        if let setup { setup.makeKeyAndOrderFront(nil) } else if demo == nil, let agent { agent.show(Note("I'm up here. Talk, or hover over the notch to type.")) }
        return false
    }

    func applicationWillTerminate(_ n: Notification) {
        Engine.shared.stop()
        if demo != nil { Demo.forgetSettings() }
    }

    // The island is ordered out and back to drop key status, which must not quit the app.
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { false }
}
