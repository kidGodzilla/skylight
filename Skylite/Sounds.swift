import Foundation

/// Names nearby that sound like something in the request, for when a word was written down wrong. Only a hint: the model decides whether it fits.
enum Sounds {
    /// How a word sounds, roughly: consonants that are often confused count as one, and vowels only matter at the edges.
    static func key(_ text: String) -> String {
        var s = String(text.lowercased().folding(options: .diacriticInsensitive, locale: nil).filter { $0.isLetter })
        for (a, b) in [("tch", "C"), ("sch", "C"), ("dge", "J"), ("dg", "J"), ("ch", "C"), ("sh", "C"), ("ph", "f"), ("gh", ""), ("ck", "k"), ("wh", "w"), ("kn", "n"), ("wr", "r"), ("qu", "kw"), ("x", "ks"), ("th", "0")] { s = s.replacingOccurrences(of: a, with: b) }
        let c = Array(s)
        var out: [Character] = []
        for (i, x) in c.enumerated() {
            let soft = i + 1 < c.count && "eiy".contains(c[i + 1]), y: Character
            switch x {
            case "a", "e", "i", "o", "u", "y", "h", "w": continue
            case "c": y = soft ? "s" : "k"
            case "g": y = soft ? "J" : "k"
            case "j": y = "J"
            case "z": y = "s"
            case "d": y = "t"
            case "b": y = "p"
            case "v": y = "f"
            case "q": y = "k"
            default: y = x
            }
            if out.last != y { out.append(y) }
        }
        return String(out)
    }

    private static let plain: Set = ["the", "a", "an", "and", "or", "to", "of", "in", "on", "at", "it", "is", "my", "me", "for", "from", "with", "that", "this", "then", "them", "saying", "says", "say", "email", "emails", "mail", "message", "file", "window", "app", "please", "can", "you", "i", "one", "all", "new", "how", "much", "what", "no"]

    /// Pairs of what was said and the name it sounds like. Words that are there as they stand need no help.
    static func alike(_ said: String, names: [String]) -> [(said: String, name: String)] {
        func words(_ s: String) -> [String] { s.split { !$0.isLetter && !$0.isNumber && $0 != "'" && $0 != "’" }.map(String.init) }
        let w = words(said).prefix(60), low = names.map { " " + words($0).joined(separator: " ").lowercased() + " " }
        var by: [String: String] = [:]  // Sound to name
        for n in names.prefix(400) {
            let p = Array(words(n).prefix(6))
            for i in p.indices { for j in i..<min(i + 3, p.count) {
                let part = p[i...j], name = part.joined(separator: " "), k = key(name)
                if k.count > 1, name.count > 2, !plain.contains(name.lowercased()), part.allSatisfy({ $0.first!.isUppercase }), by[k] == nil { by[k] = name }
            } }
        }
        var found: [(said: String, name: String)] = [], used = Set<Int>()
        for n in [4, 3, 2, 1] where w.count >= n {
            for i in 0...(w.count - n) where used.isDisjoint(with: i..<(i + n)) {
                let part = Array(w[i..<(i + n)]), text = part.joined(separator: " "), t = text.lowercased()
                guard let name = by[key(text)], !low.contains(where: { $0.contains(" \(t) ") }), name.lowercased() != t else { continue }
                if n == 1, plain.contains(t) || Wake.verbs.contains(t) || t.count < 3 { continue }
                if n > 1, plain.contains(part[0].lowercased()) && key(part[0]).isEmpty == false && key(name) == key(part.dropFirst().joined()) { continue }
                if n > 1, Wake.verbs.contains(part[0].lowercased()) { continue }
                let a = t.filter(\.isLetter), b = name.lowercased().filter(\.isLetter)
                guard abs(a.count - b.count) <= max(2, b.count / 3), !a.contains(b), !b.contains(a) else { continue }
                found.append((text, name)); used.formUnion(i..<(i + n))
            }
        }
        return Array(found.prefix(4))
    }

    /// The name in “the email from pre a” when nothing nearby is called that or sounds like it.
    static func unseen(_ said: String, names: [String]) -> String? {
        guard alike(said, names: names).isEmpty, let m = said.firstMatch(of: /(?i)\b(?:from|by|named|called)\s+((?:[\p{L}\d'’-]+\s*){1,3})/) else { return nil }
        let ends: Set = ["and", "or", "then", "to", "in", "on", "at", "with", "about", "that", "which", "please", "but", "into", "for", "saying", "is", "when", "if"]
        let skips: Set = ["the", "a", "an", "my", "me", "here", "there", "it", "this", "that", "them", "him", "her", "you", "last", "next", "now", "today", "yesterday", "tomorrow", "all", "each", "scratch"]
        let w = m.1.split(separator: " ").prefix { !ends.contains($0.lowercased()) }.map(String.init)
        guard let first = w.first, !skips.contains(first.lowercased()), !first.allSatisfy(\.isNumber), !names.contains(where: { $0.localizedCaseInsensitiveContains(first) }) else { return nil }
        return w.joined(separator: " ")
    }

    /// `more`: whether a list on screen goes on below what shows.
    static func hint(_ said: String, names: [String], more: Bool = false) -> String {
        let a = alike(said, names: names)
        if more, let n = unseen(said, names: names) { return "Nothing in view is called “\(n)” or sounds like it, but a list here goes on below. Scroll down through it, looking for that name or one that sounds like it, before you ask about it or pick something else.\n" }
        return a.isEmpty ? "" : "Sounds alike, in case a word was misheard: " + a.map { "“\($0.said)” and “\($0.name)”" }.joined(separator: "; ") + ". Ignore this if the words make sense as they are.\n"
    }
}
