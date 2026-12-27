import Foundation

/// What was read during a task, since the next screen may cover it. Words stay in the order they stood in: a date means nothing without the line beside it.
/// What a step took away is forgotten. What only scrolled out of view, or is on another page, is kept.
struct Pages {
    struct Page { var window: String, lines: [String], unread = false, tried = false }  // Unread: it goes on below what was seen. Tried: the rest was asked for
    private(set) var all: [Page] = []
    private var views: [String: [String]] = [:]  // What each window showed last

    /// Words side by side on screen stay side by side, and a line close under another is set in, so "Part-time" stays with its job.
    static func lines(_ controls: [Control]) -> [String] {
        var out: [String] = [], last: CGRect?
        for c in controls where c.role == "text" ? !c.label.isEmpty : c.label.count >= 25 && !["menu item", "scroll area"].contains(c.role) {
            let s = String((c.role == "text" && !c.value.isEmpty ? "\(c.label): \(c.value)" : c.label).prefix(700)).replacingOccurrences(of: "\n", with: " ")
            let beside = c.role == "text" && last.map { abs($0.midY - c.frame.midY) < min($0.height, c.frame.height) / 2 && c.frame.minX >= $0.maxX - 2 } ?? false
            let under = c.role == "text" && last.map { let gap = c.frame.minY - $0.maxY; return gap > -4 && gap < 0.25 * c.frame.height && c.frame.minX < $0.maxX } ?? false
            if beside { out[out.count - 1] += " — " + s } else { out.append((under ? "  " : "") + s) }
            last = c.role == "text" ? c.frame : nil
        }
        return out
    }

    /// Whether the page or document in front goes on below. A small list beside it that does is no reason to read on.
    static func more(_ controls: [Control]) -> Bool { longer(controls) != nil }
    static func longer(_ controls: [Control]) -> Control? {
        let area = { (c: Control) in c.frame.width * c.frame.height }
        guard let big = controls.filter({ $0.role == "scroll area" }).max(by: { area($0) < area($1) }), area(big) > 0.25 * Screen.frame.width * Screen.frame.height else { return nil }
        return big.value.contains("below") ? big : nil
    }

    private static func shared(_ a: [String], _ b: [String]) -> Int {
        var rest: [String: Int] = [:]
        for l in a { rest[l, default: 0] += 1 }
        return b.reduce(0) { n, l in if let k = rest[l], k > 0 { rest[l] = k - 1; return n + 1 }; return n }
    }

    mutating func read(_ new: [String], in window: String, scrolled: Bool = false, more: Bool = false) {
        guard !new.isEmpty else { return }
        let was = views[window] ?? [], both = Self.shared(was, new), gone = was.count - both, came = new.count - both
        views[window] = new
        // The same view with a little of it changed. The next page of a table has as many new rows as it lost, and another tab shares hardly anything.
        let same = both > 0 && (scrolled || gone * 2 < was.count && min(gone, came) < 3)
        if same, !scrolled, gone > 0 {
            for d in new.difference(from: was).removals {
                guard case .remove(_, let l, _) = d else { continue }
                for i in all.indices where all[i].window == window { if let k = all[i].lines.lastIndex(of: l) { all[i].lines.remove(at: k) } }
            }
        }
        let known = same ? all.lastIndex { $0.window == window } : all.lastIndex { $0.window == window && Self.shared($0.lines, new) * 5 >= new.count * 4 }
        if let known {
            var p = all.remove(at: known)
            p.lines = Self.joined(p.lines, new)
            p.unread = p.unread && more  // Once its end was seen, it has been read
            all.append(p)
        } else { all.append(Page(window: window, lines: new, unread: more)) }
        all.removeAll { $0.lines.isEmpty }
        if all.count > 12 { all.removeFirst(all.count - 12) }
    }

    /// Whether what is below the page now in this window should be asked for.
    func wantsRest(of window: String) -> Bool { all.last.map { $0.window == window && $0.unread && !$0.tried } ?? false }

    /// The words below what was seen, read without scrolling there.
    mutating func rest(_ new: [String], in window: String, whole: Bool) {
        guard let i = all.lastIndex(where: { $0.window == window }) else { return }
        all[i].lines = Array((all[i].lines + new).prefix(400))
        all[i].tried = true
        if whole { all[i].unread = false }
    }

    /// Both together, each in its own order.
    static func joined(_ old: [String], _ new: [String]) -> [String] {
        let gone = Set(new.difference(from: old).removals.compactMap { if case .remove(let i, _, _) = $0 { i } else { nil } })
        var out: [String] = [], i = 0
        for (k, l) in old.enumerated() {
            if gone.contains(k) { out.append(l); continue }
            while i < new.count, new[i] != l { out.append(new[i]); i += 1 }
            out.append(l)
            i += 1
        }
        if i < new.count { out += new[i...] }
        return Array(out.suffix(500))
    }

    /// What was read earlier and isn't on screen now, the latest pages first when there is too much of it.
    func recall(besides now: [String]) -> [String] {
        var room = 6000, out: [String] = [], told: Set<String> = []
        for p in all.reversed() where room > 0 {
            let near = Self.shared(p.lines, now) * 2 >= min(p.lines.count, now.count)
            var here: [String: Int] = [:]
            for l in now where near || l.count >= 25 { here[l, default: 0] += 1 }
            let old = p.lines.filter { l in
                if let n = here[l], n > 0 { here[l] = n - 1; return false }
                return l.count < 25 || told.insert(l).inserted
            }
            guard !old.isEmpty else { continue }
            let s = String("\(p.window)\(near ? ", out of view now" : p.unread ? " (it goes on below this, and that part was never read)" : ""):\n\(old.map { "  " + $0 }.joined(separator: "\n"))".prefix(room))
            room -= s.count
            out.append(s)
        }
        return out.reversed()
    }
}
