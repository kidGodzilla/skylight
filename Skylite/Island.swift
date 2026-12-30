import SwiftUI

/// The notch, grown. Square to the top edge with small ears, round below.
struct NotchShape: Shape {
    var ear: CGFloat
    var radius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(ear, radius) }
        set { (ear, radius) = (newValue.first, newValue.second) }
    }

    func path(in r: CGRect) -> Path {
        let e = min(ear, r.height / 2), c = min(radius, r.height - e, (r.width - 2 * e) / 2)
        var p = Path()
        p.move(to: CGPoint(x: r.minX - e, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.minY + e), control: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - c))
        p.addQuadCurve(to: CGPoint(x: r.minX + c, y: r.maxY), control: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - c, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY - c), control: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + e))
        p.addQuadCurve(to: CGPoint(x: r.maxX + e, y: r.minY), control: CGPoint(x: r.maxX, y: r.minY))
        p.closeSubpath()
        return p
    }
}

private extension Color {
    static let day = Color(red: 1, green: 0.93, blue: 0.78)
    static let dim = Color.white.opacity(0.56)
}

private extension Font {
    static let voice = Font.system(size: 17, design: .serif)  // Words someone said
    static let label = Font.system(size: 12, weight: .semibold)
}

struct Island: View {
    @ObservedObject var sky: Sky
    @ObservedObject var agent: Agent

    private var scene: Scene { sky.scene }
    private var open: Bool { scene != .closed }
    private var controls: Bool { sky.expanded }
    private var chipsShown: Bool { sky.more || sky.drawer != nil }
    @FocusState private var typing: Bool
    private var dim: Color { sky.contrast ? .white.opacity(0.85) : .dim }

    private var width: CGFloat {
        let n = sky.notch
        if !open { return n.closed.width + (sky.nudged ? 14 : 0) }
        if chipsShown { return 440 }
        let narrow = scene == .standby || scene == .done
        return n.real ? n.gap + (narrow ? 196 : 216) : (narrow ? 250 : 380)
    }

    private var radius: CGFloat { !open ? 8 : sky.size.height < 44 ? 13 : 24 }

