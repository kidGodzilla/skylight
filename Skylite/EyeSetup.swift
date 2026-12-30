import SwiftUI

/// The nine-second setup for scrolling with the eyes: look at the top, the middle and the bottom while nodding slowly.
/// The nodding is what teaches it to tell a tilted head from a lowered gaze.
@MainActor final class EyeSetup: ObservableObject {
    enum Spot: Double, CaseIterable { case top = -1, middle = 0, bottom = 1 }
    @Published private(set) var spot = Spot.top
    @Published private(set) var left = 3
    private var rows: [Fit.Row] = [], taking = false, panel: NSPanel?, keys: [Any] = [], stopped = false

    init(showing s: Spot = .top) { spot = s }
    func add(_ e: Eyes) { if taking, Guess.facing(e) { rows.append(Fit.Row(at: spot.rawValue, eyes: e)) } }

    /// The fit, or what went wrong. Nothing at all if it was called off.
    func run(on screen: NSScreen) async -> (Fit?, String?) {
        let p = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .screenSaver
        p.isOpaque = false
        p.backgroundColor = .clear
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = NSHostingView(rootView: AimView(aim: self))
        p.setFrame(screen.frame, display: true)
        p.orderFrontRegardless()
        panel = p
        let esc: (NSEvent) -> Void = { [weak self] e in if e.keyCode == 53 { self?.stopped = true } }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: esc) { keys.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { esc($0); return $0.keyCode == 53 ? nil : $0 }) { keys.append(m) }
        defer { keys.forEach(NSEvent.removeMonitor); keys = []; panel?.orderOut(nil); panel = nil }
        for s in Spot.allCases {
            spot = s
            for n in stride(from: 3, to: 0, by: -1) {
                left = n
                if n == 3 { try? await Task.sleep(for: .milliseconds(900)); taking = true }  // Eyes need a moment to arrive
                try? await Task.sleep(for: .milliseconds(850))
                if stopped { taking = false; return (nil, nil) }
            }
            taking = false
        }
        if let dir = UserDefaults.standard.string(forKey: "gazeLog"), let d = try? JSONEncoder().encode(rows) {
            try? d.write(to: URL(fileURLWithPath: dir).appendingPathComponent("aim-\(Int(Date().timeIntervalSince1970)).json"))
        }
        for s in Spot.allCases where rows.filter({ $0.at == s.rawValue }).count < 15 {
            return (nil, "I couldn't see your eyes while you looked at the \(s). Tilt the screen back a little, then switch Scroll on again.")
        }
        guard let fit = Fit(rows) else { return (nil, "I couldn't tell the bottom of the screen from the middle, so Scroll is off. More light on your face usually helps.") }
        return (fit, nil)
    }
}

struct AimView: View {
    @ObservedObject var aim: EyeSetup
    var body: some View {
        ZStack(alignment: aim.spot == .top ? .top : aim.spot == .middle ? .center : .bottom) {
            Color.black.opacity(0.75)
            VStack(spacing: 6) {
                Text("Look here and nod slowly").font(.system(size: 30, weight: .semibold))
                Text("\(aim.left)").font(.system(size: 22)).foregroundStyle(.secondary)
            }
            .padding(.vertical, 44)
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }
}
