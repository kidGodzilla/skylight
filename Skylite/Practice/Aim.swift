import AppKit

/// How often it hits something it can only see: `--practice aim`. Every icon and close button in the pretend windows, from the picture alone.
extension Practice {
    static func aiming() async {
        var model = Model()
        model.effort = "off"
        var first = 0, again = 0, close = 0, n = 0, times: [Double] = []
        for front in ["Mail", "Safari", "Notes", "Xcode"] {
            let sim = Sim(front: front)
            guard let w = sim.visible.first, let shot = try? await sim.capture(width: 768) else { continue }
            for e in w.els() where [.icon, .link].contains(e.kind) || (e.kind == .row && e.frame.height < 32) {
                let box = e.frame.offsetBy(dx: w.frame.minX, dy: w.frame.minY).insetBy(dx: -1, dy: -1)
                func hit(_ p: (Int, Int)?) -> Bool { p.map { box.contains(CGPoint(x: Double($0.0) / 1000 * sim.size.width, y: Double($0.1) / 1000 * sim.size.height)) } ?? false }
                let what = "\(e.label)\(e.kind == .icon ? " button" : "")"
                guard let a = try? await model.aim(at: what, near: nil, window: w.name, jpeg: shot.jpeg) else { continue }
                let b = try? await model.aim(at: what, near: a, window: w.name, jpeg: shot.jpeg), t = Date()
                let c = try? await model.aim(at: what, near: a, window: w.name, jpeg: shot.jpeg) { shot.closer($0, $1) }
                times.append(Date().timeIntervalSince(t)); n += 1
                first += hit(a) ? 1 : 0; again += hit(b) ? 1 : 0; close += hit(c) ? 1 : 0
                if !hit(c) || !hit(b) { print("\(hit(b) ? "hit " : "miss") same picture  \(hit(c) ? "hit " : "miss") closer  \(front): \(what)") }
            }
        }
        times.sort()
        print("AIM first \(first)/\(n)  second look, same picture \(again)/\(n)  second look, closer \(close)/\(n)  closer look median \(String(format: "%.2f", times.isEmpty ? 0 : times[times.count / 2]))s")
    }
}
