import SwiftUI

/// Words the light leaves on the screen: an answer placed by the thing it is about.
/// Points and frames are in display points from the top left, as clicks are.
struct Note: Identifiable, Equatable {
    enum Anchor: Equatable {
        case sky               // Falls from the skylight itself
        case point(CGPoint)    // Explains what is at this point
        case beside(CGRect)    // Sits next to this window, in free space
    }

    let id = UUID()
    var title: String?
    var lines: [String]
    var anchor = Anchor.sky
    var drawn = false    // The words of a mark: stays as long as the mark does
    var lasting = false  // Stays until removed, like a question
    var kept = false     // Stays until Esc or the next task, like a long answer

    init(_ text: String, at anchor: Anchor = .sky, lasting: Bool = false) {
        (lines, self.anchor, self.lasting) = ([text], anchor, lasting)
    }

    init(_ lines: [String], title: String? = nil, at anchor: Anchor = .sky) {
        (self.lines, self.title, self.anchor) = (lines, title, anchor)
    }

    /// An answer from Claude or Codex, cut to what fits in `height`. All of it is in the history.
    static func answer(_ text: String, from name: String, height: CGFloat) -> Note {
        func note(_ s: String) -> Note {
            var n = Note(s.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }, title: name)
            n.kept = true
            return n
        }
        let rest = "…\nThe rest is in History and Memory."
        if text.count < 3000, NoteLayout.size(note(text)).height <= height { return note(text) }
        var fits = 0, over = min(text.count, 3000)
        while over - fits > 1 { let mid = (fits + over) / 2; if NoteLayout.size(note(text.prefix(mid) + rest)).height <= height { fits = mid } else { over = mid } }
        let part = text.prefix(fits)
        return note((part.lastIndex(where: \.isWhitespace).map { part[..<$0] } ?? part) + rest)
    }

    /// About 200 words a minute, plus time to find it.
    var readingTime: Double {
        min(20, 2.5 + 0.055 * Double(lines.reduce(title?.count ?? 0) { $0 + $1.count }))
    }

    var isList: Bool { lines.count > 1 }
}

/// Decides where notes go. A placed note never moves.
struct NoteLayout {
    var bounds: CGRect            // Usable screen, top-left based
    var island: CGRect            // Kept clear
    var placed: [(id: UUID, rect: CGRect)] = []

    static let pad = CGSize(width: 16, height: 11)
    static let font = NSFont(descriptor: NSFont.systemFont(ofSize: 17).fontDescriptor.withDesign(.serif)!, size: 17)!
    static let titleFont = NSFont.systemFont(ofSize: 11, weight: .semibold)

    static func size(_ n: Note) -> CGSize {
        let limit: CGFloat = n.anchor == .sky ? 460 : 300
        var w: CGFloat = 0, h: CGFloat = 0
        func add(_ s: String, _ f: NSFont, gap: CGFloat) {
            let r = NSAttributedString(string: s, attributes: [.font: f])
                .boundingRect(with: CGSize(width: limit, height: 2000), options: [.usesLineFragmentOrigin, .usesFontLeading])
            (w, h) = (max(w, r.width.rounded(.up)), h + r.height.rounded(.up) + gap)
        }
        if let t = n.title { add(t.uppercased(), titleFont, gap: 7) }
        for (i, l) in n.lines.enumerated() { add(l, font, gap: i < n.lines.count - 1 ? 5 : 0) }
        return CGSize(width: w + 6 + pad.width * 2, height: h + pad.height * 2)
    }

    mutating func keep(_ ids: Set<UUID>) { placed.removeAll { !ids.contains($0.id) } }

    func rect(_ id: UUID) -> CGRect? { placed.first { $0.id == id }?.rect }

