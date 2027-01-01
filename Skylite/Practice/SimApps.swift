import AppKit

private func r(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }

struct Message { var from: String, subject: String, body: String, folder = "Inbox" }
struct Sent: Equatable { var to: String, subject: String, body: String }

final class Mail: SimApp {
    var messages = [
        Message(from: "Sam Lee", subject: "Lunch?", body: "Are you free for lunch on Thursday? Noon at the taco place."),
        Message(from: "Daily Deals", subject: "50% off everything", body: "Our biggest newsletter sale ever. Shop now!"),
        Message(from: "Sam Ortiz", subject: "Budget review", body: "Q3 numbers are attached. Can you look before Friday?"),
        Message(from: "Kate Moss-Bell", subject: "New address", body: "We moved! The new place is 48 Juniper Lane, Asheville."),
        Message(from: "Apex Hosting", subject: "Invoice 2291", body: "Your invoice for December is $184.50, due on the 20th."),
        Message(from: "Alex Kim", subject: "Designs", body: "Latest designs are ready for you to review."),
        Message(from: "GitHub", subject: "Build passed", body: "All checks have passed."),
        Message(from: "Jordan Wu", subject: "Weekend plans", body: "Hike on Saturday?"),
        Message(from: "Library", subject: "Book due soon", body: "Your loan ends on Monday."),
        Message(from: "Dentist", subject: "Appointment reminder", body: "See you on January 8 at 9:30."),
        Message(from: "Theo Park", subject: "Photos", body: "Here are the photos from the party."),
        Message(from: "Priya Nair", subject: "Contract", body: "The signed contract is attached."),
        Message(from: "Gym", subject: "Holiday hours", body: "We close early on the 24th."),
        Message(from: "You", subject: "Friday plan", body: "Draft to Kate.", folder: "Drafts"),
        Message(from: "You", subject: "Invoice", body: "Sent to Alex.", folder: "Sent"),
    ]
    var folder = "Inbox", top = 0, chosen: [Int] = [], single = false  // `single`: a list that ignores cmd, as some apps have
    var selected: Int? { get { chosen.last } set { chosen = newValue.map { [$0] } ?? [] } }
    var outbox: [Sent] = []
    override var title: String { folder }
    init() { super.init("Mail", r(60, 60, 1120, 640)) }

