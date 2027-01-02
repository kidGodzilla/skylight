import SwiftUI

/// One mark the model asks for, on a control or on an area of the screenshot.
struct Mark: Codable, Equatable {
    enum Shape: String, Codable, CaseIterable { case circle, box, underline, arrow, note }
    enum Tint: String, Codable, CaseIterable {
        case yellow, red, blue, green, white
        var color: Color {
            switch self {
            case .yellow: Color(red: 1, green: 0.80, blue: 0.28)
            case .red: Color(red: 1, green: 0.36, blue: 0.30)
            case .blue: Color(red: 0.36, green: 0.66, blue: 1)
            case .green: Color(red: 0.36, green: 0.84, blue: 0.50)
            case .white: .white
            }
        }
    }
    var shape: Shape
    var id: Int?
    var x: Int?, y: Int?, x2: Int?, y2: Int?
    var label: String?
    var color: Tint?

    /// The number is sometimes the next row's while the label has the right name. Moved only when that name is one other control's, and the user didn't mention the numbered one.
    func righted(in controls: [Control], said: [String]) -> Mark {
        guard shape != .note, let i = id, controls.indices.contains(i - 1), let label else { return self }
        let name = label.replacingOccurrences(of: #"^\s*\d+[.):]\s*"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces).lowercased()
        let at = controls[i - 1], words = Self.words(said.joined(separator: " "))
        guard name.count > 2, !at.label.isEmpty, !at.label.lowercased().contains(name), words.isDisjoint(with: Self.words(Self.head(at.label))) else { return self }
        let fits = controls.indices.filter { controls[$0].role == at.role && (controls[$0].label.lowercased() == name || Self.head(controls[$0].label) == name) }
        guard fits.count == 1 else { return self }
        var m = self
        m.id = fits[0] + 1
        return m
    }

    /// “Sam Ortiz” of “Sam Ortiz — Budget review”.
    private static func head(_ s: String) -> String { s.lowercased().components(separatedBy: " — ")[0].components(separatedBy: ", ")[0] }
    private static func words(_ s: String) -> Set<String> { Set(s.lowercased().replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "'s", with: "").split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 2 }) }

    static let schema = #"{"type":"array","items":{"type":"object","properties":{"shape":{"type":"string","enum":["# + Shape.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ",")
        + #"]},"id":{"type":"integer"},"x":{"type":"integer"},"y":{"type":"integer"},"x2":{"type":"integer"},"y2":{"type":"integer"},"label":{"type":"string"},"color":{"type":"string","enum":["#
        + Tint.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ",") + #"]}},"required":["shape"],"additionalProperties":false}}"#

    static let guide = """
    draw: marks on the user's screen, over their apps; it never clicks and changes nothing. marks = up to 6, each with a shape: circle, box, underline, arrow (points at it), or note (only words, beside it). \
    Place each by id if it is in the list of controls, otherwise by its corners x,y and x2,y2 (0-1000). label = a few words shown beside it. color only if the user asks or it tells things apart. \
    Draw whenever pointing is clearer than words: they ask where something is, how to do something, what something means, to compare or check things, or to put a mark or words on the screen. \
    Asked where or how ("where do I find X", "show me"), only draw: never click or open it for them. Mark the first thing to use now, and number the labels if there are several ("1. Open this"). \
    Don't decorate tasks you are just carrying out. "Put a note next to X", "circle", "underline", "highlight" and "point to" mean draw, not an app. Drawing again replaces the old marks; draw with no marks clears them. \
    The screenshots leave your marks out, so trust the steps. If the marks answer the Task, also give say: the answer in one sentence.
    """
}

/// A mark with its place worked out, in display points from the top left.
struct Ink: Identifiable, Equatable {
    let id = UUID()
    var shape: Mark.Shape
    var rect: CGRect
    var tint = Mark.Tint.yellow
    var on = ""          // What it marks, if that has a name
    var label: String?
    var note: UUID?      // Its words

