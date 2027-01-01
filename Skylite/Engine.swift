import AppKit

/// One size of the vision model. All three see images; smaller ones need less memory and make more mistakes.
struct Pack: Equatable, Identifiable {
    var name: String       // In plain words
    var repo: String
    var bytes: Int64       // Download
    var memory: Int        // GB a Mac needs
    var id: String { repo }

    static let all = [
        Pack(name: "Full", repo: "beamster/Qwen4-35B-A3B-Sushi-STQ-4bpw", bytes: 61_000_000_000, memory: 32),
        Pack(name: "Smallest", repo: "beamster/Qwen4-35B-A3B-Sushi-STQ-2.25bpw", bytes: 54_000_000_000, memory: 24),  // Before Compact, as it leaves 24 GB Macs more room and did as well as Full
        Pack(name: "Compact", repo: "beamster/Qwen4-35B-A3B-Sushi-STQ-3bpw", bytes: 57_000_000_000, memory: 24),
    ]
    nonisolated(unsafe) static var installedMemory = Int((Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824).rounded())
    var fits: Bool { memory <= Self.installedMemory }
    static var recommended: Pack? { all.first(where: \.fits) }

    /// What is already on this Mac wins: a finished copy, then a half-finished one, then the best that fits.
    static func best() -> Pack? {
        let ok = all.filter(\.fits)
        return ok.first(where: \.downloaded) ?? ok.max { $0.onDisk < $1.onDisk }.flatMap { $0.onDisk > 0 ? $0 : nil } ?? recommended
    }

    /// sushi's own folder, plus the one chosen in its settings, so nothing is downloaded twice.
    private static var roots: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".sushi")
        var list = [home.appendingPathComponent("models")]
        if let d = try? Data(contentsOf: home.appendingPathComponent("model-settings.json")), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
           let dir = (j["server"] as? [String: Any])?["models_dir"] as? String, !dir.isEmpty { list.append(URL(fileURLWithPath: (dir as NSString).expandingTildeInPath)) }
        return list
    }
    private var folders: [URL] { Self.roots.map { $0.appendingPathComponent(repo) } }
    var folder: URL { folders.first(where: Self.complete) ?? folders[0] }
    var downloaded: Bool { folders.contains(where: Self.complete) }

    /// Every file in sushi's list is there at its full size.
    private static func complete(_ folder: URL) -> Bool {
        struct List: Decodable { struct File: Decodable { var path: String; var size: Int64 }; var files: [File] }
        let fm = FileManager.default
        guard !fm.fileExists(atPath: folder.appendingPathComponent(".pull-incomplete").path),
              let d = try? Data(contentsOf: folder.appendingPathComponent(".sushi-pull.json")), let list = try? JSONDecoder().decode(List.self, from: d), !list.files.isEmpty else { return false }
        return list.files.allSatisfy { f in
            (try? fm.attributesOfItem(atPath: folder.appendingPathComponent(f.path).resolvingSymlinksInPath().path)[.size] as? Int64) == f.size
        }
    }

    /// Space it takes now, finished or not.
    var onDisk: Int64 {
        guard let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileAllocatedSizeKey]) else { return 0 }
        var sum: Int64 = 0
        for case let u as URL in all { sum += Int64((try? u.resourceValues(forKeys: [.fileAllocatedSizeKey]))?.fileAllocatedSize ?? 0) }
        return sum
    }
}

/// Downloads, starts and stops the vision model, so nobody needs Terminal.
/// A server that already has the model ready on the usual port is used as it is and never stopped.
@MainActor final class Engine: ObservableObject {
    enum State: Equatable {
        case idle, missing
        case off  // Switched off by the user: whatever needs no model still works
        case downloading(done: Int64, total: Int64, perSecond: Double)
        case starting, ready
        case failed(String)
    }

