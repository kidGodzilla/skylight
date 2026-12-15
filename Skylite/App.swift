import SwiftUI

@main enum Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private var agent: Agent!
    private var sky: Sky!
    private var demo: Demo?

    func applicationDidFinishLaunching(_ n: Notification) {
        let args = CommandLine.arguments
        if args.contains("--practice") {  // Before anything that touches the real Mac
            Task { await Practice.run(args); exit(0) }
            return
        }
        let snapshots = args.firstIndex(of: "--snapshot").flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }
        let isDemo = args.contains("--demo") || snapshots != nil
        if isDemo { Demo.forgetSettings() }
        agent = Agent(demo: isDemo)
        sky = Sky(agent: agent)
        guard isDemo else { return }
        let demo = Demo(agent: agent, sky: sky)
        self.demo = demo
        let beat = args.firstIndex(of: "--demo").flatMap { args.indices.contains($0 + 1) ? Demo.Beat(rawValue: args[$0 + 1]) : nil }
        if let snapshots { demo.snapshots(to: URL(fileURLWithPath: snapshots)) } else { demo.play(only: beat) }
    }

    func applicationWillTerminate(_ n: Notification) {
        if demo != nil { Demo.forgetSettings() }
    }

    // The island is ordered out and back to drop key status, which must not quit the app.
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { false }
}
