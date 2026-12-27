import Darwin
import Foundation
import Network

/// A bigger model the user already has, asked through its own command. It gets the question and nothing else.
enum Advisor: String, CaseIterable, Sendable {
    case claude, codex

    var name: String { self == .claude ? "Claude" : "Codex" }

    // MARK: Finding it

    /// Apps don't get the shell's PATH, so these are the usual places.
    private static let folders: [String] = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [home + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", home + "/.claude/local", home + "/.bun/bin", home + "/.npm-global/bin"]
    }()

    func find() -> URL? {
        let bundled = self == .claude ? [] : ["ChatGPT", "Codex"].flatMap { a in ["codex-cli/bin/codex", "codex"].map { "/Applications/\(a).app/Contents/Resources/\($0)" } }
        return (Self.folders.map { "\($0)/\(rawValue)" } + bundled).first {
            var folder: ObjCBool = false
            return FileManager.default.fileExists(atPath: $0, isDirectory: &folder) && !folder.boolValue && FileManager.default.isExecutableFile(atPath: $0)
        }.map { URL(fileURLWithPath: $0) }
    }
    static func installed() async -> [Advisor] { await Task.detached { allCases.filter { $0.find() != nil } }.value }

    // MARK: Asking it

    private static let style = "Answer in plain text without Markdown, in at most 80 words. The answer is shown in a small note, and there is no way to reply."

    /// It can search the web, and can't run commands, read files or start the user's own add-ons.
    func arguments(in folder: URL) -> [String] {
        switch self {
        case .claude: ["-p", "--output-format", "text", "--restricted", "--strict-mcp-config", "--tools", "WebSearch", "--allowedTools", "WebSearch", "--no-session-persistence", "--append-system-prompt", Self.style]
        case .codex: ["exec", "--sandbox", "read-only", "--skip-git-repo-check", "--ephemeral", "--ignore-user-config", "--ignore-rules"]
            + ["shell_tool", "unified_exec", "apps", "plugins", "hooks", "daemon_auto_start"].flatMap { ["--disable", $0] } + ["-C", folder.path, "-"]
        }
    }

