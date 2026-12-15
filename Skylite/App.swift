import SwiftUI

@main enum Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

/// Takes typing without activating, so the app being driven keeps focus.
final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let agent = Agent()
    private var panel: Panel!

    func applicationDidFinishLaunching(_ n: Notification) {
        panel = Panel(contentRect: NSRect(x: 0, y: 0, width: 380, height: 420),
                      styleMask: [.titled, .closable, .resizable, .nonactivatingPanel, .utilityWindow],
                      backing: .buffered, defer: false)
        panel.title = "Skylite"
        panel.delegate = self
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: ContentView(agent: agent))
        if let f = NSScreen.main?.visibleFrame { panel.setFrameTopLeftPoint(NSPoint(x: f.maxX - 400, y: f.maxY - 20)) }
        panel.makeKeyAndOrderFront(nil)
        // Re-ordering drops key status, so typed text reaches the target app and not this panel.
        agent.beforeRun = { [weak self] in
            self?.panel.orderOut(nil)
            self?.panel.orderFrontRegardless()
        }
    }

    // Hiding the panel in beforeRun counts as closing the last window, so quit only on a real close.
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { false }
    func windowWillClose(_ n: Notification) { NSApp.terminate(nil) }
}

struct ContentView: View {
    @ObservedObject var agent: Agent

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField(agent.running ? "Change direction…" : "What should I do?", text: $agent.input)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { agent.submit(agent.input) }
                Toggle("Listen", isOn: $agent.listening).toggleStyle(.button)
                if agent.running { Button("Stop") { agent.stop("Stopped") } }
            }
            Text(agent.status).font(.callout).textSelection(.enabled)

            if let a = agent.pending {
                HStack {
                    Text("Allow \(a.summary)?").bold()
                    Spacer()
                    Button("No") { agent.answer(false) }
                    Button("Allow") { agent.answer(true) }.buttonStyle(.borderedProminent)
                }
            }

            ScrollViewReader { proxy in
                List(agent.steps) { s in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.action.summary).lineLimit(2)
                        Text("\(ms(s.total)) = capture \(ms(s.capture)) + wait \(ms(s.firstToken)) + reply \(ms(s.generate)) + act \(ms(s.act))")
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }.id(s.id)
                }
                .onChange(of: agent.steps.count) { _, n in proxy.scrollTo(n) }
            }

            if let m = agent.median { Text("Median step \(ms(m)), plus \(agent.settle) ms settle").font(.caption) }

            HStack {
                Picker("Width", selection: agent.$width) { ForEach([768, 1024, 1512], id: \.self) { Text(String($0)) } }
                Picker("Thinking", selection: agent.$effort) { ForEach(["auto", "off", "low", "high"], id: \.self) { Text($0) } }
                Picker("Settle", selection: agent.$settle) { ForEach([0, 100, 250, 500, 1000], id: \.self) { Text(String($0)) } }
            }
            HStack {
                Toggle("Speak", isOn: agent.$speak)
                Toggle("Dry run", isOn: agent.$dryRun)
                Spacer()
                Text("Esc twice stops").foregroundStyle(.secondary)
            }
        }
        .controlSize(.small)
        .padding(12)
        .frame(minWidth: 360, minHeight: 320)
    }

    private func ms(_ s: Double) -> String { "\(Int(s * 1000)) ms" }
}
