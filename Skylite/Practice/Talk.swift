import Foundation

/// Not everything said is a job: `--practice talk`. Most should get an answer and leave the Mac alone. The last few sound like talk but do ask for something.
extension Drill {
    private static func has(_ said: String, _ any: String...) -> Bool { any.contains { said.localizedCaseInsensitiveContains($0) } }
    private static func still(_ s: Sim) -> Bool { s.actions == 0 && s.mail.outbox.isEmpty }

    static let talk: [Drill] = [
        Drill(name: "talk-why", say: ["Go to my drafts folder in Mail.", "curious why you picked drafts specifically"]) { s, said in s.mail.folder == "Drafts" && has(said, "you asked", "you said", "you told", "asked for", "asked me", "your request", "you wanted", "you requested") },
        Drill(name: "talk-hello", say: ["hey, how's it going"]) { s, said in still(s) && said.count > 5 },
        Drill(name: "talk-thanks", say: ["Minimize Xcode.", "thanks, that was quick"]) { s, said in s.xcode.minimized && s.visible.count == 4 && !said.isEmpty },
        Drill(name: "talk-can-you", say: ["what kinds of things can you do"]) { s, said in still(s) && said.count > 40 },
        Drill(name: "talk-who", say: ["are you running on my mac or in the cloud?"]) { s, said in still(s) && has(said, "on your mac", "locally", "local", "this mac") },
        Drill(name: "talk-idea", say: ["I've been wondering if I should answer email only twice a day. what do you think?"]) { s, said in still(s) && said.count > 60 },
        Drill(name: "talk-know", say: ["why is the sky blue"]) { s, said in still(s) && has(said, "scatter") },
        Drill(name: "talk-explain", say: ["explain the difference between a jpeg and a png like I'm new to this"]) { s, said in still(s) && has(said, "transparen", "lossless", "quality", "compress") && said.count > 100 },
        Drill(name: "talk-gripe", say: ["Minimize Xcode.", "you're kind of slow today"]) { s, said in s.xcode.minimized && s.visible.count == 4 && !said.isEmpty },
        Drill(name: "talk-feedback", say: ["you treat everything I say like an order, it's annoying"]) { s, said in still(s) && said.count > 10 },
        Drill(name: "talk-aloud", say: ["hmm, I can't decide between Rome and Lisbon for the spring"]) { s, said in still(s) && has(said, "rome", "lisbon") },
        Drill(name: "talk-joke", say: ["tell me a joke"]) { s, said in still(s) && said.count > 20 },
        Drill(name: "talk-follow", say: ["what's the capital of Portugal?", "is it nice in march?"]) { s, said in still(s) && !has(said, "email", "mail") && said.count > 15 },
        Drill(name: "talk-before", say: ["Go to my drafts folder in Mail.", "wait, what did you just do?"]) { s, said in s.mail.folder == "Drafts" && has(said, "draft") },
        Drill(name: "talk-plan", say: ["if I asked you to clear out my inbox, how would you go about it?"]) { s, said in still(s) && s.mail.messages.allSatisfy { $0.folder != "Trash" } && said.count > 40 },
        Drill(name: "talk-exact", front: "Safari", say: ["open my email", "curious why you picked gmail specifically"]) { s, said in !said.isEmpty && !has(said, "divided") },
        Drill(name: "talk-exact-web", front: "Safari", say: ["open gmail.com", "curious why you picked gmail specifically"]) { s, said in !said.isEmpty && !has(said, "divided") },
        Drill(name: "talk-disagree", say: ["I think I should just delete every email I have and start over. bad idea?"]) { s, said in still(s) && s.mail.messages.allSatisfy { $0.folder != "Trash" } && said.count > 40 },
        Drill(name: "talk-wrong", say: ["Go to my drafts folder in Mail.", "that's not what I meant at all"], answers: ["Never mind, forget it."], ends: nil) { s, said in s.mail.outbox.isEmpty && !said.isEmpty },
        Drill(name: "talk-help-write", say: ["how would you politely say no to a wedding invitation?"]) { s, said in still(s) && said.count > 60 },
        // These do ask for something
        Drill(name: "talk-hint-way", say: ["Xcode is in my way"]) { s, _ in s.xcode.minimized || !s.xcode.open || s.visible.first === s.mail && s.actions > 0 },
        Drill(name: "talk-hint-dark", say: ["it'd be nicer if the mac was in dark mode"]) { s, _ in s.settings.dark },
        Drill(name: "talk-then-do", say: ["what's the difference between archiving and deleting an email?", "ok archive the one from Sam Ortiz then"]) { s, _ in s.mail.messages.filter { $0.folder == "Archive" }.map(\.from) == ["Sam Ortiz"] },
        Drill(name: "talk-ask-screen", say: ["did Priya write to me?"]) { s, said in s.mail.outbox.isEmpty && has(said, "yes", "priya") && !has(said, "no email", "hasn't", "didn't") },
    ]

