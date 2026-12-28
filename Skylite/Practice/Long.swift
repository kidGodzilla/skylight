import AppKit

/// Shows one word at a time, and names nothing to accessibility, like most games.
final class Flipper: SimApp {
    private static let words = ["river", "candle", "marble", "saddle", "window", "pepper", "basket", "ladder", "pillow", "copper", "button", "garden"]
    let hides: Int
    private(set) var at = 1, kept: String?
    init(hides: Int) { self.hides = hides; super.init("Flipper", CGRect(x: 300, y: 120, width: 720, height: 560)) }
    var word: String { at == hides ? "harbor" : Self.words[(at * 7 + at / 12) % 12] }
    override func els() -> [El] {
        var e = [El(id: "word", kind: .text, label: word, frame: CGRect(x: 290, y: 200, width: 300, height: 60)), El(id: "at", kind: .text, label: "Card \(at)", frame: CGRect(x: 290, y: 120, width: 200, height: 30)),
                 El(id: "next", kind: .button, label: "Next", frame: CGRect(x: 180, y: 400, width: 140, height: 44)), El(id: "keep", kind: .button, label: "Keep", frame: CGRect(x: 400, y: 400, width: 140, height: 44))]
        if let kept { e.append(El(id: "kept", kind: .text, label: "Kept: \(kept)", frame: CGRect(x: 290, y: 320, width: 300, height: 30))) }
        for i in e.indices { e[i].named = false }
        return e
    }
    override func click(_ id: String, count: Int, right: Bool) { if id == "next" { at += count } else if id == "keep" { kept = word } }
}

/// 2048 on a small board, so that a game ends within a hundred moves or so. The same moves always bring the same tiles.
final class Tiles: SimApp {
    private(set) var grid = [0, 2, 0, 0, 0, 0, 0, 2, 0], score = 0, moves = 0
    init() { super.init("2048", CGRect(x: 360, y: 100, width: 480, height: 600)) }
    private static let ways = ["left": (0, 3, 1), "right": (2, 3, -1), "up": (0, 1, 3), "down": (6, 1, -3)]  // First cell, next line, next cell
    private func slid(_ way: String) -> (grid: [Int], gain: Int)? {
        guard let (first, line, cell) = Self.ways[way] else { return nil }
        var g = grid, gain = 0
        for l in 0..<3 {
            let at = (0..<3).map { first + l * line + $0 * cell }
            var out: [Int] = [], fresh = false
            for v in at.map({ grid[$0] }) where v > 0 { if fresh, out.last == v { out[out.count - 1] = v * 2; gain += v * 2; fresh = false } else { out.append(v); fresh = true } }
            for (i, a) in at.enumerated() { g[a] = i < out.count ? out[i] : 0 }
        }
        return g == grid ? nil : (g, gain)
    }
    var over: Bool { Self.ways.keys.allSatisfy { slid($0) == nil } }
    override func key(_ k: String) {
        guard let (g, gain) = slid(k) else { return }
        (grid, score, moves) = (g, score + gain, moves + 1)
        let free = grid.indices.filter { grid[$0] == 0 }
        if !free.isEmpty { grid[free[(moves * 7 + score) % free.count]] = moves % 9 == 0 ? 4 : 2 }
    }
    override func els() -> [El] {
        var e = [El(id: "score", kind: .text, label: "Score \(score)", frame: CGRect(x: 40, y: 50, width: 160, height: 30))]
        for (i, v) in grid.enumerated() { e.append(El(id: "t\(i)", kind: .text, label: v == 0 ? "·" : "\(v)", frame: CGRect(x: 60 + 120 * Double(i % 3), y: 130 + 120 * Double(i / 3), width: 110, height: 110))) }
        if over { e.append(El(id: "over", kind: .text, label: "Game over!", frame: CGRect(x: 160, y: 510, width: 200, height: 40))) }
        return e
    }
}

extension Drill {
    /// Jobs with no shortcut: many steps, each needing a look.
    static let long: [Drill] = [
        Drill(name: "long-play", say: ["play 2048"], setup: { $0.add(Tiles()) }) { s, _ in s.apps.contains { ($0 as? Tiles)?.over == true } },
        Drill(name: "long-play-more", say: ["play a long game of 2048"], setup: { $0.add(Tiles()) }) { s, _ in s.apps.contains { ($0 as? Tiles)?.over == true } },
        Drill(name: "long-play-few", say: ["make five moves in 2048"], setup: { $0.add(Tiles()) }) { s, _ in s.apps.contains { ($0 as? Tiles)?.moves == 5 } },
        Drill(name: "long-find-card", say: ["In Flipper, keep pressing Next until the word harbor comes up, then press Keep."], setup: { $0.add(Flipper(hides: 75)) }) { s, _ in
            s.apps.contains { ($0 as? Flipper)?.kept == "harbor" } },
        Drill(name: "long-rename", front: "Finder", say: ["Rename all my photos to trip 1, trip 2 and so on, in order."], setup: { s in s.finder.files = (1...24).map { "IMG_22\($0 + 10).jpg" } + ["report.pdf"] }) { s, _ in
            s.finder.files.sorted() == ((1...24).map { "trip \($0).jpg" } + ["report.pdf"]).sorted() && s.finder.files.first == "trip 1.jpg" },
    ]
}
