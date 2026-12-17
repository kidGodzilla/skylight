import AppKit

/// The demo apps that come inside Skylight. Opening them again starts them fresh.
@MainActor enum Companion {
    static let hint = "Try: “Put on some jazz.” Or: “Read Mina's email and make that change in my calendar.”"
    private static var id: String { (Bundle.main.bundleIdentifier ?? "") + ".demo" }

    static func close() { NSRunningApplication.runningApplications(withBundleIdentifier: id).forEach { $0.terminate() } }

    @discardableResult static func open() -> Bool {
        let app = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/Skylight Demo.app")
        guard FileManager.default.fileExists(atPath: app.path) else { return false }
        let old = NSRunningApplication.runningApplications(withBundleIdentifier: id)
        old.forEach { $0.terminate() }
        Task {
            for _ in 0..<40 where old.contains(where: { !$0.isTerminated }) { try? await Task.sleep(for: .milliseconds(50)) }
            _ = try? await NSWorkspace.shared.openApplication(at: app, configuration: .init())
        }
        return true
    }
}
