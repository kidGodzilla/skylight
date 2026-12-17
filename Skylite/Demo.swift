import AppKit
import SwiftUI

/// `--demo` walks through every state with made-up data: no model, mic, permissions, monitors or downloads.
/// `--demo <beat>` holds one. `--snapshot <folder>` writes each as a PNG over a dark and a light desktop.
@MainActor final class Demo {
    enum Beat: String, CaseIterable {
        case closed, nudge, ready, standby, listening, thinking, acting, typing, paused, asking, approval, done, label, beside, list, draw, error
    }

    private let agent: Agent
    private let sky: Sky
    private var voice: Timer?
    private var size: CGSize { sky.notch.screen.size }
    private var window: CGRect {
        CGRect(x: size.width * 0.17, y: size.height * 0.2, width: size.width * 0.46, height: size.height * 0.6)
    }

    init(agent: Agent, sky: Sky) { (self.agent, self.sky) = (agent, sky) }

    /// Demo settings live in their own domain and are thrown away.
    static func forgetSettings() { UserDefaults.standard.removePersistentDomain(forName: "local.skylite.demo") }

    func play(only beat: Beat?) {
        Task {
            if let beat { return set(beat) }
            while true {
                for (b, seconds) in [(Beat.closed, 2.0), (.nudge, 0.5), (.ready, 3.6), (.closed, 1.2), (.standby, 2), (.listening, 4.2), (.thinking, 2.6), (.acting, 1.8), (.thinking, 1.6),
                                     (.typing, 1.8), (.paused, 3.2), (.thinking, 1.8), (.asking, 4.5), (.thinking, 1.4), (.approval, 5),
                                     (.acting, 1.4), (.done, 5.5), (.label, 5), (.beside, 6), (.list, 6.5), (.error, 4)] {
                    set(b)
                    try? await Task.sleep(for: .seconds(seconds))
                }
            }
        }
    }

    private static let task = "Reply to Alex that Thursday works"
    private static let spoken = task.split(separator: " ").map(String.init)

