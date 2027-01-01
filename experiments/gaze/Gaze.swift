import SwiftUI

/// Can a webcam tell that you're reading near the bottom, with no calibration? The measuring is Skylight's own, in Eyes.swift.
@MainActor final class Lab: ObservableObject {
    enum Page { case start, look, read, nod }
    enum Ask: String, Codable, CaseIterable { case nod = "Nod yes", shake = "Shake no", music = "Bob your head to music", keys = "Look at your keyboard, then back" }
    struct Move: Codable { var ask: Ask, air: Bool, t: Double, pitch: Double, yaw: Double }
    enum Spot: String, Codable, CaseIterable { case top, middle, bottom, camera, away }
    struct Row: Codable { var spot: Spot, eyes: Eyes?, down: Double, face: Bool? = nil }

    @Published var page = Page.start
    @Published var spot = Spot.middle
    @Published var problem: String?
    @Published var result = ""
    @Published var offset = 0.0
    @Published var face = false
    @Published var speed = 0.0
    @Published var paused = false
    @Published var ask = Ask.nod
    @Published var heard = ""
    @Published var sees = ""
    struct Look: Codable { var t: Double, eyes: Eyes?, face: Bool, down: Double, speed: Double, offset: Double, wide: Double, tall: Double }
    private var looks: [Look] = []
    private var moves: [Move] = [], byAir = NodSpotter(), bySight = NodSpotter(least: 0.13), signs: [(turn: Int, air: Bool, sign: NodSpotter.Sign)] = [], turn = -1
    private let motion = HeadMotion()
    @Published var ease = 0.5
    private var guess = Guess(), rows: [Row] = [], since = Date(), creep = Creep()
    private let camera = EyeCamera()
    private var on = false

    func begin(_ p: Page) {
        Task {
            if !on {
                camera.seen = { [weak self] in self?.see($0) }
                if let why = await camera.start() { problem = why; return }
                on = true
            }
            if p == .read { (looks, offset) = ([], 0) }
            page = p
            if p == .look { await look() }
            if p == .nod { await nod() }
        }
    }

    private func see(_ s: EyeCamera.Sight) {
        var e: Eyes?, hidden: Eyes?, any = true
        switch s { case .eyes(let x): e = x; case .hidden(let x): guess.add(x); hidden = x; case .nobody: any = false }
        face = e != nil
        if let e { guess.add(e); if page == .nod, let up = e.noseY, let side = e.noseX { moved(up, side, e.t, air: false) } }
        if page == .look, Date().timeIntervalSince(since) > 0.8 { rows.append(Row(spot: spot, eyes: e, down: guess.down, face: any)) }  // Eyes need a moment to get there
        if page == .read {
            offset = max(0, offset + creep.step(down: (e ?? hidden).flatMap { !paused && Guess.facing($0) ? guess.down : nil }, tune: Creep.Tune(area: 0.15 + 0.3 * ease), at: Date().timeIntervalSince1970))
            speed = creep.speed
            let v = camera.view, now = Date().timeIntervalSince1970
            sees = "\(Int(v.width))x\(Int(v.height))  " + (!any ? "No face" : e == nil ? "Face, but no eyes" : !Guess.facing(e!) ? "Looking away" : String(format: "Eyes %.2f, scrolls past %.2f", guess.down, Creep.Tune(area: 0.15 + 0.3 * ease).line))
            looks.append(Look(t: now, eyes: e, face: any, down: guess.down, speed: speed, offset: offset, wide: v.width, tall: v.height))
            if looks.count % 75 == 0 { save(looks, "read", at: looks[0].t) }  // Every five seconds, into the same file
        }
    }

    private func moved(_ pitch: Double, _ yaw: Double, _ t: Double, air: Bool) {
        guard page == .nod, turn >= 0 else { return }
        moves.append(Move(ask: ask, air: air, t: t, pitch: pitch, yaw: yaw))
        guard let s = air ? byAir.add(pitch: pitch, yaw: yaw, at: t) : bySight.add(pitch: pitch, yaw: yaw, at: t) else { return }
        signs.append((turn, air, s))
        heard = s == .yes ? "Yes" : "No"
    }