    /// The first spot that is on screen and clear of the island and of other notes.
    mutating func place(_ n: Note) -> CGRect {
        if let r = rect(n.id) { return r }
        let s = Self.size(n), gap: CGFloat = 14
        var tries: [CGPoint] = []
        var fallback = CGPoint.zero
        switch n.anchor {
        case .sky:
            tries = [CGPoint(x: island.midX - s.width / 2, y: island.maxY + 26)]
            fallback = tries[0]
        case .point(let p):
            // Right, left, below, above: beside the thing, never on it.
            tries = [CGPoint(x: p.x + 30, y: p.y - s.height / 2), CGPoint(x: p.x - 30 - s.width, y: p.y - s.height / 2),
                     CGPoint(x: p.x - s.width / 2, y: p.y + 34), CGPoint(x: p.x - s.width / 2, y: p.y - 34 - s.height)]
            fallback = tries[0]
        case .beside(let f):
            // The roomiest side first.
            let y = f.height < 120 ? f.midY - s.height / 2 : f.minY + 28
            let sides: [(CGFloat, CGPoint)] = [
                (bounds.maxX - f.maxX, CGPoint(x: f.maxX + gap, y: y)),
                (f.minX - bounds.minX, CGPoint(x: f.minX - gap - s.width, y: y)),
                (bounds.maxY - f.maxY, CGPoint(x: f.minX + 8, y: f.maxY + gap)),
                (f.minY - bounds.minY, CGPoint(x: f.minX + 8, y: f.minY - gap - s.height)),
            ]
            tries = sides.sorted { $0.0 > $1.0 }.map(\.1)
            fallback = CGPoint(x: f.maxX - s.width - 20, y: f.minY + 48)  // No room outside: the window's own corner.
        }
        for origin in tries + [fallback] {
            var r = CGRect(origin: origin, size: s)
            let last = origin == fallback
            // Slide down past whatever is in the way.
            for _ in 0..<12 {
                guard let hit = ([island] + placed.map(\.rect)).first(where: { $0.insetBy(dx: -6, dy: -6).intersects(r) }) else { break }
                r.origin.y = hit.maxY + 10
            }
            if last {
                r.origin.x = min(max(r.minX, bounds.minX), bounds.maxX - s.width)
                r.origin.y = min(max(r.minY, bounds.minY), bounds.maxY - s.height)
            }
            if bounds.contains(r) || last {
                placed.append((n.id, r))
                return r
            }
        }
        return .zero
    }
}

/// Click-through layer the notes are written on.
struct NotesView: View {
    @ObservedObject var sky: Sky
    @ObservedObject var agent: Agent

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(agent.ink) { i in
                InkView(ink: i, words: agent.notes.first { $0.id == i.note }.flatMap(sky.noteRect), plain: sky.reduceMotion).transition(.opacity)
            }
            ForEach(agent.notes) { n in
                if let r = sky.noteRect(n) {
                    NoteView(note: n, plain: sky.reduceMotion, contrast: sky.contrast)
                        .frame(width: r.width, height: r.height)
                        .offset(x: r.minX, y: r.minY)
                        .transition(.opacity)
                }
            }
        }
        .animation(.easeOut(duration: sky.reduceMotion ? 0.15 : 0.45), value: agent.notes.map(\.id))
        .ignoresSafeArea()
    }
}

/// Ink on a patch of light, feathered at the edges so it never reads as a bubble.
struct NoteView: View {
    let note: Note
    var plain = false
    var contrast = false
    @State private var shown = 0

    private static let ink = Color(red: 0.11, green: 0.09, blue: 0.06)
    private var words: [[Substring]] { note.lines.map { $0.split(separator: " ") } }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let t = note.title {
                Text(t.uppercased()).font(.system(size: 11, weight: .semibold)).tracking(0.8)
                    .foregroundStyle(Self.ink.opacity(shown > 0 ? 0.55 : 0)).padding(.bottom, 2)
            }
            ForEach(Array(words.enumerated()), id: \.offset) { i, line in
                Text(revealed(line, from: words.prefix(i).reduce(0) { $0 + $1.count }))
                    .font(.system(size: 17, design: .serif))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, NoteLayout.pad.width).padding(.vertical, NoteLayout.pad.height)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            Canvas { g, size in
                let r = CGRect(origin: .zero, size: size)
                var shade = g
                shade.addFilter(.blur(radius: 22))
                shade.fill(Path(roundedRect: r.insetBy(dx: 34, dy: 34), cornerRadius: 16), with: .color(.black.opacity(0.30)))
                var glow = g
                glow.addFilter(.blur(radius: contrast ? 1 : 7))
                glow.fill(Path(roundedRect: r.insetBy(dx: 30, dy: 30), cornerRadius: 13),
                          with: .color(Color(red: 1, green: 0.975, blue: 0.925).opacity(contrast ? 1 : 0.96)))
            }
            .padding(-30)
        }
        .task {
            let total = words.reduce(0) { $0 + $1.count }
            if plain { shown = total; return }
            for i in 1...max(total, 1) {
                withAnimation(.easeOut(duration: 0.18)) { shown = i }
                try? await Task.sleep(for: .milliseconds(26))
            }
        }
    }

    /// All the words are laid out from the start; they turn to ink one by one.
    private func revealed(_ line: [Substring], from start: Int) -> AttributedString {
        var out = AttributedString()
        for (i, w) in line.enumerated() {
            var a = AttributedString(w + (i < line.count - 1 ? " " : ""))
            a.foregroundColor = start + i < shown ? Self.ink : .clear
            out += a
        }
        return out
    }
}
