import AppKit
import AVFoundation
import FluidAudio

/// First launch, from a fresh install to a working app. Every step looks at the real state, so it can be left and picked up again.
@MainActor final class Setup: ObservableObject {
    enum Step: Int, CaseIterable { case welcome, screen, control, microphone, download, voice, ready }
    enum Permission { case needed, waiting, granted, denied }

    @Published var step = Step.welcome
    @Published private(set) var screen = Permission.needed       // .waiting: allowed in Settings, then needs a reopen
    @Published private(set) var control = Permission.needed
    @Published private(set) var microphone = Permission.needed
    @Published private(set) var model = Engine.State.idle
    @Published private(set) var pack = Pack.all[0]               // The size chosen for this Mac
    @Published private(set) var packOnDisk = false               // Already here in full
    @Published private(set) var packStarted: Int64 = 0           // Bytes here from an unfinished download
    @Published private(set) var speech = 0.0                     // Speech model, 0 to 1
    @Published private(set) var speechProblem: String?
    @Published private(set) var words = ""                       // Live words in the voice step
    @Published private(set) var heard = false
    @Published private(set) var voiceProblem: String?
    @Published private(set) var needsMove = false                // Running from the disk image
    @Published private(set) var blocker: String?                 // This Mac can't run it
    @Published private(set) var caution: String?                 // It can, but not comfortably
    var level: Float { fake ? 0.5 : ears.level }                 // Mic level, 0 to 1

    /// Called once, at the end.
    var onFinish: (_ openDemo: Bool) -> Void = { _ in }

    private let fake: Bool
    private let engine: Engine
    private let ears = Ears()
    private var poll: Timer?
    private var speechWork: Task<Void, Never>?

    static var finished: Bool {
        get { UserDefaults.standard.bool(forKey: "setupFinished") }
        set { UserDefaults.standard.set(newValue, forKey: "setupFinished") }
    }

    /// Something it can't work without is gone, such as a permission turned off later.
    static var needed: Bool {
        !finished || !CGPreflightScreenCaptureAccess() || !mayControl || AVCaptureDevice.authorizationStatus(for: .audio) != .authorized
            || (!Engine.shared.hasSharedOffer && Pack.best()?.downloaded != true) || !AsrModels.modelsExist(at: AsrModels.defaultCacheDirectory(for: .v2), version: .v2)
    }

    init(engine: Engine = .shared) {
        (self.engine, fake) = (engine, false)
        look()
        needsMove = Bundle.main.bundlePath.hasPrefix("/Volumes/") || Bundle.main.bundlePath.contains("/AppTranslocation/")
        checkMac()
        if blocker != nil { needsMove = false }  // Moving wouldn't help
        if UserDefaults.standard.bool(forKey: "setupStarted") { step = firstUnmet }
        engine.$state.receive(on: DispatchQueue.main).assign(to: &$model)
        poll = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
    }

    /// Made-up state, for pictures of every step. Touches nothing.
    init(fake step: Step, screen: Permission = .needed, control: Permission = .needed, microphone: Permission = .needed, model: Engine.State = .idle, speech: Double = 0,
         pack: Pack = Pack.all[0], packOnDisk: Bool = false, packStarted: Int64 = 0, words: String = "", heard: Bool = false, blocker: String? = nil, caution: String? = nil, needsMove: Bool = false) {
        (fake, engine) = (true, Engine())
        (self.step, self.screen, self.control, self.microphone, self.model, self.speech) = (step, screen, control, microphone, model, speech)
        (self.pack, self.packOnDisk, self.packStarted) = (pack, packOnDisk, packStarted)
        (self.words, self.heard, self.blocker, self.caution, self.needsMove) = (words, heard, blocker, caution, needsMove)
    }

    /// macOS 27.3 split Accessibility in two. Controlling other apps now has its own place in System Settings.
    static let split = ProcessInfo.processInfo.isOperatingSystemAtLeast(.init(majorVersion: 27, minorVersion: 3, patchVersion: 0)) || CommandLine.arguments.contains("--split")
    static let controlName = split ? "System & App Protection Override" : "Accessibility"
    static var mayControl: Bool { AXIsProcessTrusted() || (split && CGPreflightPostEventAccess()) }