    static let shared = Engine()
    /// The size in use. Changes only before the model starts.
    nonisolated(unsafe) private(set) static var pack = Pack.all[0]
    /// Where the model answers. Set once, before anything asks.
    nonisolated(unsafe) static var base = URL(string: "http://localhost:12345")!

    nonisolated(unsafe) private static var sharedModelID: String?
    nonisolated static var requestModel: String { sharedModelID ?? pack.repo }

    @Published private(set) var state = State.idle
    private var picked = false
    private(set) var hasSharedOffer = false
    private var server: Process?, puller: Process?
    private var work: Task<Void, Never>?
    private var tries = 0
    private let ownPort: Int

    private let alone: Bool  // Don't look for a server someone else started
    private let sharedProbe: ([String]) async -> SharedQwen.Offer

    init(ownPort: Int = 12399, alone: Bool = false,
         sharedProbe: @escaping ([String]) async -> SharedQwen.Offer = { await SharedQwen.probe(supported: $0) }) {
        (self.ownPort, self.alone, self.sharedProbe) = (ownPort, alone, sharedProbe)
    }

    /// The copy inside the app, or Homebrew's when running from Xcode.
    nonisolated static var tool: URL? {
        [Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/sushi/sushi"), URL(fileURLWithPath: "/opt/homebrew/opt/sushi/libexec/sushi")]
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    func choose(_ p: Pack) {
        guard work == nil, puller == nil, state != .ready, state != .starting else { return }
        (Self.pack, picked, state) = (p, true, .idle)
        start()
    }

    /// Once selected, a temporarily unavailable proxy never causes a local
    /// server start or download during this app session.
    @discardableResult
    func preferShared() async -> Bool {
        guard !alone, server == nil, puller == nil else { return false }
        guard !Self.isOff else { state = .off; return true }
        let generation = LocalAIWork.generation
        guard let offer = try? await LocalAIWork.run(generation, operation: {
            await self.sharedProbe(Pack.all.map(\.repo))
        }), generation == LocalAIWork.generation, !Task.isCancelled else { return true }
        guard !Self.isOff else { state = .off; return true }
        switch offer {
        case .available(let model, let id):
            guard let pack = Pack.all.first(where: { $0.repo == model }) else { return false }
            hasSharedOffer = true
            (Self.base, Self.pack, Self.sharedModelID) = (SharedQwen.base, pack, id)
            state = .ready
        case .needsUpgrade:
            hasSharedOffer = true
            state = .failed("Update Local Models to connect to shared Qwen 4.")
        case .ambiguous:
            hasSharedOffer = true
            state = .failed("Local Models lists more than one match for shared Qwen 4.")
        case .absent:
            guard hasSharedOffer else { return false }
            state = .failed("Shared Qwen 4 is unavailable. Open Local Models and try again.")
        }
        return true
    }

    var isReady: Bool { state == .ready }

    /// Without the model: eyes, typing, simple commands and other assistants still work, and its memory is free.
    nonisolated static var isOff: Bool { UserDefaults.standard.bool(forKey: "modelOff") }
    func turn(on: Bool) {
        LocalAIWork.revoke()
        UserDefaults.standard.set(!on, forKey: "modelOff")
        tries = 0
        stop()
        guard on else { return state = .off }
        Task {
            while work != nil { try? await Task.sleep(for: .milliseconds(50)) }  // The last start is still winding down
            if !Self.isOff { start() }
        }
    }
    func waitUntilReady() async throws {
        let generation = LocalAIWork.generation
        if hasSharedOffer { await preferShared() }
        while true {
            try LocalAIWork.check(generation)
            if state == .ready { return }
            if case .failed(let why) = state { throw ModelError(why) }
            if state == .off { throw ModelError("That needs Local AI, which is off. Turn it on in Settings.") }
            if state == .missing { throw ModelError("The model isn't downloaded yet") }
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    // MARK: Running

    func start() {
        guard work == nil, state != .ready else { return }
        if !alone, Self.isOff { return state = .off }
        work = Task {
            defer { work = nil }
            if await preferShared() { return }
            let running = alone ? nil : await Self.answers(URL(string: "http://localhost:12345")!)
            guard !Task.isCancelled else { return }
            if let running {
                (Self.base, Self.pack) = (URL(string: "http://localhost:12345")!, running)
                state = .ready
                return Self.warm()
            }
            if !picked {
                let best = await Task.detached(operation: { Pack.best() }).value
                guard !Task.isCancelled else { return }
                if let best { Self.pack = best }
                picked = true
            }
            let pack = Self.pack
            let downloaded = await Task.detached(operation: { pack.downloaded }).value
            guard !Task.isCancelled else { return }
            guard downloaded else { return state = .missing }
            guard let tool = Self.tool else { return state = .failed("Part of Skylight is missing. Install it again.") }
            state = .starting
            let base = URL(string: "http://127.0.0.1:\(ownPort)")!
            let p = Process(), errors = Pipe(), tail = Tail()
            p.executableURL = tool
            p.arguments = ["serve", "--model", pack.folder.path, "--mtp", "--kv-quant", "8", "--ctx-size", "32768", "--max-concurrent", "1",
                           "--gpu-warm-secs", "300", "--prefix-cache-disk", "0", "--prefix-cache-mem", Pack.installedMemory < 48 ? "1GB" : "4GB", "--host", "127.0.0.1", "--port", "\(ownPort)",
                           "--no-update-check", "--log-file", "off"]  // Its log would keep the start of every request on disk
            p.standardOutput = FileHandle.nullDevice
            p.standardError = errors
            errors.fileHandleForReading.readabilityHandler = { tail.read($0) }  // In memory only
            do { try p.run() } catch { return state = .failed("The model couldn't start: \(error.localizedDescription)") }
            server = p
            Self.outlive(p)
            let begun = Date()
            while !Task.isCancelled {
                let ready = await Self.answers(base)
                guard !Task.isCancelled else { return }
                if ready == pack { break }
                if !p.isRunning { return state = .failed("The model stopped while starting. \(tail.last)") }
                if Date().timeIntervalSince(begun) > 300 { p.terminate(); return state = .failed("The model took too long to start.") }
                try? await Task.sleep(for: .milliseconds(300))
            }
            guard !Task.isCancelled else { return }
            Self.base = base
            state = .ready
            Self.warm()
            p.terminationHandler = { [weak self] q in Task { @MainActor in self?.died(q) } }
        }
    }

    /// Stops the server if this app goes without stopping it, as in a crash. sushi 1.11 no longer does that itself.
    private static func outlive(_ p: Process) {
        let w = Process()
        w.executableURL = URL(fileURLWithPath: "/bin/sh")
        w.arguments = ["-c", "while kill -0 $1 2>/dev/null; do kill -0 $0 2>/dev/null || { kill $1; exit; }; sleep 1; done", "\(ProcessInfo.processInfo.processIdentifier)", "\(p.processIdentifier)"]
        (w.standardInput, w.standardOutput, w.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice, FileHandle.nullDevice)
        try? w.run()
    }

    /// Starts it again twice, then says so.
    private func died(_ p: Process) {
        guard p === server, state == .ready else { return }
        server = nil
        tries += 1
        state = tries > 2 ? .failed("The model keeps stopping.") : .idle
        if state == .idle { start() }
    }

    /// Only ever stops what this app started.
    func stop() {
        work?.cancel()
        for p in [server, puller].compactMap({ $0 }) where p.isRunning { p.terminate() }
        (server, puller) = (nil, nil)
        state = .idle
    }

    func retry() {
        tries = 0
        if case .failed = state { state = .idle }
        if hasSharedOffer || Self.pack.downloaded { start() } else { download() }
    }

    private nonisolated static func answers(_ base: URL) async -> Pack? {
        var r = URLRequest(url: base.appendingPathComponent("v1/models"), timeoutInterval: 2)
        r.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (d, _) = try? await URLSession.shared.data(for: r), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        let ready = (j["data"] as? [[String: Any]] ?? []).filter { $0["state"] as? String == "ready" }.compactMap { $0["id"] as? String }
        return Pack.all.first { ready.contains($0.repo) }
    }

    // MARK: Warming up

    /// The fixed starts of the app's requests: each with only its system message, its schema and effort, and max_tokens 1.
    /// Made anew each time: they name the model, which may not be chosen yet.
    static var openings: () -> [Data] = { [] }
    private static var warming: Task<Void, Never>?

    /// Has the model read the openings now, so real requests that begin with the same bytes skip them.
    /// Happens by itself once the model is ready. Cheap to repeat, so call it again when the user starts to speak or type: it wakes the GPU too.
    static func warm() {
        guard warming == nil, !isOff, base != SharedQwen.base else { return }
        warming = Task {
            for o in openings() {
                var r = URLRequest(url: base.appendingPathComponent("v1/chat/completions"), timeoutInterval: 20)
                (r.httpMethod, r.httpBody) = ("POST", o)
                r.setValue("application/json", forHTTPHeaderField: "Content-Type")
                _ = try? await URLSession.shared.data(for: r)
            }
            warming = nil
        }
    }

    // MARK: Downloading

    /// Picks up where it left off. The size on disk is the progress, so this holds whatever the tool prints.
    func download() {
        guard work == nil, puller == nil else { return }
        work = Task {
            state = .starting
            if await preferShared() { work = nil; return }
            guard !Task.isCancelled else { work = nil; return }
            guard let tool = Self.tool else {
                work = nil
                return state = .failed("Part of Skylight is missing. Install it again.")
            }
            let pack = Self.pack
            picked = true
            state = .downloading(done: 0, total: pack.bytes, perSecond: 0)
            let p = Process(), out = Pipe(), tail = Tail()
            p.executableURL = tool
            p.arguments = ["pull", pack.repo]
            (p.standardOutput, p.standardError) = (out, out)
            out.fileHandleForReading.readabilityHandler = { tail.read($0) }
            do { try p.run() } catch { work = nil; return state = .failed("The download couldn't start: \(error.localizedDescription)") }
            puller = p
            var marks: [(Date, Int64)] = []
            while p.isRunning, !Task.isCancelled {
                let done = await Task.detached { pack.onDisk }.value
                marks.append((Date(), done))
                if marks.count > 20 { marks.removeFirst() }
                let span = marks.last!.0.timeIntervalSince(marks[0].0)
                if p.isRunning, !Task.isCancelled {
                    state = .downloading(done: min(done, pack.bytes), total: pack.bytes, perSecond: span > 1 ? max(0, Double(done - marks[0].1) / span) : 0)
                }
                try? await Task.sleep(for: .seconds(1))
            }
            let mine = puller === p
            if mine { puller = nil }
            work = nil
            guard mine, !Task.isCancelled else { return }
            if await Task.detached(operation: { pack.downloaded }).value { start() }
            else { state = .failed("The download stopped. \(tail.last)") }
        }
    }

    func pause() {
        work?.cancel()
        work = nil
        puller?.terminate()
        puller = nil
        state = .missing
    }

    /// The last readable line a tool printed.
    private final class Tail: @unchecked Sendable {
        private let lock = NSLock()
        private var text = ""
        /// Empty means the other end closed. It would be called again at once, forever, taking a whole core.
        func read(_ h: FileHandle) {
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil } else { add(d) }
        }
        func add(_ d: Data) { lock.withLock { text = String((text + String(decoding: d, as: UTF8.self)).suffix(2000)) } }
        var last: String {
            lock.withLock { text.components(separatedBy: CharacterSet(charactersIn: "\r\n")).last { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.map { String($0.prefix(160)) } ?? "" }
        }
    }
}
