import AVFoundation

/// Recordings with known ends, played into the ears through the microphone's own path at the speed of speech: `--practice listen folder`.
/// Nothing is heard or recorded. The folder holds sounds and a `truth.json` saying what was said, and when it stopped.
extension Practice {
    struct Truth: Decodable { var kind: String, want: [String], start: Double, end: Double, gaps: [[Double]], noise: String, reply: String?, speaks: Double?, quits: Double? }
    struct Ear { var name: String, truth: Truth, log: [(at: Double, what: String, text: String)], looks: Double }

    /// What is made of short recordings: `--practice words <folder>`. Tells how the name and “stop listening” are misheard.
    static func words(_ args: [String]) async {
        guard let i = args.firstIndex(of: "words"), args.indices.contains(i + 1), let all = try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: args[i + 1]), includingPropertiesForKeys: nil) else { return print("--practice words <folder>") }
        do { try await Parakeet.shared.load() } catch { return print("No speech model: \(error.localizedDescription)") }
        for u in all.filter({ $0.pathExtension == "wav" }).sorted(by: { $0.path < $1.path }) {
            guard let f = try? AVAudioFile(forReading: u, commonFormat: .pcmFormatFloat32, interleaved: false), f.processingFormat.sampleRate == 16_000, let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)),
                  (try? f.read(into: b)) != nil, let c = b.floatChannelData, let t = try? await Parakeet.shared.transcribe(Array(UnsafeBufferPointer(start: c[0], count: Int(b.frameLength)))) else { print("UNREADABLE \(u.lastPathComponent)"); continue }
            print("\(u.deletingPathExtension().lastPathComponent)\t\(Wake.request(in: t) != nil ? "called" : "-")\t\(Wake.sleeps(t) ? "sleeps" : "-")\t\(t)")
        }
    }

    static func listen(_ args: [String]) async {
        guard let i = args.firstIndex(of: "listen"), args.indices.contains(i + 1) else { return print("--practice listen <folder>") }
        let dir = URL(fileURLWithPath: args[i + 1]), only = args.firstIndex(of: "--only").map { args[$0 + 1] }, wide = args.contains("--wide") ? 4 : 1
        guard let d = try? Data(contentsOf: dir.appendingPathComponent("truth.json")), let truth = try? JSONDecoder().decode([String: Truth].self, from: d) else { return print("No truth.json") }
        do { try await Parakeet.shared.load() } catch { return print("No speech model: \(error.localizedDescription)") }
        _ = try? await Parakeet.shared.transcribe([Float](repeating: 0, count: 16_000))
        let names = truth.keys.filter { only == nil || $0.contains(only!) }.sorted()
        var all: [Ear] = []
        for at in stride(from: 0, to: names.count, by: wide) {
            await withTaskGroup(of: Ear.self) { g in
                for n in names[at..<min(at + wide, names.count)] { g.addTask { await play(dir.appendingPathComponent(n + ".wav"), truth[n]!) } }
                for await e in g { all.append(e) }
            }
        }
        all.sort { $0.name < $1.name }
        let plain = { (s: String) in s.lowercased().replacingOccurrences(of: "’", with: "'").split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init) }
        var quiet = (0, 0), overs: [Double] = [], delays: [Double] = [], likely: [Double] = [], cut = 0, lost = 0, retracted = 0, split = 0, stops: [Double] = [], missed = 0, wrongly = 0, byNoise: [String: [Double]] = [:]
        for e in all {
            let t = e.truth, said = e.log.filter { $0.what == "said" }, stop = e.log.first { $0.what == "stop" || ($0.what == "said" && ["stop", "stop it", "cancel", "never mind", "nevermind"].contains(plain($0.text).joined(separator: " "))) }
            var note = ""
            if let speaks = t.speaks {  // A reply is being read aloud, and perhaps talked over
                let over = e.log.first { $0.what == "interrupt" }, text = said.map(\.text).joined(separator: " ")
                if t.want.isEmpty { quiet.0 += 1; if over != nil || !said.isEmpty || stop != nil { quiet.1 += 1; note += " HEARD ITSELF" } }
                else if let over, over.at > speaks { overs.append(over.at - speaks); if Double(plain(t.want[0]).filter(Set(plain(text)).contains).count) < Double(plain(t.want[0]).count) * 0.6, stop == nil { note += " WORDS LOST" } }
                else { note += over == nil ? " NOT INTERRUPTED" : " HEARD ITSELF" }
            } else if t.kind == "stop" {
                if let stop { stops.append(stop.at - t.end) } else { missed += 1; note += " MISSED" }
            } else if t.kind == "keep", stop != nil { wrongly += 1; note += " STOPPED WRONGLY" }
            if t.kind != "stop", t.speaks == nil {
                // Every stretch that ends a sentence: the real end, and for two sentences the long gap between them.
                let ends = t.want.count > 1 ? t.gaps.filter { $0[1] - $0[0] > 0.9 }.map { $0[0] } + [t.end] : [t.end]
                for end in ends {
                    guard let s = said.first(where: { $0.at > end }) else { lost += 1; note += " NEVER SENT"; continue }
                    delays.append(s.at - end); byNoise[t.noise == "room" ? "quiet" : "noisy", default: []].append(s.at - end)
                    if let l = e.log.last(where: { $0.what == "likely" && $0.at > end && $0.at <= s.at }) { likely.append(l.at - end) }
                }
                if t.want.count == 1, said.contains(where: { $0.at < t.end }) { cut += 1; note += " CUT EARLY" }
                if said.filter({ !plain($0.text).isEmpty }).count > t.want.count { split += 1 }
                retracted += e.log.filter { $0.what == "retract" }.count
                let heard = Set(plain(said.map { $0.text }.joined(separator: " "))), want = plain(t.want.joined(separator: " "))
                if Double(want.filter(heard.contains).count) < Double(want.count) * 0.6 { note += " WORDS LOST" }
            }
            if !note.isEmpty || args.contains("--verbose") {
                print(note.isEmpty ? "ok" : note.trimmingCharacters(in: .whitespaces), e.name)
                for l in e.log where args.contains("--verbose") || l.what != "words" { print("     \(String(format: "%+.2f", l.at - t.end)) \(l.what) \(l.text)") }
            }
        }
        func line(_ name: String, _ x: [Double]) {
            let s = x.sorted()
            print("\(name) median \(s.isEmpty ? "-" : String(format: "%.2f", s[s.count / 2]))s  worst \(s.last.map { String(format: "%.2f", $0) } ?? "-")s  of \(s.count)")
        }
        if !delays.isEmpty {
            line("END OF SPEECH", delays); for (k, v) in byNoise.sorted(by: { $0.key < $1.key }) { line("  \(k)", v) }
            line("  early signal", likely)
            print("  cut early \(cut), split \(split), never sent \(lost), taken back \(retracted), of \(all.filter { $0.truth.kind != "stop" }.count) recordings")
        }
        if all.contains(where: { $0.truth.kind == "stop" || $0.truth.kind == "keep" }) { line("STOP", stops); print("  missed \(missed), stopped wrongly \(wrongly) of \(all.filter { $0.truth.kind == "keep" }.count)") }
        if quiet.0 > 0 { line("TALKED OVER, silent after", overs); print("  took its own voice for a request \(quiet.1) of \(quiet.0)") }
        let looks = all.map(\.looks).filter { $0 > 0 }.sorted()
        print("TRANSCRIBING median \(String(format: "%.0f", 1000 * (looks.isEmpty ? 0 : looks[looks.count / 2]))) ms")
    }

    private static func play(_ f: URL, _ truth: Truth) async -> Ear {
        var out = Ear(name: f.deletingPathExtension().lastPathComponent, truth: truth, log: [], looks: 0)
        guard let file = try? AVAudioFile(forReading: f), let recorder = Recorder(from: file.processingFormat) else { return out }
        let ears = Ears(), rate = file.processingFormat.sampleRate, size = AVAudioFrameCount(2048)
        var buffers: [AVAudioPCMBuffer] = []
        while file.framePosition < file.length, let b = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: size), (try? file.read(into: b, frameCount: size)) != nil, b.frameLength > 0 { buffers.append(b) }
        // The reply is a second sound, and stops when the ears say so.
        var echo: [Float] = []
        if let e = try? AVAudioFile(forReading: f.deletingPathExtension().appendingPathExtension("echo")), let b = AVAudioPCMBuffer(pcmFormat: e.processingFormat, frameCapacity: AVAudioFrameCount(e.length)), (try? e.read(into: b)) != nil {
            echo = Array(UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)))
        }
        let hush = Flag()
        let began = Date(), now = { Date().timeIntervalSince(began) }
        var last = -10.0
        ears.canExtend = { now() - last < 2 }  // A task that has begun to think and not yet acted
        ears.onPartial = { out.log.append((now(), "words", $0)) }
        ears.onUtterance = { text, whole in last = now(); out.log.append((now(), "said", whole ?? text)) }
        ears.onLikely = { out.log.append((now(), "likely", $0)) }  // new
        ears.onRetract = { out.log.append((now(), "retract", "")) }  // new
        ears.busy = { truth.kind == "stop" || truth.kind == "keep" }  // new
        ears.onStop = { out.log.append((now(), "stop", "")) }  // new
        ears.onInterrupt = { hush.on = true; out.log.append((now(), "interrupt", "")) }  // new
        if let reply = truth.reply {  // new
            Task { try? await Task.sleep(for: .seconds(truth.start)); ears.saying = reply; try? await Task.sleep(for: .seconds((truth.quits ?? truth.end) - truth.start)); ears.saying = nil }  // new
        }  // new
        let run = Task { try? await ears.run(recorder) }
        let sound = Sound(buffers), echo2 = echo
        await Task.detached(priority: .userInitiated) {
            for (n, b) in sound.buffers.enumerated() {  // A buffer arrives when its last sample has been heard
                let due = began.addingTimeInterval(Double(n + 1) * Double(size) / rate)
                try? await Task.sleep(for: .seconds(max(0, due.timeIntervalSinceNow)))
                if !hush.on { for i in 0..<Int(b.frameLength) where n * Int(size) + i < echo2.count { b.floatChannelData![0][i] += echo2[n * Int(size) + i] } }
                recorder.feed(b)
            }
        }.value
        run.cancel()
        if let t = try? await timed({ _ = try await Parakeet.shared.transcribe(recorder.audio + [Float](repeating: 0, count: 48_000)) }) { out.looks = t }
        return out
    }

    private static func timed(_ work: () async throws -> Void) async rethrows -> Double { let t = Date(); try await work(); return Date().timeIntervalSince(t) }
    private final class Flag: @unchecked Sendable { var on = false }
    private struct Sound: @unchecked Sendable { let buffers: [AVAudioPCMBuffer]; init(_ b: [AVAudioPCMBuffer]) { buffers = b } }
}

