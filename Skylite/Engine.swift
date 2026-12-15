import AppKit
import FluidAudio

/// Downloads, starts and stops the vision model, so nobody needs Terminal.
/// A server that already has the model ready on the usual port is used as it is and never stopped.
@MainActor final class Engine: ObservableObject {
    enum State: Equatable {
        case idle, missing
        case downloading(done: Int64, total: Int64, perSecond: Double)
        case starting, ready
        case failed(String)
    }

    static let shared = Engine()
    nonisolated static let model = "beamster/Qwen4-35B-A3B-Sushi-STQ-4bpw"
    nonisolated static let size: Int64 = 61_021_868_664
    /// Where the model answers. Set once, before anything asks.
    nonisolated(unsafe) static var base = URL(string: "http://localhost:12345")!

    @Published private(set) var state = State.idle
    private var server: Process?, puller: Process?
    private var work: Task<Void, Never>?
    private var tries = 0
    private let ownPort: Int

    init(ownPort: Int = 12399) { self.ownPort = ownPort }

    nonisolated static var folder: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".sushi/models/\(model)") }

    /// The copy inside the app, or Homebrew's when running from Xcode.
    nonisolated static var tool: URL? {
        [Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/sushi/sushi"), URL(fileURLWithPath: "/opt/homebrew/opt/sushi/libexec/sushi")]
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// Every file in the list is there at its full size.
    nonisolated static var downloaded: Bool {
        struct List: Decodable { struct File: Decodable { var path: String; var size: Int64 }; var files: [File] }
        guard let d = try? Data(contentsOf: folder.appendingPathComponent(".sushi-pull.json")), let list = try? JSONDecoder().decode(List.self, from: d), !list.files.isEmpty else { return false }
        return list.files.allSatisfy { f in
            let path = folder.appendingPathComponent(f.path).resolvingSymlinksInPath().path
            return (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int64) == f.size
        }
    }

    var isReady: Bool { state == .ready }
    func waitUntilReady() async throws {
        while state != .ready {
            if case .failed(let why) = state { throw ModelError(why) }
            if state == .missing { throw ModelError("The model isn't downloaded yet") }
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    // MARK: Running

    func start() {
        guard work == nil, state != .ready else { return }
        work = Task {
            defer { work = nil }
            if await Self.answers(URL(string: "http://localhost:12345")!) {
                Self.base = URL(string: "http://localhost:12345")!
                return state = .ready
            }
            guard await Task.detached(operation: { Self.downloaded }).value else { return state = .missing }
            guard let tool = Self.tool else { return state = .failed("Part of Skylight is missing. Install it again.") }
            state = .starting
            let base = URL(string: "http://127.0.0.1:\(ownPort)")!
            let p = Process(), errors = Pipe(), tail = Tail()
            p.executableURL = tool
            p.arguments = ["serve", "--model", Self.folder.path, "--mtp", "--kv-quant", "8", "--ctx-size", "32768", "--max-concurrent", "1",
                           "--prefix-cache-disk", "0", "--prefix-cache-mem", "4GB", "--host", "127.0.0.1", "--port", "\(ownPort)",
                           "--parent-pid", "\(ProcessInfo.processInfo.processIdentifier)"]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = errors
            errors.fileHandleForReading.readabilityHandler = { tail.add($0.availableData) }  // In memory only
            do { try p.run() } catch { return state = .failed("The model couldn't start: \(error.localizedDescription)") }
            server = p
            let begun = Date()
            while !Task.isCancelled {
                if await Self.answers(base) { break }
                if !p.isRunning { return state = .failed("The model stopped while starting. \(tail.last)") }
                if Date().timeIntervalSince(begun) > 300 { p.terminate(); return state = .failed("The model took too long to start.") }
                try? await Task.sleep(for: .milliseconds(300))
            }
            guard !Task.isCancelled else { return p.terminate() }
            Self.base = base
            state = .ready
            p.terminationHandler = { [weak self] q in Task { @MainActor in self?.died(q) } }
        }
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

    func retry() { tries = 0; if case .failed = state { state = .idle }; Self.downloaded ? start() : download() }

    private nonisolated static func answers(_ base: URL) async -> Bool {
        var r = URLRequest(url: base.appendingPathComponent("v1/models"), timeoutInterval: 2)
        r.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (d, _) = try? await URLSession.shared.data(for: r), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return false }
        return (j["data"] as? [[String: Any]] ?? []).contains { $0["id"] as? String == model && $0["state"] as? String == "ready" }
    }

    // MARK: Downloading

    /// Picks up where it left off. The size on disk is the progress, so this holds whatever the tool prints.
    func download() {
        guard work == nil, puller == nil else { return }
        guard let tool = Self.tool else { return state = .failed("Part of Skylight is missing. Install it again.") }
        state = .downloading(done: 0, total: Self.size, perSecond: 0)
        work = Task {
            let p = Process(), out = Pipe(), tail = Tail()
            p.executableURL = tool
            p.arguments = ["pull", Self.model]
            (p.standardOutput, p.standardError) = (out, out)
            out.fileHandleForReading.readabilityHandler = { tail.add($0.availableData) }
            do { try p.run() } catch { work = nil; return state = .failed("The download couldn't start: \(error.localizedDescription)") }
            puller = p
            var marks: [(Date, Int64)] = []
            while p.isRunning, !Task.isCancelled {
                let done = await Task.detached { Self.onDisk() }.value
                marks.append((Date(), done))
                if marks.count > 20 { marks.removeFirst() }
                let span = marks.last!.0.timeIntervalSince(marks[0].0)
                if p.isRunning, !Task.isCancelled {
                    state = .downloading(done: min(done, Self.size), total: Self.size, perSecond: span > 1 ? max(0, Double(done - marks[0].1) / span) : 0)
                }
                try? await Task.sleep(for: .seconds(1))
            }
            let mine = puller === p
            if mine { puller = nil }
            work = nil
            guard mine, !Task.isCancelled else { return }
            if await Task.detached(operation: { Self.downloaded }).value { start() }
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

    nonisolated static func onDisk() -> Int64 {
        guard let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileAllocatedSizeKey]) else { return 0 }
        var sum: Int64 = 0
        for case let u as URL in all { sum += Int64((try? u.resourceValues(forKeys: [.fileAllocatedSizeKey]))?.fileAllocatedSize ?? 0) }
        return sum
    }

    /// The last readable line a tool printed.
    private final class Tail: @unchecked Sendable {
        private let lock = NSLock()
        private var text = ""
        func add(_ d: Data) { lock.withLock { text = String((text + String(decoding: d, as: UTF8.self)).suffix(2000)) } }
        var last: String {
            lock.withLock { text.components(separatedBy: CharacterSet(charactersIn: "\r\n")).last { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.map { String($0.prefix(160)) } ?? "" }
        }
    }
}