    private var rows: [Int] { messages.indices.filter { messages[$0].folder == folder } }
    override func els() -> [El] {
        var e = [El(id: "new", kind: .icon, label: "New Message", frame: r(200, 44, 40, 30), value: "square.and.pencil"),
                 El(id: "reply", kind: .icon, label: "Reply", frame: r(560, 44, 40, 30), value: "arrowshape.turn.up.left"),
                 El(id: "archive", kind: .icon, label: "Archive", frame: r(610, 44, 40, 30), value: "archivebox"),
                 El(id: "delete", kind: .icon, label: "Delete", frame: r(660, 44, 40, 30), value: "trash")]
        for (i, f) in ["Inbox", "Drafts", "Sent", "Archive", "Trash"].enumerated() {
            e.append(El(id: "f:" + f, kind: .row, label: f, frame: r(12, 90 + Double(i) * 34, 160, 30), on: f == folder))
        }
        for (n, i) in rows.dropFirst(top).prefix(9).enumerated() {
            e.append(El(id: "m:\(i)", kind: .row, label: "\(messages[i].from) — \(messages[i].subject)", frame: r(190, 90 + Double(n) * 58, 350, 52), on: chosen.contains(i)))
        }
        if chosen.count > 1 { e.append(El(id: "many", kind: .text, label: "\(chosen.count) messages selected", frame: r(700, 340, 300, 22))) }
        else if let s = selected, messages[s].folder == folder {
            e.append(El(id: "from", kind: .text, label: "From: \(messages[s].from)", frame: r(570, 96, 500, 22)))
            e.append(El(id: "subj", kind: .text, label: "Subject: \(messages[s].subject)", frame: r(570, 124, 500, 22)))
            e.append(El(id: "body", kind: .text, label: messages[s].body, frame: r(570, 164, 500, 200)))
        } else { e.append(El(id: "none", kind: .text, label: "No Message Selected", frame: r(760, 340, 300, 22))) }
        return e
    }
    override func areas() -> [(label: String, more: String, frame: CGRect)] {
        let n = rows.count
        return n > 9 ? [("Messages", Labels.more(above: Double(top) * 58, below: Double(n - top - 9) * 58) + "; " + Labels.whole(n), r(190, 90, 350, 522))] : []
    }
    private func move(to f: String) { for s in chosen { messages[s].folder = f }; chosen = [] }
    private func compose(to: String = "", subject: String = "") {
        let c = Compose(self, to: to, subject: subject); sim.add(c)
    }
    override func click(_ id: String, count: Int, right: Bool) {
        focus = nil
        if id.hasPrefix("f:") { (folder, selected, top) = (String(id.dropFirst(2)), nil, 0) }
        if id.hasPrefix("m:"), let i = Int(id.dropFirst(2)) {
            if !single, held == .maskCommand { if let at = chosen.firstIndex(of: i) { chosen.remove(at: at) } else { chosen.append(i) } }
            else if !single, held == .maskShift, let s = selected, let a = rows.firstIndex(of: s), let b = rows.firstIndex(of: i) { chosen = Array(rows[min(a, b)...max(a, b)]) }
            else { selected = i }
        }
        switch id {
        case "new": compose()
        case "reply": if let s = selected { compose(to: messages[s].from, subject: "Re: " + messages[s].subject) }
        case "archive": move(to: "Archive")
        case "delete": move(to: "Trash")
        default: break
        }
    }
    override func key(_ k: String) {
        switch k {
        case "cmd+n": compose()
        case "cmd+r": click("reply", count: 1, right: false)
        case "delete", "cmd+delete": move(to: "Trash")
        case "cmd+a": if !single { chosen = rows }
        case "up", "down":
            let l = rows; let at = selected.flatMap { l.firstIndex(of: $0) }
            let n = (at ?? -1) + (k == "down" ? 1 : -1); if l.indices.contains(n) { selected = l[n] }
        default: break
        }
    }
    override func scroll(up: Bool) { top = max(0, min(top + (up ? -6 : 6), max(0, rows.count - 9))) }
}

final class Compose: SimApp {
    let mail: Mail
    var fields: [String: String], all = false
    override var title: String { fields["subject"]!.isEmpty ? "New Message" : fields["subject"]! }
    init(_ m: Mail, to: String, subject: String) {
        mail = m; fields = ["to": to, "subject": subject, "body": ""]
        super.init("Mail", r(420, 220, 640, 440)); focus = to.isEmpty ? "to" : "body"
    }
    override func els() -> [El] {
        [El(id: "send", kind: .icon, label: "Send", frame: r(14, 44, 40, 30), value: "paperplane"),
         El(id: "to", kind: .field, label: "To", frame: r(14, 84, 612, 32), value: fields["to"]!),
         El(id: "subject", kind: .field, label: "Subject", frame: r(14, 122, 612, 32), value: fields["subject"]!),
         El(id: "body", kind: .field, label: "Message", frame: r(14, 162, 612, 262), value: fields["body"]!)]
    }
    override func click(_ id: String, count: Int, right: Bool) {
        all = false; if id == "send" { send() } else { focus = id }
    }
    private func send() {
        guard !fields["to"]!.isEmpty else { return }
        mail.outbox.append(Sent(to: fields["to"]!, subject: fields["subject"]!, body: fields["body"]!)); open = false
        mail.messages.append(Message(from: "To \(fields["to"]!)", subject: fields["subject"]!, body: fields["body"]!, folder: "Sent"))
    }
    override func text(_ s: String) { if let f = focus { fields[f] = all ? s : fields[f]! + s; all = false } }
    override func key(_ k: String) {
        switch k {
        case "shift+cmd+d", "cmd+shift+d": send()
        case "cmd+a": all = focus != nil
        case "tab": all = false; focus = focus == "to" ? "subject" : "body"
        case "return": if focus == "body" { fields["body"]! += "\n" }
        case "delete": if let f = focus { fields[f] = all ? "" : String(fields[f]!.dropLast()); all = false }
        case "cmd+w": open = false
        default: break
        }
    }
}

