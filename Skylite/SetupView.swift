import SwiftUI

/// First launch, drawn. Always dark, like the notch: a small notch at the top of the window says how things stand,
/// and the light under it grows as setup gets closer to done.
struct SetupView: View {
    @ObservedObject var setup: Setup
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View { SetupPage(setup: setup, contrast: contrast == .increased, plain: reduceMotion) }
}

/// One button: what it says and what it does.
private struct Act {
    var title: String
    var enabled = true
    var run: () -> Void
}

/// Everything one moment of setup shows.
private struct Page {
    var word: String                    // In the notch
    var tone = SetupTone.day
    var lead: String?                   // Small line over the title
    var title: String
    var spoken = false                  // The title is something to say, or something said
    var text = ""
    var note: String?                   // Smaller, under the text
    var problem: String?                // Stops them
    var caution: String?                // Doesn't
    var main: Act?
    var second: Act?
    var quiet: Act?                     // Bottom right
    var power = 0.5, reach = 0.6        // The light
}

struct SetupPage: View {
    @ObservedObject var setup: Setup
    var contrast = false
    var plain = false

    @State private var paused: Bool
    @State private var sizes: Bool
    @State private var asked = false     // Download was pressed
    @State private var waited = false    // Speech has had time to start by itself
    @State private var reached: Int64 = 0
    @StateObject private var meter = SetupMeter()

    init(setup: Setup, contrast: Bool = false, plain: Bool = false, paused: Bool = false, sizes: Bool = false) {
        (self.setup, self.contrast, self.plain) = (setup, contrast, plain)
        (_paused, _sizes) = (State(initialValue: paused), State(initialValue: sizes))
    }

    private var dim: Color { .white.opacity(contrast ? 0.9 : 0.62) }
    private var faint: Color { .white.opacity(contrast ? 0.85 : 0.46) }
    private let steps = Setup.Step.allCases.count

    var body: some View {
        let page = self.page
        ZStack(alignment: .top) {
            Color(red: 0.067, green: 0.063, blue: 0.059)
            SetupLight(power: page.power * (contrast ? 0.45 : 1), reach: page.reach, red: page.tone.rgb.0, green: page.tone.rgb.1, blue: page.tone.rgb.2,
                       voice: listening && !plain ? meter.level : 0, slit: SetupNotch.size.width / 2 - 20, top: SetupNotch.size.height)
                .animation(plain ? nil : .spring(response: 0.6, dampingFraction: 0.6), value: page.power)
                .animation(plain ? nil : .easeOut(duration: 0.7), value: page.reach)
                .animation(plain ? nil : .easeOut(duration: 0.5), value: page.tone)
            SetupNotch(word: page.word, tone: page.tone, contrast: contrast)

            VStack(spacing: 0) {
                words(page)
                    .frame(width: 500)
                    .frame(maxHeight: .infinity)
                    .id(page.title + page.word)
                    .transition(.opacity)
                buttons(page).frame(height: 40)
                footer(page).padding(.top, 58)
            }
            .padding(.top, SetupNotch.size.height + 18).padding(.bottom, 20)
        }
        .frame(width: 720, height: 520)
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .animation(.easeOut(duration: plain ? 0.12 : 0.3), value: page.title + page.word)
        .onChange(of: page.title) { _, new in AccessibilityNotification.Announcement(new).post() }
        .onChange(of: setup.model) { _, new in
            if case .downloading(let done, _, _) = new { (reached, paused) = (max(reached, done), false) }
        }
        .onChange(of: setup.pack) { _, _ in reached = 0 }
        .onChange(of: listening, initial: true) { _, on in
            let s = setup
            if on { meter.start { [weak s] in s?.level ?? 0 } } else { meter.stop() }
        }
        .task(id: setup.step) {
            waited = false
            guard setup.step == .download else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { waited = true }
        }
    }

    private var listening: Bool { setup.step == .voice && !setup.heard && setup.voiceProblem == nil }

    // MARK: Layout