// MARK: Who is being spoken to

/// Lines for the quick test of whether words are for Skylight. Both sets were written before any rule was.
extension Practice {
    struct Line { var words: String, ours: Bool, doing: String? = nil, question: String? = nil, before: [String] = [] }
    private static func ours(_ s: String...) -> [Line] { s.map { Line(words: $0, ours: true) } }
    private static func theirs(_ s: String...) -> [Line] { s.map { Line(words: $0, ours: false) } }

    static let tuned: [Line] = ours(
        "Open the downloads folder.", "Close all my tabs.", "Can you open Slack?", "Turn the volume up.", "Please scroll to the bottom.", "Send an email to Priya about the launch.",
        "Switch to Notes.", "Quit Photoshop.", "Create a new document.", "Delete this file.", "Take a screenshot.", "Search the web for train times.", "Rename this folder to receipts.",
        "Reply to Marcus and tell him yes.", "Go to my inbox.", "What's on my calendar tomorrow?", "Show me the last email from Dana.", "Copy this paragraph into Notes.",
        "Set the brightness to half.", "Turn off notifications.", "Remind me to water the plants at six.", "Select all the text.", "Make the window smaller.", "Could you please zoom in?",
        "Find my tax return.", "Book a meeting with Theo on Monday.", "Is there anything from the bank?", "Play something quiet.", "Hide the toolbar.", "Save this as a PDF.")
        + theirs(
        "Can you pass me the salt?", "I'll open the door in a second.", "She said she'd send the email tomorrow.", "Close the door behind you, please.", "Turn the oven off, would you?",
        "Open your mouth.", "What time are you getting home?", "Send the kids up, dinner's ready.", "He moved all the folders and now nobody can find anything.", "Show me your homework.",
        "Play nicely, you two.", "Let's go to the park.", "I opened the file and it just crashed.", "Go to bed.", "Turn left at the lights.", "Did you feed the dog?", "Stop hitting your brother.",
        "Take the bins out when you go.", "Okay, so open Safari, and then you'll see a button at the top, yeah?", "Can you share your screen?", "You're on mute.", "Just close the laptop and come here.",
        "Move over a bit.", "Sounds good, talk to you later.", "Thanks so much, bye.", "Find your shoes, we're late.", "And then he clicks on the file and deletes it.", "Yeah, send me the file when you can.",
        "Delete his number, honestly.", "Check the mail on your way in.", "Open a window, I'm melting.", "Run to the shop for me.", "Look at this photo Dana sent me.", "Close your tabs, mate, you've got about fifty.")
        + [Line(words: "Use the second one.", ours: true, doing: "Attach the budget file"), Line(words: "Open the other file.", ours: true, doing: "Open the budget file"),
           Line(words: "Open the file I sent you, yeah, that one.", ours: false, before: ["Hi Tom, can you hear me?", "Great, I'll share in a second."]),
           Line(words: "Click on the settings menu, then scroll down.", ours: false, before: ["No, Mum, the other button.", "Okay, can you see the settings?"]),
           Line(words: "Yes.", ours: true, question: "Send this to Sam?"), Line(words: "Yeah, I'm nearly done, two minutes.", ours: false, question: "Send this to Sam?")]

