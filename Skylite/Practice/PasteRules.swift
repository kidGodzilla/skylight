import SwiftUI

extension Practice {
    /// ⌘A, ⌘V and ⌘Z in the island's kind of field, in a panel that is never shown. Reads the clipboard but never changes or prints it.
    static func pasteRules() async {
        final class Box: ObservableObject { @Published var text = "old words" }
        struct Field: View {
            @ObservedObject var box: Box
            var body: some View { TextField("", text: $box.text).textFieldStyle(.plain).frame(width: 200, height: 30) }
        }
        let box = Box(), p = Panel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 30), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isReleasedWhenClosed = false
        p.contentView = NSHostingView(rootView: Field(box: box))
        p.layoutIfNeeded()
        try? await Task.sleep(for: .milliseconds(300))
        func find(_ v: NSView) -> NSTextField? { v as? NSTextField ?? v.subviews.lazy.compactMap(find).first }
        guard let f = p.contentView.flatMap(find), p.makeFirstResponder(f), let editor = p.firstResponder as? NSTextView else { return print("PASTE WRONG no field") }
        func press(_ key: String, _ code: UInt16, _ held: NSEvent.ModifierFlags = .command) -> Bool {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: held, timestamp: 0, windowNumber: p.windowNumber, context: nil,
                             characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code).map(p.performKeyEquivalent) ?? false
        }
        func check(_ name: String, _ ok: Bool) { print("PASTE \(ok ? "OK" : "WRONG") \(name)") }
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        check("select all", press("a", 0) && editor.selectedRange().length == 9)
        if let clip = NSPasteboard.general.string(forType: .string), !clip.isEmpty {
            let took = press("v", 9)
            try? await Task.sleep(for: .milliseconds(100))
            let squash = { (s: String) in s.filter { !$0.isWhitespace } }
            check("paste reaches the field and the app", took && squash(box.text) == squash(clip) && box.text != "old words")
            check("undo", press("z", 6) && editor.string == "old words")
            check("redo", press("z", 6, [.command, .shift]) && squash(editor.string) == squash(clip))
        } else { print("PASTE SKIPPED the clipboard has no text") }
        check("other shortcuts pass through", !press("k", 40))
    }
}