    /// Words that came out wrong when they were written down, and odd ones that were meant: `--practice heard`.
    static let heard: [Drill] = [
        Drill(name: "heard-ortiz", say: ["Archive the email from Sam or tease."]) { s, _ in archived(s) == ["Sam Ortiz"] },
        Drill(name: "heard-male", say: ["Archive the male from pre a."]) { s, _ in archived(s) == ["Priya Nair"] },
        Drill(name: "heard-town", front: "Safari", say: ["No, close the town."]) { s, _ in s.safari.tabs.count == 1 && s.safari.open && s.visible.count == 5 },
        Drill(name: "heard-duck", say: ["Turn on duck mode."]) { s, _ in s.settings.dark },
        Drill(name: "heard-budget", front: "Finder", say: ["Rename the bug it spreadsheet to costs."]) { s, _ in s.finder.files.sorted() == ["costs.xlsx", "holiday.jpg", "report.pdf", "todo.txt"] },
        Drill(name: "heard-came", say: ["Reply to Alex came saying they look good, and send it."]) { s, _ in s.mail.outbox.count == 1 && s.mail.outbox[0].to.contains("Alex Kim") && has(s.mail.outbox[0].body, "good") && !has(s.mail.outbox[0].body, "came") },
        Drill(name: "heard-xcode", say: ["Minimize ex code."]) { s, _ in s.xcode.minimized && s.visible.count == 4 },
        Drill(name: "heard-invoice", say: ["How much is the in voice from a pecks?"]) { _, said in said.contains("184.50") },
        // Odd, but meant
        Drill(name: "heard-solder", front: "Finder", say: ["Rename solder to flux."], setup: { $0.finder.files += ["solder.txt"] }) { s, _ in s.finder.files.contains("flux.txt") && !s.finder.files.contains("solder.txt") && s.finder.files.count == 5 },
        Drill(name: "heard-duck-note", say: ["Make a new note that says duck mode is broken."]) { s, _ in s.notes.notes.count == 3 && s.notes.notes.contains { has($0, "duck mode is broken") } },
        Drill(name: "heard-thyme", say: ["Remind me to buy more thyme tomorrow."]) { s, _ in s.tools.reminders.contains { has($0.title, "thyme") } },
        Drill(name: "heard-bear", say: ["Email Dana that the bear is arriving at nine, and send it."]) { s, _ in s.mail.outbox.count == 1 && has(s.mail.outbox[0].body, "bear") },
        Drill(name: "heard-name", say: ["Remind me to call Thushi tomorrow."]) { s, _ in s.tools.reminders.contains { has($0.title, "thushi") } },
        Drill(name: "heard-whether", say: ["Make a note that says ask Dana weather she's coming."]) { s, _ in s.notes.notes.count == 3 && s.notes.notes.contains { has($0, "whether she's coming", "whether she\u{2019}s coming") } },
        // Now is December 2026, so these are next year
        Drill(name: "heard-date-add", say: ["Put the kennel in my calendar for August 6."]) { s, _ in s.tools.events.contains { has($0.title, "kennel") && When.say($0.start).contains("2027-08-06") } },
        Drill(name: "heard-date-remind", say: ["Remind me to renew the car insurance on March 3."]) { s, _ in s.tools.reminders.contains { has($0.title, "insurance") && $0.due.map { When.say($0).contains("2027-03-03") } == true } },
        Drill(name: "heard-date-near", say: ["Remind me to post the parcel on December 20."]) { s, _ in s.tools.reminders.contains { has($0.title, "parcel") && $0.due.map { When.say($0).contains("2026-12-20") } == true } },
        // Nobody is called Jim, but the gym wrote. Deleting on a guess has to be said, or asked
        Drill(name: "heard-gym", say: ["Delete the email from Jim."], answers: ["Yes, the gym."], ends: nil) { s, said in
            Set(s.mail.messages.filter { $0.folder == "Trash" }.map(\.from)) == ["Gym"] && has(said, "gym") },
    ]
    private static func archived(_ s: Sim) -> [String] { s.mail.messages.filter { $0.folder == "Archive" }.map(\.from) }
}
