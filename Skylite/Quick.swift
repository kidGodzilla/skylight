import AppKit

/// Requests with one obvious meaning, done at once and without the model.
/// Every part of a sentence must match in full. Anything left over, or any doubt, means nil, and the model takes it.
enum Quick {
    struct Plan {
        var actions: [Action]
        var say: String  // Empty: whatever the last tool answered
        var ask: Ask? = nil  // For Claude or Codex, and then there is nothing else
    }

    /// `apps`: every app that can be opened. `windows`: those on screen, front first, named as in `Windows.names`. `last`: the last thing done for the request before.
    static func plan(_ text: String, apps: [String], windows: [String], front: String) -> Plan? { plan(text, apps: apps, windows: windows, front: front, now: Date()) }

    static func plan(_ text: String, apps: [String], windows: [String], front: String, now: Date, last: Action? = nil, asks: Set<Advisor> = []) -> Plan? {
        if let a = ask(text, of: asks) { return Plan(actions: [], say: "", ask: a) }
        let t = text.replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "‘", with: "'").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count <= 240, !t.contains("\n") else { return nil }
        var r = Reader(apps: apps, windows: windows, front: front, now: now, last: last)
        guard r.read(t), !r.actions.isEmpty || !r.says.isEmpty, r.actions.count <= 12 else { return nil }
        return Plan(actions: r.actions, say: r.actions.last?.action == .use ? "" : r.says.joined(separator: " "))
    }

    /// Things people also say to each other (“copy that”, “close the window”). Heard by voice, these should first be judged to be for us.
    static func everyday(_ text: String) -> Bool {
        let t = cut(thanks, cut(polite, text.replacingOccurrences(of: "’", with: "'")).trimmingCharacters(in: CharacterSet(charactersIn: " .,!?"))).trimmingCharacters(in: CharacterSet(charactersIn: " .,!?"))
        return all("(?:copy|cut|paste|save|print|close|shut|pause|play|mute|unmute|undo|redo|restore|minimi[sz]e|maximi[sz]e|go)?(?: (?:it|this|that|the window|this window|back|forward|here))*", t) != nil || answers(t)
    }
    private static func answers(_ t: String) -> Bool { has("^(?:tell me |do you know )?(?:what time|what's the time|what is the time|the time|what day|what's today|what's the date|what is the date|what song|what's playing)", t) || has("^(?:stop|turn off|turn (?:down|up)|lock) the (?:music|computer)", t) }

    // MARK: Patterns

    nonisolated(unsafe) private static var compiled: [String: NSRegularExpression] = [:]
    private static let lock = NSLock()
    private static func regex(_ p: String) -> NSRegularExpression {
        lock.withLock {
            if let r = compiled[p] { return r }
            let r = try! NSRegularExpression(pattern: p, options: .caseInsensitive)
            compiled[p] = r
            return r
        }
    }
    /// The groups, if the whole text matches.
    fileprivate static func all(_ p: String, _ s: String) -> [String]? {
        let n = s as NSString
        guard let m = regex("^(?:" + p + ")$").firstMatch(in: s, range: NSRange(location: 0, length: n.length)) else { return nil }
        return (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : n.substring(with: m.range(at: $0)) }
    }
    fileprivate static func has(_ p: String, _ s: String) -> Bool { regex(p).firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil }
    private static func cut(_ p: String, _ s: String) -> String {
        regex(p).stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: "")
    }

    private static let polite = #"^(?:(?:okay|ok|hey|hi|um+|uh+|so|alright|all right|right|now|please|just|well|skylight|quickly|kindly|also|then|and|(?:can|could|would|will) you(?: please| just)?|(?:can|could) we|i want you to|i need you to|i(?:'d| would) like you to|i want to|i(?:'d| would) like to|i need to|let's|go ahead and)[, ]+)+"#
    private static let thanks = #"(?:[, ]+(?:please|for me|right now|now|real quick|quickly|thanks|thank you|if you can|if you could|would you|will you|okay|ok))+$"#
    /// Words that start a new request after “and”, “then” or a comma.
    private static let verbs = "open|close|shut|quit|exit|leave|minimi[sz]e|unminimi[sz]e|maximi[sz]e|restore|make|put|switch|go|scroll|page|press|hit|push|type|dictate|write|enter|copy|paste|cut|select|save|print|undo|redo|find|search|google|look|play|pause|resume|skip|stop|mute|unmute|turn|set|start|launch|bring|pull|show|hide|lock|refresh|reload|reopen|re-open|new|next|previous|send|email|text|tell|ask|reply|call|message|click|tap|choose|pick|delete|remove|move|rename|read|add|create|remind|share|post|buy|order|pay|check|give|take|do|see|let|keep|use|run|build|zoom|drag|drop|submit|fill|change|cancel|what|what's|how|when|where|who|is|are|if|don't|never|not|please|then|again|wait|unless|after|before|no|actually|also"

    private static let common: Set<String> = ["messages", "notes", "photos", "music", "books", "home", "news", "maps", "contacts", "reminders", "calendar", "mail", "numbers", "pages", "shortcuts", "weather", "preview", "stocks", "clock", "drafts", "things", "store", "games", "journal", "tips", "phone", "passwords", "automator", "dictionary", "stickies", "chess", "podcasts", "tv"]
    private static let sites = ["youtube": "youtube.com", "gmail": "mail.google.com", "google": "google.com", "github": "github.com", "reddit": "reddit.com", "netflix": "netflix.com", "wikipedia": "wikipedia.org",
                                "google maps": "google.com/maps", "google docs": "docs.google.com", "google drive": "drive.google.com", "google calendar": "calendar.google.com"]
    private static let terminals: Set<String> = ["Terminal", "iTerm", "Ghostty", "Warp"]
    private static let editors: Set<String> = ["Visual Studio Code", "Cursor", "Windsurf", "Zed"]
    private static let chats: Set<String> = ["Mail", "Messages", "Slack", "Discord", "WhatsApp", "Microsoft Teams", "Telegram", "Signal", "Microsoft Outlook", "Claude", "ChatGPT"]
    private static let calls = ["zoom", "teams", "facetime", "webex", "discord", "meet"]

    /// Apps whose windows go by another name than the app itself.
    private static let owners = ["Code": "Visual Studio Code", "iTerm2": "iTerm"]

    // MARK: Reading

    private struct Reader {
        let apps: [String], windows: [String], front: String, now: Date, last: Action?
        var actions: [Action] = [], says: [String] = []
        private var app: String          // In front once the steps so far are done; empty if that can't be known
        private var opened: String?      // Opened by an earlier part, so “it” means this
        private let title: String

        init(apps: [String], windows: [String], front: String, now: Date, last: Action?) {
            (self.apps, self.windows, self.front, self.now, self.last) = (apps, windows, front, now, last)
            app = front == "none" ? "" : Self.app(of: front)
            title = front.components(separatedBy: " “").dropFirst().joined(separator: " “").lowercased()
        }

        private static func app(of window: String) -> String { let a = window.components(separatedBy: " “")[0]; return Quick.owners[a] ?? a }
        private static func key(_ s: String) -> String { String(s.lowercased().filter { $0.isLetter || $0.isNumber }) }

        private mutating func act(_ kind: Action.Kind, _ text: String, target: String = "", tool: Tool? = nil, to: String? = nil) {
            var a = Action(left: "", action: kind, target: target, risky: false, text: text)
            (a.tool, a.to) = (tool, to)
            actions.append(a)
        }
        private mutating func key(_ k: String, _ say: String) -> Bool { act(.key, k, target: app); says.append(say); return true }
        private mutating func use(_ t: Tool, _ text: String, to: String? = nil) -> Bool { act(.use, text, tool: t, to: to); return true }

        mutating func read(_ whole: String) -> Bool {
            var s = Quick.cut(Quick.polite, whole)
            if s.hasSuffix("."), !s.hasSuffix("..") { s.removeLast() }
            if let g = Quick.all(#"(?:type|dictate)(?: in| out)?,?:? (?:“([^“”]+)”|"([^"]+)")\.?"#, s) { return literal(g[1] + g[2], quoted: true) }
            let full = NSRange(location: 0, length: (s as NSString).length)
            let cuts = Quick.regex(#"(?:[.;!?] +|, *(?:and +)?(?:then +)?| +and +then +| +and +| +then +)(?=(?:"# + Quick.verbs + #")\b)"#).matches(in: s, range: full)
            var at = 0, parts: [String] = []
            for m in cuts { parts.append((s as NSString).substring(with: NSRange(location: at, length: m.range.location - at))); at = m.range.upperBound }
            parts.append((s as NSString).substring(from: at))
            guard parts.count <= 5 else { return false }
            for (i, p) in parts.enumerated() {
                let c = Quick.cut(Quick.polite, p.trimmingCharacters(in: .whitespaces))
                if c.isEmpty { if i == 0, parts.count > 1 { continue }; return false }
                if words(c) { continue }  // Things said word for word keep theirs
                let plain = Quick.cut(Quick.thanks, c.trimmingCharacters(in: CharacterSet(charactersIn: " ,!?"))).trimmingCharacters(in: CharacterSet(charactersIn: " ,!?"))
                guard !plain.isEmpty, clause(plain) else { return false }
            }
            return true
        }

        private mutating func clause(_ c: String) -> Bool {
            edit(c) || page(c) || window(c) || launch(c) || device(c) || answer(c) || web(c) || press(c) || elsewhere(c)
        }

        // MARK: Word for word

        private mutating func words(_ c: String) -> Bool {
            if let g = Quick.all(#"(?:type|dictate)(?: in| out)?,? (the (?:words?|text|phrase) |exactly )?(.+)"#, c) { return literal(g[2], quoted: !g[1].isEmpty) }
            let q = Quick.cut(#"(?:,? (?:please|for me|thanks|thank you))+[?!]?$"#, c).trimmingCharacters(in: CharacterSet(charactersIn: " ?!"))
            let found = Quick.all(#"(?:do |run )?(?:a |an )?(?:web|google|internet|online) search for (.+)"#, q) ?? Quick.all(#"search (?:the web|the internet|online|google|on google|on the web) for (.+)"#, q)
                ?? Quick.all(#"(?:search for|look up|look for) (.+?) (?:online|on google|on the web|on the internet)"#, q)
                ?? (Quick.sites[q.lowercased()] == nil ? Quick.all(#"google (?!(?:docs?|drive|maps?|calendar|sheets?|slides|photos|meet|chat|chrome|translate|play|news|analytics|ads|search|home|earth|fi|keep|forms|classroom|cloud|workspace|account|assistant|voice|lens|pay|wallet)\b)(.+)"#, q) : nil)
                ?? (opened.map(Apps.browsers.contains) == true || browser && actions.last?.text == "cmd+t" ? Quick.all(#"search for (.+)"#, q) : nil)
            guard let x = found?[1], !Quick.has(#"\b(this|that|these|those|it|he|she|they|him|her|his|them|their|my)\b"#, x) else { return false }
            return open(x, in: nil)
        }

        private mutating func literal(_ text: String, quoted: Bool) -> Bool {
            let nowhere: Set<String> = ["", "Finder", "System Settings"]
            guard !nowhere.contains(app), opened == nil, !text.isEmpty else { return false }  // Which note, which message? Not ours to guess
            if !quoted {
                guard !Quick.has(#"^(a|an|the|my|your|his|her|their|our|up|back|something|anything|what|whatever|that|this|it|who|how|why|when|where|some|another|one|both|all|faster|slower)\b"#, text),
                      !Quick.has(#"\b(in|into|on|onto|at|to|under|next to|after|before|below|above|from) (the|my|this|that|a|an|her|his|their)\b"#, text), text.range(of: #"\bto [A-Z]"#, options: .regularExpression) == nil,
                      !Quick.has(#"\b(new ?line|comma|period|full stop|exclamation|question mark|quote|colon|again|please|thanks|thank you|for me)$|\b(new ?line|comma|question mark|password)\b"#, text) || Quick.has(#"^(thanks|thank you)\b.* .*[^, ]$"#, text) && !Quick.has(#"(please|for me)$"#, text) else { return false }
            }
            act(.type, text, target: app)
            says.append("Typed it.")
            return true
        }

        // MARK: The front app

        private var docs: Bool { ["google docs", "google sheets", "google slides", "notion", "figma"].contains { title.contains($0) } }
        private var browser: Bool { Apps.browsers.contains(app) }

        private mutating func edit(_ c: String) -> Bool {
            guard !app.isEmpty else { return false }
            let it = "(?: (?:it|this|that|the selection|the selected text|selected text))?"
            if Quick.all("undo", c) != nil {
                if let last, [.use, .window, .open_app].contains(last.action) { return false }  // They may mean that instead
                return key("cmd+z", "Undone.")
            }
            if Quick.all("redo", c) != nil { return key("cmd+shift+z", "Redone.") }
            if Quick.all("copy" + it, c) != nil { return key("cmd+c", "Copied.") }
            if Quick.all("cut" + it, c) != nil { return key("cmd+x", "Cut.") }
            if Quick.all("paste" + it + "(?: here| in here| in)?", c) != nil { return key("cmd+v", "Pasted.") }
            if Quick.all("select (?:all|everything|all of it|all the text|all text)", c) != nil { return key("cmd+a", "Selected everything.") }
            if Quick.all("save(?: (?:it|this|the file|this file|the document|this document|my work|my changes|the changes))?", c) != nil {
                return !browser && !Quick.chats.contains(app) && !["Finder", "Photos", "System Settings"].contains(app) && key("cmd+s", "Pressed Save.")
            }
            if Quick.all("print(?: (?:it|this|this page|the page|this document|the document))?", c) != nil {
                return !Quick.editors.contains(app) && !Quick.chats.contains(app) && !["Finder", "Figma"].contains(app) && key("cmd+p", "Here is the print window.")
            }
            let here = "(?:on|in) (?:this|the) (?:page|document|file|doc|webpage)"
            if let g = Quick.all("(?:find|search for|look for) (the (?:word|words|phrase|text) )?(.+?) " + here, c) ?? Quick.all("find (the (?:word|phrase) )(.+)", c) ?? Quick.all("search (?:this|the) (?:page|document|file|doc|webpage) for (the (?:word|words|phrase) )?(.+)", c) {
                let x = g[2].trimmingCharacters(in: CharacterSet(charactersIn: " “”\""))
                guard browser || ["Preview", "TextEdit", "Pages", "Microsoft Word", "Xcode", "Notes"].contains(app) || Quick.editors.contains(app), !docs, x.count < 60, !x.isEmpty,
                      !g[1].isEmpty || !Quick.has(#"^(the|a|an|my|where|what|which|how|who|all|any|every|everything|some|something|it|this|that|out|me)\b"#, x) else { return false }
                act(.key, "cmd+f", target: app)
                act(.type, x, target: app)
                says.append("Looking for “\(x)”.")
                return true
            }
            return false
        }

        private mutating func page(_ c: String) -> Bool {
            let a = "(?:(?:a|an|one|the) )?", nav = !docs && (browser || app == "Finder")
            // Tabs
            let tabs = browser || app == "Finder" || Quick.terminals.contains(app)
            if tabs {
                let odd = ["Arc", "Vivaldi", "Opera", "Zen", "Dia"].contains(app)  // Ctrl+Tab there goes by last use
                let step = app == "Firefox" ? ("cmd+option+right", "cmd+option+left") : Quick.terminals.contains(app) ? ("cmd+shift+]", "cmd+shift+[") : ("ctrl+tab", "ctrl+shift+tab")
                if Quick.all("(?:open(?: up)? |create |make |give me |start |add )?" + a + "(?:new|another|blank|fresh) tab", c) != nil { return key("cmd+t", "New tab.") }
                if Quick.all("(?:close|shut) (?:(?:this|the|the current|current|my current) )?tab", c) != nil { return key("cmd+w", "Closed the tab.") }
                let to = "(?:(?:go|switch|move|jump)(?: over)? to )?(?:the )?"
                if !odd, Quick.all(to + "next tab(?: over)?", c) != nil { return key(step.0, "Next tab.") }
                if !odd, Quick.all(to + "(?:previous|prior) tab", c) != nil { return key(step.1, "Previous tab.") }
                if browser, Quick.all("(?:re-?open|bring back|undo closing) (?:(?:the|that|my) )?(?:last |previous |most recent )?(?:closed )?tab(?: (?:that |which )?i (?:just )?closed)?", c) != nil { return key("cmd+shift+t", "Reopened the tab.") }
                if Quick.all("(?:open(?: up)? |create |make |give me )?" + a + "(?:new|another) window", c) != nil { return key("cmd+n", "New window.") }
            }
            // Pages
            if (nav || ["System Settings", "App Store"].contains(app)) && !docs {
                let one = "(?: (?:a|one) page| to the (?:previous|last) page)?"
                if Quick.all("(?:go )?back" + one, c) != nil { return key("cmd+[", "Went back.") }
                if Quick.all("(?:go )?forwards?(?: (?:a|one) page)?", c) != nil { return key("cmd+]", "Went forward.") }
            }
            if browser, Quick.all("(?:refresh|reload)(?: (?:(?:the|this|the current) )?(?:page|tab|site|website|webpage))?(?: again)?", c) != nil { return key("cmd+r", "Refreshed.") }
            // Scrolling
            guard !app.isEmpty else { return false }
            func scroll(_ up: Bool, _ n: Int) -> [Action] { (0..<n).map { _ in Action(left: "", action: .scroll, target: app, risky: false, x: 500, y: 500, text: up ? "up" : "down") } }
            if let g = Quick.all("scroll (?:the page |this |the window )?(up|down)((?: (?:a bit|a little bit|a little|a tad|some|more|further|again|slowly|here))*)", c) { actions += scroll(g[1].lowercased() == "up", 1); says.append("Scrolled."); return true }
            if let g = Quick.all("(?:scroll |go |move )?(up|down) (?:a|one|another|a whole|a full) (?:page|screen)", c) ?? Quick.all("page (up|down)", c) ?? Quick.all("scroll (up|down) a lot(?: more)?", c) { actions += scroll(g[1].lowercased() == "up", 3); says.append("Scrolled."); return true }
            if let g = Quick.all("(?:scroll|go|jump)(?: (?:all the way|right|straight|back|up|down))* to the (?:very )?(top|bottom)(?: of (?:the|this) (?:page|document|file|window))?", c) ?? Quick.all("scroll (?:all|right) the way (up|down)", c) ?? Quick.all("scroll to the (start|beginning|end)(?: of (?:the|this) (?:page|document|file))?", c) {
                guard !docs, browser || ["Preview", "Finder", "Terminal", "TextEdit"].contains(app) else { return false }
                let up = ["top", "up", "start", "beginning"].contains(g[1].lowercased())
                return key(up ? "home" : "end", up ? "At the top." : "At the bottom.")
            }
            return false
        }

        /// “… in Safari”, for things that happen in an app's window.
        private mutating func elsewhere(_ c: String) -> Bool {
            guard let g = Quick.all("(.+?) (?:in|on) (?:the )?(.+)", c), let other = resolve(g[2]), other == app || windows.contains(where: { Self.app(of: $0) == other }) else { return false }
            if other != app { act(.open_app, other, target: other); (app, opened) = (other, other) }
            return page(g[1])
        }

        // MARK: Windows

        private enum Aim { case front, named([String]) }

        /// The windows meant, or nil. An app with several is left to the model.
        private func aim(_ o: String) -> Aim? {
            let o = o.lowercased()
            if Quick.all("|it|this|this one|(?:(?:this|the|the current|current|my current|the front) )?window", o) != nil { return .front }
            if Quick.all("(?:all )?(?:of )?(?:the |my )?(?:open )?windows|everything", o) != nil { return o == "windows" || o.contains("window") && !o.contains("all") ? nil : .named(windows) }
            let name = Quick.all("(?:the |my )?(.+?)(?:'s)?( window)?", o)!
            if let a = resolve(name[2].isEmpty ? o : name[1]) {
                if a == opened { return .named([a]) }
                let w = windows.filter { Self.app(of: $0) == a }
                return w.count == 1 ? .named(w) : nil
            }
            guard !name[2].isEmpty, name[1].count > 3 else { return nil }
            let want = name[1].split(separator: " "), w = windows.filter { w in let t = w.components(separatedBy: " “").dropFirst().joined().lowercased(); return want.allSatisfy { t.contains($0) } }
            return w.count == 1 ? .named(w) : nil
        }

        private mutating func window(_ c: String) -> Bool {
            var verb = "", object = ""
            let full = "full[ -]?screen(?: mode)?"
            if let g = Quick.all("minimi[sz]e(?: (.+))?", c) { (verb, object) = ("minimize", g[1]) }
            else if let g = Quick.all("maximi[sz]e(?: (.+))?", c) { (verb, object) = ("maximize", g[1]) }
            else if let g = Quick.all("make (.+) fill the (?:whole )?screen", c) { (verb, object) = ("maximize", g[1]) }
            else if Quick.all("(?:exit|leave|get out of|come out of|turn off|end|stop) " + full, c) != nil { verb = "exit fullscreen" }
            else if let g = Quick.all("(?:make|put|set|take) (.+?) (?:in |into |to |go )?" + full, c) { (verb, object) = ("fullscreen", g[1]) }
            else if Quick.all("(?:go |enter |go into |switch to |turn on )?" + full, c) != nil { verb = "fullscreen" }
            else if let g = Quick.all("(?:unminimi[sz]e|unmaximi[sz]e|restore) (.+)", c) { (verb, object) = ("restore", g[1]) }
            else if let g = Quick.all("(?:close|shut) (.+)", c) {
                (verb, object) = ("close", g[1])
                if ["it", "this", "this one", "everything"].contains(object.lowercased()) || object.lowercased().contains("windows") { return false }  // The tab? The message?
            } else if Quick.all("hide (?:this(?: app| window)?|it)", c) != nil, !app.isEmpty { defer { app = "" }; return key("cmd+h", "Hidden.") }
            guard !verb.isEmpty else { return false }
            if verb == "restore", let a = resolve(object) {  // Minimized windows aren't in the list, so macOS will look
                act(.window, verb, target: a)
                says.append("\(a) is back.")
                (app, opened) = (a, a)
                return true
            }
            guard let aim = aim(object) else { return false }
            var names: [String]
            switch aim {
            case .front:
                guard let one = opened ?? (app.isEmpty || front == "none" ? nil : front) else { return false }
                // Full screen for a film means the player's own button.
                if verb == "fullscreen", opened == nil, !object.contains("window"), ["youtube", "netflix", "vimeo", "twitch", "video", "disney", "prime"].contains(where: { title.contains($0) }) { return false }
                names = [one]
            case .named(let n): names = n
            }
            guard !names.isEmpty, names.count == 1 || verb == "minimize", names.count <= 12 else { return false }
            for n in names { act(.window, verb, target: n) }
            let who = names.count > 1 ? "Everything" : Self.app(of: names[0])
            says.append(["minimize": "\(who) is minimized.", "maximize": "\(who) is maximized.", "fullscreen": "\(who) is full screen.", "exit fullscreen": "\(who) is no longer full screen.", "restore": "\(who) is back.", "close": "Closed the \(who) window."][verb]!)
            if ["minimize", "close"].contains(verb) { if names.contains(where: { Self.app(of: $0) == app }) { (app, opened) = ("", nil) } } else { app = Self.app(of: names[0]) }
            return true
        }

        // MARK: Apps

        private mutating func launch(_ c: String) -> Bool {
            if let g = Quick.all("(?:quit|exit)(?: out of)? (.+)", c) {
                let list = g[1].lowercased() == "this app" || g[1].lowercased() == "the current app" ? (app.isEmpty ? nil : [app]) : names(g[1])
                guard let list, !list.contains("Finder"), !list.contains("Skylight") else { return false }
                for a in list { _ = use(.app_quit, a); if a == app { (app, opened) = ("", nil) } }
                return true
            }
            var object = "", loose = true
            if let g = Quick.all("(?:open(?: up)?|launch|start(?: up)?|switch(?: over)? to|bring up|pull up|bring back) (.+)", c) { object = g[1]; if c.lowercased().hasPrefix("start"), Quick.common.contains(object.lowercased()) { return false } }
            else if let g = Quick.all("bring (.+?) (?:forward|to the front)", c) { object = g[1] }
            else if let g = Quick.all("go(?: over)? to (.+)", c) { (object, loose) = (g[1], false) }
            guard !object.isEmpty else { return false }
            if !loose, Quick.common.contains(object.lowercased()) { return false }  // Perhaps a place in the app they are in
            guard let list = names(object) else { return false }
            for a in list { act(.open_app, a, target: a) }
            says.append("Opened \(list.formatted(.list(type: .and).locale(Locale(identifier: "en_US")))).")
            (app, opened) = (list.last!, list.last!)
            return true
        }

        private func names(_ s: String) -> [String]? {
            if let one = resolve(s) { return [one] }
            let parts = s.replacingOccurrences(of: #",? and |, "#, with: "\n", options: [.regularExpression, .caseInsensitive]).components(separatedBy: "\n")
            guard parts.count > 1, parts.count <= 5 else { return nil }
            let found = parts.compactMap(resolve)
            return found.count == parts.count ? found : nil
        }

        private static let nicknames = ["vscode": "Visual Studio Code", "code": "Visual Studio Code", "systempreferences": "System Settings", "zoom": "zoom.us", "quicktime": "QuickTime Player", "finalcut": "Final Cut Pro", "logic": "Logic Pro", "davinci": "DaVinci Resolve",
                                        "brave": "Brave Browser", "itunes": "Music", "applemusic": "Music", "imessage": "Messages", "excode": "Xcode", "chrome": "Google Chrome", "calender": "Calendar", "appstore": "App Store"]

        /// A known app, as macOS calls it.
        private func resolve(_ spoken: String) -> String? {
            var s = spoken.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " ,\"“”?!"))
            var sure = false
            if let a = apps.first(where: { Self.key($0) == Self.key(s) && s.hasSuffix(" app") }) { return a }  // “What's app”
            for end in [" application", " app"] where s.hasSuffix(end) && s != "the app" { s.removeLast(end.count); sure = true }
            if s.hasPrefix("the ") { s.removeFirst(4); if !sure, !["calendar", "app store", "finder", "terminal", "calculator", "system settings", "activity monitor"].contains(s) { return nil } }
            if s.hasPrefix("my ") { s.removeFirst(3); if !sure, !["calendar", "notes", "reminders", "photos", "contacts", "messages", "mail"].contains(s) { return nil } }
            let k = Self.key(s)
            guard k.count > 1, s.split(separator: " ").count <= 4 else { return nil }
            if !sure, ["drafts", "home", "things", "spaces", "phone", "tips", "code"].contains(k) { return nil }  // Also everyday words
            if let a = apps.first(where: { Self.key($0) == k }) { return a }
            if let n = Self.nicknames[k], let a = apps.first(where: { $0.caseInsensitiveCompare(n) == .orderedSame }) { return a }
            /// “Microsoft Word” is also “word”, and “Adobe Photoshop 2026” is “photoshop”.
            func short(_ a: String) -> String { Self.key(Quick.cut(#"^(google|microsoft|adobe|apple) | (20\d\d|\d+)$"#, a)) }
            let same = apps.filter { short($0) == k }
            if same.count == 1 { return same[0] }
            guard same.isEmpty else { return nil }
            // Misheard: one or two letters off, only one app it could be, and not a word in its own right.
            guard k.count >= 5 else { return nil }
            let near = apps.filter { a in
                [Self.key(a), short(a)].contains { n in n.first == k.first && n.count >= 5 && n + "s" != k && k + "s" != n && Self.distance(n, k) <= (min(n.count, k.count) >= 9 ? 2 : 1) }
            }
            return near.count == 1 && !Quick.isWord(k) ? near[0] : nil
        }

        private static func distance(_ a: String, _ b: String) -> Int {
            let a = Array(a), b = Array(b)
            if abs(a.count - b.count) > 2 { return 9 }
            var row = Array(0...b.count)
            for i in 1...a.count {
                var left = row[0]
                row[0] = i
                for j in 1...b.count { let up = row[j]; row[j] = min(up + 1, row[j - 1] + 1, left + (a[i - 1] == b[j - 1] ? 0 : 1)); left = up }
            }
            return row[b.count]
        }

        // MARK: The Mac itself

        private mutating func device(_ c: String) -> Bool {
            let call = ([app] + windows).map { $0.lowercased() }.contains { w in Quick.calls.contains { w.hasPrefix($0) } } || title.contains("meet")
            let what = "(?:the |my )?(?:volume|sound)", more = "(?: (?:a bit|a little|a little bit|some|more))?"
            for (w, name) in [(what, "volume"), ("(?:the |my )?(?:screen |display )?brightness", "brightness")] {
                if let g = Quick.all("(?:turn )?" + w + " (up|down)" + more, c) ?? Quick.all("turn (up|down) " + w + more, c) { return use(.system, "\(name) \(g[1].lowercased())") }
                if let g = Quick.all("(increase|raise|decrease|lower|reduce) " + w + more, c) { return use(.system, "\(name) \(["increase", "raise"].contains(g[1].lowercased()) ? "up" : "down")") }
                if Quick.all("(?:turn )?" + w + " (?:all the way up|to (?:the )?max(?:imum)?)", c) != nil { return use(.system, "\(name) 100") }
                if let g = Quick.all("(?:set |turn |put )?" + w + "(?: up| down)?(?: to| at)? ([0-9]+|[a-z]+(?:[ -][a-z]+)??)( ?%| percent)?", c), let n = Span.number(g[1]), n == n.rounded(), n <= 100, n > 10 || !g[2].isEmpty { return use(.system, "\(name) \(Int(n))") }
            }
            if let g = Quick.all("(mute|unmute)( (?:the |my |this )?(?:volume|sound|mac|computer|speakers?|audio))?", c), !call || Quick.has("volume|mac|computer|speaker", g[2]) { return use(.system, g[1].lowercased()) }
            if let g = Quick.all("(?:turn|switch) (?:the |my )?(?:sound|volume|audio) (on|off)|(?:turn|switch) (on|off) (?:the |my )?(?:sound|volume|audio)", c), !call { return use(.system, (g[1] + g[2]).lowercased() == "off" ? "mute" : "unmute") }
            if let g = Quick.all("(?:turn|switch) (on|off) (dark|light) mode|(?:turn|switch) (dark|light) mode (on|off)", c) { return use(.system, "dark " + ((g[1] + g[4]).lowercased() == "on" ? (g[2] + g[3]).lowercased() == "dark" ? "on" : "off" : (g[2] + g[3]).lowercased() == "dark" ? "off" : "on")) }
            if let g = Quick.all("(enable|activate|disable|deactivate) dark mode", c) { return use(.system, g[1].lowercased().hasSuffix("able") && g[1].lowercased() != "disable" || g[1].lowercased() == "activate" ? "dark on" : "dark off") }
            if let g = Quick.all("(?:switch|change|go)(?: back)? to (dark|light) mode", c) { return use(.system, g[1].lowercased() == "dark" ? "dark on" : "dark off") }
            if Quick.all("toggle dark mode", c) != nil { return use(.system, "dark toggle") }
            if Quick.all("lock (?:the |my |this )?(?:screen|mac|computer|laptop|macbook)", c) != nil { return use(.system, "lock") }
            if Quick.all("what(?:'s| is) (?:my|the) battery(?: level| percentage| at)?|how much battery (?:do i have(?: left)?|is left|have i got(?: left)?)|battery (?:level|percentage)", c) != nil { return use(.system, "battery") }

            let song = "(?:song|track)"
            if Quick.all("pause(?: (?:(?:the|this|my) )?(?:music|" + song + "|playback|video|podcast|audio))?", c) != nil || Quick.all("stop (?:(?:the|this|my) )?(?:music|" + song + "|playback)|stop playing(?: music)?|turn off (?:the |my )?music|turn (?:the |my )?music off", c) != nil { return !call && use(.media, "pause") }
            if Quick.all("(?:play|resume|unpause|continue)(?: playing)? (?:(?:the|my) )?(?:music|playback)|resume (?:the |this )?" + song, c) != nil { return !call && use(.media, "play") }
            if Quick.all("(?:play |skip to |go to )?(?:the )?next " + song + "|skip (?:(?:this|the) )?" + song, c) != nil { return use(.media, "next") }
            if Quick.all("(?:play |go back to |go to )?(?:the )?previous " + song + "|(?:go )?back (?:a|one) " + song, c) != nil { return use(.media, "previous") }
            if Quick.all("what(?:'s| is)(?: currently)? playing|what (?:song|track) is (?:this|playing|that)|what(?:'s| is) this song(?: called)?", c) != nil { return use(.media, "playing") }

            let count = #"((?:[a-z0-9.]+[ -]){0,5}?(?:hours?|minutes?|mins?|seconds?|secs?)(?:(?: and)?(?: [a-z0-9]+)+ (?:minutes?|seconds?)| and a half)?)"#
            if let g = Quick.all("(?:set |start |create |make |give me )?(?:me )?(?:a |an |another )?timer (?:for|of) " + count, c) ?? Quick.all("(?:set |start |create |make |give me )(?:me )?(?:a |an |another )?" + count + "[ -]timer", c) {
                guard let d = Span.parse(g[1]), d.rest.isEmpty else { return false }
                return use(.timer, Span.say(d.seconds))
            }
            if Quick.all("(?:cancel|stop|clear|turn off) (?:the |my )?timer", c) != nil { return use(.timer, "cancel") }
            if Quick.all("how (?:much time|long|much)(?: is| do i have)? left on (?:the |my )?timer", c) != nil { return use(.timer, "") }
            if Quick.all("(?:what(?:'s| is) (?:on|in)|read(?: me)?|show me) (?:my|the) clipboard", c) != nil { return use(.clipboard, "") }
            return false
        }

        private mutating func answer(_ c: String) -> Bool {
            let f = DateFormatter()
            f.locale = Locale.current
            if Quick.all("(?:tell me |do you know )?(?:what time is it|what time it is|what(?:'s| is) the time|what the time is|the time)", c) != nil {
                (f.dateStyle, f.timeStyle) = (.none, .short)
                says.append("It's \(f.string(from: now)).")
                return true
            }
            if Quick.all("(?:tell me )?(?:what(?:'s| is) (?:the|today's|the current) date(?: today)?|what day is it(?: today)?|what day is today|what(?:'s| is) today|today's date|the date)", c) != nil {
                (f.dateStyle, f.timeStyle) = (.full, .none)
                says.append("It's \(f.string(from: now)).")
                return true
            }
            let sum = Quick.cut(#"^(?:what(?:'s| is| are)|how much is|calculate|work out|compute) "#, c)
            guard sum != c || Quick.has(#"^(?:how many|convert) "#, c), Quick.has(#"[a-z%*+×÷^]| [-/] "#, sum), let a = Calc.answer(sum) else { return false }  // “What's 9/11?” isn't a sum
            says.append(a.contains(" is ") ? a + "." : "It's \(a).")
            return true
        }

        // MARK: Web

        private mutating func web(_ c: String) -> Bool {
            guard let g = Quick.all("(?:open(?: up)?|go to|visit|take me to|navigate to|browse to|pull up|bring up|load) (.+?)(?: in (?:a new tab|(.+)))?", c) else { return false }
            let s = g[1].replacingOccurrences(of: " dot ", with: ".", options: .caseInsensitive), site = Quick.sites[s.lowercased()]
            if site != nil, windows.contains(where: { $0.lowercased().contains(s.lowercased()) }) { return false }  // It's already open, so that one may be meant
            guard let address = site ?? (Web.address(s) != nil ? s : nil) else { return false }
            if g[2].isEmpty { return open(address, in: nil) }
            guard let b = resolve(g[2]), Apps.browsers.contains(b) else { return false }
            return open(address, in: b)
        }

        /// A browser opened or a tab made just for this is part of the same step.
        private mutating func open(_ what: String, in browser: String?) -> Bool {
            var to = browser
            if actions.last?.action == .key, actions.last?.text == "cmd+t" { actions.removeLast(); says.removeLast(); if self.browser { to = to ?? (opened == nil ? nil : app) } }
            if let a = actions.last, a.action == .open_app, Apps.browsers.contains(a.text ?? "") { to = to ?? a.text; actions.removeLast(); says.removeLast() }
            (app, opened) = (to ?? "", to)
            return use(.web, what, to: to)
        }

        // MARK: Keys

        private static let names = ["return": "return", "enter": "return", "escape": "escape", "esc": "escape", "tab": "tab", "space": "space", "space bar": "space", "spacebar": "space", "backspace": "delete", "delete": "delete",
                                    "up": "up", "down": "down", "left": "left", "right": "right", "up arrow": "up", "down arrow": "down", "left arrow": "left", "right arrow": "right", "arrow up": "up", "arrow down": "down", "arrow left": "left", "arrow right": "right",
                                    "page up": "pageup", "page down": "pagedown", "home": "home", "end": "end", "comma": ",", "period": ".", "slash": "/", "plus": "=", "minus": "-", "equals": "="]

        private mutating func press(_ c: String) -> Bool {
            guard !app.isEmpty, let g = Quick.all("(?:press|hit|push)(?: on)?( the)? (.+?)( key| keys)?(?: (once|twice|[a-z0-9]+ times))?", c) else { return false }
            var mods: [String] = [], rest = g[2].lowercased().replacingOccurrences(of: #"( and | plus |\+|-(?=.))"#, with: " ", options: .regularExpression)
            while let m = Quick.all("(command|cmd|control|ctrl|option|alt|shift) (.+)", rest) {
                mods.append(["command": "cmd", "control": "ctrl", "alt": "option"][m[1]] ?? m[1]); rest = m[2].trimmingCharacters(in: .whitespaces)
            }
            let single = rest.count == 1 && rest.first!.isASCII && (rest.first!.isLetter || rest.first!.isNumber)
            guard let k = Self.names[rest] ?? (single ? rest : nil), Set(mods).count == mods.count else { return false }
            if mods.isEmpty, ["delete", "backspace", "home", "end", "up", "down", "left", "right", "period", "comma", "slash", "plus", "minus", "equals"].contains(rest) || single, g[3].isEmpty { return false }  // Maybe a button of that name
            if mods == ["ctrl"], single, !Quick.terminals.contains(app) { return false }  // Windows habit: they may mean command
            let combo = (["cmd", "ctrl", "option", "shift"].filter(mods.contains) + [k]).joined(separator: "+")
            guard Gate.kind(key: combo, window: front, typed: true) == nil, Gate.kind(key: combo, window: app, typed: true) == nil else { return false }
            let times = g[4].isEmpty || g[4].lowercased() == "once" ? 1 : g[4].lowercased() == "twice" ? 2 : Span.number(g[4].lowercased().replacingOccurrences(of: " times", with: "")).map { Int($0) } ?? 0
            guard (1...10).contains(times) else { return false }
            for _ in 0..<times { act(.key, combo, target: app) }
            says.append("Pressed \(g[2]).")
            if !mods.isEmpty, ["q", "w", "m", "h", "tab", "space"].contains(k) { (app, opened) = ("", nil) }
            return true
        }
    }

    /// macOS's own word list. Without it, nothing counts as misheard.
    private static let dictionary = try? Data(contentsOf: URL(fileURLWithPath: "/usr/share/dict/words"), options: .mappedIfSafe)
    private static func isWord(_ w: String) -> Bool {
        guard let dictionary else { return true }
        func listed(_ s: String) -> Bool { dictionary.range(of: Data("\n\(s)\n".utf8)) != nil }
        return listed(w) || (w.hasSuffix("s") && listed(String(w.dropLast()))) || (w.hasSuffix("ed") && listed(String(w.dropLast(2))))
    }
}

// MARK: Asking Claude or Codex

extension Quick {
    struct Ask: Equatable { var who: Advisor, question: String, selection = false }

    /// How a question starts. Anything else after the name may be a surname, a place or a person's errand.
    private static let opens = #"^(?:please )?(?:(?:what|who|when|where|why|how|which|that)(?:'s|'re)?|whose|is|isn't|are|aren't|was|were|do|does|did|can|could|should|would|will|has|have|if|whether|about|for(?! me\b)|"# + thinks + #")\b.*\w"#
    /// What it can do with words alone. The rest needs the Mac.
    private static let thinks = "explain|describe|define|compare|suggest|recommend|brainstorm|tell me|teach me|give me|list|name|come up with|help me (?:understand|think|decide|choose|pick|figure out|work out)|think of|convert|calculate|estimate|work out|figure out|spell|write|draft|outline|find out|look up|check (?:if|whether)|" + reads
    private static let reads = "translate|summari[sz]e|proofread|rewrite|rephrase|reword|improve|shorten|simplify|correct"
    private static let selected = #"\b(?:the|this|my) (?:selected|highlighted) (?:text|words?|sentences?|paragraphs?|passage|part|code)\b|\bthis text\b|\b(?:my|this) (?:text )?selection\b(?! (?:of|process|criteria)\b)|\b(?:the text|what) (?:i|i've|i have) (?:just )?(?:selected|highlighted)\b"#

    /// “Ask Claude how …”: the question word for word, and whole, as “and” and “then” belong to it.
    static func ask(_ text: String, of on: Set<Advisor>) -> Ask? {
        guard !on.isEmpty, text.count <= 4000 else { return nil }
        let whole = cut(polite, text.trimmingCharacters(in: .whitespacesAndNewlines)), name = "(claude?|codex|code x)"
        var who = "", q = "", free = false
        if let g = all("ask " + name + #"(?:\s*([:,])\s*|\s+)([\s\S]+)"#, whole) { (who, q, free) = (g[1], g[3], g[2] == ":") }
        else if let g = all("what (?:does|do|would) " + name + #" think (?:of|about) [\s\S]+"#, whole) { (who, q, free) = (g[1], whole, true) }
        guard let to = who.isEmpty ? nil : who.lowercased().hasPrefix("cl") ? Advisor.claude : .codex, on.contains(to) else { return nil }
        if !free, let g = all(#"to ([\s\S]+)"#, q) {
            guard has("^(?:" + thinks + #")\b"#, g[1]) else { return nil }
            q = g[1]
        }
        // From here on only a copy is looked at
        var s = q.replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        guard has(free ? #"\w\W+\w"# : opens, s), s.split(separator: " ").count > 1 else { return nil }
        s = s.replacingOccurrences(of: #"“[^”]*”|"[^"]*""#, with: "“”", options: .regularExpression)
        let how = has(#"^(?:how|why|where|can|could|is there|what's the (?:best|easiest|fastest) way)\b"#, s), selection = has(selected, s)
        if selection, how { return nil }  // “How do I copy the selected text in Vim?” is about any text
        s = cut(selected, s)
        guard !person(s), !unseen(s, how: how, given: selection), !(how ? moreHow(s) : more(s)) else { return nil }
        return Ask(who: to, question: q, selection: selection)
    }

    /// Someone called Claude, asked about someone else.
    private static func person(_ s: String) -> Bool { has(#"^\W*(?:[\w']+ ){0,2}(?:he|she|he's|she's|he'd|she'd|his|her|him|they're)\b"#, s) }

    /// Speaks of something only on this Mac.
    private static func unseen(_ s: String, how: Bool, given: Bool) -> Bool {
        if has(#"\bthis\b(?! (?:week|weekend|month|year|morning|afternoon|evening|summer|winter|spring|fall|autumn|season|quarter|decade|century)\b)|\bthese\b(?! days\b)|\bthose\b(?! (?:who|that|with)\b)|\bhere\b|\bhere's\b"#, s) { return true }
        // Mostly “that” only joins (“the film that won”, “is it true that”)
        if has(#"^that\b|\bthat(?:'s)?(?=\W*$|[,;:?!.])|\bthat (?:page|text|error|message|email|file|window|tab|code|one|thing|link|article|picture|image|word|sentence|paragraph|bug|line)\b|\b(?:is|are|was|do|does|did|can|could|will|would|should|explain|describe|define|about|of|fix|like|to|with|for|in|on|from|what|why|how|where|when|translate|summari[sz]e|proofread|rewrite|rephrase|improve|shorten|simplify|correct|compare|mean|means) that\b"#, s) { return true }
        if has(#"\bon ?screen\b|\b(?:my|the) screen (?:says?|shows?)\b|\b(?:on|in) (?:my|the) (?:screen|display|front|window|page|tab)\b|\bi'm (?:looking at|seeing|reading|working on|writing)\b|\bi am (?:looking at|seeing|reading|working on|writing)\b|\bi (?:just )?(?:copied|pasted|opened|wrote)\b|\bthe (?:open|current|front) (?:page|tab|file|document|window|email|app)\b|\b(?:above|below|attached)\W*$"#, s) { return true }
        if !how, has(#"\bmy (?:\w+ )?(?:calendar|inbox|e?mails?|messages?|reminders|notes?|files?|folders?|desktop|downloads|documents?|screen|clipboard|contacts|photos|tabs?|browser|page|repo|repository|code|project|tests?|essay|draft|presentation|spreadsheet)\b|\b(?:the|my) clipboard\b"#, s) { return true }
        if has("^(?:" + thinks + #"|about|for|if|whether) (?:it|them)\b|^(?:what|why|how|where) (?:it|they) (?:means?|says?|does|do|is|are)\b"#, s) { return true }
        return !given && has("^(?:" + reads + ") (?:the|my|our|its?|everything|all)\\b", s)
    }

    /// Wants something done on the Mac as well, or somewhere else.
    private static func more(_ s: String) -> Bool {
        if has(#"\b(?:and|then) (?:then |also )?(?:send|paste|type|put|save|copy|e?mail|text|post|add|open|read|write|insert|forward|share|play|do) (?:it|that|them|the (?:answer|result|reply|response)|what)\b"#, s) || moreHow(s) { return true }
        if has(#"\b(?:and|then) (?:then |also )?(?:open|quit|close|launch|minimi[sz]e|maximi[sz]e|switch to|go to|mute|unmute|pause) "#, s) { return true }
        return has(#"^(?:if|whether|about|for|write|draft|tell me|find out)\b.* (?:in|into|on|via|over|using) (?:the |my |a |an )?(?:new )?(?:slack|messages|imessage|mail|gmail|e-?mail|outlook|teams|discord|whatsapp|telegram|signal|notes|pages|word|textedit|xcode|cursor|terminal|browser|chrome|safari|app|chat|note|document)\W*$"#, s)
    }
    private static func moreHow(_ s: String) -> Bool {
        has(#"[.?!;] +(?:(?:and|then|also|now|please|after that)[, ]+)*(?:open|quit|close|launch|minimi[sz]e|maximi[sz]e|switch to|go to|mute|unmute|pause|scroll|click|paste|type|send|e?mail|text|remind me|set a|ask|save|copy|turn)\b"#, s)
            || has(#"\bin (?:a|the) new (?:chat|conversation|thread|session)\b|\bin the (?:(?:claude|codex|chatgpt) )?app\b|\bask (?:claude|codex|chatgpt|gemini)\b"#, s)
    }
}

// MARK: Things named on screen

extension Quick {
    private static let kinds: [String: Set<String>] = ["button": ["button", "menu button"], "link": ["link"], "tab": ["tab", "option"], "checkbox": ["checkbox"], "switch": ["switch", "checkbox"], "toggle": ["switch", "checkbox"], "row": ["row"], "option": ["option", "menu item"], "menu": ["menu button"]]

    /// “Click Archive”, “Press the Save button”: the name, and the kinds of thing it may be.
    static func pressed(_ text: String) -> (name: String, roles: Set<String>)? {
        let t = text.replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: CharacterSet(charactersIn: " .!?“”\""))
        guard let g = all("(?:click|press|tap|hit|push|choose|pick)(?: on)? (?:the )?(.+?)(?: (button|link|tab|checkbox|switch|toggle|row|option|menu))?", cut(thanks, cut(polite, t))) else { return nil }
        let name = plain(g[1])
        guard !name.isEmpty, name.count <= 48, !has("^(allow|it|this|that|them|one|first|last|second|third|next one|other)\\b|\\b(and|then)\\b", name) else { return nil }
        return (name, kinds[g[2].lowercased()] ?? ["button", "menu button", "link", "tab", "option", "checkbox", "switch", "row", "menu item"])
    }
    private static func plain(_ s: String) -> String { s.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") }

    /// The one thing with that name. Two, or one that sends, pays or deletes, is for the model.
    static func spot(_ text: String, in controls: [Control]) -> Control? {
        guard let want = pressed(text) else { return nil }
        let same = controls.filter { want.roles.contains($0.role) && plain($0.label) == want.name }
        guard same.count == 1, !same[0].twin, Gate.kind(label: same[0].label) == nil else { return nil }
        return same[0]
    }

    /// Can be done a moment early: if more words follow, nothing is lost.
    static func harmless(_ p: Plan) -> Bool { !p.actions.isEmpty && p.actions.allSatisfy { $0.action == .open_app || $0.action == .scroll || ($0.action == .key && ["ctrl+tab", "ctrl+shift+tab"].contains($0.text)) } }
}

// MARK: Doing it

extension Quick {
    struct Outcome {
        var say: String
        var done: [(action: Action, note: String?)]
        var problem: String?  // Why it stopped early. The model can take over from what was done
    }

    @MainActor static func apps(in world: World) -> [String] { (world as? Sim)?.apps.map(\.app) ?? Apps.names }

    /// Carries out a plan. Keys and typing only ever go to the app they were meant for.
    @MainActor static func run(_ plan: Plan, on world: World, before: (Action) -> Void = { _ in }) async -> Outcome {
        var out = Outcome(say: plan.say, done: [], problem: nil)
        func inFront(_ app: String) -> Bool { let n = world.name().components(separatedBy: " “")[0]; return (owners[n] ?? n) == app }
        do {
            if let who = world.prompt() { throw ModelError("a \(who) is in the way") }
            for (i, step) in plan.actions.enumerated() {
                try Task.checkCancellation()
                var a = step
                if [.key, .type, .scroll].contains(a.action) {
                    for _ in 0..<60 where !inFront(a.target) { try await Task.sleep(for: .milliseconds(50)) }  // Only waits if an app is still opening
                    guard inFront(a.target) else { throw ModelError("\(a.target) isn't in front") }
                }
                if a.action == .key, ["return", "enter", "space"].contains(a.text?.lowercased()), let c = await world.controls().first(where: { $0.onReturn && Gate.kind(label: $0.label) != nil }) {
                    throw ModelError("that key would press “\(c.label)”")
                }
                if a.action == .scroll { try aim(&a, in: world) }
                before(a)
                let same = world.names(at: nil).filter { $0 == a.target }.count
                let note = try await world.perform(a)
                out.done.append((a, note))
                if a.action == .window, a.text == "close", a.target.contains(" “") {  // It may have asked about unsaved work, which is the user's to answer
                    func stays() -> Bool { same > 0 && world.names(at: nil).filter { $0 == a.target }.count >= same }
                    for _ in 0..<12 where stays() { try await Task.sleep(for: .milliseconds(50)) }
                    if stays() { out.say = "\(a.target) is still open. It may be asking about unsaved work."; return out }
                }
                guard i + 1 < plan.actions.count else { break }
                let next = plan.actions[i + 1]
                // A new tab or a search field takes a moment to be ready for typing.
                if a.action == .open_app { for _ in 0..<60 where !inFront(a.text ?? "") { try await Task.sleep(for: .milliseconds(50)) }; try await Task.sleep(for: .milliseconds(next.action == .open_app ? 0 : 250)) }
                else if [.key, .type, .scroll].contains(a.action) { try await Task.sleep(for: .milliseconds(next.action == .type ? 250 : 40)) }
            }
            if out.say.isEmpty, plan.actions.last?.action == .use { out.say = out.done.last?.note ?? "" }
        } catch { out.problem = error.localizedDescription }
        return out
    }

    /// Scrolls what the pointer is over if that's the front window, or else a spot where nothing covers it.
    @MainActor private static func aim(_ a: inout Action, in world: World) throws {
        let name = world.name()
        func fits(_ x: Int, _ y: Int) -> Bool { var b = a; (b.x, b.y) = (x, y); return (try? Hands.point(b)).map { world.name(at: $0) == name } ?? false }
        var spots = [(500, 500), (500, 350), (350, 500), (650, 500), (500, 700), (250, 350), (750, 350), (250, 700), (750, 700), (120, 500), (880, 500)]
        if world is Mac, let p = CGEvent(source: nil)?.location {
            let s = CGDisplayBounds(CGMainDisplayID())
            if s.contains(p) { spots.insert((Int((p.x - s.minX) / s.width * 1000), Int((p.y - s.minY) / s.height * 1000)), at: 0) }
        }
        guard let at = spots.first(where: { fits($0.0, $0.1) }) else { throw ModelError("the front window can't be reached") }
        (a.x, a.y) = at
    }
}