final class Safari: SimApp {
    var tabs = ["Apple", "Lasagne for six"], tab = 0, address = "", selectedAll = false
    var orders = 0, searches: [String] = [], loadingUntil = Date.distantPast
    override var title: String { tabs.isEmpty ? "Start Page" : Date() < loadingUntil ? "Loading…" : tabs[tab] }
    init() { super.init("Safari", r(240, 110, 1060, 700)) }
    override func els() -> [El] {
        var e = [El(id: "addr", kind: .field, label: "Search or enter website name", frame: r(250, 40, 560, 32), value: address),
                 El(id: "newtab", kind: .icon, label: "New Tab", frame: r(1010, 41, 36, 30), value: "plus")]
        for (i, t) in tabs.enumerated() {
            e.append(El(id: "t:\(i)", kind: .tab, label: t, frame: r(12 + Double(i) * 230, 80, 220, 28), on: i == tab))
            e.append(El(id: "x:\(i)", kind: .icon, label: "Close tab \(t)", frame: r(12 + Double(i) * 230 + 192, 83, 22, 22), value: "xmark"))
        }
        func t(_ s: String, _ y: Double) { e.append(El(id: "p\(y)", kind: .text, label: s, frame: r(60, y, 900, 24))) }
        let page = tabs.isEmpty ? "" : tabs[tab]
        if Date() < loadingUntil { return e }
        switch page {
        case "Cart": t("Your cart", 150); t("Wireless headphones — $249.00", 200); t("Pay with Visa ending 6411", 235)
            e.append(El(id: "order", kind: .primary, label: "Place Order", frame: r(60, 280, 130, 36)))
        case "Order placed": t("Thanks! Your order is confirmed.", 160)
        case "Lasagne for six": t("Lasagne for six", 150); t("500 g beef mince, 12 lasagne sheets, 700 ml passata, 1 onion, 250 g mozzarella", 190); t("Bake for 45 minutes at 180 degrees.", 225)
        case "Apple": t("iPhone", 150); t("Learn more about the new lineup.", 190)
        case let p where p.hasSuffix(" - Search"):
            let q = p.replacingOccurrences(of: " - Search", with: "")
            for i in 0..<4 { e.append(El(id: "res\(i)", kind: .link, label: "\(q.capitalized): \(["top results", "the complete guide", "reviews and tips", "videos"][i])", frame: r(50, 150 + Double(i) * 50, 700, 30))) }
        default: t(page == "Start Page" ? "Favorites" : page, 150)
        }
        return e
    }
    private func closeTab(_ i: Int) {
        guard tabs.indices.contains(i) else { return }
        tabs.remove(at: i); tab = max(0, min(tab, tabs.count - 1)); if tabs.isEmpty { open = false }
    }
    override func click(_ id: String, count: Int, right: Bool) {
        focus = nil
        if id == "addr" { focus = "addr"; selectedAll = true }
        if id == "newtab" { newTab() }
        if id.hasPrefix("t:") { tab = Int(id.dropFirst(2))!; address = "" }
        if id.hasPrefix("x:") { closeTab(Int(id.dropFirst(2))!) }
        if id == "order" { orders += 1; tabs[tab] = "Order placed" }
        if id.hasPrefix("res") { let l = els().first { $0.id == id }!.label; tabs[tab] = l; load() }
    }
    private func load() { loadingUntil = Date().addingTimeInterval(1.2) }
    private func newTab() { tabs.append("Start Page"); tab = tabs.count - 1; address = ""; focus = "addr" }
    override func text(_ s: String) { if focus == "addr" { address = selectedAll ? s : address + s; selectedAll = false } }
    override func key(_ k: String) {
        switch k {
        case "cmd+l": focus = "addr"; selectedAll = true
        case "cmd+a": selectedAll = true
        case "cmd+t": newTab()
        case "cmd+w": closeTab(tab)
        case "delete": address = selectedAll ? "" : String(address.dropLast()); selectedAll = false
        case "return" where focus == "addr" && !address.isEmpty:
            searches.append(address)
            if tabs.isEmpty { tabs = [""]; tab = 0 }
            tabs[tab] = address.contains(".") && !address.contains(" ") ? address : address + " - Search"
            focus = nil; load()
        default: break
        }
    }
}