    /// Nil when the model gave no usable place.
    init?(_ m: Mark, controls: [Control], screen: CGRect) {
        if let i = m.id, controls.indices.contains(i - 1) {
            rect = controls[i - 1].frame.offsetBy(dx: -screen.minX, dy: -screen.minY)
        } else if let x = m.x, let y = m.y, (0...1000).contains(x), (0...1000).contains(y) {
            let (a, b) = (m.x2 ?? x, m.y2 ?? y)
            guard (0...1000).contains(a), (0...1000).contains(b) else { return nil }
            rect = CGRect(x: CGFloat(min(x, a)) / 1000 * screen.width, y: CGFloat(min(y, b)) / 1000 * screen.height,
                          width: CGFloat(abs(a - x)) / 1000 * screen.width, height: CGFloat(abs(b - y)) / 1000 * screen.height)
            if rect.width < 24 { rect = rect.insetBy(dx: (rect.width - 24) / 2, dy: 0) }
            if rect.height < 24 { rect = rect.insetBy(dx: 0, dy: (rect.height - 24) / 2) }
        } else { return nil }
        shape = m.shape
        tint = m.color ?? .yellow
        label = m.label.flatMap { $0.isEmpty ? nil : String($0.prefix(160)) }
        let mid = CGPoint(x: rect.midX + screen.minX, y: rect.midY + screen.minY)
        on = controls.filter { $0.frame.contains(mid) && !$0.label.isEmpty }.min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }?.label ?? ""
        if shape == .note, label == nil { return nil }
    }

    var summary: String { "\(shape.rawValue)\(on.isEmpty ? "" : " on “\(on.prefix(60))”")\(label.map { " saying “\($0)”" } ?? "")" }

    /// Where the words keep clear of. An arrow needs some length.
    var keepClear: CGRect { rect.insetBy(dx: shape == .arrow ? -64 : -10, dy: shape == .arrow ? -44 : -8) }
}

/// Draws one mark, in a single stroke.
struct InkView: View {
    let ink: Ink
    var words: CGRect?
    var plain = false
    @State private var drawn = false

    var body: some View {
        let path = self.path
        ZStack {
            path.trim(from: 0, to: drawn ? 1 : 0).stroke(.black.opacity(0.35), style: .init(lineWidth: 6.5, lineCap: .round, lineJoin: .round)).blur(radius: 2)
            path.trim(from: 0, to: drawn ? 1 : 0).stroke(ink.tint.color, style: .init(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
        }
        .accessibilityElement()
        .accessibilityLabel(ink.summary)
        .onAppear { if plain { drawn = true } else { withAnimation(.easeInOut(duration: 0.45)) { drawn = true } } }
    }

    private var path: Path {
        let r = ink.rect
        switch ink.shape {
        case .note: return Path()
        case .circle: return Path(ellipseIn: r.insetBy(dx: -max(8, r.width * 0.08), dy: -max(8, r.height * 0.18)))
        case .box: return Path(roundedRect: r.insetBy(dx: -5, dy: -5), cornerRadius: 8)
        case .underline: return Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.maxY + 3))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY + 3), control: CGPoint(x: r.midX, y: r.maxY + 6))
        }
        case .arrow:
            // From the edge of the words to the edge of the thing.
            let from = words.map { w in CGPoint(x: min(max(r.midX, w.minX), w.maxX), y: min(max(r.midY, w.minY), w.maxY)) } ?? CGPoint(x: r.maxX + 80, y: r.maxY + 60)
            let box = r.insetBy(dx: -6, dy: -6)
            let tip = CGPoint(x: min(max(from.x, box.minX), box.maxX), y: min(max(from.y, box.minY), box.maxY))
            let (dx, dy) = (tip.x - from.x, tip.y - from.y), length = max(hypot(dx, dy), 1)
            let bend = CGPoint(x: (from.x + tip.x) / 2 - dy * 0.18, y: (from.y + tip.y) / 2 + dx * 0.18)
            let angle = atan2(tip.y - bend.y, tip.x - bend.x), head = min(16, length * 0.5)
            return Path { p in
                p.move(to: from)
                p.addQuadCurve(to: tip, control: bend)
                for turn in [2.6, -2.6] {
                    p.move(to: tip)
                    p.addLine(to: CGPoint(x: tip.x + cos(angle + turn) * head, y: tip.y + sin(angle + turn) * head))
                }
            }
        }
    }
}
