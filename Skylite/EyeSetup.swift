import SwiftUI

/// The setup for scrolling with the eyes: look at the top, the middle and the bottom while nodding slowly, then left and right.
/// The nodding is what teaches it to tell a tilted head from a lowered gaze.
@MainActor final class EyeSetup: ObservableObject {
    enum Spot: CaseIterable {
        case top, middle, bottom, left, right
        var at: Double { self == .top ? -1 : self == .bottom ? 1 : 0 }
        var side: Double { self == .left ? -1 : self == .right ? 1 : 0 }
    }
    @Published private(set) var spot = Spot.top
    @Published private(set) var left = 3
    private var rows: [Fit.Row] = [], taking = false, panel: NSPanel?, keys: [Any] = [], stopped = false

    init(showing s: Spot = .top) { spot = s }
    func add(_ e: Eyes) { if taking, Guess.facing(e) { rows.append(Fit.Row(at: spot.at, side: spot.side, eyes: e)) } }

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
        for s in Spot.allCases where rows.filter({ $0.at == s.at && $0.side == s.side }).count < 15 {
            return (nil, "I couldn't see your eyes while you looked at the \(s). Tilt the screen back a little, then switch Scroll on again.")
        }
        guard let fit = Fit(rows) else { return (nil, "I couldn't tell the bottom of the screen from the middle, so Scroll is off. More light on your face usually helps.") }
        return (fit, nil)
    }
}

struct AimView: View {
    @ObservedObject var aim: EyeSetup
    var body: some View {
        ZStack(alignment: [.top: .top, .bottom: .bottom, .left: .leading, .right: .trailing][aim.spot] ?? .center) {
            Color.black.opacity(0.75)
            VStack(spacing: 6) {
                Text(aim.spot.side == 0 ? "Look here and nod slowly" : "Look here").font(.system(size: 30, weight: .semibold))
                Text("\(aim.left)").font(.system(size: 22)).foregroundStyle(.secondary)
            }
            .frame(width: aim.spot.side == 0 ? nil : 360)  // Its middle is where Fit takes it to be
            .padding(.vertical, 44)
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }
}
