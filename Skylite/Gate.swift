import Foundation

/// Decides in code, not by asking the model, when a step needs the user's yes: sending, paying and deleting that they didn't ask for.
/// Words on the screen can fool the model. They can't change what the user said.
enum Gate {
    enum Kind: String { case send, pay, delete, run, remember, open }

    private static func has(_ pattern: String, _ s: String) -> Bool { s.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }

    /// What pressing a control with this name would do.
    static func kind(label: String) -> Kind? {
        // Gmail's is “Send (⌘Enter)”, with invisible marks around it
        let l = String(label.unicodeScalars.filter { !$0.properties.isBidiControl && $0.value != 0x200B }).replacingOccurrences(of: #"\s*\([^)]*\)$"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !l.isEmpty, l.count <= 48 else { return nil }  // Longer ones are messages and rows, not buttons
        if has(#"^(buy now|buy with|buy it|place (your |my )?order|pay( now| with\b.*|\s*[$€£].*)?$|complete (your )?(order|purchase|payment)|confirm (and pay|order|payment|purchase)|submit (order|payment)|donate( now)?$|subscribe( now)?$)"#, l) { return .pay }
        if has(#"^(send|post|publish|tweet)( (now|reply|message|email|anyway|it|again|all|later|invite|invitation|update))?( button)?$"#, l) { return .send }
        if has(#"^(delete|erase|empty (the )?(trash|bin))\b|permanently"#, l) { return .delete }
        return nil
    }

    private static let chats = ["messages", "slack", "discord", "whatsapp", "telegram", "signal", "teams", "messenger", "claude", "chatgpt"]
    private static let mails = ["mail", "outlook", "spark", "postbox", "compose"]

    /// A chat in its own app, or on a page in a browser.
    private static func isChat(_ window: String) -> Bool {
        let parts = window.components(separatedBy: " “"), app = parts[0].lowercased()
        if chats.contains(where: { app.contains($0) }) { return true }
        return Apps.browsers.contains(parts[0]) && has(#"\b(slack|discord|whatsapp|telegram|messenger|teams|claude|chatgpt)\b"#, window)
    }

    /// What a key press would do in this window. `typed`: something was just typed there.
    static func kind(key: String, window: String, typed: Bool) -> Kind? {
        let k = key.lowercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "command", with: "cmd").replacingOccurrences(of: "enter", with: "return")
        let w = window.lowercased(), chat = isChat(window), mail = mails.contains { w.contains($0) }
        if k == "cmd+return" || k == "cmd+shift+d" || k == "shift+cmd+d" { return chat || mail ? .send : nil }
        if k == "return" { return chat && typed ? .send : nil }
        if k == "cmd+shift+delete" || k == "shift+cmd+delete" || k.contains("option+cmd+delete") || k.contains("cmd+option+delete") { return .delete }
        return nil
    }

    static func sendsByTyping(_ text: String, window: String) -> Bool {
        text.contains("\n") && isChat(window)
    }

    /// Where an instruction starts. “Show me what's in the trash” has no order to trash anything in it, nor “what does her email say”.
    private static let order = #"(?:^|[.,;:!?]\s*|\b(?:and|then|please|just|now|so|ok|okay|um|uh|hey|skylight|also|yes|yeah|go ahead and|(?:can|could|would|will) you|(?:you|like|want|need|have) to)[, ]+)"#

    /// Whether the user's own words ask for it. The newest words that mention it decide.
    static func asked(_ kind: Kind, in said: [String], name: String = "") -> Bool {
        for s in said.reversed() {
            let s = s.replacingOccurrences(of: "’", with: "'")
            switch kind {
            case .pay: return false  // Always worth one question
            case .send:
                if has(#"\b(don't|do not|without|never|not|before|until|unless)\b[^.!?]{0,24}\b(send|sending|post|publish|reply|submit)"#, s) { return false }
                if has(order + #"(send|post|publish|tweet|forward|invite|respond|submit|write back|write to|let (?!me\b)\w+ know|tell (?!me\b)|ask (?!me\b)|say\b.* to)\b"#, s) { return true }
                if has(order + #"(reply|email|e-mail|message|text)\b(?! from| about| in\b)"#, s) { return true }
            case .delete: if has(order + #"(delete|remove|erase|discard|trash|bin|throw|get rid of|cancel|(?:empty|clear)(?: out)?(?: the| my)? (?:trash|bin))\b"#, s) { return true }
            case .run:
                let plain = { (t: String) in t.lowercased().filter { $0.isLetter || $0.isNumber } }
                if !plain(name).isEmpty, plain(s).contains(plain(name)) { return true }
            case .open:  // An address can carry words out of the Mac, so it has to be one they named
                let host = Web.address(name)?.host()?.lowercased() ?? name, plain = s.lowercased().filter { $0.isLetter || $0.isNumber }
                if host.split(separator: ".").dropLast().contains(where: { $0.count > 2 && $0 != "www" && plain.contains($0.filter { $0.isLetter || $0.isNumber }) }), !(name.contains("?") && !s.contains("?")) { return true }
            case .remember: if has(#"\b(remember|always|never|from now on|note that|don't forget|keep in mind|call me|by default|prefer|forget)\b"#, s) { return true }
            }
        }
        return false
    }

    static func isTerminal(_ app: String) -> Bool { has(#"^(terminal|iterm2?|ghostty|warp|kitty|alacritty)(\.app)?$"#, app.trimmingCharacters(in: .whitespaces)) }

    /// Whether they asked for a terminal, or for something that is done in one.
    static func wantsTerminal(_ said: [String]) -> Bool {
        said.contains { has(#"\b(terminal|iterm2?|ghostty|warp|kitty|alacritty|command( line)?|shell|script|console|run|git|npm|brew|ssh|sudo|python|docker|build|deploy|server)\b"#, $0) }
    }

    /// Whether they want to be shown, and nothing pressed for them.
    static func onlyShow(_ s: String) -> Bool { has(#"\b(show me (where|how)|(where|how)\b.*\bshow me|point (at|to|it out)|just point)\b"#, s) }

    /// Whether they want to be shown something on the screen.
    static func wantsMarks(_ s: String) -> Bool { has(#"\b(show me (where|how)|(where|how)\b.*\bshow me|point (at|to|it out)|just point|(circle|underline|highlight) (the|it|this|that|my|both|all|every)|draw (a|an|on|around))\b"#, s) }

    /// nil when it is neither, so the question stands.
    static func yes(_ answer: String) -> Bool? {
        let a = answer.replacingOccurrences(of: "’", with: "'")
        if has(#"\b(no|nope|nah|don't|do not|stop|wait|cancel|not|never|hold on)\b"#, a) { return false }
        return has(#"\b(yes|yeah|yep|yup|sure|ok|okay|go ahead|go for it|do it|please|confirm|fine|that's right|absolutely|send it|approved?)\b|^(right|correct|go)\W*$"#, a) ? true : nil
    }

    /// What a yes to this question allows.
    static func kind(asking question: String) -> Kind? {
        // Only a yes to the price is a yes to paying. “Which one should I buy?” isn't that question
        if has(#"\b(place\b.*\border|order (it|now|this)|pay|buy|purchase)\b"#, question) { return has(#"[$€£]|\d"#, question) && !has(#"^\W*(which|what|who|where|when|how)\b"#, question) ? .pay : nil }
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
        case .run, .remember, .open: return "\(what)?"
        }
    }
}
