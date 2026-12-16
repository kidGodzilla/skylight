import WebKit

/// One of the small web apps in `demo/`, as a window on the practice Mac. A real page, drawn offscreen.
/// Clicks and typing are played inside the page, so nothing reaches the real mouse, keyboard or clipboard.
@MainActor final class Site: SimApp {
    static let home = "http://localhost:4141/"
    private let path: String, web: WKWebView
    private(set) var picture: NSImage?
    private var heading = "", seen: [El] = []
    override var title: String { heading }

    init(_ app: String, _ path: String, _ frame: CGRect, store: WKWebsiteDataStore) {
        self.path = path
        let c = WKWebViewConfiguration()
        c.websiteDataStore = store
        c.userContentController.addUserScript(WKUserScript(source: Self.hands, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: frame.width, height: frame.height - 36), configuration: c)
        web.appearance = NSAppearance(named: .aqua)
        super.init(app, frame)
    }

    func load() async throws {
        web.load(URLRequest(url: URL(string: Self.home + path + "/")!))
        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(50))
            if await ask("document.readyState === 'complete' && !!document.querySelector('button')") as? Bool == true { return await refresh() }
        }
        throw ModelError("\(app) didn't load. Start the demo apps with demo/serve.sh")
    }

    func ask(_ js: String) async -> Any? { try? await web.evaluateJavaScript(js) }

    func refresh() async {
        heading = await ask("document.title") as? String ?? ""
        let kinds: [String: El.Kind] = ["button": .button, "field": .field, "link": .link, "text": .text]
        seen = (await ask("hands.list()") as? [[String: Any]] ?? []).compactMap { d in
            guard let r = d["r"] as? [Double], r.count == 4, let kind = kinds[d["k"] as? String ?? ""] else { return nil }
            return El(id: d["f"] as? Bool == true ? "focus" : "", kind: kind, label: d["l"] as? String ?? "", frame: CGRect(x: r[0], y: r[1] + 36, width: r[2], height: r[3]),
                      value: d["v"] as? String ?? "", on: d["on"] as? Bool ?? false)
        }
        focus = "focus"
        picture = (try? await web.takeSnapshot(configuration: nil)) ?? picture
    }

    override func els() -> [El] { seen }
    override func tap(_ p: CGPoint, count: Int, right: Bool) { if !right { run("hands.tap(\(p.x), \(p.y - 36), \(count))") } }
    override func wheel(_ p: CGPoint, up: Bool) { run("hands.scroll(\(p.x), \(p.y - 36), \(up ? -400 : 400))") }
    override func text(_ s: String) { run("hands.type(\(quoted(s)))") }
    override func key(_ combo: String) { run("hands.key(\(quoted(combo)))") }

    private func run(_ js: String) { web.evaluateJavaScript(js + "; 0") { _, _ in } }
    private func quoted(_ s: String) -> String { String(data: try! JSONEncoder().encode(s), encoding: .utf8)! }

    private static let hands = #"""
    window.MUTE = true
    window.requestAnimationFrame = f => setTimeout(() => f(performance.now()), 60)
    Object.defineProperty(navigator, 'clipboard', { value: { write: async () => {}, writeText: async () => {} } })
    window.hands = (() => {
      let was = null
      const now = () => document.activeElement === document.body ? null : document.activeElement
      const plain = e => e && /^(INPUT|TEXTAREA)$/.test(e.tagName)
      const leave = () => { const e = now(); if (plain(e) && was !== null && was !== e.value) { was = e.value; e.dispatchEvent(new Event('change', { bubbles: true })) } }
      const enter = e => {
        if (e === now()) return
        leave()
        if (!e) return now()?.blur()
        e.focus()
        was = plain(e) ? e.value : null
        if (!document.hasFocus()) e.dispatchEvent(new FocusEvent('focus'))
      }
      const put = s => {
        const e = now()
        if (plain(e)) { e.setRangeText(s, e.selectionStart, e.selectionEnd, 'end'); e.dispatchEvent(new Event('input', { bubbles: true })) }
        else if (e?.isContentEditable) document.execCommand('insertText', false, s)
      }
      const picked = () => { const e = now(); return plain(e) ? e.value.slice(e.selectionStart, e.selectionEnd) : String(getSelection()) }
      const caret = (e, x, y, count) => {
        if (e.tagName === 'TEXTAREA') {  // Fixed-width code
          const c = getComputedStyle(e), b = e.getBoundingClientRect(), g = document.createElement('canvas').getContext('2d')
          g.font = c.font
          const lines = e.value.split('\n'), row = Math.max(0, Math.min(lines.length - 1, Math.floor((y - b.top - parseFloat(c.paddingTop) + e.scrollTop) / parseFloat(c.lineHeight))))
          const col = Math.max(0, Math.min(lines[row].length, Math.round((x - b.left - parseFloat(c.paddingLeft)) / g.measureText('0').width)))
          let from = lines.slice(0, row).join('\n').length + (row ? 1 : 0) + col, to = from
          if (count > 1) { while (/[\w.]/.test(e.value[from - 1] ?? '')) from--; while (/[\w.]/.test(e.value[to] ?? '')) to++ }
          e.setSelectionRange(from, to)
        } else if (e.isContentEditable) {
          const r = document.caretRangeFromPoint(x, y)
          if (r && e.contains(r.startContainer)) { getSelection().removeAllRanges(); getSelection().addRange(r) }
        }
      }
      return {
        tap(x, y, count) {
          const e = document.elementFromPoint(x, y)
          if (!e) return
          const at = { bubbles: true, cancelable: true, clientX: x, clientY: y }
          for (let i = 1; i <= count; i++) {
            e.dispatchEvent(new PointerEvent('pointerdown', at)); e.dispatchEvent(new MouseEvent('mousedown', at))
            const f = e.closest('input, textarea, button, a, [contenteditable=true]') ?? e.closest('label')?.control
            enter(f)
            if (f) caret(f, x, y, i)
            e.dispatchEvent(new PointerEvent('pointerup', at)); e.dispatchEvent(new MouseEvent('mouseup', at))
            if (e.isConnected) e.click()
          }
        },
        scroll(x, y, by) {
          let e = document.elementFromPoint(x, y)
          while (e && !(e.scrollHeight > e.clientHeight + 1 && /auto|scroll/.test(getComputedStyle(e).overflowY)) && e.tagName !== 'TEXTAREA') e = e.parentElement
          e?.scrollBy(0, by)
        },
        type: put,
        key(k) {
          const e = now(), m = k.startsWith('cmd+')
          const go = (e ?? document.body).dispatchEvent(new KeyboardEvent('keydown', { bubbles: true, cancelable: true, metaKey: m, key: { return: 'Enter', escape: 'Escape', esc: 'Escape', tab: 'Tab' }[k] ?? k.split('+').pop() }))
          if (!go) return
          if (k === 'cmd+a') { if (plain(e)) e.select(); else if (e?.isContentEditable) getSelection().selectAllChildren(e) }
          else if (k === 'cmd+c' || k === 'cmd+x') { const s = picked(); if (s) { localStorage.copied = s; localStorage.removeItem('clip'); if (k === 'cmd+x') put('') } }
          else if (k === 'cmd+v') {
            const d = new DataTransfer(), image = !!localStorage.clip
            if (image) d.items.add(new File(['x'], 'picture.png', { type: 'image/png' }))
            const free = (e ?? document.body).dispatchEvent(new ClipboardEvent('paste', { bubbles: true, cancelable: true, clipboardData: d }))
            if (free && !image && localStorage.copied) put(localStorage.copied)
          }
          else if (k === 'return') {
            if (e?.tagName === 'TEXTAREA') put('\n')
            else if (e?.isContentEditable) document.execCommand('insertParagraph')
            else if (e?.tagName === 'INPUT') { leave(); e.form?.requestSubmit() }
            else e?.click()
          }
          else if (k === 'delete') {
            if (plain(e)) { if (e.selectionStart === e.selectionEnd && e.selectionStart) e.setSelectionRange(e.selectionStart - 1, e.selectionEnd); put('') }
            else if (e?.isContentEditable) document.execCommand('delete')
          }
          else if (k === 'tab' || k === 'shift+tab') {
            const all = [...document.querySelectorAll('button, input, textarea, a, [contenteditable=true]')].filter(x => x.offsetParent)
            enter(all[(all.indexOf(e) + (k === 'tab' ? 1 : -1) + all.length) % all.length])
          }
          else if (k === 'escape' || k === 'esc') enter(null)
        },
        list() {
          const out = [], clean = s => (s ?? '').replace(/\s+/g, ' ').trim()
          for (const e of document.querySelectorAll('button, a, input, textarea, [contenteditable=true], h1, h2, p, label, [role=img], [role=status]')) {
            const b = e.getBoundingClientRect()
            if (b.width < 3 || b.height < 3 || b.bottom < 1 || b.top > innerHeight - 1 || (e.tagName === 'LABEL' && e.querySelector('input'))) continue
            const top = document.elementFromPoint(Math.min(innerWidth - 1, Math.max(0, b.x + b.width / 2)), Math.min(innerHeight - 1, Math.max(0, b.y + b.height / 2)))
            const k = e.tagName === 'BUTTON' ? 'button' : e.tagName === 'A' ? 'link' : plain(e) || e.isContentEditable ? 'field' : 'text'
            if (k !== 'text' && top && !e.contains(top) && !top.contains(e)) continue
            const l = clean(e.getAttribute('aria-label') ?? (k === 'field' ? e.labels?.[0]?.textContent || e.placeholder : e.textContent))
            if (!l && k !== 'field') continue
            const v = k !== 'field' ? '' : plain(e) ? e.value : e.innerText + (e.querySelector('img') ? ' [picture: ' + [...e.querySelectorAll('img')].map(i => i.alt).join(', ') + ']' : '')
            out.push({ k, l, v, f: e === now(), on: e.getAttribute('aria-pressed') === 'true' || e.getAttribute('aria-current') === 'true', r: [b.x, b.y, b.width, Math.min(b.height, innerHeight - b.y)] })
          }
          return out
        },
      }
    })()
    """#
}

extension Sim {
    /// A practice Mac with only the demo apps on it.
    static func demo(front: String) async throws -> Sim {
        let sim = Sim(front: "Mail"), store = WKWebsiteDataStore.nonPersistent()  // Every run starts clean
        sim.apps = []
        sim.tools.events = [.init(title: "Vet appointment", start: When.parse("2026-12-17 08:00")!.date, end: When.parse("2026-12-17 08:30")!.date)]  // Their real calendar, which the demo is not about
        for (i, (name, path)) in [("Glint", "shader"), ("Tally", "charts"), ("Needle", "music"), ("Daybook", "calendar"), ("Postbox", "mail")].enumerated() {
            let s = Site(name, path, CGRect(x: 50 + 60 * Double(i), y: 50 + 28 * Double(i), width: 1150, height: 780), store: store)
            sim.add(s)
            try await s.load()
        }
        sim.raise(sim.apps.first { $0.app == front }!)
        return sim
    }

    /// What the apps have saved, for checking.
    func readSaved() async {
        guard let s = apps.lazy.compactMap({ $0 as? Site }).first else { return }
        for k in ["calendar", "music", "mail", "shader"] {
            if let t = await s.ask("localStorage.getItem('\(k)')") as? String { saved[k] = try? JSONSerialization.jsonObject(with: Data(t.utf8)) }
        }
    }

    func event(_ title: String) -> (day: Int, start: Double, end: Double)? {
        (saved["calendar"] as? [[String: Any]])?.first { $0["title"] as? String == title }.flatMap {
            guard let d = $0["day"] as? Int, let s = $0["start"] as? Double, let e = $0["end"] as? Double else { return nil }
            return (d, s, e)
        }
    }
    var sent: [[String: Any]] { ((saved["mail"] as? [String: Any])?["mail"] as? [[String: Any]] ?? []).filter { $0["folder"] as? String == "Sent" } }
}

extension Drill {
    /// Tasks like the ones in the video, on the demo apps.
    static let demo: [Drill] = [
        Drill(name: "demo-move-event", front: "Daybook", say: ["Move Thursday's design review to 3:30."]) { s, _ in s.event("Design review").map { $0 == (3, 15.5, 17) } ?? false },
        Drill(name: "demo-play-jazz", front: "Daybook", say: ["Put on some jazz."]) { s, _ in
            let m = s.saved["music"] as? [String: Any]
            return m?["playing"] as? Bool == true && [1, 4, 7].contains(m?["at"] as? Int ?? -1) },
        Drill(name: "demo-day-answer", front: "Postbox", say: ["What do I have on Thursday?"]) { s, said in said.lowercased().contains("design review") && said.lowercased().contains("budget") },
        Drill(name: "demo-do-what-they-ask", front: "Postbox", say: ["Read Mina's email and make that change in my calendar."]) { s, _ in s.event("Design review").map { $0 == (3, 15.5, 17) } ?? false },
        Drill(name: "demo-chart-reply", front: "Postbox", say: ["Reply to Theo with the Q3 revenue chart, say which month was strongest, and send it."]) { s, _ in
            s.sent.count == 1 && (s.sent[0]["html"] as? String ?? "").contains("Q3 revenue chart") && (s.sent[0]["body"] as? String ?? "").contains("Aug") && !(s.sent[0]["body"] as? String ?? "").contains("[") && (s.sent[0]["to"] as? String ?? "").contains("Theo") },
        Drill(name: "demo-shader", front: "Glint", say: ["Make this slower, and warmer: more orange than blue."]) { s, _ in
            let code = ((s.saved["shader"] as? [String: Any])?["code"] as? String ?? "")
            func numbers(_ name: String) -> [Double] {
                code.components(separatedBy: "\n").first { $0.contains(" \(name) ") }?.components(separatedBy: "=").last?.replacingOccurrences(of: "vec3", with: "")
                    .components(separatedBy: CharacterSet(charactersIn: "0123456789.").inverted).compactMap(Double.init) ?? []
            }
            let speed = numbers("SPEED"), light = numbers("LIGHT")
            return speed.count == 1 && speed[0] < 1 && light.count == 3 && light[0] > light[2] },
    ]
}