    static let unseen: [Line] = ours(
        "Open System Settings.", "Scroll up.", "Close the other window.", "Can you find the email about the lease?", "Turn off dark mode.", "Please empty the trash.", "Forward this email to Kate.",
        "Minimize everything.", "Put the photos in a new folder.", "Type hello world.", "Add lunch with Nadia to my calendar on Friday.", "Switch to the next tab.", "Mute the Mac.",
        "Refresh the page.", "What did Dana say in her last email?", "Download the attachment.", "Open a new tab and go to the weather.", "Could you make the font bigger?", "Archive all of these messages.",
        "Click the blue button.", "Print this page.", "How many unread emails do I have?", "Move this file to the desktop.", "Pause the music.", "Draft a reply saying I'm busy.",
        "Launch the calculator.", "Show my reminders.", "Go to the second tab.", "Start a timer for ten minutes.", "Paste it here.")
        + theirs(
        "Could you open this jar for me?", "Close your eyes.", "Put the phone down.", "Turn the music down, I'm on a call.", "Go to your room.", "Find me a clean shirt, would you?", "Send Grandma my love.",
        "I need to delete some photos off my phone.", "Open the fridge and get the milk.", "Move your car, please.", "We should really close that account.", "Show Daddy what you made.",
        "Type faster, we're late!", "They clicked the link and lost everything.", "Click on the link I just sent you.", "Scroll down on your phone, it's near the bottom.", "What's on TV tonight?",
        "Let me open the door for you.", "Are you still in the meeting?", "Mum, can you print my homework?", "Bring up the laundry when you come.", "Check your email, I sent it an hour ago.",
        "Open the curtains.", "Press the button for the lift.", "Hi, can I book a table for two?", "Call me when you land.", "No, I told you, it's in the folder.", "Add some salt to it.",
        "So you go to settings, click on privacy, and turn that off.", "Start the car, I'll be right there.", "Save me a slice.", "Switch the kettle on.", "Play with your sister.", "Copy that, over.")
        + [Line(words: "Open the one from Monday instead.", ours: true, doing: "Open the newest report"), Line(words: "Open the document and go to page three, everyone.", ours: false, before: ["Morning, all.", "Can everybody see the agenda?"]),
           Line(words: "Send the email.", ours: true, doing: "Write an email to Kate"), Line(words: "Close the window, it's freezing.", ours: false, before: ["Brr."]),
           Line(words: "No, don't send it.", ours: true, question: "Send this to Sam?"), Line(words: "No, I'm not hungry, thanks.", ours: false, question: "Send this to Sam?")]
}