    @ViewBuilder private func words(_ page: Page) -> some View {
        VStack(spacing: 0) {
            if let lead = page.lead {
                Text(lead).font(.system(size: 13, weight: .semibold)).foregroundStyle(contrast ? .white : page.tone.color).padding(.bottom, 10)
            }
            Text(page.title)
                .font(.system(size: page.spoken ? 36 : 32, design: .serif)).foregroundStyle(.white)
                .lineLimit(2).minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
            if !page.text.isEmpty {
                Text(page.text).font(.system(size: 15)).foregroundStyle(dim).lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 440).padding(.top, 14)
            }
            extra
            if let note = page.note {
                Text(note).font(.system(size: 13)).foregroundStyle(faint).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 420).padding(.top, 14)
            }
            if let problem = page.problem { warning(problem, .ember) }
            if let caution = page.caution { warning(caution, .gold) }
        }
        .multilineTextAlignment(.center)
    }

    private func warning(_ text: String, _ tone: SetupTone) -> some View {
        Text(text).font(.system(size: 13, weight: .medium)).foregroundStyle(contrast ? .white : tone.color).lineSpacing(3)
            .lineLimit(5).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 470).padding(.top, 16)
    }

    private func buttons(_ page: Page) -> some View {
        HStack(spacing: 10) {
            if let second = page.second {
                Button(second.title, action: second.run).buttonStyle(SetupButton(contrast: contrast)).disabled(!second.enabled)
            }
            if let main = page.main {
                Button(main.title, action: main.run).buttonStyle(SetupButton(main: true, contrast: contrast))
                    .keyboardShortcut(.defaultAction).disabled(!main.enabled)
            }
        }
    }

    private func footer(_ page: Page) -> some View {
        let at = setup.step.rawValue + 1
        return ZStack {
            VStack(spacing: 7) {
                Text("Step \(at) of \(steps)").font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundStyle(faint)
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(contrast ? 0.4 : 0.14))
                    Capsule().fill(contrast ? Color.white : SetupTone.day.color.opacity(0.9)).frame(width: 112 * CGFloat(at) / CGFloat(steps))
                }
                .frame(width: 112, height: 2.5)
            }
            .accessibilityElement().accessibilityLabel("Step \(at) of \(steps)")
            HStack {
                if setup.step != .welcome {
                    Button("Back") { setup.back() }.buttonStyle(SetupButton(height: 28, contrast: contrast))
                        .keyboardShortcut("[", modifiers: .command)
                }
                Spacer()
                if let quiet = page.quiet {
                    Button(quiet.title, action: quiet.run).buttonStyle(SetupButton(height: 28, contrast: contrast))
                }
            }
            .padding(.horizontal, 22)
        }
        .frame(height: 28)
    }

    /// What only one step has: the download bar, the size chips, the live words, the three things to know.
    @ViewBuilder private var extra: some View {
        switch setup.step {
        case .download:
            if case .downloading(let done, let total, let rate) = setup.model {
                bar(total > 0 ? Double(done) / Double(total) : 0, label: "Model download").padding(.top, 24)
                Text(progress(done, total, rate)).font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.9)).padding(.top, 12)
            } else if setup.model == .ready, setup.speech > 0, setup.speech < 1, setup.speechProblem == nil {
                bar(setup.speech, label: "Speech download").padding(.top, 24)
            } else if choosing {
                VStack(spacing: 10) {
                    HStack(spacing: 6) {
                        ForEach(setup.packs) { p in
                            Button("\(p.name) \(gb(p.bytes)) GB") { setup.choose(p) }
                                .buttonStyle(SetupButton(main: p == setup.pack, height: 28, contrast: contrast))
                                .accessibilityLabel("\(p.name), \(gb(p.bytes)) gigabytes, needs \(p.memory) gigabytes of memory")
                                .accessibilityAddTraits(p == setup.pack ? .isSelected : [])
                        }
                    }
                    Text("Smaller needs less memory and makes more mistakes.").font(.system(size: 13)).foregroundStyle(faint)
                }
                .padding(.top, 20)
            }
        case .voice:
            if listening {
                VStack(spacing: 12) {
                    Text(setup.words.isEmpty ? " " : setup.words)
                        .font(.system(size: 20, design: .serif)).foregroundStyle(.white)
                        .lineLimit(2).truncationMode(.head)
                        .frame(maxWidth: 440, minHeight: 26)
                        .accessibilityLabel(setup.words.isEmpty ? "Nothing heard yet" : "Heard so far: \(setup.words)")
                    LinearGradient(colors: [.clear, SetupTone.day.color, SetupTone.day.color, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 36 + 320 * meter.level, height: 2)
                        .frame(width: 360)
                        .accessibilityHidden(true)
                }
                .padding(.top, 30)
            }
        case .ready:
            VStack(spacing: 0) {
                ForEach(Array([("Hover the notch", "to type"), ("Right-click it", "for the menu"), ("Press Esc twice", "to stop")].enumerated()), id: \.offset) { i, row in
                    if i > 0 { Rectangle().fill(.white.opacity(contrast ? 0.5 : 0.13)).frame(height: 1) }
                    HStack {
                        Text(row.0).font(.system(size: 16, weight: .medium)).foregroundStyle(.white)
                        Spacer()
                        Text(row.1).font(.system(size: 16)).foregroundStyle(dim)
                    }
                    .frame(height: 44)
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(width: 330).padding(.top, 26)
        default: EmptyView()
        }
    }

    private func bar(_ part: Double, label: String) -> some View {
        ZStack(alignment: .leading) {
            Capsule().fill(.white.opacity(contrast ? 0.4 : 0.16))
            Capsule().fill(contrast ? Color.white : SetupTone.day.color).frame(width: max(4, 360 * min(max(part, 0), 1)))
        }
        .frame(width: 360, height: 4)
        .accessibilityElement().accessibilityLabel(label).accessibilityValue("\(Int(part * 100)) percent")
    }

    // MARK: What each moment says

    private var page: Page {
        switch setup.step {
        case .welcome: welcome
        case .screen: screen
        case .control: control
        case .microphone: microphone
        case .download: download
        case .voice: voice
        case .ready:
            Page(word: "Ready", title: "Skylight is ready",
                 main: Act(title: "Open the demo") { setup.finish(openDemo: true) }, second: Act(title: "Skip") { setup.finish(openDemo: false) },
                 power: 1, reach: 1)
        }
    }

    private var go: Act { Act(title: "Continue", enabled: setup.canContinue) { setup.next() } }
    private var settings: Act { Act(title: "Open Settings") { setup.openSettings() } }

    private var stale: Act { Act(title: "Already on? Ask again") { setup.askAgain() } }

    private var welcome: Page {
        var p = Page(word: "Skylight", title: "Say it, and your Mac does it",
                     text: "Skylight lives in the notch. It sees the screen, and clicks and types for you. Everything runs on this Mac.",
                     problem: setup.blocker, caution: setup.blocker == nil ? setup.caution : nil, power: 0.8, reach: 0.9)
        if setup.needsMove {
            if setup.blocker == nil { p.note = "First it moves to Applications, then opens again." }
            p.main = Act(title: "Move to Applications") { setup.moveToApplications() }
        } else {
            p.main = Act(title: "Begin", enabled: setup.canContinue) { setup.next() }
        }
        if setup.blocker != nil {
            (p.tone, p.power, p.reach) = (.ember, 0.45, 0.5)
            p.quiet = Act(title: "Quit") { NSApp.terminate(nil) }
        }
        return p
    }

    private var screen: Page {
        switch setup.screen {
        case .granted:
            Page(word: "Allowed", title: "Skylight can see the screen", main: go, power: 1, reach: 1)
        case .waiting, .denied:
            Page(word: "Waiting", tone: .gold, title: "Switch on Skylight",
                 text: "In System Settings, switch on Skylight under Screen & System Audio Recording. Then reopen Skylight.",
                 note: "Setup carries on from this step.",
                 main: settings, second: Act(title: "Reopen Skylight") { setup.reopen() }, quiet: stale, power: 0.5, reach: 0.55)
        case .needed:
            Page(word: "Screen", title: "Let it see the screen",
                 text: "Skylight looks at the screen to find what to click. What it sees stays on this Mac.",
                 note: "Skylight has to reopen once this is on. Setup carries on from here.",
                 main: Act(title: "Allow Screen Recording") { setup.allowScreen() }, power: 0.4, reach: 0.5)
        }
    }

    private var control: Page {
        switch setup.control {
        case .granted:
            Page(word: "Allowed", title: "Skylight can click and type", main: go, power: 1, reach: 1)
        case .waiting, .denied:
            Page(word: "Waiting", tone: .gold, title: "Switch on Skylight",
                 text: Setup.split ? "In System Settings, under System & App Protection Override, add Skylight if it isn’t there. Then open it and switch on Control Your Entire Mac and All Apps. This window notices by itself."
                    : "In System Settings, switch on Skylight under Accessibility. This window notices by itself.",
                 main: settings, quiet: stale, power: 0.5, reach: 0.55)
        case .needed:
            Page(word: "Control", title: "Let it click and type",
                 text: "Skylight moves the pointer and types for you. Press Esc twice and it stops.",
                 main: Act(title: "Allow Control") { setup.allowControl() }, power: 0.4, reach: 0.5)
        }
    }

    private var microphone: Page {
        switch setup.microphone {
        case .granted:
            Page(word: "Allowed", title: "Skylight can hear you", main: go, power: 1, reach: 1)
        case .waiting:
            Page(word: "Waiting", tone: .gold, title: "Choose Allow", text: "macOS is asking about the microphone.",
                 second: settings, quiet: stale, power: 0.5, reach: 0.55)
        case .denied:
            Page(word: "Off", tone: .gold, title: "The microphone is off",
                 text: "In System Settings, switch on Skylight under Microphone. This window notices by itself.",
                 main: settings, quiet: stale, power: 0.5, reach: 0.55)
        case .needed:
            Page(word: "Microphone", title: "Let it hear you",
                 text: "Skylight listens for tasks. Speech becomes words on this Mac. The notch has a button to turn the microphone off.",
                 main: Act(title: "Allow Microphone") { setup.allowMicrophone() }, power: 0.4, reach: 0.5)
        }
    }

    private var again: Act { Act(title: "Try Again") { asked = true; setup.download() } }

    /// The size chips are out: asked for, and still before any download.
    private var choosing: Bool { sizes && setup.model == .missing && setup.packs.count > 1 && !setup.packOnDisk }

    private var download: Page {
        let pack = setup.pack, size = gb(pack.bytes)
        switch setup.model {
        case .failed(let why):
            return Page(word: "Problem", tone: .ember, title: "That didn't work", problem: why, main: again, power: 0.5, reach: 0.5)
        case .downloading(let done, let total, _):
            var p = Page(word: "Downloading", title: "Downloading the model", note: "You can keep using your Mac.",
                         problem: setup.speechProblem, second: Act(title: "Pause") { paused = true; setup.pause() },
                         power: 0.75, reach: 0.3 + 0.7 * (total > 0 ? Double(done) / Double(total) : 0))
            if setup.speechProblem != nil { p.main = again }
            return p
        case .starting:
            return Page(word: "Loading", tone: .cool, title: "Loading the model",
                        text: setup.packOnDisk && reached == 0 ? "Found on this Mac, so there is no model to download." : "This can take a minute.",
                        power: 0.7, reach: 0.9)
        case .idle, .off:
            return Page(word: "Checking", tone: .cool, title: "Checking this Mac", power: 0.45, reach: 0.5)
        case .missing:
            let had = max(setup.packStarted, reached)
            if had > 0 {
                return Page(word: paused ? "Paused" : "Unfinished", tone: .gold, title: paused ? "Paused" : "Pick up the download",
                            text: "\(gb(max(0, pack.bytes - had))) GB of \(size) GB left. It goes on from where it stopped.",
                            main: Act(title: "Resume") { asked = true; setup.download() },
                            power: 0.5, reach: 0.3 + 0.7 * Double(had) / Double(max(pack.bytes, 1)))
            }
            let best = pack == setup.packs.first
            return Page(word: "Download", title: "One download, \(size) GB",
                        text: (best ? "The \(pack.name) model, the best fit for your \(Pack.installedMemory) GB Mac." : "The \(pack.name) model. It needs \(pack.memory) GB of memory.")
                            + " Speech adds about 500 MB.",
                        note: choosing ? nil : "Nothing downloads until you click.",
                        main: Act(title: "Download") { asked = true; setup.download() },
                        quiet: setup.packs.count > 1 ? Act(title: sizes ? "Hide sizes" : "Other sizes") { sizes.toggle() } : nil,
                        power: 0.4, reach: 0.3)
        case .ready:
            if setup.speech >= 1 {
                return Page(word: "Ready", title: "It's all on this Mac", main: go, power: 1, reach: 1)
            }
            if let problem = setup.speechProblem {
                return Page(word: "Problem", tone: .ember, title: "That didn't work", problem: problem, main: again, power: 0.5, reach: 0.5)
            }
            let found = setup.packOnDisk && reached == 0
            if setup.speech > 0 || asked || !waited {
                return Page(word: "Loading", tone: .cool, title: "Getting speech ready", text: found && setup.speech == 0 ? "The model was found on this Mac." : "", power: 0.7, reach: 0.9)
            }
            return Page(word: "Download", title: found ? "The model is here" : "One more piece",
                        text: (found ? "Found on this Mac, so there is no model to download. " : "") + "Speech needs about 500 MB.",
                        note: "Nothing downloads until you click.",
                        main: Act(title: "Download") { asked = true; setup.download() }, power: 0.6, reach: 0.8)
        }
    }

    private var voice: Page {
        let skip = Act(title: "Skip") { setup.next() }
        if setup.heard {
            return Page(word: "Heard", lead: "Skylight heard", title: "“\(setup.words)”", spoken: true, main: go, power: 1, reach: 1)
        }
        if let problem = setup.voiceProblem {
            return Page(word: "Problem", tone: .ember, title: "It can't hear you", problem: problem,
                        main: Act(title: "Listen Again") { setup.listenAgain() }, quiet: skip, power: 0.45, reach: 0.5)
        }
        return Page(word: "Listening", lead: "Say", title: "“Open my calendar”", spoken: true, main: go, quiet: skip, power: 0.6, reach: 0.8)
    }

    // MARK: Numbers

    private func gb(_ bytes: Int64) -> String {
        let n = Double(bytes) / 1_000_000_000
        return n >= 10 || n == n.rounded() ? String(Int(n.rounded())) : String(format: "%.1f", n)
    }

    private func progress(_ done: Int64, _ total: Int64, _ rate: Double) -> String {
        let have = String(format: "%.1f", Double(done) / 1_000_000_000) + " of \(gb(total)) GB"
        guard rate > 0 else { return have }
        let speed = rate >= 1_000_000 ? "\(Int((rate / 1_000_000).rounded())) MB a second" : "\(max(1, Int((rate / 1000).rounded()))) KB a second"
        let seconds = Double(total - done) / rate, minutes = Int((seconds / 60).rounded()), hours = Int((seconds / 3600).rounded())
        let left = seconds < 50 ? "less than a minute left" : minutes < 2 ? "about a minute left" : minutes < 90 ? "about \(minutes) minutes left"
            : hours < 2 ? "about 2 hours left" : hours > 48 ? "days left" : "about \(hours) hours left"
        return "\(have)  ·  \(speed)  ·  \(left)"
    }
}