    private func nod() async {
        (moves, signs, byAir, bySight, turn) = ([], [], NodSpotter(), NodSpotter(least: 0.13), -1)
        motion.start { [weak self] in self?.moved($0, $1, $2, air: true) }
        let order: [Ask] = [.nod, .shake, .nod, .keys, .shake, .music, .nod, .shake, .keys, .nod, .shake, .music]
        for (i, a) in order.enumerated() {
            (ask, heard, turn) = (a, "", i)
            try? await Task.sleep(for: .seconds(4))
        }
        turn = -1
        motion.stop()
        func line(_ name: String, _ air: Bool) -> String {
            guard moves.contains(where: { $0.air == air }) else { return "\(name): nothing received" }
            func got(_ i: Int) -> [NodSpotter.Sign] { signs.filter { $0.turn == i && $0.air == air }.map(\.sign) }
            func hits(_ a: Ask, _ s: NodSpotter.Sign) -> Int { order.indices.filter { order[$0] == a && got($0) == [s] }.count }
            let wrong = order.indices.filter { [.music, .keys].contains(order[$0]) && !got($0).isEmpty }.count
            return "\(name): \(hits(.nod, .yes)) of 4 nods, \(hits(.shake, .no)) of 4 shakes, \(wrong) of 4 false alarms"
        }
        result = [line("AirPods", true), line("Webcam", false)].joined(separator: "\n")
        save(moves, "nod")
        page = .start
    }

    private func save<T: Encodable>(_ v: T, _ name: String, at: Double = Date().timeIntervalSince1970) {
        let dir = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("gaze")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? JSONEncoder().encode(v).write(to: dir.appendingPathComponent("\(name)-\(Int(at)).json"))
    }

    private func look() async {
        (rows, guess) = ([], Guess())
        var order: [Spot] = []
        for _ in 0..<4 { var r = Spot.allCases.shuffled(); if r.first == order.last { r.swapAt(0, 1) }; order += r }
        for s in order {
            (spot, since) = (s, Date())
            try? await Task.sleep(for: .seconds(2.4))
        }
        result = Self.score(rows)
        save(rows, "look")
        page = .start
    }

    /// How often a random bottom moment reads lower than a random other one. 50% is a coin toss.
    static func score(_ rows: [Row]) -> String {
        func beats(_ a: [Double], _ b: [Double]) -> Int? {
            guard a.count > 5, b.count > 5 else { return nil }
            let n = a.reduce(0.0) { s, x in s + b.reduce(0.0) { $0 + (x > $1 ? 1 : x == $1 ? 0.5 : 0) } }
            return Int((n / Double(a.count * b.count) * 100).rounded())
        }
        func down(_ s: Spot) -> [Double] { rows.filter { $0.spot == s && $0.eyes != nil }.map(\.down) }
        func say(_ name: String, _ n: Int?) -> String { "\(name): \(n.map { "\($0)%" } ?? "not enough data")" }
        func share(_ s: Spot, _ ok: (Row) -> Bool) -> Int { let r = rows.filter { $0.spot == s }; return r.isEmpty ? 0 : r.filter(ok).count * 100 / r.count }
        return [say("Bottom told from middle", beats(down(.bottom), down(.middle))), say("Middle told from top", beats(down(.middle), down(.top))),
                "Eyes seen at the top \(share(.top) { $0.eyes != nil })%, middle \(share(.middle) { $0.eyes != nil })%, bottom \(share(.bottom) { $0.eyes != nil })%",
                "Facing the screen: \(share(.camera) { $0.eyes.map(Guess.facing) ?? false })% at the camera, \(share(.away) { $0.eyes.map(Guess.facing) ?? false })% looking away",
                "50% is a coin toss. Above 90% should feel right."].joined(separator: "\n")
    }
}

