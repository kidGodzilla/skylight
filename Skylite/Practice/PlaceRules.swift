import CoreGraphics
import Foundation

extension Practice {
    /// Which words of a request are looked up as names of files and folders, and how rows and saved files are read.
    static func placeRules() {
        var wrong = 0, all = 0
        func check(_ what: String, _ ok: Bool) { all += 1; if !ok { wrong += 1; print("WRONG \(what)") } }
        func finds(_ said: String, _ name: String, _ yes: Bool = true) { check("“\(said)” \(yes ? "names" : "doesn't name") “\(name)”", Places.names(in: said).contains { $0.lowercased() == name.lowercased() } == yes) }
        finds("In my Garden plans folder there's one called beds for spring. Open it.", "garden plans")
        finds("In my Garden plans folder there's one called beds for spring. Open it.", "beds for spring")
        finds("move everything from Receipts folder to the desktop", "receipts")
        finds("open report.pdf", "report.pdf")
        finds("Save it as Dog walker rota, in Pets and vets", "pets and vets")
        finds("Save it as Dog walker rota, in Pets and vets", "rota in pets", false)  // A comma ends a name
        finds("open my notes", "notes", false)
        finds("what's the weather like", "weather", false)
        check("about files", Places.about("in my Garden plans folder") && !Places.about("play some jazz"))
        check("nothing to look up", Places.names(in: "mute").isEmpty)
        check("quotes stay out of the search", Places.query(["a\"b", "c*d"]) == nil)
        func word(_ t: String, _ x: Double, _ y: Double, _ p: Int) -> Labels.Word { Labels.Word(path: [p], text: t, at: CGRect(x: x, y: y, width: 50, height: 17)) }
        check("a title kept last is read first", Labels.Word.inOrder([word("2 tins", 60, 30, 0), word("9:41", 10, 31, 1), word("Fence paint", 10, 10, 2)]) == ["Fence paint", "9:41", "2 tins"])
        check("one line goes left to right", Labels.Word.inOrder([word("b", 100, 10, 1), word("a", 0, 12, 0), word("c", 200, 11, 2)]) == ["a", "b", "c"])
        check("a page is not a file", Mac.place("https://example.com/a") == nil)
        check("a file elsewhere", Mac.place("file:///Volumes/Disk/a%20b.txt") == "/Volumes/Disk/a b.txt")
        let near = ["Sam Lee — Lunch?", "Sam Ortiz — Budget review", "Apex Hosting — Invoice 2291", "Priya Nair — Contract", "Gym — Holiday hours", "Theo Park — Photos", "Kate Moss-Bell — New address", "Safari", "Drafts", "Xcode", "GitHub — Build passed"]
        func sounds(_ t: String, _ want: String?) { let got = Sounds.alike(t, names: near); check("\(t) sounds like \(want ?? "nothing"), not \(got)", want.map { w in got.contains { $0.name.hasPrefix(w) } } ?? got.isEmpty) }
        sounds("Archive the email from Sam or tease.", "Sam Ortiz")
        sounds("Archive the male from pre a.", "Priya")
        sounds("Delete the email from Jim.", "Gym")
        sounds("How much is the in voice from a pecks?", "Apex")
        sounds("Send it to Kate Moss Bell", nil)
        sounds("Archive the email from Sam Ortiz", nil)
        sounds("what do you think about the weather today", nil)
        sounds("curious why you picked gmail specifically", nil)
        sounds("Reply to Theo and say thanks for the photos", nil)
        func unseen(_ t: String, _ want: String?) { let got = Sounds.unseen(t, names: near.filter { !$0.hasPrefix("Priya") }); check("\(t) leaves \(want ?? "nothing") to look for, not \(got ?? "nothing")", got == want) }
        unseen("Archive the male from pre a.", "pre a")
        unseen("Open the email from Priya.", "Priya")
        unseen("Archive the one from Marcus and reply to Theo", "Marcus")
        unseen("Archive the email from Sam Ortiz", nil)
        unseen("Delete the email from Jim.", nil)
        unseen("Archive everything from last week", nil)
        unseen("what do you think about the weather today", nil)
        print("PLACES \(all - wrong) of \(all)")
    }
}