    func set(_ beat: Beat) {
        voice?.invalidate()
        let wasRunning = agent.running
        agent.demoLevel = 0
        agent.input = ""
        agent.listening = ![.closed, .nudge, .ready, .error].contains(beat)
        agent.running = [.thinking, .acting, .typing, .paused, .asking, .approval].contains(beat)
        if !agent.running || !wasRunning { agent.aim = nil }
        if beat != .asking { agent.clearNotes() }
        agent.status = Self.task
        if agent.running, agent.steps.isEmpty || !wasRunning { agent.steps = [] }

        let send = Action(left: "send it", action: .click, target: "Send", risky: true, x: 590, y: 742)
        switch beat {
        case .closed, .nudge, .standby:
            agent.phase = .idle
            agent.steps = Self.steps
        case .ready:
            agent.phase = .idle
            agent.steps = Self.steps
            speak(typed: true)
        case .listening:
            agent.phase = .idle
            speak()
        case .thinking:
            agent.phase = .thinking
        case .acting:
            agent.caption = "Click Reply"
            agent.aim = CGPoint(x: size.width * 0.30, y: size.height * 0.34)
            agent.phase = .acting
            agent.steps = Array(Self.steps.prefix(1))
        case .typing:
            agent.caption = "Type “Thursday works for me.”"
            agent.aim = CGPoint(x: size.width * 0.36, y: size.height * 0.52)
            agent.phase = .acting
            agent.steps = Array(Self.steps.prefix(2))
        case .paused:
            (agent.phase, agent.aim) = (.paused, nil)
            agent.status = "You have control. I'll continue when you pause."
        case .asking:
            agent.phase = .asking
            if agent.notes.isEmpty { agent.show(Note("Morning or afternoon on Thursday?", lasting: true)) }
        case .approval:
            agent.caption = send.caption
            agent.aim = CGPoint(x: size.width * 0.59, y: size.height * 0.742)
            agent.phase = .approval
            agent.show(Note("Send this to Alex?", lasting: true))
            agent.steps = Array(Self.steps.prefix(3))
        case .done:
            agent.steps = Self.steps
            agent.status = "Sent. Alex has your reply."
            agent.phase = .done
            agent.show(Note(agent.status))
        case .label:
            agent.phase = .idle
            agent.show(Note("Reviewing the latest designs with Alex.", at: .point(CGPoint(x: size.width * 0.33, y: size.height * 0.45))))
        case .beside:
            agent.phase = .idle
            agent.show(Note("Alex wants the designs by Thursday.", at: .beside(window)))
            agent.show(Note("Two invoices are overdue. The larger is $1,240.", at: .beside(window)))
        case .list:
            agent.phase = .idle
            agent.show(Note(["400 g spaghetti", "4 egg yolks", "150 g guanciale", "60 g pecorino", "Black pepper"], title: "Ingredients",
                            at: .point(CGPoint(x: size.width * 0.70, y: size.height * 0.42))))
        case .draw:
            agent.phase = .idle
            let all = [Control(role: "button", label: "Reply", frame: CGRect(x: size.width * 0.10, y: size.height * 0.30, width: 84, height: 30)),
                       Control(role: "text", label: "Thursday at 3:30", frame: CGRect(x: size.width * 0.22, y: size.height * 0.50, width: 190, height: 22))]
            let marks = [Mark(shape: .circle, id: 1, label: "1. Open the reply"), Mark(shape: .underline, id: 2, color: .red),
                         Mark(shape: .arrow, x: 720, y: 560, x2: 780, y2: 600, label: "2. Then send it here", color: .blue), Mark(shape: .box, x: 690, y: 720, x2: 900, y2: 820, label: "Draft", color: .green)]
            agent.draw(marks.compactMap { Ink($0, controls: all, screen: CGRect(origin: .zero, size: size)) })
        case .error:
            agent.status = "Server returned 503: the model is still loading."
            agent.phase = .error
        }
        sky.demoNudge(beat == .nudge)
        sky.demoHover(beat == .ready)
    }