struct Screen: View {
    @ObservedObject var lab: Lab
    static let story = [
        "Keep reading at your normal pace. When your eyes settle near the bottom of the window, the page should start to creep upward. Look near the top for a moment and it should come back.",
        "The harbor at Wendle has two clocks, and they have never agreed. The one on the customs house runs four minutes fast, because a keeper long ago was tired of watching people miss the ferry.",
        "The other hangs above the bakery. It is slow, though nobody can say by how much, since the only thing anyone checks it against is the customs house.",
        "Visitors find this maddening. They stand in the square with their phones held up, looking from one face to the other, as if the truth might be somewhere in between.",
        "People who live there simply learned which clock to use for what. Boats go by the fast one. Bread goes by the slow one. Weddings start when the bride's mother says so.",
        "One spring a repairman came from the city with a van full of tools. He had been hired by letter, and the letter had not been signed.",
        "He fixed the customs house clock in an afternoon. By the end of the week eleven people had missed the ferry, including the repairman.",
        "While he waited for the next one he sat outside the bakery and ate a roll that was, by the clock above him, not yet baked.",
        "It was a very good roll. He bought another, and asked the baker whether she would like her clock put right as well.",
        "She thought about it for some time. Then she asked him what he imagined would happen to the bread.",
        "He left on the evening boat. Before he went he climbed the customs house stairs once more, alone, and nobody asked what he did up there.",
        "The next morning the clock was four minutes fast again, and everyone was on time."]

    var body: some View {
        ZStack {
            Color(nsColor: .textBackgroundColor).ignoresSafeArea()
            switch lab.page {
            case .start: start
            case .look: look
            case .read: read
            case .nod: nod
            }
        }
    }

    private var start: some View {
        VStack(spacing: 18) {
            Text("Can the webcam follow your reading?").font(.system(size: 30, weight: .semibold))
            Text("Nothing is recorded. Each picture is measured and thrown away; only the numbers are saved.").foregroundStyle(.secondary)
            if let p = lab.problem { Text(p).foregroundStyle(.red) }
            if !lab.result.isEmpty { Text(lab.result).font(.system(size: 18)).multilineTextAlignment(.center).lineSpacing(5).padding(.vertical, 8) }
            HStack {
                Button("Score it, 48 seconds") { lab.begin(.look) }
                Button("Nods, 48 seconds") { lab.begin(.nod) }
                Button("Read a page") { lab.begin(.read) }
            }.controlSize(.large)
        }.padding(40)
    }

    private var nod: some View {
        VStack(spacing: 16) {
            Text(lab.ask.rawValue).font(.system(size: 34, weight: .semibold))
            Text(lab.heard.isEmpty ? " " : "Took that as \(lab.heard)").font(.system(size: 20)).foregroundStyle(.secondary)
        }
    }
    private var look: some View {
        VStack {
            if lab.spot == .top || lab.spot == .camera { word } ; Spacer()
            if lab.spot == .middle || lab.spot == .away { word; Spacer() }
            if lab.spot == .bottom { word }
        }.padding(24)
    }
    private var word: some View {
        Text(lab.spot == .camera ? "Look into the camera" : lab.spot == .away ? "Look away, at the wall beside the screen" : "Read this line")
            .font(.system(size: 26, weight: .semibold))
    }

