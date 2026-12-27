import Foundation

/// Phrases for Quick: what must run at once, and what must wait for the model. Part of `--practice rules`.
extension Practice {
    private static let apps = ["Safari", "Mail", "Notes", "Finder", "Xcode", "System Settings", "Google Chrome", "Slack", "Messages", "Calendar", "Reminders", "Music", "Spotify", "Photos", "Preview", "TextEdit",
                               "Visual Studio Code", "Terminal", "zoom.us", "Microsoft Word", "Microsoft Excel", "Microsoft Teams", "FaceTime", "App Store", "Calculator", "Maps", "Drafts", "Home", "Numbers", "Pages",
                               "Contacts", "Notion", "Linear", "Figma", "WhatsApp", "Activity Monitor", "Photo Booth", "QuickTime Player", "Final Cut Pro", "Books", "Weather", "Shortcuts", "Claude"]
    private static let windows = ["Safari “Apple”", "Mail “Inbox”", "Notes “Notes”", "Finder “Documents”", "Xcode “skylite — Agent.swift”"]

    /// front app (nil = Safari), phrase, what it should do (nil = leave it to the model)
    typealias QuickPhrase = (front: String?, say: String, want: String?)

    static let quickTuned: [QuickPhrase] = [
        (nil, "Open Mail.", "open Mail"), (nil, "Okay, can you open Safari for me?", "open Safari"), (nil, "switch to Xcode", "open Xcode"), (nil, "Go to Slack.", "open Slack"),
        (nil, "Launch Chrome", "open Google Chrome"), (nil, "open VS Code please", "open Visual Studio Code"), (nil, "Could you please open up the Calendar app?", "open Calendar"), (nil, "Open X code.", "open Xcode"),
        (nil, "Open Saffari.", "open Safari"), (nil, "open what's app", "open WhatsApp"), (nil, "Open Word.", "open Microsoft Word"), (nil, "Open Safari and Mail.", "open Safari; open Mail"),
        (nil, "Open my calendar.", "open Calendar"), (nil, "Open System Preferences", "open System Settings"), (nil, "Open Face Time", "open FaceTime"),
        (nil, "Quit Mail.", "app_quit Mail"), (nil, "quit Google Chrome please", "app_quit Google Chrome"), (nil, "Quit this app.", "app_quit Safari"),
        (nil, "Open Safari and make it full screen.", "open Safari; fullscreen Safari"), (nil, "open Notes and maximize it", "open Notes; maximize Notes"), (nil, "Open Safari, then open a new tab.", "open Safari; key cmd+t"),
        (nil, "Minimize this window.", "minimize Safari “Apple”"), (nil, "minimize this", "minimize Safari “Apple”"), (nil, "Minimise Xcode", "minimize Xcode “skylite — Agent.swift”"), (nil, "Can you maximize Mail?", "maximize Mail “Inbox”"),
        (nil, "Maximize the window", "maximize Safari “Apple”"), (nil, "Restore Safari.", "restore Safari"), (nil, "Close this window.", "close Safari “Apple”"), (nil, "Close the Finder window", "close Finder “Documents”"),
        (nil, "Make this full screen.", "fullscreen Safari “Apple”"), (nil, "exit full screen", "exit fullscreen Safari “Apple”"), (nil, "Put Mail in full screen.", "fullscreen Mail “Inbox”"),
        (nil, "Minimize all the windows.", "minimize Safari “Apple”; minimize Mail “Inbox”; minimize Notes “Notes”; minimize Finder “Documents”; minimize Xcode “skylite — Agent.swift”"),
        (nil, "New tab.", "key cmd+t"), (nil, "Open a new tab", "key cmd+t"), (nil, "Close this tab.", "key cmd+w"), (nil, "close the tab please", "key cmd+w"), (nil, "Next tab", "key ctrl+tab"),
        (nil, "Go to the previous tab.", "key ctrl+shift+tab"), (nil, "Reopen the last tab", "key cmd+shift+t"), (nil, "Reopen that closed tab", "key cmd+shift+t"), (nil, "New window", "key cmd+n"), ("Finder", "open a new window", "key cmd+n"),
        (nil, "Scroll down.", "scroll down"), (nil, "Scroll up a bit", "scroll up"), (nil, "Scroll to the top.", "key home"), (nil, "scroll all the way down", "key end"), (nil, "Scroll to the bottom of the page", "key end"), (nil, "Page down", "scroll down; scroll down; scroll down"),
        (nil, "Can you scroll down a page?", "scroll down; scroll down; scroll down"), ("Mail", "scroll down", "scroll down"),
        (nil, "Go back.", "key cmd+["), (nil, "go forward", "key cmd+]"), (nil, "Refresh.", "key cmd+r"), (nil, "Reload this page", "key cmd+r"), (nil, "refresh the page for me", "key cmd+r"),
        ("Notes", "Undo.", "key cmd+z"), ("Notes", "Redo", "key cmd+shift+z"), ("Notes", "Copy that.", "key cmd+c"), ("Notes", "Paste it here", "key cmd+v"), ("Notes", "Cut", "key cmd+x"), ("Notes", "Select all", "key cmd+a"),
        ("Notes", "Select everything and copy it.", "key cmd+a; key cmd+c"), ("Xcode", "Save.", "key cmd+s"), ("TextEdit", "save this file", "key cmd+s"),
        (nil, "Find the word shipping on this page.", "key cmd+f; type shipping"), (nil, "search this page for Free returns", "key cmd+f; type Free returns"), (nil, "Print this.", "key cmd+p"),
        (nil, "Press escape.", "key escape"), ("Notes", "hit enter", "key return"), (nil, "Press command shift T", "key cmd+shift+t"), (nil, "press command plus L", "key cmd+l"), (nil, "Press the down arrow", "key down"), (nil, "press tab three times", "key tab; key tab; key tab"),
        ("Notes", "Type hello world.", "type hello world"), ("Notes", "type salt and pepper", "type salt and pepper"), ("Notes", "Type “See you at 5!”", "type See you at 5!"), ("Notes", "Type hello and press enter.", "type hello; key return"),
        (nil, "Turn the volume up.", "system volume up"), (nil, "volume down", "system volume down"), (nil, "Set the volume to 40 percent.", "system volume 40"), (nil, "Set volume to fifty", "system volume 50"), (nil, "Turn the volume all the way up", "system volume 100"),
        (nil, "Mute.", "system mute"), (nil, "mute the sound", "system mute"), (nil, "Unmute", "system unmute"), (nil, "Turn the brightness down.", "system brightness down"), (nil, "Set brightness to 80%", "system brightness 80"),
        (nil, "Pause the music.", "media pause"), (nil, "pause", "media pause"), (nil, "Play some music", nil), (nil, "Play the music.", "media play"), (nil, "Next song.", "media next"), (nil, "skip this song", "media next"), (nil, "Previous track", "media previous"), (nil, "What's playing?", "media playing"), (nil, "What song is this?", "media playing"),
        (nil, "Turn on dark mode.", "system dark on"), (nil, "switch to light mode", "system dark off"), (nil, "Turn dark mode off please", "system dark off"), (nil, "Lock my screen.", "system lock"), (nil, "lock the Mac", "system lock"),
        (nil, "What time is it?", "say 5:40"), (nil, "What's the date?", "say December 15"), (nil, "what day is it today", "say Tuesday"),
        (nil, "Open apple.com.", "web apple.com"), (nil, "Go to github.com/apple", "web github.com/apple"), (nil, "go to nytimes dot com", "web nytimes.com"), (nil, "open bbc.co.uk in Chrome", "web bbc.co.uk > Google Chrome"), (nil, "Open Safari and go to apple.com.", "web apple.com > Safari"),
        (nil, "Search the web for banana bread recipes.", "web banana bread recipes"), (nil, "Google flights to Oslo", "web flights to Oslo"), (nil, "search online for salt and pepper shakers", "web salt and pepper shakers"), (nil, "Open YouTube", "web youtube.com"),
        (nil, "Set a timer for ten minutes.", "timer 10 minutes"), (nil, "set a 5 minute timer", "timer 5 minutes"), (nil, "Cancel the timer", "timer cancel"),
        (nil, "What's 15 percent of 80?", "say 12"), (nil, "What is 12 times 9", "say 108"), (nil, "How many kilometers is 5 miles?", "say 8.04"), (nil, "what's 72 Fahrenheit in Celsius", "say 22.2"),
        (nil, "What's on my clipboard?", "clipboard"),

        // For the model
        (nil, "Open the email from Sam.", nil), (nil, "Open my drafts.", nil), (nil, "Close the deal email.", nil), (nil, "Save me a seat.", nil), (nil, "Play that again for Kate.", nil),
        (nil, "Open Photoshop.", nil), (nil, "Open Note", nil), (nil, "open message", nil), (nil, "Open a window, it's hot", nil), (nil, "Open Messages from Kate", nil), (nil, "Open the Notes from yesterday", nil), (nil, "go to my drafts folder in Mail", nil), (nil, "Open drafts", nil),
        (nil, "Don't open Safari", nil), (nil, "Did you open Safari?", nil), (nil, "How do I open a new tab?", nil), (nil, "Open Slack and tell Kate I'm late", nil), (nil, "Open Safari and find the lasagne tab", nil), (nil, "Switch to the other window", nil),
        (nil, "Quit", nil), (nil, "Quit everything except Mail", nil), (nil, "Force quit Safari", nil), (nil, "quit it", nil),
        (nil, "Close everything", nil), (nil, "Close this", nil), (nil, "Close it.", nil), (nil, "Close the lasagne tab in Safari.", nil), (nil, "close my rings", nil), (nil, "close the other tabs", nil), (nil, "Close", nil),
        (nil, "Make it bigger", nil), (nil, "Put it back how it was.", nil), (nil, "Minimize the distraction", nil),
        ("Mail", "New tab", nil), ("Mail", "Refresh", nil), ("Mail", "Go back", nil), ("Mail", "New window", nil), (nil, "Go back to what you were doing", nil), (nil, "Go back two pages", nil),
        (nil, "Scroll down to the comments", nil), (nil, "Keep scrolling until you find Priya", nil),
        (nil, "Undo that", nil), (nil, "Copy Kate's new address into a note", nil), (nil, "Copy this to my notes", nil), (nil, "Paste it into Notes", nil), (nil, "Save", nil), (nil, "Save this as a PDF", nil), (nil, "Save it to my desktop", nil),
        (nil, "Find my keys", nil), (nil, "Find the budget file", nil), (nil, "Print two copies", nil), (nil, "Press the send button", nil), (nil, "Press play", nil), ("Slack", "Press enter", nil), ("Mail", "press command return", nil),
        ("Notes", "Type a reply to Sam", nil), ("Notes", "Type up my notes", nil), ("Notes", "type my address", nil), ("Notes", "Type hello and send it", nil), ("Notes", "Type hello in the search box", nil), ("Notes", "Type what she said", nil), (nil, "Open Notes and type buy milk", nil),
        ("zoom.us", "Mute", nil), (nil, "Mute Slack notifications", nil), (nil, "Turn it down", nil), (nil, "Turn the volume up in Zoom", nil), (nil, "Play some jazz", nil), (nil, "Play", nil), (nil, "Next", nil), (nil, "Stop", nil), (nil, "Skip the meeting", nil),
        (nil, "Dark mode in Slack", nil), (nil, "Is dark mode on?", nil), (nil, "Lock this note", nil), (nil, "What time is it in Tokyo?", nil), (nil, "What time is my meeting?", nil), (nil, "What's the date of the board meeting?", nil),
        (nil, "Open report.pdf", nil), (nil, "Open Agent.swift", nil), (nil, "Open notes.md", nil), (nil, "Search for banana bread recipes.", nil), (nil, "Google Docs", nil), (nil, "Look up Priya", nil), (nil, "Search the web for flights and email them to Kate", nil),
        (nil, "Remind me in ten minutes to call Dana", nil), (nil, "What's 9/11?", nil), (nil, "What's 5 dollars in euros?", nil), (nil, "What's on Thursday?", nil), (nil, "Reply to Sam saying Thursday works", nil), (nil, "", nil), (nil, "Okay.", nil), (nil, "No, the other one", nil), (nil, "Delete this", nil), (nil, "Send", nil), (nil, "Show me my messages", nil),
    ]

