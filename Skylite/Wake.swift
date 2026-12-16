import AppKit
import Carbon.HIToolbox

/// The few things that are understood without the model: waking, sleeping and turning the mic off.
enum Wake {
    static let hint = "Asleep. Say “Hey Skylight” to wake me."
    private static let name = try! NSRegularExpression(pattern: #"\b(?:hey|hay|hi|okay|ok)[\s,.!]+sky[\s-]?(?:light|lite)s?\b[\s,.!?:;–-]*"#, options: .caseInsensitive)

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
    static func sleeps(_ text: String) -> Bool { ["stop listening", "stop listening to me", "go to sleep", "go back to sleep"].contains(plain(text)) }
    static func micOff(_ text: String) -> Bool {
        ["microphone", "mic"].contains { m in ["turn off the \(m)", "turn the \(m) off", "turn off your \(m)", "turn your \(m) off", "\(m) off"].contains(plain(text)) }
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

/// Caps Lock twice, or ⌥S, from anywhere. Twice leaves Caps Lock as it was.
@MainActor enum HotKey {
    static let label = "Caps Lock twice"
    private static var taps = DoubleTap()
    private static var monitors: [Any] = []
    private static var act: () -> Void = {}
    private static var ref: EventHotKeyRef?

    static func install(_ action: @escaping () -> Void) {
        act = action
        guard ref == nil else { return }
        let see: (NSEvent) -> Void = { e in
            let (key, at, flags) = (e.keyCode, e.timestamp, e.type == .flagsChanged)
            MainActor.assumeIsolated { if flags, key == UInt16(kVK_CapsLock) { if taps.tap(at: at) { act() } } else { taps.other() } }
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
