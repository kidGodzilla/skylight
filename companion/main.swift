import AppKit
import WebKit

/// The five demo apps, each in its own window. A separate app, because Skylight never looks at its own windows.
/// Pages come from inside the bundle and nothing is saved, so every launch starts fresh.
final class Pages: NSObject, WKURLSchemeHandler {
    let root: URL
    init(_ root: URL) { self.root = root.resolvingSymlinksInPath() }

    func webView(_ w: WKWebView, start task: WKURLSchemeTask) {
        let url = task.request.url!
        let path = url.path(percentEncoded: false)  // Keeps the final slash, which url.path drops
        let file = root.appendingPathComponent(path.hasSuffix("/") ? path + "index.html" : path).resolvingSymlinksInPath()
        guard file.path.hasPrefix(root.path + "/"), let data = try? Data(contentsOf: file) else { NSLog("Missing demo page: \(url.path)"); return task.didFailWithError(URLError(.fileDoesNotExist)) }
        let types = ["html": "text/html; charset=utf-8", "js": "text/javascript", "css": "text/css", "svg": "image/svg+xml", "webmanifest": "application/manifest+json"]
        task.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                        headerFields: ["Content-Type": types[file.pathExtension] ?? "application/octet-stream", "Content-Length": "\(data.count)"])!)
        task.didReceive(data)
        task.didFinish()
    }
    func webView(_ w: WKWebView, stop task: WKURLSchemeTask) {}
}

final class Companion: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKScriptMessageHandler {
    private let apps = [("shader", "Shader Editor"), ("charts", "Charts"), ("music", "Music"), ("calendar", "Calendar"), ("mail", "Mail")]  // Back to front
    private var windows: [NSWindow] = []
    private let store = WKWebsiteDataStore.nonPersistent()
    private lazy var pages = Pages(Bundle.main.resourceURL!.appendingPathComponent("apps"))

    func applicationDidFinishLaunching(_ n: Notification) {
        menu()
        let shots = CommandLine.arguments.firstIndex(of: "--check").map { URL(fileURLWithPath: CommandLine.arguments[$0 + 1]) }
        let area = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 860)
        let size = NSSize(width: min(1080, area.width - 180), height: min(720, area.height - 130))
        for (i, (path, title)) in apps.enumerated() {
            let c = WKWebViewConfiguration()
            c.websiteDataStore = store
            c.mediaTypesRequiringUserActionForPlayback = []
            c.setURLSchemeHandler(pages, forURLScheme: "skylight-demo")
            c.userContentController.add(self, name: "copy")
            let web = Page(frame: NSRect(origin: .zero, size: size), configuration: c)
            web.load(URLRequest(url: URL(string: "skylight-demo://apps/\(path)/")!))
            let step = CGFloat(i)
            let w = NSWindow(contentRect: NSRect(x: area.minX + 24 + step * 32, y: area.maxY - size.height - 40 - step * 26, width: size.width, height: size.height),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            (w.title, w.contentView, w.isReleasedWhenClosed, w.tabbingMode) = (title, web, false, .disallowed)
            w.contentMinSize = NSSize(width: 760, height: 480)
            windows.append(w)
            if shots == nil { w.makeKeyAndOrderFront(nil) }
        }
        if let shots { Task { await check(shots) } } else { NSApp.activate(ignoringOtherApps: true) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }

    /// A chart copied in one window is also on the real clipboard.
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let d = m.body as? [String: String], let s = d["url"], let comma = s.firstIndex(of: ","), let png = Data(base64Encoded: String(s[s.index(after: comma)...])) else { return }
        for w in windows { (w.contentView as? WKWebView)?.callAsyncJavaScript("window.COPIED = picture", arguments: ["picture": d], in: nil, in: .page) }
        if CommandLine.arguments.contains("--check") { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(png, forType: .png)
    }

    private func menu() {
        let bar = NSMenu()
        func add(_ title: String, _ items: [(String, Selector, String)]) {
            let m = NSMenu(title: title)
            for (t, s, k) in items { m.addItem(withTitle: t, action: s, keyEquivalent: k) }
            let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            i.submenu = m
            bar.addItem(i)
        }
        add("Skylight Demo", [("Hide Skylight Demo", #selector(NSApplication.hide(_:)), "h"), ("Quit Skylight Demo", #selector(NSApplication.terminate(_:)), "q")])
        add("Edit", [("Undo", Selector(("undo:")), "z"), ("Redo", Selector(("redo:")), "Z"), ("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
                     ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")])
        add("Window", [("Close", #selector(NSWindow.performClose(_:)), "w"), ("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")])
        NSApp.mainMenu = bar
    }

    /// Proves the pages load and share what they copy, without showing a window or touching the clipboard.
    private func check(_ dir: URL) async {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? await Task.sleep(for: .seconds(2))
        func js(_ i: Int, _ s: String) async -> String { (try? await (windows[i].contentView as! WKWebView).evaluateJavaScript(s)).map { "\($0)" } ?? "failed" }
        for i in apps.indices { print(apps[i].1, "|", await js(i, "document.querySelector('h1').textContent + ' | buttons ' + document.querySelectorAll('button').length + ' | ' + (document.getElementById('problem')?.textContent || 'no problem')")) }
        _ = await js(1, "[...document.querySelectorAll('button')].find(b => b.textContent === 'Q3').click(); [...document.querySelectorAll('button')].find(b => b.textContent === 'Copy chart').click(); 0")
        try? await Task.sleep(for: .milliseconds(300))  // Far quicker than anyone clicks
        _ = await js(4, "document.querySelector('[aria-label^=Theo]').click(); [...document.querySelectorAll('button')].find(b => b.textContent === 'Reply').click(); [...document.querySelectorAll('button')].find(b => b.textContent === 'Insert copied picture').click(); 0")
        print("Chart reached the email |", await js(4, "document.querySelector('#body img')?.alt ?? 'no'"))
        for i in apps.indices {
            if let s = try? await (windows[i].contentView as! WKWebView).takeSnapshot(configuration: nil), let t = s.tiffRepresentation {
                try? NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(apps[i].0).png"))
            }
        }
        exit(0)
    }
}

/// A click works even when its window is at the back.
final class Page: WKWebView { override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true } }

let app = NSApplication.shared
let companion = Companion()
app.setActivationPolicy(CommandLine.arguments.contains("--check") ? .prohibited : .regular)
app.delegate = companion
app.run()
