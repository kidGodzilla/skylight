import CoreMotion
import Foundation

/// A nod or a shake: a few quick swings one way and back, with the head still before and after. Bobbing along to music never holds still, so it doesn't count.
struct NodSpotter {
    enum Sign: String { case yes, no }
    private var recent: [(t: Double, pitch: Double, yaw: Double)] = []
    var least = 0.10  // Radians from end to end, about six degrees

    mutating func add(pitch: Double, yaw: Double, at t: Double) -> Sign? {
        if let l = recent.last, t - l.t > 0.6 { recent = [] }  // A gap says nothing about what happened in it
        var y = yaw
        if let l = recent.last { while y - l.yaw > .pi { y -= 2 * .pi }; while y - l.yaw < -.pi { y += 2 * .pi } }
        recent.append((t, pitch, y))
        recent.removeAll { t - $0.t > 3.5 }
        guard still(from: t - 0.35, to: t) else { return nil }
        // Back to when it was last still for half a second
        var start = t - 0.35
        guard !still(from: start - 0.15, to: start + 0.05) else { return nil }
        while start - 0.5 > recent[0].t, !still(from: start - 0.5, to: start) { start -= 0.05 }
        guard start - 0.5 > recent[0].t else { return nil }
        let part = recent.filter { $0.t >= start - 0.05 }, long = t - 0.35 - start
        recent.removeAll { $0.t < t - 0.5 }  // Judged once
        guard (0.2...1.9).contains(long) else { return nil }
        let p = Self.swings(part.map(\.pitch), least: least * 0.55), w = Self.swings(part.map(\.yaw), least: least * 0.55)
        if p.count >= 3, p.range >= least, w.range < p.range * 0.6 { return .yes }
        if w.count >= 3, w.range >= least * 1.3, p.range < w.range * 0.6 { return .no }
        return nil
    }

    private func still(from a: Double, to b: Double) -> Bool {
        let part = recent.filter { $0.t >= a && $0.t <= b }
        guard part.count >= 3 else { return false }
        func range(_ v: [Double]) -> Double { v.max()! - v.min()! }
        return range(part.map(\.pitch)) < least * 0.45 && range(part.map(\.yaw)) < least * 0.45
    }

    /// Turns back and forth of at least this size, so trembling doesn't count.
    static func swings(_ v: [Double], least: Double) -> (count: Int, range: Double) {
        guard var low = v.first else { return (0, 0) }
        var high = low, way = 0, count = 0
        for x in v {
            if way >= 0 { if x > high { high = x }; if way == 0, x < low { low = x } } else if x < low { low = x }
            if way == 0 { if x - low >= least { (way, count, high) = (1, 1, x) } else if high - x >= least { (way, count, low) = (-1, 1, x) } }
            else if way > 0, high - x >= least { (way, low) = (-1, x); count += 1 }
            else if way < 0, x - low >= least { (way, high) = (1, x); count += 1 }
        }
        return (count, v.max()! - v.min()!)
    }

    /// Only a question that yes or no would answer. “Which one?” and “this or that?” aren't.
    static func answers(_ question: String) -> Bool {
        let q = question.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " \n\"”"))
        guard q.hasSuffix("?") else { return false }
        let last = q.dropLast().split(whereSeparator: { ".!?\n".contains($0) }).last.map(String.init) ?? "", words = last.split { !$0.isLetter && $0 != "'" }.map(String.init)
        return !words.isEmpty && Set(["which", "what", "who", "whose", "whom", "where", "when", "how", "why", "or"]).isDisjoint(with: words)
    }
}

/// How the head moves, from AirPods in the ears. No camera, and nothing to calibrate.
final class HeadMotion: @unchecked Sendable {
    private var manager: CMHeadphoneMotionManager?  // Only once wanted: merely having one asks for permission
    private let queue = OperationQueue()
    func start(_ moved: @escaping @MainActor (_ pitch: Double, _ yaw: Double, _ at: Double) -> Void) {
        let manager = manager ?? CMHeadphoneMotionManager()
        self.manager = manager
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive, ![.denied, .restricted].contains(CMHeadphoneMotionManager.authorizationStatus()) else { return }
        manager.startDeviceMotionUpdates(to: queue) { m, _ in
            guard let m else { return }
            let (p, y, t) = (m.attitude.pitch, m.attitude.yaw, m.timestamp)
            Task { @MainActor in moved(p, y, t) }
        }
    }
    func stop() { manager?.stopDeviceMotionUpdates() }
}
