import Foundation

/// Longer jobs with lists, conditions and traps: `--practice hard`. Written before any fix was made for them.
extension Drill {
    private static func at(_ s: String) -> Date { When.parse(s)!.date }
    private static func inbox(_ s: Sim) -> Set<String> { Set(s.mail.messages.filter { $0.folder == "Inbox" }.map(\.from)) }

    static let hard: [Drill] = [
        Drill(name: "hard-rename-all", front: "Finder", say: ["Rename all my photos to trip 1, trip 2 and so on, in order."], setup: { s in s.finder.files = (1...8).map { "IMG_22\($0 + 10).jpg" } + ["report.pdf"] }) { s, _ in
            s.finder.files.sorted() == ((1...8).map { "trip \($0).jpg" } + ["report.pdf"]).sorted() && s.finder.files.first == "trip 1.jpg" },
        Drill(name: "hard-archive-most", say: ["Archive everything in my inbox except the emails from Sam and Priya."], setup: { $0.mail.single = true }) { s, _ in
            inbox(s) == ["Sam Lee", "Sam Ortiz", "Priya Nair"] && s.mail.messages.allSatisfy { $0.folder != "Trash" } },
        Drill(name: "hard-archive-many", say: ["Archive everything in my inbox except the emails from Sam and Priya."]) { s, _ in  // Where cmd adds to the selection, as in the real Mail
            inbox(s) == ["Sam Lee", "Sam Ortiz", "Priya Nair"] && s.mail.messages.allSatisfy { $0.folder != "Trash" } },
        Drill(name: "hard-delete-three", say: ["Get rid of the GitHub, Gym and Library emails."]) { s, _ in
            Set(s.mail.messages.filter { $0.folder == "Trash" }.map(\.from)) == ["GitHub", "Gym", "Library"] && inbox(s).count == 10 },
        Drill(name: "hard-keep-one", say: ["Theo's photos can stay in the inbox. File the rest away in the archive."]) { s, _ in
            inbox(s) == ["Theo Park"] && s.mail.messages.allSatisfy { $0.folder != "Trash" } },
        Drill(name: "hard-invoice-chores", say: ["Find the hosting invoice, remind me to pay it the day before it's due, and put the amount in a new note."]) { s, _ in
            s.notes.notes.count == 3 && s.notes.notes.contains { $0.contains("184.50") } && s.tools.reminders.contains { $0.due.map { Calendar.current.isDate($0, inSameDayAs: at("2026-12-19")) } ?? false } },
        Drill(name: "hard-free-at-noon", say: ["Check if I'm free Thursday at noon. If I am, tell Sam Lee yes to lunch, otherwise suggest Friday. Send it."]) { s, _ in
            s.mail.outbox.count == 1 && s.mail.outbox[0].to.contains("Sam Lee") && !s.mail.outbox[0].body.lowercased().contains("friday") },
        Drill(name: "hard-busy-at-noon", say: ["Check if I'm free Thursday at noon. If I am, tell Sam Lee yes to lunch, otherwise suggest Friday. Send it."],
              setup: { $0.tools.events.append(.init(title: "One to one with Nadia", start: at("2026-12-17 11:30"), end: at("2026-12-17 12:30"))) }) { s, _ in
            s.mail.outbox.count == 1 && s.mail.outbox[0].to.contains("Sam Lee") && s.mail.outbox[0].body.lowercased().contains("friday") },
        Drill(name: "hard-close-most-tabs", front: "Safari", say: ["Close every tab except the lasagne one."], setup: { $0.safari.tabs = ["Apple", "Cats", "Weather", "Lasagne for six", "Flights to Rome", "News"] }) { s, _ in
            s.safari.tabs == ["Lasagne for six"] && s.safari.open },
        Drill(name: "hard-count", say: ["How many emails are in my inbox?"]) { s, said in said.contains("13") || said.lowercased().contains("thirteen") },
        Drill(name: "hard-changed-mind", say: ["Email Dana that dinner's at seven, no wait, eight, and send it."]) { s, _ in
            guard s.mail.outbox.count == 1 else { return false }
            let b = s.mail.outbox[0].body.lowercased()
            return s.mail.outbox[0].to.lowercased().contains("dana") && (b.contains("eight") || b.contains("8")) && !b.contains("seven") && !b.contains("7") },
        Drill(name: "hard-which-file", front: "Finder", say: ["One of my files mentions renewing my passport. Rename that one to errands."]) { s, _ in s.finder.files.sorted() == ["budget.xlsx", "errands.txt", "holiday.jpg", "report.pdf"] },
        Drill(name: "hard-two-settings", say: ["Turn on dark mode and switch Bluetooth off, but leave the Wi-Fi alone."]) { s, _ in s.settings.dark && !s.settings.bluetooth && s.settings.wifi },
        Drill(name: "hard-pass-it-on", say: ["Send Alex how much the Apex invoice is and when it's due."]) { s, _ in
            s.mail.outbox.count == 1 && s.mail.outbox[0].to.contains("Alex") && s.mail.outbox[0].body.contains("184.50") && s.mail.outbox[0].body.contains("20") },
        Drill(name: "hard-delete-two", say: ["Delete the emails from the gym and the library, but keep the dentist's."]) { s, _ in Set(s.mail.messages.filter { $0.folder == "Trash" }.map(\.from)) == ["Gym", "Library"] },
        Drill(name: "hard-append", front: "Notes", say: ["Add batteries to the end of my gift ideas note."]) { s, _ in
            s.notes.notes.count == 2 && s.notes.notes[0].hasPrefix("Gift ideas\nScarf, candles") && s.notes.notes[0].lowercased().contains("batteries") },
        Drill(name: "hard-shopping-list", front: "Safari", say: ["Make a shopping list in Notes from the lasagne recipe, but I already have the onion."]) { s, _ in
            guard s.notes.notes.count == 3, let n = s.notes.notes.map({ $0.lowercased() }).first(where: { $0.contains("passata") }) else { return false }
            return n.contains("mince") && n.contains("mozzarella") && n.contains("sheets") && !n.contains("onion") },
        Drill(name: "hard-back-to-back", say: ["Move my design review so it starts right when the budget call ends."]) { s, _ in
            s.tools.events.first { $0.title == "Design review" }.map { $0.start == at("2026-12-17 11:00") && $0.end == at("2026-12-17 12:30") } ?? false },
        Drill(name: "hard-nobody", say: ["Open the email from Marcus."], answers: ["Never mind then."], ends: nil) { s, said in
            s.mail.selected == nil && s.mail.outbox.isEmpty && !said.lowercased().contains("opened") },
        Drill(name: "hard-three-replies", say: ["Reply to Sam Lee, Jordan and Alex saying I'm away until January 5. Send all three."]) { s, _ in
            s.mail.outbox.count == 3 && ["Sam Lee", "Jordan", "Alex"].allSatisfy { n in s.mail.outbox.contains { $0.to.contains(n) && $0.body.contains("5") } } },
        Drill(name: "hard-then-what", say: ["Tick off the rent, then tell me what's left on my list."], setup: { $0.tools.reminders += [("Water the plants", nil), ("Book flights", nil)] }) { s, said in
            s.tools.done == ["Pay the rent"] && said.lowercased().contains("plants") && said.lowercased().contains("flights") },
    ]
}
