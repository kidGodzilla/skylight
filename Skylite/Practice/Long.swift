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

extension Drill {
    /// Jobs with no shortcut: many steps, each needing a look.
    static let long: [Drill] = [
        Drill(name: "long-find-card", say: ["In Flipper, keep pressing Next until the word harbor comes up, then press Keep."], setup: { $0.add(Flipper(hides: 75)) }) { s, _ in
            s.apps.contains { ($0 as? Flipper)?.kept == "harbor" } },
        Drill(name: "long-rename", front: "Finder", say: ["Rename all my photos to trip 1, trip 2 and so on, in order."], setup: { s in s.finder.files = (1...24).map { "IMG_22\($0 + 10).jpg" } + ["report.pdf"] }) { s, _ in
            s.finder.files.sorted() == ((1...24).map { "trip \($0).jpg" } + ["report.pdf"]).sorted() && s.finder.files.first == "trip 1.jpg" },
    ]
}