    /// Written with the others and before any of the code, then left alone while tuning.
    static let heldOut: [QuickPhrase] = [
        (nil, "Hey, could you bring up Terminal for me", "open Terminal"), (nil, "please launch Spotify", "open Spotify"), (nil, "I'd like you to open Excel", "open Microsoft Excel"), (nil, "Um, open Teams", "open Microsoft Teams"), (nil, "Switch over to Mail", "open Mail"), (nil, "Open the app store", "open App Store"),
        (nil, "Open Spottify", "open Spotify"), (nil, "open Zoom", "open zoom.us"), (nil, "Open QuickTime", "open QuickTime Player"), (nil, "Exit Spotify", "app_quit Spotify"), (nil, "Open Mail and then minimize Xcode", "open Mail; minimize Xcode “skylite — Agent.swift”"),
        (nil, "Just minimize the current window", "minimize Safari “Apple”"), (nil, "Go full screen", "fullscreen Safari “Apple”"), (nil, "Leave full screen mode", "exit fullscreen Safari “Apple”"), (nil, "Shut this window", "close Safari “Apple”"), (nil, "unminimize Notes", "restore Notes"),
        (nil, "Give me a new tab", "key cmd+t"), (nil, "switch to the next tab", "key ctrl+tab"), ("Google Chrome", "Bring back the tab I just closed", "key cmd+shift+t"), ("Google Chrome", "reload", "key cmd+r"), ("Finder", "go back", "key cmd+["),
        (nil, "Scroll down a little bit please", "scroll down"), (nil, "go to the top of the page", "key home"), (nil, "page up", "scroll up; scroll up; scroll up"), ("Notes", "select all of it and cut it", "key cmd+a; key cmd+x"), ("Notes", "Okay, paste", "key cmd+v"),
        (nil, "Find refund policy on this page", "key cmd+f; type refund policy"), (nil, "Press control tab", "key ctrl+tab"), (nil, "hit the space bar", "key space"), ("Notes", "Dictate thanks for coming", "type thanks for coming"),
        (nil, "Turn up the volume", "system volume up"), (nil, "volume at 25 percent", "system volume 25"), (nil, "Increase the brightness", "system brightness up"), (nil, "Skip to the next track", "media next"), (nil, "Stop the music", "media pause"), (nil, "Enable dark mode", "system dark on"), (nil, "Lock the computer", "system lock"),
        (nil, "Can you tell me what time it is?", "say 5:40"), (nil, "what's today's date", "say December 15"), (nil, "take me to wikipedia.org", "web wikipedia.org"), (nil, "Do a web search for running shoes", "web running shoes"), (nil, "Start a timer for 90 seconds", "timer 90 seconds"), (nil, "what's 250 divided by 8", "say 31.25"), (nil, "convert 3 pounds to grams", "say 1360"),

        (nil, "Open the window", nil), (nil, "Open up about your feelings", nil), (nil, "Open the file I was working on", nil), (nil, "Open Safari's settings", nil), (nil, "Open Contact", nil), (nil, "Quit smoking tips", nil), (nil, "Close the door", nil), (nil, "Close all my Safari windows but this one", nil), (nil, "Maximize profits", nil),
        (nil, "Scroll down and click the first link", nil), (nil, "Back up my files", nil), (nil, "Copy", "key cmd+c"), (nil, "Copy the link", nil), (nil, "Cut the meeting short", nil), (nil, "Save that image", nil), (nil, "Print the boarding pass from Kate's email", nil), (nil, "Press on", nil), ("Notes", "Type the same thing again", nil), ("Messages", "Type on my way\nand send", nil),
        (nil, "Play the next video from Kate", nil), (nil, "Pause my subscription", nil), (nil, "Turn up the contrast", nil), (nil, "Set the volume of the podcast lower", nil), (nil, "Lock in the date with Sam", nil), (nil, "What's the time difference with Oslo?", nil), (nil, "Go to sent", nil), (nil, "Go to the gym tomorrow at nine", nil), (nil, "Google Calendar invite for Kate", nil), (nil, "Search my email for invoices", nil), (nil, "Set a timer", nil), (nil, "What's 15 percent of the invoice?", nil), (nil, "Refresh my memory", nil), (nil, "Undo the last change to the calendar", nil), (nil, "Mute that guy", nil), (nil, "Next week works", nil), (nil, "open sam.lee@example.com", nil),
    ]

