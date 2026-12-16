import Foundation

/// Decides in code, not by asking the model, when a step needs the user's yes: sending, paying and deleting that they didn't ask for.
/// Words on the screen can fool the model. They can't change what the user said.
enum Gate {
    enum Kind: String { case send, pay, delete, run, remember }

    private static func has(_ pattern: String, _ s: String) -> Bool { s.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }

    /// What pressing a control with this name would do.
    static func kind(label: String) -> Kind? {
        let l = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !l.isEmpty, l.count <= 48 else { return nil }  // Longer ones are messages and rows, not buttons
        if has(#"^(buy now|buy with|buy it|place (your |my )?order|pay( now| with\b.*|\s*[$€£].*)?$|complete (your )?(order|purchase|payment)|confirm (and pay|order|payment|purchase)|submit (order|payment)|donate( now)?$|subscribe( now)?$)"#, l) { return .pay }
        if has(#"^(send|post|publish|tweet)( (now|reply|message|email|anyway|it|again|all|later|invite|invitation|update))?( button)?$"#, l) { return .send }
        if has(#"^(delete|erase|empty (the )?(trash|bin))\b|permanently"#, l) { return .delete }
        return nil
    }

    private static let chats = ["messages", "slack", "discord", "whatsapp", "telegram", "signal", "teams", "messenger", "claude", "chatgpt"]
    private static let mails = ["mail", "outlook", "spark", "postbox", "compose"]

    /// What a key press would do in this window. `typed`: something was just typed there.
    static func kind(key: String, window: String, typed: Bool) -> Kind? {
        let k = key.lowercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "command", with: "cmd").replacingOccurrences(of: "enter", with: "return")
        let w = window.lowercased(), app = w.components(separatedBy: " “").first ?? w
        let chat = chats.contains { app.contains($0) }, mail = mails.contains { w.contains($0) }
        if k == "cmd+return" || k == "cmd+shift+d" || k == "shift+cmd+d" { return chat || mail ? .send : nil }
        if k == "return" { return chat && typed ? .send : nil }
        if k == "cmd+shift+delete" || k == "shift+cmd+delete" || k.contains("option+cmd+delete") || k.contains("cmd+option+delete") { return .delete }
        return nil
    }

    static func sendsByTyping(_ text: String, window: String) -> Bool {
        let app = window.lowercased().components(separatedBy: " “").first ?? ""
        return text.contains("\n") && chats.contains { app.contains($0) }
    }

    /// Whether the user's own words ask for it. The newest words that mention it decide.
    static func asked(_ kind: Kind, in said: [String], name: String = "") -> Bool {
        for s in said.reversed() {
            let s = s.replacingOccurrences(of: "’", with: "'")
            switch kind {
            case .pay: return false  // Always worth one question
            case .send:
                if has(#"\b(don't|do not|without|never|not)\b[^.!?]{0,24}\b(send|post|publish|reply|submit)"#, s) { return false }
                if has(#"\b(send|post|publish|tweet|forward|invite|respond|submit|write back|write to|let \w+ know|tell (?!me\b)|ask (?!me\b)|say)\b"#, s) { return true }
                // As verbs only: “email Kate”, not “open the email”.
                if has(#"(?<!\b(?:the|a|an|my|his|her|their|this|that|any|each|every|new|last|latest|first|next|old|read|open|check|find|draft|of) )(?<!'s )\b(reply|email|e-mail|message|text)\b(?! from| about| in\b)"#, s) { return true }
            case .delete: if has(#"\b(delete|remove|erase|empty|clear|trash|bin|throw|get rid|clean|cancel)\b"#, s) { return true }
            case .run:
                let plain = { (t: String) in t.lowercased().filter { $0.isLetter || $0.isNumber } }
                if !plain(name).isEmpty, plain(s).contains(plain(name)) { return true }
            case .remember: if has(#"\b(remember|always|never|from now on|note that|don't forget|keep in mind|call me|by default|prefer|forget)\b"#, s) { return true }
            }
        }
        return false
    }

    /// nil when it is neither, so the question stands.
    static func yes(_ answer: String) -> Bool? {
        let a = answer.replacingOccurrences(of: "’", with: "'")
        if has(#"\b(no|nope|nah|don't|do not|stop|wait|cancel|not|never|hold on)\b"#, a) { return false }
        return has(#"\b(yes|yeah|yep|yup|sure|ok|okay|go|do it|please|confirm|fine|right|correct|absolutely|send it|approved?)\b"#, a) ? true : nil
    }

    /// What a yes to this question allows.
    static func kind(asking question: String) -> Kind? {
        if has(#"\b(place\b.*\border|order (it|now|this)|pay|buy|purchase)\b"#, question) { return .pay }
        if has(#"\b(send|post|publish)\b"#, question) { return .send }
        if has(#"\b(delete|erase|empty)\b"#, question) { return .delete }
        return nil
    }

    static func question(_ kind: Kind, _ a: Action) -> String {
        let what = a.caption
        switch kind {
        case .send: return "\(what)? You didn't ask me to send anything."
        case .pay: return a.say.flatMap { $0.contains("?") ? $0 : nil } ?? "\(what)? This costs money."
        case .delete: return "\(what)? You didn't ask me to delete anything."
        case .run, .remember: return "\(what)?"
        }
    }
}
