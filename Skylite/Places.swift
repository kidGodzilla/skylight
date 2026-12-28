import Foundation

/// Files and folders a request calls by name. People say “the Choir letters folder” without saying where it is, and the model went looking in Notes and Reminders.
enum Places {
    private static let kinds: Set<String> = ["folder", "folders", "file", "files", "document", "documents", "spreadsheet", "pdf", "directory", "doc"]
    private static let plain: Set<String> = ["a", "an", "the", "my", "in", "on", "of", "to", "it", "is", "and", "or", "for", "with", "that", "this", "all", "put", "from", "me", "i", "you", "can", "please", "into", "new", "old", "one", "them", "at", "as", "be", "so", "if", "do", "not", "up", "out", "some", "any", "there", "called", "named", "folder", "file", "document", "make", "open", "find", "move", "save", "delete", "rename"]

    /// Every run of words that could be a name, longest first. A single word only counts beside “folder” or “file”: “notes” and “work” are said all the time.
    static func names(in said: String) -> [String] {
        let edge = CharacterSet(charactersIn: ".,;:!?\"“”‘()[]…").union(.whitespaces)
        // A comma or full stop ends a name
        let parts = said.replacingOccurrences(of: #"[,;:!?“”"\n()]|\.(?=\s|$)"#, with: " | ", options: .regularExpression).split(whereSeparator: \.isWhitespace).map { $0.trimmingCharacters(in: edge) }.prefix(90)
        let words = Array(parts), low = words.map { $0.lowercased() }
        var out: [String] = []
        for n in stride(from: 6, through: 1, by: -1) where n <= words.count {
            for i in 0...(words.count - n) {
                let run = low[i..<(i + n)]
                guard !run.contains("|"), !run.contains(""), !plain.contains(run.last!) || n > 2, run.contains(where: { !plain.contains($0) && $0.count > 2 }) else { continue }
                if n == 1 {
                    let near = low[max(0, i - 3)..<min(low.count, i + 3)]
                    guard run.first!.count > 2, !kinds.contains(run.first!), near.contains(where: kinds.contains) || run.first!.contains(".") else { continue }
                }
                let name = words[i..<(i + n)].joined(separator: " ")
                if !out.contains(where: { $0.lowercased() == name.lowercased() }) { out.append(name) }
            }
        }
        return Array(out.prefix(260))
    }

    /// Whether it is about files at all. Only then are folders opened to look, as macOS may ask the user about that.
    static func about(_ said: String) -> Bool { said.range(of: "call it ", options: .caseInsensitive) != nil || !kinds.union(["desktop", "downloads", "save", "saved", "called", "titled"]).isDisjoint(with: said.lowercased().split { !$0.isLetter }.map(String.init)) }

    /// What lies near the top of the usual folders under these names. Spotlight can take many seconds to hear of something new.
    static func near(_ home: URL, _ names: [String]) -> [URL] {
        let want = Set(names.map { $0.lowercased() }), end = Date().addingTimeInterval(0.2)
        var out: [URL] = [], queue = ["Desktop", "Documents", "Downloads"].map { (home.appendingPathComponent($0), 0) }, at = 0
        while at < queue.count, Date() < end, out.count < 40 {
            let (folder, depth) = queue[at]; at += 1
            for f in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey], options: .skipsHiddenFiles)) ?? [] {
                if want.contains(f.lastPathComponent.lowercased()) || want.contains(f.deletingPathExtension().lastPathComponent.lowercased()) { out.append(f) }
                if depth < 1, let v = try? f.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]), v.isDirectory == true, v.isPackage != true { queue.append((f, depth + 1)) }
            }
        }
        return out
    }

    /// Exact names only, with or without an ending, which Spotlight answers in a few hundredths of a second.
    static func query(_ names: [String]) -> String? {
        let safe = names.filter { !$0.contains("*") && !$0.contains("\\") && !$0.contains("\"") }
        return safe.isEmpty ? nil : safe.map { "kMDItemFSName == \"\($0)\"cd || kMDItemFSName == \"\($0).*\"cd" }.joined(separator: " || ")
    }
}