    /// Written after the first round, to try to trick the finished rules, and scored once before anything was changed for it.
    static let tricky: [QuickPhrase] = [
        (nil, "Open Pager", nil), (nil, "Open a page", nil), (nil, "Open the preview", nil), (nil, "Open up the calendar invite", nil), (nil, "Open Mail's junk folder", nil), (nil, "Open Music for airports", nil), (nil, "Open linear algebra notes", nil), (nil, "Open house on Saturday", nil), (nil, "Open Slack huddle", nil),
        (nil, "Switch to the Kate thread", nil), (nil, "Switch to Spanish", nil), (nil, "Go to notes", nil), (nil, "Go to settings", nil), (nil, "Go home", nil), (nil, "Start recording", nil), (nil, "Start the music app and play Miles Davis", nil), (nil, "Bring up the rear", nil), (nil, "Pull up Kate's email", nil),
        (nil, "Quit my job", nil), (nil, "Quit and reopen Safari", nil), (nil, "Exit the presentation", nil), (nil, "Quit Finder", nil), (nil, "Close Safari and Mail", nil), (nil, "Close the book", nil), (nil, "Close the deal", nil), (nil, "Close that window", nil), (nil, "Shut up", nil), (nil, "Shut down", nil), (nil, "Minimize everything except Notes", nil), (nil, "Restore the file I deleted", nil), (nil, "Restore my purchases", nil),
        (nil, "Copy that, over and out", nil), (nil, "Cut it out", nil), (nil, "Paste the address from Kate's email", nil), (nil, "Undo, redo, whatever", nil), (nil, "Print it and mail it to Dana", nil), ("TextEdit", "Save it as draft two", nil), ("TextEdit", "Save the date", nil),
        (nil, "Hit the gym", nil), (nil, "Hit me", nil), (nil, "Press the delete", nil), (nil, "Press delete", nil), (nil, "Press space to continue", nil), (nil, "Push it to GitHub", nil), (nil, "Press control W", nil), (nil, "Press F5", nil),
        ("Notes", "Type out a thank you note for Kate", nil), ("Notes", "Type faster", nil), ("Notes", "Dictate an email to Sam", nil), ("Notes", "Type hi to Sam", nil), ("Finder", "Type hello", nil), ("Slack", "Type hello then hit enter", nil),
        (nil, "Scroll up to where Sam mentions lunch", nil), (nil, "Go to the top five results", nil), (nil, "Back off", nil), (nil, "Forward this to Kate", nil), (nil, "Forward it", nil), (nil, "Refresh the sales numbers", nil), (nil, "Page Kate", nil), (nil, "Next, open the report", nil),
        (nil, "Volume five", nil), (nil, "Turn up at eight", nil), (nil, "Turn it off", nil), (nil, "Lower the price to 40", nil), (nil, "Stop the recording", nil), (nil, "Pause the download", nil), (nil, "Play the voicemail from Dana", nil), (nil, "Skip it", nil), ("FaceTime", "Pause", nil), (nil, "Dark mode", nil), (nil, "Lock the door", nil),
        (nil, "Set a timer for lunch", nil), (nil, "Timer for ten eggs", nil), (nil, "Set a meeting for 30 minutes", nil), (nil, "Set a timer for 10 minutes and text Kate when it's done", nil), (nil, "What's 24/7 support?", nil), (nil, "What's 50 50?", nil), (nil, "What is 5 to 6 in their notation", nil), (nil, "How many people are in the meeting?", nil), (nil, "How many cups are on the order?", nil), (nil, "Convert this to a PDF", nil), (nil, "What's the date on this invoice?", nil), (nil, "What's today's plan?", nil),
        (nil, "Google it", nil), (nil, "Google what this means", nil), (nil, "Open the website Kate sent", nil), (nil, "Go to apple.com and buy a Mac", nil), (nil, "Open sam.txt", nil), (nil, "Open main.swift in Xcode", nil), (nil, "Find the cheapest one on this page", nil), (nil, "Look up the address online for Dana and text it to her", nil),
        // And plain ones that should still go through
        (nil, "Turn the sound off", "system mute"), (nil, "Turn off the music", "media pause"), (nil, "Open a new tab and search for banana bread", "web banana bread"), (nil, "Would you mind opening Notes?", "open Notes"), (nil, "Can you open Calendar and Reminders", "open Calendar; open Reminders"), (nil, "Close this window please", "close Safari “Apple”"), (nil, "Minimize this one", "minimize Safari “Apple”"), (nil, "open a new tab in Safari", "key cmd+t"),
        ("Notes", "Go back in Safari", "open Safari; key cmd+["), (nil, "two plus two", nil), (nil, "What's two plus two?", "say 4"), (nil, "What's 20% off 60?", "say 48"), (nil, "Switch to Slack please", "open Slack"), (nil, "Make Safari full screen", "fullscreen Safari “Apple”"), (nil, "Google how to tie a tie", "web how to tie a tie"), (nil, "Set a timer for an hour and a half", "timer 1 hour 30 minutes"), (nil, "Put the volume at 30", "system volume 30"), (nil, "Press command A then command C", nil), (nil, "How much battery is left?", "system battery"), (nil, "Open Safari and Mail, then minimize Xcode", "open Safari; open Mail; minimize Xcode “skylite — Agent.swift”"),
    ]

