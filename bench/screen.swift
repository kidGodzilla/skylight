import AppKit
// --draws: can the Mac still show a window at all? Opens a small one of its own for a moment. An empty desktop is fine, one that can't draw is not.
if CommandLine.arguments.contains("--draws") {
    let app = NSApplication.shared; app.setActivationPolicy(.accessory)
    let w = NSWindow(contentRect: NSRect(x: 700, y: 500, width: 120, height: 80), styleMask: [.borderless], backing: .buffered, defer: false)
    w.level = .floating; w.ignoresMouseEvents = true; w.orderFrontRegardless()
    RunLoop.main.run(until: Date() + 0.4)
    let on = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).contains { $0[kCGWindowNumber as String] as? Int == w.windowNumber }
    print(on); exit(0)
}
// The state of the screen as JSON: whether split screen was left open, and every ordinary window showing.
// --clear: hides every app, as if someone had tidied up. Nothing is closed.
if CommandLine.arguments.contains("--clear") {
    for a in NSWorkspace.shared.runningApplications where a.activationPolicy == .regular && a.bundleIdentifier != "com.apple.finder" { a.hide() }
    NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == "com.apple.finder" }?.activate()
    exit(0)
}
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
var split = false, windows: [[String: Any]] = []
for w in list {
    let owner = w[kCGWindowOwnerName as String] as? String ?? "", name = w[kCGWindowName as String] as? String ?? ""
    if owner == "Dock", name.hasPrefix("half-backdrop") { split = true }
    guard w[kCGWindowLayer as String] as? Int == 0, let b = w[kCGWindowBounds as String] as? [String: Double], (b["Width"] ?? 0) > 80, (b["Height"] ?? 0) > 60 else { continue }
    windows.append(["app": owner, "x": b["X"]!, "y": b["Y"]!, "w": b["Width"]!, "h": b["Height"]!])
}
let s = NSScreen.screens.first?.visibleFrame ?? .zero, f = NSScreen.screens.first?.frame ?? .zero
let out: [String: Any] = ["split": split, "windows": windows, "front": NSWorkspace.shared.frontmostApplication?.localizedName ?? "",
    "screen": ["x": s.minX, "y": f.maxY - s.maxY, "w": s.width, "h": s.height]]
print(String(data: try! JSONSerialization.data(withJSONObject: out), encoding: .utf8)!)