    var body: some View {
        ZStack(alignment: .top) {
            NotchShape(ear: open ? 7 : 0, radius: radius)
                .fill(.black)
                .overlay { if sky.contrast, open { NotchShape(ear: 7, radius: radius).stroke(.white.opacity(0.7), lineWidth: 1.5) } }
                .frame(width: sky.size.width, height: sky.size.height)
            content
                .frame(width: width)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { sky.measured($0) }
                .frame(width: sky.size.width, height: sky.size.height, alignment: .top)
                .clipShape(NotchShape(ear: 0, radius: radius))
            sill
        }
        .opacity(sky.tucked ? 0.3 : 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .animation(.easeOut(duration: 0.2), value: scene)
        .animation(.easeOut(duration: 0.2), value: controls)
        .animation(.easeOut(duration: 0.2), value: sky.tucked)
    }

    /// The opening the light comes through: a line along the lower edge.
    private var sill: some View {
        LinearGradient(colors: [.clear, tint, tint, .clear], startPoint: .leading, endPoint: .trailing)
            .frame(width: max(0, sky.size.width - 2 * radius - 8), height: 1.5)
            .opacity(open ? (scene == .paused ? 0.25 : 0.95) : 0)
            .frame(width: sky.size.width, height: sky.size.height, alignment: .bottom)
            .allowsHitTesting(false)
    }

    private var tint: Color {
        switch scene {
        case .thinking: Color(red: 0.80, green: 0.88, blue: 1)
        case .acting: Color(red: 1, green: 0.86, blue: 0.58)
        case .approval: Color(red: 1, green: 0.72, blue: 0.36)
        case .error: Color(red: 1, green: 0.48, blue: 0.40)
        case .paused: .white
        default: .day
        }
    }

    private var word: String {
        switch scene {
        case .closed: ""
        case .ready: agent.asleep ? "Asleep" : "Skylight"
        case .standby, .listening: agent.loading ? "Getting ready" : agent.ignored ? "Not for me" : "Listening"
        case .thinking: "Thinking"
        case .acting: "Acting"
        case .paused: "Paused"
        case .asking: "Question"
        case .approval: "Checking"
        case .done: "Done"
        case .error: agent.steps.isEmpty ? "Problem" : "Not finished"
        }
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        if !open {
            Color.clear.frame(height: sky.notch.closed.height + (sky.nudged ? 6 : 0))
        } else {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    Text(word).font(.label).foregroundStyle(tint)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Color.clear.frame(width: sky.notch.gap)
                    HStack(spacing: 6) {
                        if agent.running, !agent.steps.isEmpty { Text("Step \(agent.steps.count + 1)") }
                        if controls { mic }
                    }
                        .font(.label).monospacedDigit().foregroundStyle(dim)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .lineLimit(1)
                .padding(.horizontal, 18)
                .frame(height: sky.notch.bar)
                .padding(.bottom, (bare && sky.notch.real ? 5 : 0) + (sky.nudged ? 5 : 0))

                if let line {
                    Text(line.text).font(line.font).foregroundStyle(line.ink)
                        .lineLimit(scene == .error ? 5 : 3).truncationMode(scene == .listening || !agent.input.isEmpty ? .head : .tail)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 18).padding(.top, 4).padding(.bottom, 15)
                }
                if controls || scene == .asking || scene == .approval { field }
                if chipsShown { chips }
                if sky.drawer == .steps { steps }
                if sky.drawer == .settings { settings }
            }
        }
    }

    /// Only the row beside the notch. It reaches past the real notch, which would otherwise cover the lit edge.
    private var bare: Bool { line == nil && !controls && !chipsShown && scene != .asking && scene != .approval }

    /// One line under the notch saying what is going on.
    private var line: (text: String, font: Font, ink: Color)? {
        // Words being spoken now come first, whatever else is going on.
        if agent.running, !controls, scene != .asking, scene != .approval, !agent.input.isEmpty { return (agent.input, .voice, .white) }
        return sceneLine
    }

    private var sceneLine: (text: String, font: Font, ink: Color)? {
        switch scene {
        case .listening where !controls:
            agent.input.isEmpty ? ("Say a task", .voice, dim) : (agent.input, .voice, .white)
        case .thinking: (agent.status, .system(size: 15, design: .serif), dim)
        case .acting: (agent.caption, .system(size: 15, weight: .medium), .white)
        case .paused: ("You have control. I go on when you stop.", .system(size: 14), dim)
        case .error: (agent.status, .system(size: 13), .white.opacity(0.9))
        default: nil
        }
    }

    private var mic: some View {
        Button { agent.listening && !agent.asleep ? (agent.listening = false) : agent.wake() } label: {
            Image(systemName: agent.asleep ? "moon.fill" : agent.listening ? "mic.fill" : "mic.slash.fill")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(awake ? .black : .white.opacity(0.85))
                .frame(width: 30, height: 22)
                .background(awake ? Color.day : .white.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .frame(height: sky.notch.bar).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(micHelp)
        .accessibilityLabel(micHelp)
    }
    private var awake: Bool { agent.listening && !agent.asleep }
    private var micHelp: String { awake ? "Turn microphone off" : agent.asleep ? "Start listening. The microphone is on, waiting for “Hey Skylight”" : "Turn microphone on" }

    private var field: some View {
        HStack(spacing: 8) {
            TextField("", text: Binding(get: { agent.input }, set: { sky.edited($0) }),
                      prompt: Text(scene == .asking || scene == .approval ? (agent.listening ? "Say or type" : "Answer") : agent.running ? "Change direction" : agent.asleep ? "Say “Hey Skylight” or type" : "What should I do?").foregroundStyle(dim))
                .textFieldStyle(.plain).font(.system(size: 16, design: .serif)).foregroundStyle(.white)
                .focused($typing)
                .onSubmit { sky.submit() }
                .onExitCommand { sky.escape() }
                .onChange(of: sky.focused, initial: true) { _, key in typing = key }
                .padding(.horizontal, 12).frame(height: 36)
                .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            if !chipsShown { Button("More") { sky.more = true }.buttonStyle(Chip(on: false, height: 36)) }
            if agent.running {
                Button("Stop") { agent.stop("Stopped") }
                    .buttonStyle(Chip(on: true, fill: Color(red: 1, green: 0.42, blue: 0.36), height: 36))
                    .help("Esc twice also stops")
            }
        }
        .padding(.horizontal, 14).padding(.bottom, 12)
    }

    private var chips: some View {
        HStack(spacing: 6) {
            if !agent.steps.isEmpty || agent.running {
                Button("Steps") { sky.drawer = sky.drawer == .steps ? nil : .steps }.buttonStyle(Chip(on: sky.drawer == .steps))
            }
            Button("Settings") { sky.drawer = sky.drawer == .settings ? nil : .settings }.buttonStyle(Chip(on: sky.drawer == .settings))
            Spacer()
            Button("Less") { sky.more = false }.buttonStyle(Chip(on: false))
            Button("Quit") { NSApp.terminate(nil) }.buttonStyle(Chip(on: false))
        }
        .padding(.horizontal, 14).padding(.bottom, 14)
    }

    // MARK: Drawers

    private var steps: some View {
        VStack(alignment: .leading, spacing: 8) {
            rule
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 9) {
                        ForEach(agent.steps) { s in
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(s.action.caption).font(.system(size: 13)).foregroundStyle(.white).lineLimit(1)
                                    Spacer()
                                    Text(seconds(s.total)).font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
                                }
                                Text("capture \(ms(s.capture)) · wait \(ms(s.firstToken)) · reply \(ms(s.generate)) · act \(ms(s.act)) ms")
                                    .font(.system(size: 11)).foregroundStyle(dim)
                            }
                            .monospacedDigit().id(s.id)
                        }
                    }
                    .padding(.horizontal, 18)
                }
                .frame(height: min(CGFloat(max(agent.steps.count, 1)) * 41, 205))
                .onChange(of: agent.steps.count) { _, n in proxy.scrollTo(n) }
            }
            if let m = agent.median {
                Text("Median \(seconds(m)) + \(agent.settle) ms settle")
                    .font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundStyle(Color.day)
                    .padding(.horizontal, 18)
            } else {
                Text("No steps yet").font(.system(size: 12)).foregroundStyle(dim).padding(.horizontal, 18)
            }
        }
        .padding(.bottom, 16)
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 10) {
            rule
            pick("Width", [768, 1024, 1512], agent.width) { agent.width = $0 }
            pick("Thinking", ["auto", "off", "low", "high"], agent.effort) { agent.effort = $0 }
            pick("Settle", [0, 100, 250, 500, 1000], agent.settle) { agent.settle = $0 }
            if !agent.advisors.isEmpty {
                HStack(spacing: 4) {
                    Text("Ask").font(.system(size: 12)).foregroundStyle(dim).frame(width: 66, alignment: .leading)
                    ForEach(agent.advisors, id: \.self) { a in
                        Button(a.name) { agent.toggle(a) }.buttonStyle(Chip(on: agent.isOn(a))).help("“Ask \(a.name) how …” sends the question to \(a.name)")
                    }
                }
                .padding(.horizontal, 18)
            }
            HStack(spacing: 4) {
                Text("Look").font(.system(size: 12)).foregroundStyle(dim).frame(width: 66, alignment: .leading)
                Button("Scroll") { Gaze.shared.toggle(.scroll); agent.objectWillChange.send() }.buttonStyle(Chip(on: Gaze.shared.isOn(.scroll)))
                    .help("Look near the bottom to scroll on, near the top to go back. Uses the camera")
                Button("Eye contact") { Gaze.shared.toggle(.contact); agent.objectWillChange.send() }.buttonStyle(Chip(on: Gaze.shared.isOn(.contact)))
                    .help("Look at the notch while you talk, and it knows you mean Skylight. Uses the camera")
                Button("Nods") { Gaze.shared.toggle(.nod); agent.objectWillChange.send() }.buttonStyle(Chip(on: Gaze.shared.isOn(.nod)))
                    .help("Nod or shake your head to answer. Uses AirPods if you wear them, or else the camera, only while a question waits")
                if Gaze.shared.isSetUp { Button("Calibrate") { Gaze.shared.setUp() }.buttonStyle(Chip(on: false)).help("Look at the top, middle and bottom so it learns how you're sitting, then turns Scroll on. Or say “calibrate”") }
            }
            .padding(.horizontal, 18)
            if Gaze.shared.isOn(.scroll) { ScrollSliders(dim: dim) }
            HStack(spacing: 6) {
                Button("Speak") { agent.speak.toggle(); agent.objectWillChange.send() }.buttonStyle(Chip(on: agent.speak))
                Button("Dry run") { agent.dryRun.toggle(); agent.objectWillChange.send() }.buttonStyle(Chip(on: agent.dryRun))
                Button("Local AI") {
                    if case .failed = Engine.shared.state { Engine.shared.retry() } else { Engine.shared.turn(on: Engine.isOff) }
                    agent.objectWillChange.send()
                }
                .buttonStyle(Chip(on: !Engine.isOff)).help("Off, simple commands and scrolling with your eyes still work")
                Spacer()
                Text("Esc twice stops").font(.system(size: 12)).foregroundStyle(dim)
            }
            .padding(.horizontal, 14)
        }
        .padding(.bottom, 16)
        .onAppear { agent.findAdvisors() }
    }

    private func pick<T: Hashable>(_ name: String, _ options: [T], _ value: T, set: @escaping (T) -> Void) -> some View {
        HStack(spacing: 4) {
            Text(name).font(.system(size: 12)).foregroundStyle(dim).frame(width: 66, alignment: .leading)
            ForEach(options, id: \.self) { o in
                Button(String(describing: o)) { set(o); agent.objectWillChange.send() }.buttonStyle(Chip(on: o == value))
            }
        }
        .monospacedDigit()
        .padding(.horizontal, 18)
    }

    private var rule: some View { Rectangle().fill(.white.opacity(0.12)).frame(height: 1).padding(.horizontal, 18) }

    private func ms(_ s: Double) -> String { String(Int(s * 1000)) }
    private func seconds(_ s: Double) -> String { String(format: "%.2f s", s) }
}