    private static func brief(_ p: Quick.Plan?) -> String? {
        guard let p else { return nil }
        if p.actions.isEmpty { return "say " + p.say }
        return p.actions.map { a in
            switch a.action {
            case .open_app: return "open \(a.text!)"
            case .window: return "\(a.text!) \(a.target)"
            case .use: return [a.tool == .system || a.tool == .app_quit || a.tool == .web || a.tool == .media || a.tool == .timer || a.tool == .clipboard ? a.tool!.rawValue : "?", a.text!].filter { !$0.isEmpty }.joined(separator: " ") + (a.to.map { " > \($0)" } ?? "")
            default: return "\(a.action.rawValue) \(a.text ?? "")"
            }
        }.joined(separator: "; ")
    }

    /// What the new tools make of their words. Nothing here touches the Mac.
    private static func toolRules() {
        var right = 0, total = 0
        func check(_ what: String, _ ok: Bool) { total += 1; if ok { right += 1 } else { print("WRONG \(what)") } }
        for (q, want) in [("15% of 80", "12"), ("2 + 3 * 4", "14"), ("(2+3)*4", "20"), ("2^10", "1,024"), ("10 / 4", "2.5"), ("1,200 * 3", "3,600"), ("20% off 60", "48"), ("80 + 15%", "92"), ("square root of 144", "12"), ("-3 - -5", "2"), ("twenty-five times four", "100"),
                          ("5 miles in km", "5 miles is 8.0467 km"), ("72 fahrenheit in celsius", "72 fahrenheit is 22.2222 celsius"), ("how many cups in a liter", "1 liter is 4.1667 cups"), ("2 kg to pounds", "2 kg is 4.4092 pounds"), ("60 mph in km/h", "60 mph is 96.5606 km/h"), ("0.1 + 0.2", "0.3"), ("7 times 6 minus 2", "40"),
                          ("10 / 0", nil), ("5 miles in kg", nil), ("5", nil), ("rm -rf", nil), ("5 +", nil), ("1 2 + 3", nil), ("", nil), ("2 ^ ^ 3", nil), ("5 dollars in euros", nil)] as [(String, String?)] { let got = Calc.answer(q); check("calc \(q): \(got ?? "nil")", got == want) }
        for (q, want) in [("volume 40", .volume(40)), ("volume 40%", .volume(40)), ("set volume to 40 percent", .volume(40)), ("volume up", .volumeBy(12)), ("mute", .mute(true)), ("unmute", .mute(false)), ("brightness 60", .brightness(60)), ("dark on", .dark(true)), ("dark mode off", .dark(false)), ("light mode", .dark(false)), ("dark toggle", .dark(nil)), ("lock", .lock), ("lock screen", .lock), ("battery", .battery),
                          ("volume 400", nil), ("wifi off", nil), ("", nil), ("volume", nil), ("shut down", nil)] as [(String, Setting?)] { check("setting \(q)", Setting(q) == want) }
        for (q, want) in [("apple.com", "https://apple.com"), ("https://example.com/a?b=c", "https://example.com/a?b=c"), ("localhost:3000", "http://localhost:3000"), ("salt & pepper", "https://www.google.com/search?q=salt%20%26%20pepper"), ("c++ map", "https://www.google.com/search?q=c%2B%2B%20map"), ("report.pdf", "https://www.google.com/search?q=report.pdf"),
                          ("file:///etc/passwd", nil), ("javascript:alert(1)", nil), ("mailto:kate@example.com", nil), ("shortcuts://run?name=x", nil), ("x-apple.systempreferences:", "https://www.google.com/search?q=x-apple.systempreferences:")] as [(String, String?)] { let got = try? Web.url(q).absoluteString; check("web \(q): \(got ?? "nil")", got == want) }
        for (q, want) in [("10 minutes", 600), ("ten minutes tea", 600), ("1 hour 30 minutes", 5400), ("an hour and a half", 5400), ("half an hour", 1800), ("90 seconds", 90), ("twenty five minutes", 1500), ("1.5 hours", 5400), ("two minutes and 30 seconds", 150), ("tea", nil), ("0 minutes", nil), ("30 hours", nil)] as [(String, Double?)] { let got = Span.parse(q)?.seconds; check("timer \(q): \(got ?? -1)", got == want) }
        check("timer's name", Span.parse("ten minutes tea")?.rest == "tea")
        check("spans", Span.say(600) == "10 minutes" && Span.say(90) == "90 seconds" && Span.say(5400) == "1 hour 30 minutes" && Span.say(3600) == "1 hour")
        check("play doesn't pause", (try? Media.key("play", playing: ["Music"])) == .some(nil) && (try? Media.key("play", playing: [])) == 16)
        check("pause needs something playing", (try? Media.key("pause", playing: [])) == nil && (try? Media.key("pause", playing: ["Music"])) == 16)
        check("captions and schema know every tool", Tool.allCases.allSatisfy { t in Tool.guide.contains(t.rawValue) && !Action(left: "", action: .use, tool: t, target: "", risky: false).caption.isEmpty })
        check("undo after a tool is left alone", Quick.plan("Undo", apps: apps, windows: windows, front: "Notes “Notes”", now: Date(), last: Action(left: "", action: .use, tool: .calendar_move, target: "", risky: false)) == nil)
        check("nothing in front", Quick.plan("Close this window", apps: apps, windows: [], front: "none") == nil && Quick.plan("Copy", apps: apps, windows: [], front: "none") == nil)
        check("a film's full screen is the player's", Quick.plan("Make this full screen", apps: apps, windows: ["Safari “Cats - YouTube”"], front: "Safari “Cats - YouTube”") == nil)
        check("two windows of an app", Quick.plan("Minimize Mail", apps: apps, windows: ["Mail “Inbox”", "Mail “Re: Lunch”"], front: "Mail “Inbox”") == nil)
        check("no app by that name", Quick.plan("Open Slack", apps: ["Safari"], windows: windows, front: windows[0]) == nil)
        for (t, want) in [("Copy that.", true), ("Close the window, please.", true), ("What time is it?", true), ("Pause.", true), ("Okay, go back.", true), ("Scroll down.", false), ("Open Safari.", false), ("New tab.", false), ("Minimize Xcode", false), ("Set the volume to 40 percent", false)] { check("everyday: \(t)", Quick.everyday(t) == want) }
        func thing(_ role: String, _ label: String) -> Control { Control(role: role, label: label, frame: CGRect(x: 0, y: 0, width: 9, height: 9)) }
        let bar = [thing("button", "Archive"), thing("button", "Send"), thing("button", "Allow"), thing("tab", "News"), thing("button", "News"), thing("link", "Edit"), thing("link", "Edit"), thing("button", "Save As…"), thing("text", "Archive")]
        for (q, want) in [("Click Archive.", "Archive"), ("Okay, press the archive button please", "Archive"), ("Click save as", "Save As…"), ("Click the News tab", "News"), ("Click News", nil), ("Click Edit", nil), ("Click Send", nil), ("Click Allow", nil), ("Click Archive and then send it", nil), ("Click it", nil), ("Hit the road", nil), ("Don't click Archive", nil), ("Archive", nil)] as [(String, String?)] { let got = Quick.spot(q, in: bar)?.label; check("press “\(q)”: \(got ?? "left to the model")", got == want) }
        for (q, want) in [("Scroll down", true), ("Open Mail", true), ("Next tab", true), ("Close the tab", false), ("Undo", false), ("Volume up", false), ("Search the web for cats", false), ("Minimize Xcode", false)] { check("early “\(q)”", (Quick.plan(q, apps: apps, windows: windows, front: windows[0]).map(Quick.harmless) ?? false) == want) }
        func mixed(_ note: String, _ item: Int, _ titles: [String?], twice: Bool = false) -> Bool {
            var m = Mixup()
            let a = Action(left: note, action: .use, tool: .calendar_move, target: "", risky: false, item: item)
            if twice { try? m.check(a, titles: titles) }
            do { try m.check(a, titles: titles); return false } catch { return true }
        }
        let two = ["Design review", "Budget call"]
        check("the wrong event", mixed("Move design review to 11:00", 2, two))
        check("the right event", !mixed("Move design review to 11:00", 1, two))
        check("sent again, it goes through", !mixed("Move design review to 11:00", 2, two, twice: true))
        check("both named", !mixed("Move design review after budget call", 1, two) && !mixed("Move design review after budget call", 2, two))
        check("none named", !mixed("Move it to 11:00", 2, two) && !mixed("", 2, two) && !mixed("Move design review", 9, two))
        check("part of a word isn't the title", !mixed("Move the reviewer lunch", 2, ["Review", "Lunch with Kate"]))
        check("the same title twice", !mixed("Move standup to 9", 1, ["Standup", "Standup"]))
        var reader = Plan.Reader()
        let early = [#"{"left":"Move “A” [to] \"11\"","ste"#, #"ps":[{"action":"use","tool":"calendar_move","item":2},"#, #"{"action":"wait"}],"say":"x"}"#].flatMap { reader.add($0) }
        check("early steps carry the note", early.count == 2 && early.allSatisfy { $0?.left == #"Move “A” [to] "11""# })
        check("files don't count", !mixed("Delete dentist", 2, [nil, "Lunch"]))
        print("TOOLS \(right)/\(total)")
    }

    static func quick() {
        toolRules()
        let now = When.parse("2026-12-15 17:40")!.date
        func score(_ name: String, _ list: [QuickPhrase]) {
            var right = 0, wrongly = 0, missed = 0, none = 0, times: [Double] = []
            for p in list {
                let app = p.front ?? "Safari", front = windows.first { $0.hasPrefix(app) } ?? app, on = [front] + windows.filter { $0 != front }
                let t = DispatchTime.now().uptimeNanoseconds
                let got = brief(Quick.plan(p.say, apps: apps, windows: on, front: front, now: now))
                times.append(Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6)
                if p.want == nil { none += 1 }
                let ok = p.want.map { w in w.hasPrefix("say ") ? got?.hasPrefix("say ") == true && got!.replacingOccurrences(of: ",", with: "").contains(w.dropFirst(4)) : got == w } ?? (got == nil)
                if ok { right += 1; continue }
                if got != nil { wrongly += 1 } else { missed += 1 }
                print("WRONG “\(p.say)” in \(app): \(got ?? "left to the model"), not \(p.want ?? "left to the model")")
            }
            let sorted = times.sorted()
            print("\(name) \(right)/\(list.count) (\(none) must wait for the model)  acted wrongly \(wrongly)  missed \(missed)  median \(String(format: "%.2f", sorted[sorted.count / 2])) ms  slowest \(String(format: "%.2f", sorted.last!)) ms  first \(String(format: "%.2f", times[0])) ms")
        }
        score("QUICK", quickTuned)
        // This Mac's own apps, each opened by its full name
        var t = DispatchTime.now().uptimeNanoseconds
        func ms() -> String { defer { t = DispatchTime.now().uptimeNanoseconds }; return String(format: "%.1f", Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6) }
        let mine = Apps.names, scan = ms()
        let found = mine.filter { n in Quick.plan("Open \(n).", apps: mine, windows: [], front: "none").map { $0.actions.map(\.text) == [n] } ?? false }, other = mine.filter { n in Quick.plan("Open \(n).", apps: mine, windows: [], front: "none").map { $0.actions.map(\.text) != [n] } ?? false }
        print("APPS \(mine.count) found in \(scan) ms; \(found.count) open by name, \(mine.count - found.count - other.count) left to the model, \(other.count) opened wrongly")
        if CommandLine.arguments.contains("--held-out") { score("QUICK, UNSEEN", heldOut); score("QUICK, TRICKS", tricky) }
    }
}