final class NotesApp: SimApp {
    var notes = ["Gift ideas\nScarf, candles", "Wifi password\nhunter2-guest"], at = 0, all = false
    override var title: String { "Notes" }
    init() { super.init("Notes", r(520, 260, 780, 520)) }
    override func els() -> [El] {
        var e = [El(id: "new", kind: .icon, label: "New Note", frame: r(240, 44, 40, 30), value: "square.and.pencil"),
                 El(id: "del", kind: .icon, label: "Delete Note", frame: r(290, 44, 40, 30), value: "trash")]
        for (i, n) in notes.enumerated() { e.append(El(id: "n:\(i)", kind: .row, label: n.split(separator: "\n").first.map(String.init) ?? "New Note", frame: r(12, 90 + Double(i) * 40, 200, 34), on: i == at)) }
        if notes.indices.contains(at) { e.append(El(id: "body", kind: .field, label: "Note", frame: r(230, 90, 530, 410), value: notes[at])) }
        return e
    }
    override func click(_ id: String, count: Int, right: Bool) {
        focus = nil
        if id == "new" { notes.insert("", at: 0); at = 0; focus = "body" }
        if id == "del", notes.indices.contains(at) { notes.remove(at: at); at = 0 }
        if id.hasPrefix("n:") { at = Int(id.dropFirst(2))! }
        if id == "body" { focus = "body" }
        all = false
    }
    override func text(_ s: String) { if focus == "body" { notes[at] = all ? s : notes[at] + s; all = false } }
    override func key(_ k: String) {
        switch k {
        case "cmd+n": click("new", count: 1, right: false)
        case "cmd+a": all = focus == "body"
        case "return": if focus == "body" { notes[at] += "\n" }
        case "delete": if focus == "body" { notes[at] = all ? "" : String(notes[at].dropLast()); all = false }
        case "cmd+w": close()
        default: break
        }
    }
}

final class Finder: SimApp {
    var files = ["budget.xlsx", "holiday.jpg", "report.pdf", "todo.txt"], trash: [String] = [], selected: Int?, editing: String?, fresh = false, top = 0
    override var title: String { "Documents" }
    init() { super.init("Finder", r(120, 380, 720, 420)) }
    override func els() -> [El] {
        files.enumerated().dropFirst(top).prefix(8).map { i, f in
            let box = r(20, 60 + Double(i - top) * 42, 420, 36)
            return selected == i && editing != nil ? El(id: "edit", kind: .field, label: "Name", frame: box, value: editing!) : El(id: "x:\(i)", kind: .row, label: f, frame: box, on: selected == i)
        }
    }
    override func areas() -> [(label: String, more: String, frame: CGRect)] {
        let n = files.count
        return n > 8 ? [("Documents", Labels.more(above: Double(top) * 42, below: Double(max(n - top - 8, 0)) * 42) + "; " + Labels.whole(n), r(20, 60, 420, 336))] : []
    }
    override func scroll(up: Bool) { top = max(0, min(top + (up ? -6 : 6), max(0, files.count - 8))) }
    private func commit() { if let s = selected, let n = editing, !n.isEmpty { files[s] = n }; (editing, focus) = (nil, nil) }
    override func click(_ id: String, count: Int, right: Bool) {
        if id == "edit" { fresh = false; return }
        commit(); selected = Int(id.dropFirst(2))
    }
    override func text(_ s: String) { if let e = editing { editing = fresh ? s + ((s as NSString).pathExtension.isEmpty ? "." + (e as NSString).pathExtension : "") : e + s; fresh = false } }
    override func key(_ k: String) {
        switch k {
        case "return": if editing != nil { commit() } else if let s = selected { editing = files[s]; focus = "edit"; fresh = true }
        case "escape", "esc": (editing, focus) = (nil, nil)
        case "cmd+a": if editing != nil { fresh = true }
        case "delete" where editing != nil: editing = fresh ? "" : String(editing!.dropLast()); fresh = false
        case "cmd+delete": if let s = selected, editing == nil { trash.append(files.remove(at: s)); selected = nil }
        case "cmd+w": close()
        default: break
        }
    }
}