extension Practice {
    static func lines(_ more: [Line] = []) {
        func score(_ name: String, _ lines: [Line]) {
            var yes = 0, no = 0, unsure = 0, wrongYes = 0, wrongNo = 0
            for l in lines {
                let m = Wake.meant(l.words, running: l.doing != nil, asked: l.question != nil, talking: !l.before.isEmpty)
                switch m {
                case .yes: yes += 1; if !l.ours { wrongYes += 1; print("WRONG yes |", l.words) }
                case .no: no += 1; if l.ours { wrongNo += 1; print("WRONG no |", l.words) }
                case .unsure: unsure += 1
                }
                if CommandLine.arguments.contains("--verbose"), m == .unsure, l.ours { print("unsure |", l.words) }
            }
            let ours = lines.filter(\.ours).count
            print("\(name) \(lines.count) lines: settled \(yes + no) (\(yes) of \(ours) requests, \(no) of \(lines.count - ours) others), left to the model \(unsure), wrong yes \(wrongYes), wrong no \(wrongNo)")
        }
        score("TUNED", tuned); score("UNSEEN", unseen); if !more.isEmpty { score("HEARING", more) }
        for t in ["Stop.", "Cancel", "Never mind.", "Wait, stop!", "Stop stop stop", "Hey Skylight, stop.", "Please stop now", "No. Stop it."] where !Wake.stops(t) { print("FAIL should stop |", t) }
        for t in ["Stop by the shop.", "Cancel my 3 o'clock.", "Never mind the noise.", "Stop the music.", "Don't stop.", "Stop sign", "Bus stop", ""] where Wake.stops(t) { print("FAIL should not stop |", t) }
        let phrases: [(String, Phrase)] = [("Open the email from", .hanging), ("Reply to.", .hanging), ("Scroll down.", .closed), ("Open Safari.", .closed), ("Open the email.", .ready), ("Reply to Sam.", .open), ("Email Kate that", .hanging),
            ("Turn it on.", .ready), ("Zoom in.", .closed), ("Rename the budget file.", .open), ("Close this tab.", .closed), ("Open.", .hanging), ("Move it to the archive folder.", .ready), ("Put it in", .hanging), ("Turn on dark mode.", .closed), ("Send it to um", .hanging)]
        for (t, want) in phrases where Phrase.of(t) != want { print("FAIL \(t) is \(Phrase.of(t)), not \(want)") }
        print("PHRASES \(phrases.count)")
    }

