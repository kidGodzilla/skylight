import AppKit
// The state of the screen as JSON: whether split screen was left open, and every ordinary window showing.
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