    /// Only what it needs. Keys and the like stay out, so it uses its own sign-in.
    private static func environment(for tool: URL) -> [String: String] {
        let keep = ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "LC_ALL", "CLAUDE_CONFIG_DIR", "CODEX_HOME", "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "NO_PROXY", "http_proxy", "https_proxy", "all_proxy", "no_proxy", "SSL_CERT_FILE", "NODE_EXTRA_CA_CERTS"]
        var e = ProcessInfo.processInfo.environment.filter { keep.contains($0.key) }
        e["PATH"] = ([tool.deletingLastPathComponent().path] + folders + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]).joined(separator: ":")
        e["DISABLE_AUTOUPDATER"] = "1"  // It may be stopped at any moment
        return e
    }

    static let home = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Skylight/Ask")

    /// `tool` and `folder` are only given in practice.
    func ask(_ question: String, tool given: URL? = nil, folder: URL = home, seconds: Double = 120) async throws -> String {
        guard let tool = given ?? find() else { throw ModelError("\(name) isn't installed.") }
        if given == nil, await !Self.online() { throw ModelError("\(name) needs the internet, and this Mac is offline.") }
        try Task.checkCancellation()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let input = self == .claude ? question : "\(question)\n\n(\(Self.style))\n"  // Codex takes no instructions of its own
        let r = try await Child.run(tool, arguments(in: folder), input: input, folder: folder, environment: Self.environment(for: tool), seconds: seconds)
        try Task.checkCancellation()
        if r.late { throw ModelError("\(name) took longer than \(seconds < 120 ? "\(Int(seconds.rounded(.up))) seconds" : "\(Int(seconds / 60)) minutes"), so I stopped it.") }
        let text = r.out.trimmingCharacters(in: .whitespacesAndNewlines)
        guard r.status == 0 else { throw ModelError(problem(text + "\n" + r.err, besides: input)) }
        guard !text.isEmpty else { throw ModelError("\(name) gave no answer.") }
        return text.count > 8000 ? text.prefix(8000) + "…" : text
    }

    /// What went wrong, from what it printed. Codex repeats the question there, which says nothing about the problem.
    func problem(_ printed: String, besides question: String) -> String {
        let lines = printed.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !question.contains($0) }
        func has(_ p: String, _ s: String) -> Bool { s.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }
        let telling = lines.filter { has(#"error|failed|limit|quota|credit|logged in|log in|/login|expired|api key|offline|connect"#, $0) }, all = telling.joined(separator: "\n")
        if has(#"(usage|rate|session|weekly|hour|spend\w*) limit|hit your limit|limit reached|quota|out of credits|credit balance|\b429\b"#, all) { return "\(name)'s usage limit is reached. Try again later." }
        if has(#"not logged in|/login|codex login|log in again|sign in again|api key|unauthori[sz]ed|\b401\b|token.*expired|authentication"#, all) { return "\(name) isn't signed in. Run \(rawValue) in Terminal and sign in." }
        if has(#"enotfound|econn|etimedout|getaddrinfo|resolve host|dns|error sending request|unable to connect|connection (error|refused|failed)|network|offline|stream disconnected"#, all) { return "\(name) couldn't be reached. Check the internet connection." }
        guard let last = telling.last ?? lines.last else { return "\(name) stopped without an answer." }
        return "\(name) failed: " + last.replacingOccurrences(of: #"^\W*error:?\s*"#, with: "", options: [.regularExpression, .caseInsensitive]).prefix(200)
    }

    private static func online() async -> Bool {
        let m = NWPathMonitor(), paths = AsyncStream<Bool> { s in
            m.pathUpdateHandler = { s.yield($0.status != .unsatisfied) }
            m.start(queue: .global())
        }
        defer { m.cancel() }
        for await on in paths { return on }
        return true
    }
}

/// One run of a command, with no shell. When it is stopped, everything it started goes with it.
final class Child: @unchecked Sendable {
    struct Result { var status: Int32, out: String, err: String, late: Bool }

    private let process = Process(), lock = NSLock()
    private var started = false, stopped = false, late = false

    static func run(_ tool: URL, _ args: [String], input: String, folder: URL, environment: [String: String], seconds: Double) async throws -> Result {
        let e = Child()
        return try await withTaskCancellationHandler { try await e.go(tool, args, input, folder, environment, seconds) } onCancel: { e.stop() }
    }

    private func go(_ tool: URL, _ args: [String], _ input: String, _ folder: URL, _ environment: [String: String], _ seconds: Double) async throws -> Result {
        let out = Gather(), err = Gather(), feed = Pipe()
        (process.executableURL, process.arguments, process.currentDirectoryURL, process.environment) = (tool, args, folder, environment)
        (process.standardInput, process.standardOutput, process.standardError) = (feed, out.pipe, err.pipe)
        let to = feed.fileHandleForWriting
        _ = fcntl(to.fileDescriptor, F_SETNOSIGPIPE, 1)  // It may quit without reading
        let clock = Task { try await Task.sleep(for: .seconds(seconds)); self.stop(late: true) }
        defer { clock.cancel(); out.close(); err.close() }
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            process.terminationHandler = { _ in c.resume() }
            do {
                try lock.withLock {
                    if stopped { throw CancellationError() }
                    try process.run()
                    started = true
                }
                Task.detached { try? to.write(contentsOf: Data(input.utf8)); try? to.close() }
            } catch {
                process.terminationHandler = nil
                c.resume(throwing: error)
            }
        }
        for _ in 0..<100 where !(out.ended && err.ended) { try? await Task.sleep(for: .milliseconds(10)) }  // Something it left behind may hold these open
        return Result(status: process.terminationReason == .exit ? process.terminationStatus : -1, out: out.text, err: err.text, late: lock.withLock { late })
    }

    private func stop(late: Bool = false) {
        lock.withLock {
            guard !stopped else { return }
            stopped = true
            guard started, process.isRunning else { return }
            self.late = late
            let pid = process.processIdentifier, all = Self.family(pid)
            if getpgid(pid) == pid { kill(-pid, SIGKILL) }
            for p in all { kill(p, SIGKILL) }
        }
    }

    /// A process and all it started, itself first.
    static func family(_ pid: pid_t) -> [pid_t] {
        var found = [pid], at = 0
        while at < found.count, found.count < 500 {
            var kids = [pid_t](repeating: 0, count: 256)
            let n = proc_listchildpids(found[at], &kids, Int32(kids.count * MemoryLayout<pid_t>.size))
            if n > 0 { found += kids.prefix(Int(n)).filter { $0 > 0 && !found.contains($0) } }
            at += 1
        }
        return found
    }

    /// Reads everything, so the command never waits, and keeps the first megabyte.
    private final class Gather: @unchecked Sendable {
        let pipe = Pipe()
        private let lock = NSLock()
        private var data = Data(), done = false
        var ended: Bool { lock.withLock { done } }
        var text: String { lock.withLock { String(decoding: data, as: UTF8.self) } }

        init() {
            pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
                let d = h.availableData
                if d.isEmpty { h.readabilityHandler = nil }
                guard let self else { return }
                lock.withLock { if d.isEmpty { self.done = true } else if self.data.count < 1_000_000 { self.data.append(d) } }
            }
        }
        func close() { pipe.fileHandleForReading.readabilityHandler = nil }
    }
}