    /// Replies made into sound and never played: how soon the first piece is ready, against waiting for all of it.
    static func voice(_ args: [String]) async {
        let t = Date()
        guard let k = try? await Mouth.voice() else { return print("No voice") }
        print("VOICE loaded in \(String(format: "%.1f", Date().timeIntervalSince(t)))s")
        let replies = ["Done.", "Your design review is now Friday at eleven.", "Which Sam did you mean, Sam Lee or Sam Ortiz?",
                       "I archived the email from Sam Ortiz. There are three more from him in your inbox, and one of them is marked as urgent.",
                       "You have four meetings on Thursday, starting with the design review at nine thirty and ending with a call with Dana at five."]
        var olds: [Double] = [], news: [Double] = []
        for (i, r) in replies.enumerated() {
            var old = 0.0, new = 0.0, before = 0.0, pieces = 0, gap = 0.0, samples: [Float] = []
            for _ in 0..<3 {
                var t = Date()
                let whole = try? await k.synthesizeDetailed(text: r)
                old += Date().timeIntervalSince(t) / 3
                before = Double(whole?.samples.prefix { abs($0) < 0.01 }.count ?? 0) / 24_000
                (t, pieces, samples, gap) = (Date(), 0, [], 0)
                var ends = 0.0  // When the sound so far would run out
                do {
                    for try await b in Mouth.render(r, with: k) {
                        let at = Date().timeIntervalSince(t)
                        if pieces == 0 { new += at / 3; ends = at } else { gap = max(gap, at - ends); ends = max(ends, at) }
                        ends += Double(b.frameLength) / b.format.sampleRate
                        pieces += 1
                        samples += UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength))
                    }
                } catch { print("FAILED", error.localizedDescription) }
            }
            let quiet = Double(samples.prefix { abs($0) < 0.01 }.count) / 24_000
            olds.append(old + before); news.append(new + quiet)
            print(String(format: "all at once %.0f + %.0f ms of silence, now %.0f + %.0f ms, %d pieces, %.1f s of sound%@", old * 1000, before * 1000, new * 1000, quiet * 1000, pieces, Double(samples.count) / 24_000, gap > 0 ? String(format: ", GAP %.2f s", gap) : ""), "|", r)
            if let i2 = args.firstIndex(of: "--out"), args.indices.contains(i2 + 1), let f = AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1), let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(samples.count)) {
                b.frameLength = b.frameCapacity
                b.floatChannelData![0].update(from: samples, count: samples.count)
                try? AVAudioFile(forWriting: URL(fileURLWithPath: args[i2 + 1]).appendingPathComponent("reply-\(i).wav"), settings: f.settings).write(from: b)
            }
        }
        print(String(format: "VOICE first word, median %.0f ms to %.0f ms, worst %.0f ms to %.0f ms", olds.sorted()[2] * 1000, news.sorted()[2] * 1000, olds.max()! * 1000, news.max()! * 1000))
    }
}