    private var read: some View {
        GeometryReader { g in
            VStack(alignment: .leading, spacing: 26) {
                ForEach(0..<36, id: \.self) { Text(Self.story[$0 % Self.story.count]).font(.system(size: 21, design: .serif)).lineSpacing(7) }
            }
            .frame(width: min(680, g.size.width - 80), alignment: .leading).fixedSize(horizontal: false, vertical: true)
            .padding(.top, 70)
            .offset(y: -lab.offset)
            .frame(width: g.size.width, height: g.size.height, alignment: .top).clipped()
        }
        .overlay(alignment: .top) {
            HStack(spacing: 14) {
                Button("Back") { lab.page = .start }
                Button(lab.paused ? "Resume" : "Pause") { lab.paused.toggle() }.keyboardShortcut(.space, modifiers: [])
                Button("To the top") { lab.offset = 0 }
                Text("Later"); Slider(value: $lab.ease, in: 0...1).frame(width: 150); Text("Sooner")
                Text(lab.speed > 5 ? "Down" : lab.speed < -5 ? "Back up" : "Waiting").frame(width: 60, alignment: .leading)
                Text(lab.sees).monospacedDigit().frame(width: 260, alignment: .leading).foregroundStyle(.secondary)
            }.padding(10).frame(maxWidth: .infinity).background(.bar)
        }
    }
}

@main struct Main {
    @MainActor static func main() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--replay") { return replay(args[i + 1]) }
        if args.contains("--check") { return check() }
        let app = NSApplication.shared, lab = Lab(), d = Done()
        app.setActivationPolicy(.regular)
        app.delegate = d
        let w = NSWindow(contentRect: NSScreen.main?.visibleFrame ?? .zero, styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        w.title = "Gaze Test"
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: Screen(lab: lab))
        w.makeKeyAndOrderFront(nil)
        app.activate(ignoringOtherApps: true)
        withExtendedLifetime(d) { app.run() }
    }

    /// A saved run through today's guess: how low it reads in each place, and how often it would scroll.
    @MainActor static func replay(_ file: String) {
        guard let d = FileManager.default.contents(atPath: file), let rows = try? JSONDecoder().decode([Lab.Row].self, from: d) else { return print("can't read it") }
        var g = Guess(), out: [Lab.Row] = []
        for r in rows { if let e = r.eyes { g.add(e) }; out.append(.init(spot: r.spot, eyes: r.eyes, down: g.down, face: r.face)) }
        for s in Lab.Spot.allCases {
            let v = out.filter { $0.spot == s && $0.eyes != nil }.map(\.down).sorted()
            guard !v.isEmpty else { continue }
            func share(_ f: (Double) -> Bool) -> Int { v.filter(f).count * 100 / v.count }
            print(s.rawValue, "n \(v.count)", String(format: "low %.2f middle %.2f high %.2f", v[v.count / 10], v[v.count / 2], v[v.count * 9 / 10]), "would go down \(share { $0 > 0.65 })% back \(share { $0 < -0.75 })%")
        }
        print(Lab.score(out))
    }

    /// Made-up eyes: does the guess rise when they go down, and ignore blinks and a slow drift?
    @MainActor static func check() {
        var g = Guess(), rows: [Lab.Row] = [], t = 0.0
        for i in 0..<60 {
            let s: Lab.Spot = [.middle, .bottom, .top, .middle, .bottom][i % 5]
            for f in 0..<72 {
                t += 1 / 30
                let low = s == .bottom ? 1.0 : s == .top ? -0.6 : 0, noise = Double.random(in: -0.02...0.02)
                g.add(Eyes(t: t, open: f == 50 ? 0.05 : 0.25 - 0.045 * low + noise + t * 0.0001, pupilY: 0.06 - 0.02 * low + noise / 4, pupilX: 0.49, faceY: 0.5))
                if f > 24 { rows.append(.init(spot: s, eyes: Eyes(pupilX: 0.49), down: g.down)) }
            }
        }
        print(Lab.score(rows))
        let lab = Lab(); lab.result = Lab.score(rows)
        for (n, p) in [("start", Lab.Page.start), ("look", .look), ("read", .read), ("nod", .nod)] {
            lab.page = p
            let v = NSHostingView(rootView: Screen(lab: lab)); v.frame = NSRect(x: 0, y: 0, width: 1100, height: 700); v.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            if let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: CommandLine.arguments.last! + "/\(n).png")) }
        }
    }
}
final class Done: NSObject, NSApplicationDelegate { func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true } }