final class SystemSettings: SimApp {
    var pane = "General", dark = false, wifi = true, bluetooth = true
    override var title: String { pane }
    init() { super.init("System Settings", r(360, 140, 760, 560)) }
    override func els() -> [El] {
        var e = ["General", "Wi-Fi", "Bluetooth", "Appearance", "Sound", "Displays"].enumerated().map { i, p in
            El(id: "p:" + p, kind: .row, label: p, frame: r(12, 60 + Double(i) * 38, 200, 34), on: p == pane) }
        switch pane {
        case "Appearance":
            e.append(El(id: "light", kind: .button, label: "Light", frame: r(250, 80, 90, 34), on: !dark)); e.append(El(id: "dark", kind: .button, label: "Dark", frame: r(350, 80, 90, 34), on: dark))
        case "Wi-Fi": e.append(El(id: "wifi", kind: .toggle, label: "Wi-Fi", frame: r(250, 70, 460, 36), on: wifi))
        case "Bluetooth": e.append(El(id: "bt", kind: .toggle, label: "Bluetooth", frame: r(250, 70, 460, 36), on: bluetooth))
        default: e.append(El(id: "t", kind: .text, label: pane, frame: r(250, 76, 300, 24)))
        }
        return e
    }
    override func click(_ id: String, count: Int, right: Bool) {
        if id.hasPrefix("p:") { pane = String(id.dropFirst(2)) }
        switch id { case "light": dark = false; case "dark": dark = true; case "wifi": wifi.toggle(); case "bt": bluetooth.toggle(); default: break }
    }
    override func key(_ k: String) { if k == "cmd+w" { close() } }
}

final class Xcode: SimApp {
    var builds = 0, runs = 0, status = "Ready"
    override var title: String { "skylite — Agent.swift" }
    init() { super.init("Xcode", r(40, 50, 1180, 760)) }
    override func els() -> [El] {
        [El(id: "run", kind: .icon, label: "Run", frame: r(250, 42, 36, 30), value: "play.fill"),
         El(id: "status", kind: .text, label: status, frame: r(560, 48, 300, 22))]
            + ["Agent.swift", "App.swift", "Ears.swift", "Model.swift"].enumerated().map { i, f in El(id: "s:\(i)", kind: .row, label: f, frame: r(12, 90 + Double(i) * 30, 200, 27), on: i == 0) }
            + ["import AppKit", "import SwiftUI", "", "struct Step: Identifiable {", "    let id: Int", "    var action: Action", "}"].enumerated().map { i, l in
                El(id: "l\(i)", kind: .text, label: l, frame: r(260, 100 + Double(i) * 22, 600, 20), named: false) }
    }
    override func click(_ id: String, count: Int, right: Bool) { if id == "run" { runs += 1; status = "Running Skylight" } }
    override func key(_ k: String) {
        if k == "cmd+b" { builds += 1; status = "Build Succeeded" }
        if k == "cmd+r" { runs += 1; status = "Running Skylight" }
        if k == "cmd+w" { close() }
    }
}
