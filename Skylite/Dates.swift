import ApplicationServices
import Foundation

/// Date and time boxes. What looks like one field is really several: a month, a day, a year, each of which takes its own number.
/// Empty ones still claim to hold today, so only their parts say what is really in them.
enum DateBox {
    static let roles: Set<String> = ["AXDateTimeArea", "AXDateField", "AXTimeField"]
    enum Unit: String { case year, month, day, hour, minute, second, half }
    struct Part { var unit: Unit, element: AXUIElement; var value: Int { Int(AX.text(AX.get(element, kAXValueAttribute))) ?? 0 } }

    static func parts(_ e: AXUIElement) -> [Part] {
        var out: [Part] = [], queue = AX.list(e, kAXChildrenAttribute).map { ($0, 0) }
        while !queue.isEmpty, out.count < 8 {
            let (x, depth) = queue.removeFirst()
            if AX.string(x, kAXRoleAttribute) == "AXIncrementor" {
                let name = [kAXDescriptionAttribute, kAXTitleAttribute].map { AX.string(x, $0).lowercased() }.first { !$0.isEmpty } ?? ""
                guard let u = name.isEmpty ? .half : [Unit.month, .day, .year, .hour, .minute, .second].first(where: { name.hasPrefix($0.rawValue) }) ?? (name.contains("am") || name.contains("pm") ? .half : nil) else { return [] }
                out.append(Part(unit: u, element: x))
            } else if depth < 4 { queue = AX.list(x, kAXChildrenAttribute).map { ($0, depth + 1) } + queue }
        }
        return out
    }

    /// What is really in it: "2027-05-07", "14:30", or nothing. Nil when it has no parts to ask.
    static func holds(_ e: AXUIElement) -> String? {
        let p = parts(e)
        guard !p.isEmpty else { return nil }
        let v = Dictionary(p.map { ($0.unit, $0.value) }, uniquingKeysWith: { a, _ in a })
        let days = [Unit.year, .month, .day].filter { v[$0] != nil }
        if !days.isEmpty, days.allSatisfy({ v[$0] == 0 }) { return "" }  // A time of 0 may be midnight, but there is no day 0
        if days.isEmpty, let half = v[.half], half < 0 { return "" }
        if days.contains(where: { v[$0] == 0 }) { return "only partly filled in" }
        let date = days.map { String(format: $0 == .year ? "%04d" : "%02d", v[$0]!) }.joined(separator: "-")
        guard var h = v[.hour] else { return date }
        if let half = v[.half] { h = h % 12 + (half == 1 ? 12 : 0) }
        return [date, ([h] + [v[.minute], v[.second]].compactMap { $0 }).map { String(format: "%02d", $0) }.joined(separator: ":")].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// A date or time however it is written: "2027-05-07", "May 7, 2027", "05/07/2027", "2:30 pm".
    /// Whether it could mean two days, such as 03/02/2027. A guess here is a wrong date half the time.
    static func ambiguous(_ text: String) -> Bool {
        guard let r = try? NSRegularExpression(pattern: #"^\s*(\d{1,2})[/.-](\d{1,2})[/.-]\d{4}\b"#), let m = r.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let a = Range(m.range(at: 1), in: text).flatMap({ Int(text[$0]) }), let b = Range(m.range(at: 2), in: text).flatMap({ Int(text[$0]) }) else { return false }
        return a <= 12 && b <= 12 && a != b
    }

    static func read(_ text: String, monthFirst: Bool = (DateFormatter.dateFormat(fromTemplate: "Md", options: 0, locale: .current) ?? "M/d").first != "d") -> [Unit: Int] {
        let t = text.lowercased()
        func find(_ pattern: String) -> [String]? {
            guard let r = try? NSRegularExpression(pattern: pattern), let m = r.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) else { return nil }
            return (1..<m.numberOfRanges).map { Range(m.range(at: $0), in: t).map { String(t[$0]) } ?? "" }
        }
        var out: [Unit: Int] = [:]
        func set(_ y: String, _ m: String, _ d: String) { (out[.year], out[.month], out[.day]) = (Int(y), Int(m), Int(d)) }
        if let m = find(#"\b(\d{4})-(\d{1,2})(?:-(\d{1,2}))?"#) ?? find(#"^\s*((?:19|20)\d{2})(\d{2})(\d{2})\s*$"#) { set(m[0], m[1], m[2]) }
        else if let m = find(#"\b(\d{1,2})[/.-](\d{1,2})[/.-](\d{4})\b"#) ?? find(#"^\s*(\d{2})(\d{2})(\d{4})\s*$"#), let a = Int(m[0]), let b = Int(m[1]) {
            let first = a > 12 ? false : b > 12 ? true : monthFirst
            set(m[2], first ? m[0] : m[1], first ? m[1] : m[0])
        } else if t.contains(where: \.isLetter), find(#"\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\b"#) != nil,
                  let d = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue).firstMatch(in: text, range: NSRange(text.startIndex..., in: text))?.date {
            let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
            (out[.year], out[.month], out[.day]) = (c.year, c.month, c.day)
        }
        if let m = find(#"\b(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([ap]?)\.?m?"#) ?? find(#"\b(\d{1,2})()()\s*([ap])\.?m\b"#), var h = Int(m[0]) {
            if !m[3].isEmpty { h = h % 12 + (m[3] == "p" ? 12 : 0) }
            (out[.hour], out[.minute], out[.second]) = (h, Int(m[1]) ?? 0, Int(m[2]) ?? 0)
        }
        return out
    }
}