/// Small word button. On is said with a filled shape, never a dot.
struct Chip: ButtonStyle {
    var on: Bool
    var fill = Color.white
    var height: CGFloat = 26

    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(on ? .black : .white.opacity(0.85))
            .padding(.horizontal, 11).frame(height: height)
            .background(on ? fill.opacity(0.94) : .white.opacity(0.11), in: RoundedRectangle(cornerRadius: height * 0.31, style: .continuous))
            .opacity(c.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

/// How scrolling with the eyes feels. Each takes effect while it's being dragged.
struct ScrollSliders: View {
    var dim: Color
    @AppStorage("eyeGrabs") private var grabs = false
    @AppStorage("eyeAmount") private var amount = Creep.Tune().amount
    @AppStorage("eyeGlide") private var glide = Creep.Tune().glide
    @AppStorage("eyeGrabArea") private var grabArea = Creep.Tune.grabArea
    @AppStorage("eyeSpeed") private var speed = Creep.Tune().speed
    @AppStorage("eyeArea") private var area = Creep.Tune().area
    @AppStorage("eyeWait") private var wait = Creep.Tune().wait

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                Text("Move").font(.system(size: 12)).foregroundStyle(dim).frame(width: 66, alignment: .leading)
                Button("Drift") { grabs = false }.buttonStyle(Chip(on: !grabs)).help("Keeps moving while you look low")
                Button("Grab") { grabs = true }.buttonStyle(Chip(on: grabs)).help("Holds still while you read, then moves up a little")
                Spacer()
            }
            if grabs {
                row("Amount", $amount, Creep.Tune.amounts, "\(Int((amount * 100).rounded()))%").help("How much of the page each grab moves")
                row("Glide", $glide, Creep.Tune.glides, String(format: "%.1f s", glide)).help("How long each grab takes. Longer is easier to follow")
            } else { row("Speed", $speed, Creep.Tune.speeds, "\(Int(speed))").help("The fastest the page ever moves") }
            row("Area", grabs ? $grabArea : $area, Creep.Tune.areas, "\(Int(((grabs ? grabArea : area) * 100).rounded()))%").help("How much of the page, from its bottom up, sets it off")
            row("Wait", $wait, Creep.Tune.waits, String(format: "%.1f s", wait)).help("How long you look there before it moves")
        }
        .padding(.horizontal, 18)
    }

    private func row(_ name: String, _ v: Binding<Double>, _ r: ClosedRange<Double>, _ shown: String) -> some View {
        HStack(spacing: 4) {
            Text(name).foregroundStyle(dim).frame(width: 66, alignment: .leading)
            Slider(value: v, in: r).controlSize(.small).tint(.white).accessibilityLabel(name)
            Text(shown).monospacedDigit().foregroundStyle(dim).frame(width: 44, alignment: .trailing)
        }
        .font(.system(size: 12))
    }
}
