import AppKit
import Carbon.HIToolbox

/// The few things that are understood without the model: waking, sleeping and turning the mic off.
enum Wake {
    static let hint = "Asleep. Say “Hey Skylight” to wake me."
    /// Also how it is misheard, and the name alone, when a pause sets it apart: “See Skylight, open Safari”. Not “A skylight is a window”.
    private static let name = try! NSRegularExpression(pattern: #"\b(?:hey|hay|hi|okay|ok)[\s,.!]+sky[\s-]?(?:light|lite)s?\b[\s,.!?:;–-]*|^\W*(?:(?:see|hair|here|hear|say|hate|heh|hello|yo|a)[\s,.!]+)?sky[\s-]?(?:light|lite)(?:\s*[,.!?:;–-][\s,.!?:;–-]*|\s*$)"#, options: .caseInsensitive)

    /// What follows “Hey Skylight”. Empty when it was only called, nil when it wasn't.
    static func request(in text: String) -> String? {
        let t = text as NSString
        // Said alone, “Hey” is easily misheard. As part of a sentence “his skylight” is just a skylight.
        if t.range(of: #"^\W*(here's|his|he|a) sky[\s-]?(light|lite)\W*$"#, options: [.regularExpression, .caseInsensitive]).location != NSNotFound { return "" }
        guard let m = name.matches(in: text, range: NSRange(location: 0, length: t.length)).last else { return nil }
        return t.substring(from: m.range.upperBound).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Called by name at the very start, so there is nothing to judge.
    static func opens(_ text: String) -> Bool {
        name.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length))?.range.location == 0
    }

    private static func plain(_ text: String) -> String {
        var s = (request(in: text) ?? text).lowercased().filter { $0.isLetter || $0 == " " }.trimmingCharacters(in: .whitespaces)
        for w in ["please ", "skylight "] where s.hasPrefix(w) { s.removeFirst(w.count) }
        for w in [" please", " now", " skylight"] where s.hasSuffix(w) { s.removeLast(w.count) }
        return s
    }
    private static let rest = "^(?:(?:ok|okay|alright|all right|right|thanks|thank you|cool|great|perfect|no|and|so|well|then|just|please|now|hey|skylight|thats all|thats it|im done|never ?mind|you can|you may|you could|can you|could you|would you|will you|i want you to|i need you to|id like you to) )*"
        + "(?:stop listening|quit listening|go (?:back )?to sleep)(?: to (?:me|us|this|the room))?(?: (?:now|please|for now|for a (?:bit|while|minute|moment)|then|thanks|thank you|again|skylight|ok|okay))*$"
    /// Words that ask for nothing: “Okay, that's all. Thanks.”
    private static let small: Set = ["ok", "okay", "alright", "all", "right", "thanks", "thank", "you", "that's", "it", "for", "now", "good", "great", "cool", "perfect", "nice", "no", "nope", "never", "mind", "i'm", "we're", "done", "nothing", "else", "hey", "skylight", "today"]

    /// “You can stop listening”, however it is put. What was asked for before it, if anything: “Open Safari, then stop listening.” nil when it isn't that.
    static func before(_ text: String) -> String? {
        let said = (request(in: text) ?? text) as NSString
        guard let end = try! NSRegularExpression(pattern: #"[^.?!;]*\w[^.?!;]*[.?!;\s]*$"#).firstMatch(in: said as String, range: NSRange(location: 0, length: said.length))?.range,
              plain(said.substring(with: end)).range(of: rest, options: .regularExpression) != nil else { return nil }
        let first = said.substring(to: end.location).trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = first.split { ".?!;".contains($0) }.map(String.init).filter { $0.contains(where: \.isLetter) }
        guard let last = parts.last, !stops(last), !parts.allSatisfy({ Phrase.words($0).allSatisfy(small.contains) }) else { return "" }  // “Never mind” takes back what came before it
        return first
    }
    static func sleeps(_ text: String) -> Bool { before(text) == "" }
    static func micOff(_ text: String) -> Bool {
        ["microphone", "mic"].contains { m in ["turn off the \(m)", "turn the \(m) off", "turn off your \(m)", "turn your \(m) off", "\(m) off"].contains(plain(text)) }
    }
}

/// Understood without the model when it is obvious. Everything else is `unsure`, and the model decides.
extension Wake {
    enum Meant { case yes, no, unsure }

    /// “Stop”, said to whatever is running. Not “Stop by the shop”.
    static func stops(_ text: String) -> Bool {
        var w = Phrase.words(request(in: text) ?? text).filter { !Phrase.fillers.contains($0) }
        while w.count > 1, let f = w.first, ["no", "wait", "okay", "ok", "hey", "please", "skylight", "just", "actually"].contains(f) { w.removeFirst() }
        while w.count > 1, let l = w.last, ["please", "now", "skylight"].contains(l) { w.removeLast() }
        let s = w.joined(separator: " ")
        return ["stop", "stop it", "stop that", "cancel", "cancel that", "cancel it", "never mind", "nevermind"].contains(s) || (!w.isEmpty && w.allSatisfy { $0 == "stop" })
    }

    /// Commands, as the first word of a request.
    static let verbs: Set = ["open", "close", "quit", "launch", "minimize", "maximize", "hide", "show", "scroll", "zoom", "click", "press", "select", "copy", "paste", "cut", "undo", "redo", "save", "delete", "remove", "move", "rename", "create",
        "make", "new", "search", "find", "go", "switch", "turn", "set", "mute", "unmute", "pause", "play", "resume", "refresh", "reload", "send", "reply", "forward", "archive", "email", "message", "write", "draft", "type", "add", "put",
        "download", "upload", "print", "take", "start", "run", "build", "book", "remind", "empty", "lock", "check", "read", "attach", "share", "drag", "drop", "change", "look", "tell", "mark", "flag", "sort", "replace", "highlight", "draw", "restart", "browse", "insert", "duplicate", "compress", "increase", "decrease"]
    /// Verbs people only use about a screen.
    private static let screenVerbs: Set = ["minimize", "maximize", "rename", "scroll", "zoom", "refresh", "reload", "unmute", "archive"]
    private static let apps: Set = ["safari", "chrome", "firefox", "slack", "xcode", "finder", "photoshop", "figma", "terminal", "notion", "spotify", "zoom", "outlook", "gmail", "excel", "powerpoint", "illustrator", "calculator", "textedit", "keynote", "imessage", "facetime", "github", "youtube", "whatsapp", "discord", "todoist", "obsidian"]
    private static let things: Set = ["tab", "tabs", "folder", "folders", "file", "files", "browser", "desktop", "email", "emails", "inbox", "drafts", "screenshot", "downloads", "spreadsheet", "document", "documents", "pdf", "bluetooth", "wifi",
        "notifications", "calendar", "reminders", "font", "toolbar", "sidebar", "attachment", "attachments", "website", "webpage", "wallpaper", "brightness", "app", "apps", "settings", "spam", "newsletter", "cursor", "url", "paragraph"]
    private static let pairs = ["dark mode", "light mode", "system settings", "this page", "the page", "this web", "the web", "web for", "all the text", "the text", "shopping list", "menu bar", "all the windows", "a note", "new note", "into notes", "to notes", "open notes", "open mail", "open photos", "open messages", "open music", "open maps"]
    /// Signs that a person is being spoken to.
    private static let people: Set = ["you", "your", "you're", "you'll", "yours", "you've", "we", "we're", "us", "our", "i'm", "i'll", "he", "she", "he's", "she's", "they", "they're", "his", "mate", "mum", "mom", "dad", "daddy", "mummy", "guys", "everyone", "everybody", "folks", "love", "honey", "babe", "dude", "darling", "sweetie",
        "yeah", "thanks", "bye", "honestly", "phone", "ipad", "tv", "telly", "cabinet", "drawer", "desk", "shelf", "bag", "car", "fridge", "kitchen", "laptop", "someone", "somebody"]
    /// Things people also ask each other to do, so “Can you …” settles nothing.
    private static let favours: Set = ["send", "forward", "reply", "email", "message", "share", "check", "read", "print", "move", "put", "add", "look", "book", "write", "tell", "make", "take", "bring", "show", "find", "attach", "draft"]
    private static let vague: Set = ["a", "bit", "little", "more", "again", "please", "up", "down", "in", "out", "left", "right", "to", "the", "top", "bottom", "further", "everything", "all", "this", "that", "it", "windows", "window", "page", "lot"]

    /// A command that leaves nothing to add, as lower-case words.
    static func isWhole(_ w: [String]) -> Bool {
        guard let first = w.first, w.count > 1 else { return false }
        let rest = w.dropFirst(), s = w.joined(separator: " ")
        if ["scroll", "zoom"].contains(first) { return rest.allSatisfy(vague.contains) && !["to", "the", "a", "this", "that"].contains(w.last!) }
        if ["open", "minimize", "maximize", "quit", "close", "hide", "launch", "show"].contains(first), w.count < 4, apps.contains(w.last!) { return true }
        if ["go back", "go forward", "undo that", "undo it", "redo that", "close this tab", "close the tab", "close this window", "select all", "take a screenshot", "minimize everything", "minimize all the windows", "next tab", "previous tab", "go home"].contains(s) { return true }
        return ["turn", "switch"].contains(first) && (rest.contains("on") || rest.contains("off")) && ["mode", "bluetooth", "wifi", "notifications", "fi"].contains { rest.contains($0) } && !["on", "off"].contains(w.last!)
    }

    /// “Recalibrate”, “calibrate my eyes again”. Not “calibrate the display”, which is something to do on the Mac.
    static func recalibrates(_ text: String) -> Bool {
        let w = Phrase.words(request(in: text) ?? text).filter { !Phrase.fillers.contains($0) }
        let about: Set = ["re", "my", "the", "your", "eye", "eyes", "scroll", "scrolling", "tracking", "tracker", "gaze", "again", "please", "can", "you", "could", "let's", "lets", "it", "now"]
        return w.contains { ["recalibrate", "calibrate", "recalibration", "calibration", "recalibrating"].contains($0) } && w.allSatisfy { about.contains($0) || $0.hasPrefix("recalibrat") || $0.hasPrefix("calibrat") }
    }

    /// Whether words were said to Skylight. `talking`: other people were just heard. `asked`: it is waiting for an answer.
    static func meant(_ text: String, running: Bool = false, asked: Bool = false, talking: Bool = false) -> Meant {
        let s = Phrase.words(text).filter { !Phrase.fillers.contains($0) }
        guard !s.isEmpty else { return .unsure }
        if !running, !asked {
            if s.count < 7, s.allSatisfy({ ["yeah", "yep", "totally", "right", "sure", "thanks", "thank", "you", "bye", "cool", "wow", "nice", "exactly", "okay", "ok", "so", "much", "haha", "true", "good", "sounds", "great", "lovely"].contains($0) }) { return .no }
            if s.count > 3, ["he", "she", "they"].contains(s[0]), ["said", "says", "told", "was", "were", "went", "thinks", "never", "always", "didn't", "doesn't", "don't", "wants", "wanted", "moved", "clicked", "thought", "just"].contains(s[1]) { return .no }
            let all = s.joined(separator: " ")
            if ["talk to you later", "you're on mute", "on your way in", "on your way out", "on your way home", "when you land", "grab me a", "get me a coffee", "save me a seat", "save me a slice", "pass me the", "come here", "dinner's ready"].contains(where: all.contains) { return .no }
        }
        guard !asked, !talking, s.count <= 16, people.isDisjoint(with: s.dropFirst(["can", "could", "would"].contains(s[0]) && s.count > 1 && s[1] == "you" ? 2 : 0)) else { return .unsure }
        let parts = text.split { ".?!".contains($0) }.map { Phrase.words(String($0)).filter { !Phrase.fillers.contains($0) } }.filter { !$0.isEmpty }
        return !parts.isEmpty && parts.allSatisfy(isCommand) ? .yes : .unsure
    }

    private static func isCommand(_ words: [String]) -> Bool {
        var w = words, polite = false
        while w.count > 1, ["please", "okay", "ok", "now", "and", "then"].contains(w[0]) { w.removeFirst() }
        if w.count > 2, ["can", "could", "would"].contains(w[0]), w[1] == "you" { polite = true; w.removeFirst(w[2] == "please" ? 3 : 2) }
        let all = " " + w.joined(separator: " ") + " ", first = w[0]
        let named = !things.isDisjoint(with: w) || !apps.isDisjoint(with: w.dropFirst()) || pairs.contains { all.contains(" \($0) ") }
        if !polite, ["what's on my calendar", "how many unread", "what's in my inbox", "do i have any unread", "do i have any new email", "when is my next meeting"].contains(where: { all.hasPrefix(" " + $0) }) { return true }
        guard verbs.contains(first), !(polite && favours.contains(first)) else { return false }
        if [" send me ", " give me ", " get me ", " for me ", " tell me ", " with me ", " to me "].contains(where: all.contains) { return false }
        return named || isWhole(w) || screenVerbs.contains(first)
    }
}

/// The same key twice in a row, quickly, with nothing typed in between.
struct DoubleTap {
    private var last = -Double.infinity
    mutating func tap(at t: Double) -> Bool {
        let twice = t - last < 0.6
        last = twice ? -.infinity : t  // A third tap starts over
        return twice
    }
    mutating func other() { last = -.infinity }
}

/// From anywhere: Caps Lock twice opens the field, ⌥S starts and stops listening. Twice leaves Caps Lock as it was.
@MainActor enum HotKey {
    static let label = "⌥S"
    static var write: () -> Void = {}
    private static var taps = DoubleTap()
    private static var monitors: [Any] = []
    private static var act: () -> Void = {}
    private static var ref: EventHotKeyRef?

    static func install(_ action: @escaping () -> Void) {
        act = action
        guard ref == nil else { return }
        let see: (NSEvent) -> Void = { e in
            let (key, at, flags) = (e.keyCode, e.timestamp, e.type == .flagsChanged)
            MainActor.assumeIsolated { if flags, key == UInt16(kVK_CapsLock) { if taps.tap(at: at) { write() } } else { taps.other() } }
        }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged, .keyDown], handler: see) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown], handler: { see($0); return $0 }) { monitors.append(m) }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { HotKey.act() } }
            return noErr
        }, 1, &spec, nil, nil)
        RegisterEventHotKey(UInt32(kVK_ANSI_S), UInt32(optionKey), EventHotKeyID(signature: 0x534B594C, id: 1), GetApplicationEventTarget(), 0, &ref)
    }
}
