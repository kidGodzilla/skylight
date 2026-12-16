import AppKit

/// Synthetic mouse and keyboard. Events are tagged so real user input can be told apart.
enum Hands {
    static let tag: Int64 = 0x534B594C

    static func point(_ a: Action) throws -> CGPoint {
        guard let x = a.x, let y = a.y, (0...1000).contains(x), (0...1000).contains(y) else {
            throw ModelError("\(a.action.rawValue) without valid coordinates")
        }
        let b = CGDisplayBounds(CGMainDisplayID())
        return CGPoint(x: b.minX + Double(x) / 1000 * b.width, y: b.minY + Double(y) / 1000 * b.height)
    }

    static func perform(_ a: Action) async throws -> String? {
        switch a.action {
        case .click: try await click(try point(a))
        case .double_click: try await click(try point(a), count: 2)
        case .right_click: try await click(try point(a), right: true)
        case .type: try await type(a.text ?? "")
        case .key: try key(a.text ?? "")
        case .scroll:
            mouse(.mouseMoved, try point(a))
            let up = a.text?.lowercased() == "up"
            post(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: up ? 10 : -10, wheel2: 0, wheel3: 0))
        case .open_app:
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            p.arguments = ["-a", a.text ?? ""]
            let code: Int32 = try await withCheckedThrowingContinuation { c in
                p.terminationHandler = { c.resume(returning: $0.terminationStatus) }
                do { try p.run() } catch { p.terminationHandler = nil; c.resume(throwing: error) }
            }
            if code != 0 { throw ModelError("no app called “\(a.text ?? "")” is installed on this Mac") }
        case .window: return try await Desk.perform(a.text ?? "", on: a.target)
        case .wait: try await Task.sleep(for: .milliseconds(500))
        case .fill, .ask, .done, .use: break  // The agent splits fill into a click, select all and typing
        }
        return nil
    }

    private static func post(_ e: CGEvent?) {
        e?.setIntegerValueField(.eventSourceUserData, value: tag)
        e?.post(tap: .cghidEventTap)
    }

    private static func mouse(_ t: CGEventType, _ p: CGPoint, button: CGMouseButton = .left, count: Int = 1) {
        let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: button)
        e?.flags = []
        if t != .mouseMoved { e?.setIntegerValueField(.mouseEventClickState, value: Int64(count)) }
        post(e)
    }

    private static func click(_ p: CGPoint, count: Int = 1, right: Bool = false) async throws {
        try await Desk.bringForward(at: p)
        mouse(.mouseMoved, p)
        try await Task.sleep(for: .milliseconds(20))
        for n in 1...count {
            mouse(right ? .rightMouseDown : .leftMouseDown, p, button: right ? .right : .left, count: n)
            mouse(right ? .rightMouseUp : .leftMouseUp, p, button: right ? .right : .left, count: n)
        }
    }

    private static func type(_ text: String) async throws {
        // One character per event: some apps drop longer strings.
        for ch in text {
            try Task.checkCancellation()
            if ch == "\n" { press(36, []); continue }
            let units = Array(String(ch).utf16)
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
                e?.flags = []
                e?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                post(e)
            }
            try await Task.sleep(for: .milliseconds(4))
        }
    }

    private static func press(_ code: CGKeyCode, _ flags: CGEventFlags) {
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
            e?.flags = flags
            post(e)
        }
    }

    private static func key(_ combo: String) throws {
        var flags: CGEventFlags = []
        var code: CGKeyCode?
        for part in combo.lowercased().split(separator: "+").map({ $0.trimmingCharacters(in: .whitespaces) }) {
            switch part {
            case "cmd", "command": flags.insert(.maskCommand)
            case "shift": flags.insert(.maskShift)
            case "alt", "option", "opt": flags.insert(.maskAlternate)
            case "ctrl", "control": flags.insert(.maskControl)
            default: code = codes[part]
            }
        }
        guard let code else { throw ModelError("Unknown key “\(combo)”") }
        press(code, flags)
    }

    // US layout.
    private static let codes: [String: CGKeyCode] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13,
        "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25,
        "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "l": 37, "j": 38,
        "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "`": 50,
        "return": 36, "enter": 36, "tab": 48, "space": 49, "delete": 51, "backspace": 51, "escape": 53, "esc": 53,
        "left": 123, "right": 124, "down": 125, "up": 126, "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
    ]
}