    /// Has macOS ask, if it isn't allowed yet. From 27.3, asking for every app has to be said, or nobody is asked.
    @discardableResult static func askControl() -> Bool {
        var options: [String: Any] = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        if #available(macOS 27.3, *) { options[kAXTrustedCheckOptionTargetBundleIdentifier as String] = kAXTrustedCheckTargetAllApplications as String }
        return AXIsProcessTrustedWithOptions(options as CFDictionary) || mayControl
    }

    private var firstUnmet: Step {
        if screen != .granted { return .screen }
        if control != .granted { return .control }
        if microphone != .granted { return .microphone }
        return .download
    }

    private func checkMac() {
        let memory = Pack.installedMemory
        guard ProcessInfo.processInfo.isOperatingSystemAtLeast(.init(majorVersion: 26, minorVersion: 2, patchVersion: 0)) else { blocker = "Skylight needs macOS 26.2 or later."; return }
        if engine.hasSharedOffer {
            pack = Engine.pack
            return
        }
        guard let best = Pack.best() else { blocker = "Skylight needs 24 GB of memory. This Mac has \(memory) GB."; return }
        use(best)
        let free = (try? FileManager.default.homeDirectoryForCurrentUser.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? .max
        let need = packOnDisk ? 0 : max(0, pack.bytes - packStarted) + 3_000_000_000
        if free < need { blocker = "Skylight needs \(need / 1_000_000_000) GB of free space. This Mac has \(free / 1_000_000_000) GB." }
        else if memory < 48 { caution = "The model uses most of this Mac's memory. Close big apps while you use it." }
    }

    /// Sizes this Mac has the memory for, best first.
    var packs: [Pack] { Pack.all.filter(\.fits) }

    private func use(_ p: Pack) { (pack, packOnDisk) = (p, p.downloaded); packStarted = packOnDisk ? 0 : p.onDisk }

    /// Before downloading only.
    func choose(_ p: Pack) {
        guard !fake, model == .missing else { return }
        use(p)
        engine.choose(p)
    }

    private func look() {
        if CGPreflightScreenCaptureAccess() { if screen != .granted { screen = .granted } }
        if Self.mayControl { if control != .granted { control = .granted } }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: if microphone != .granted { microphone = .granted }
        case .denied, .restricted: if microphone != .denied { microphone = .denied }
        default: break
        }
    }

    // MARK: Moving on

    var canContinue: Bool {
        switch step {
        case .welcome: blocker == nil && !needsMove
        case .screen: screen == .granted
        case .control: control == .granted
        case .microphone: microphone == .granted
        case .download: (model == .ready || model == .off) && speech >= 1
        case .voice: heard
        case .ready: true
        }
    }

    func next() {
        guard !fake, canContinue || step == .voice, let n = Step(rawValue: step.rawValue + 1) else { return }
        go(n)
    }

    func back() {
        guard !fake, let p = Step(rawValue: step.rawValue - 1) else { return }
        go(p)
    }

    private func go(_ s: Step) {
        if step == .welcome { UserDefaults.standard.set(true, forKey: "setupStarted") }
        if step == .voice { ears.stop() }
        step = s
        if s == .download { arrive() }
        if s == .voice { listen() }
    }

    // MARK: Permissions

    func allowScreen() {
        guard !fake else { return }
        CGRequestScreenCaptureAccess()
        screen = CGPreflightScreenCaptureAccess() ? .granted : .waiting
    }
    func allowControl() {
        guard !fake else { return }
        control = Self.askControl() ? .granted : .waiting
    }
    func allowMicrophone() {
        guard !fake else { return }
        microphone = .waiting
        Task { microphone = await AVCaptureDevice.requestAccess(for: .audio) ? .granted : .denied }
    }
    func openSettings() {
        guard !fake else { return }
        let pane = [Step.screen: "Privacy_ScreenCapture", .control: "Privacy_Accessibility", .microphone: "Privacy_Microphone"][step] ?? "Privacy"
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }

    /// macOS ties a permission to how a copy was signed. After a differently signed copy, the switch shows on but the answer is no.
    /// Forgets Skylight's own answer for this step, then reopens so macOS asks again.
    func askAgain() {
        guard !fake, let id = Bundle.main.bundleIdentifier else { return }
        let services = [Step.screen: ["ScreenCapture"], .control: ["Accessibility", "PostEvent"] + (Self.split ? ["AccessibilityPerTarget", "PostEventPerTarget"] : []), .microphone: ["Microphone"]][step] ?? []
        for service in services {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            p.arguments = ["reset", service, id]
            do { try p.run(); p.waitUntilExit() } catch { continue }
        }
        reopen()
    }

    /// Screen Recording only takes effect in a fresh start.
    func reopen() { if !fake { Self.relaunch(Bundle.main.bundleURL) } }

    static func relaunch(_ app: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 $0 2>/dev/null; do sleep 0.1; done; open \"$1\"", "\(ProcessInfo.processInfo.processIdentifier)", app.path]
        try? p.run()
        NSApp.terminate(nil)
    }

    /// Copies itself to Applications and starts from there. Never replaces another copy without asking.
    func moveToApplications() {
        guard !fake else { return }
        let to = URL(fileURLWithPath: "/Applications/Skylight.app"), fm = FileManager.default
        do {
            if fm.fileExists(atPath: to.path) {
                let a = NSAlert()
                a.messageText = "Replace the Skylight in Applications?"
                a.informativeText = "The copy there goes to the Trash. Your settings stay."
                a.addButton(withTitle: "Replace"); a.addButton(withTitle: "Cancel")
                guard a.runModal() == .alertFirstButtonReturn else { return }
                try fm.trashItem(at: to, resultingItemURL: nil)
            }
            try fm.copyItem(at: Bundle.main.bundleURL, to: to)
            Self.relaunch(to)
        } catch { blocker = "Drag Skylight into Applications in Finder, then open it there. (\(error.localizedDescription))" }
    }

    // MARK: Models

    /// On reaching the step: load what is already here. Downloading waits for a click.
    private func arrive() {
        if engine.state == .idle { engine.start() }  // Loads it if it is here, reports .missing, or finds a running server
        if AsrModels.modelsExist(at: AsrModels.defaultCacheDirectory(for: .v2), version: .v2) { getSpeech() }
    }

    func download() {
        guard !fake else { return }
        if case .failed = engine.state { engine.retry() } else if engine.state == .missing { engine.download() }
        getSpeech()
    }
    func pause() { if !fake { engine.pause(); use(pack) } }

    private func getSpeech() {
        guard speechWork == nil, speech < 1 else { return }
        speechProblem = nil
        speechWork = Task {
            do {
                _ = try await AsrModels.download(version: .v2, progressHandler: { p in Task { @MainActor [weak self] in if let self, self.speech < 0.99 { self.speech = min(0.99, p.fractionCompleted) } } })
                try await Parakeet.shared.load()
                speech = 1
            } catch { speechProblem = "Speech recognition didn't download. \(error.localizedDescription)" }
            speechWork = nil
        }
    }

    // MARK: Trying the mic

    private func listen() {
        (words, heard, voiceProblem) = ("", false, nil)
        ears.onPartial = { [weak self] in if !$0.isEmpty { self?.words = $0 } }
        ears.onUtterance = { [weak self] text, _ in self?.words = text; self?.heard = true }
        ears.onError = { [weak self] in self?.voiceProblem = $0 }
        ears.start()
    }
    func listenAgain() { if !fake { ears.stop(); listen() } }

    func finish(openDemo: Bool) {
        guard !fake else { return }
        ears.stop()
        poll?.invalidate()
        Self.finished = true
        UserDefaults.standard.set(true, forKey: "listening")
        onFinish(openDemo)
    }
}