    /// Words arrive as they would from the recognizer, with a voice-like level.
    private func speak(typed: Bool = false) {
        let start = Date()
        voice = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let t = Date().timeIntervalSince(start)
                let talking = t > 0.5 && t < 3.1
                self.agent.demoLevel = talking && !typed ? Float(0.35 + 0.3 * sin(t * 9) + 0.25 * sin(t * 23 + 1)).magnitude : 0
                let n = min(Self.spoken.count, max(0, Int((t - 0.6) / 0.38)))
                let text = Self.spoken.prefix(n).joined(separator: " ")
                if text != self.agent.input { self.agent.input = text }
            }
        }
    }

    private static let steps: [Step] = [
        Step(id: 1, action: Action(left: "open the reply", action: .click, target: "Reply", risky: false, x: 300, y: 340),
             capture: 0.062, firstToken: 0.71, generate: 0.34, act: 0.031),
        Step(id: 2, action: Action(left: "write the reply", action: .type, target: "message", risky: false, text: "Thursday works for me."),
             capture: 0.058, firstToken: 0.66, generate: 0.41, act: 0.112),
        Step(id: 3, action: Action(left: "send it", action: .click, target: "Send", risky: true, x: 590, y: 742),
             capture: 0.060, firstToken: 0.69, generate: 0.30, act: 0.029),
        Step(id: 4, action: Action(left: "nothing", action: .done, target: "", risky: false, say: "Sent. Alex has your reply."),
             capture: 0.057, firstToken: 0.64, generate: 0.22),
    ]

    // MARK: Snapshots

    func snapshots(to dir: URL) {
        Task {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var beats: [(String, Beat, Drawer?)] = Beat.allCases.map { ($0.rawValue, $0, nil) }
            beats += [("steps", .ready, .steps), ("settings", .ready, .settings)]
            for (name, beat, drawer) in beats {
                set(beat)
                if beat == .listening || beat == .ready { agent.input = beat == .ready && drawer != nil ? "" : Self.task; agent.demoLevel = beat == .ready ? 0 : 0.6; voice?.invalidate() }
                if drawer != nil { sky.more = true }
                sky.drawer = drawer
                try? await Task.sleep(for: .seconds(1.0))
                sky.light.settle()
                for dark in [true, false] {
                    guard let image = compose(dark: dark) else { continue }
                    let rep = NSBitmapImageRep(cgImage: image)
                    try? rep.representation(using: .png, properties: [:])?
                        .write(to: dir.appendingPathComponent("\(name)-\(dark ? "dark" : "light").png"))
                }
            }
            NSApp.terminate(nil)
        }
    }

    /// What the screen would show: a made-up desktop, then the light, the words and the island, as the window server stacks them.
    private func compose(dark: Bool) -> CGImage? {
        let s: CGFloat = 2, w = size.width, h = size.height
        guard let g = CGContext(data: nil, width: Int(w * s), height: Int(h * s), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        g.scaleBy(x: s, y: s)
        func rect(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: h - r.maxY, width: r.width, height: r.height) }  // Top-left in, bottom-left out
        func fill(_ r: CGRect, _ white: CGFloat, _ alpha: CGFloat = 1, radius: CGFloat = 0) {
            g.setFillColor(CGColor(gray: white, alpha: alpha))
            g.addPath(CGPath(roundedRect: rect(r), cornerWidth: radius, cornerHeight: radius, transform: nil))
            g.fillPath()
        }

        let colors = dark ? [CGColor(red: 0.05, green: 0.07, blue: 0.16, alpha: 1), CGColor(red: 0.22, green: 0.10, blue: 0.26, alpha: 1)]
                          : [CGColor(red: 0.80, green: 0.88, blue: 0.96, alpha: 1), CGColor(red: 0.97, green: 0.93, blue: 0.88, alpha: 1)]
        let wall = CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: nil)!
        g.drawLinearGradient(wall, start: CGPoint(x: 0, y: h), end: CGPoint(x: w, y: 0), options: [])
        fill(CGRect(x: 0, y: 0, width: w, height: sky.notch.bar), dark ? 0 : 1, 0.35)
        let win = window
        fill(win, dark ? 0.13 : 1, 1, radius: 12)
        fill(CGRect(x: win.minX, y: win.minY, width: win.width, height: 44), dark ? 0.18 : 0.94, 1, radius: 12)
        for i in 0..<14 {
            let y = win.minY + 76 + CGFloat(i) * 34
            guard y < win.maxY - 30 else { break }
            fill(CGRect(x: win.minX + 28, y: y, width: win.width * (i % 3 == 2 ? 0.45 : 0.82), height: 9), dark ? 0.55 : 0.25, 1, radius: 4)
        }
        let side = CGRect(x: w * 0.68, y: h * 0.52, width: w * 0.27, height: h * 0.36)
        fill(side, dark ? 0.95 : 0.16, 1, radius: 12)

        if sky.sheet.isVisible {
            if let light = sky.light.image() {
                g.interpolationQuality = .high
                g.draw(light, in: CGRect(x: 0, y: 0, width: w, height: h))
            }
            draw(sky.notesHost, at: CGRect(x: 0, y: 0, width: w, height: h), in: g)
        }
        if sky.notch.real {
            let n = sky.notch
            fill(CGRect(x: n.midX - n.gap / 2, y: -10, width: n.gap, height: n.bar + 10), 0, 1, radius: 9)
        }
        if let v = sky.panel.contentView { draw(v, at: sky.panel.frame, in: g) }
        return g.makeImage()
    }

    private func draw(_ v: NSView, at frame: CGRect, in g: CGContext) {
        guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        if let i = rep.cgImage { g.draw(i, in: frame) }
    }
}
