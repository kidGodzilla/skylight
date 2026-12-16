import SwiftUI

/// What the user asked it to remember, and what it did. One readable file on this Mac, for this user only.
@MainActor final class Memory: ObservableObject {
    struct Record: Codable, Identifiable {
        var id = UUID()
        var at: Date
        var request: String
        var steps: [String]
        var outcome: String
        var finished: Bool
    }
    private struct Saved: Codable { var facts: [String], records: [Record] }

    @Published private(set) var facts: [String] = []
    @Published private(set) var records: [Record] = []  // Oldest first
    let file: URL?

    static let shared = Memory(file: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Skylight/Memory.json"))

    /// Without a file nothing is kept, as on the practice Mac.
    init(file: URL?, facts: [String] = []) {
        (self.file, self.facts) = (file, facts)
        guard let file, let d = try? Data(contentsOf: file) else { return }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        if let s = try? decoder.decode(Saved.self, from: d) { (self.facts, records) = (s.facts, s.records) }
        else { try? FileManager.default.moveItem(at: file, to: file.deletingPathExtension().appendingPathExtension("damaged.json")) }  // Never written over
    }

    private func save() {
        guard let file else { return }
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try e.encode(Saved(facts: facts, records: records)).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        } catch { NSLog("Memory: \(error)") }
    }

    func remember(_ fact: String) throws -> String {
        let f = String(fact.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        guard !f.isEmpty else { throw ModelError("text must hold what to remember") }
        guard facts.count < 40 || facts.contains(f) else { throw ModelError("40 things are remembered already. Ask the user which one to forget") }
        facts.removeAll { $0.caseInsensitiveCompare(f) == .orderedSame }
        facts.append(f)
        save()
        return "remembered: \(f)"
    }

    func forget(_ words: String) throws -> String {
        let want = Self.words(words)
        guard !want.isEmpty, let best = facts.max(by: { hits(want, $0) < hits(want, $1) }), hits(want, best) > 0 else { throw ModelError("nothing like that is remembered") }
        drop(best)
        return "forgotten: \(best)"
    }

    func drop(_ fact: String) { facts.removeAll { $0 == fact }; save() }
    func note(_ r: Record) { records.append(r); records = Array(records.suffix(500)); save() }
    func clearHistory() { records = []; save() }

    func find(_ words: String) -> String {
        let want = Self.words(words)
        let found = records.filter { r in want.isEmpty || hits(want, r.request + " " + r.outcome) > 0 }.suffix(10).reversed()
        return found.isEmpty ? "no earlier request like that" : found.map { "\(When.say($0.at)) “\($0.request.prefix(200))” Result: \($0.outcome.prefix(200))" }.joined(separator: "\n")
    }

    private static func words(_ s: String) -> [String] { s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 2 } }
    private func hits(_ want: [String], _ s: String) -> Int { let h = Set(Self.words(s)); return want.filter(h.contains).count }
}

struct MemoryView: View {
    @ObservedObject var memory: Memory
    @State private var open: UUID?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Remembered").font(.title2.weight(.semibold))
                    if memory.facts.isEmpty { Text("Say “Remember that I take meetings after ten.”").foregroundStyle(.secondary) }
                    ForEach(memory.facts, id: \.self) { f in
                        HStack(alignment: .firstTextBaseline) {
                            Text(f).textSelection(.enabled)
                            Spacer()
                            Button("Forget") { memory.drop(f) }.controlSize(.small)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("History").font(.title2.weight(.semibold))
                        Spacer()
                        if !memory.records.isEmpty { Button("Clear History") { memory.clearHistory() }.controlSize(.small) }
                    }
                    if memory.records.isEmpty { Text("Nothing yet.").foregroundStyle(.secondary) }
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(memory.records.reversed()) { r in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(r.request).fontWeight(.medium).textSelection(.enabled)
                                Text(r.finished ? r.outcome : "Not finished. " + r.outcome).foregroundStyle(.secondary).textSelection(.enabled)
                                HStack(spacing: 10) {
                                    Text(r.at.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary)
                                    if !r.steps.isEmpty { Button(open == r.id ? "Hide Steps" : r.steps.count == 1 ? "1 Step" : "\(r.steps.count) Steps") { open = open == r.id ? nil : r.id }.buttonStyle(.link) }
                                }
                                .font(.callout)
                                if open == r.id {
                                    ForEach(Array(r.steps.enumerated()), id: \.offset) { i, s in Text("\(i + 1). \(s)").font(.callout).foregroundStyle(.secondary) }
                                }
                            }
                        }
                    }
                }
                Text("Kept only on this Mac. What Skylight typed is left out.").font(.callout).foregroundStyle(.secondary)
            }
            .padding(24).frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: 420, minHeight: 360)
    }
}

/// Dates as the model reads and writes them, in this Mac's time zone.
enum When {
    private static func format(_ f: String) -> DateFormatter {
        let d = DateFormatter()
        (d.locale, d.dateFormat) = (Locale(identifier: "en_US_POSIX"), f)
        return d
    }
    static func say(_ d: Date) -> String { format("EEE yyyy-MM-dd HH:mm").string(from: d) }
    static func time(_ d: Date) -> String { format("HH:mm").string(from: d) }
    static func day(_ d: Date) -> String { format("EEE yyyy-MM-dd").string(from: d) }

    static func parse(_ s: String?) -> (date: Date, dayOnly: Bool)? {
        guard let s = s?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        for f in ["yyyy-MM-dd HH:mm", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss"] { if let d = format(f).date(from: s) { return (d, false) } }
        return format("yyyy-MM-dd").date(from: s).map { ($0, true) }
    }

    static func need(_ s: String?, _ field: String) throws -> (date: Date, dayOnly: Bool) {
        guard let d = parse(s) else { throw ModelError("\(field) must be a date like 2026-03-09 14:30") }
        return d
    }

    /// A span of whole days unless times are given. Nothing given means the coming week.
    static func span(_ from: String?, _ to: String?, now: Date) -> (Date, Date) {
        let c = Calendar.current, f = parse(from), t = parse(to)
        let start = f?.date ?? c.startOfDay(for: now)
        var end = t?.date ?? c.date(byAdding: .day, value: f == nil ? 7 : 1, to: c.startOfDay(for: start))!
        if t?.dayOnly == true { end = c.date(byAdding: .day, value: 1, to: end)! }
        return (start, max(end, start.addingTimeInterval(60)))
    }
}
