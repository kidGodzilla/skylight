import AppIntents

/// Puts Skylight in the Shortcuts app, where a task can run at a time of day, when an email arrives and so on.
struct AskSkylight: AppIntent {
    static let title: LocalizedStringResource = "Ask Skylight"
    static let description = IntentDescription("Gives Skylight a task. It starts right away, and always asks before it sends, buys or deletes anything.")
    static let openAppWhenRun = false

    @Parameter(title: "Task", inputOptions: .init(multiline: true)) var request: String
    static var parameterSummary: some ParameterSummary { Summary("Ask Skylight: \(\.$request)") }

    @MainActor func perform() async throws -> some IntentResult {
        for _ in 0..<150 where Agent.main == nil { try await Task.sleep(for: .milliseconds(100)) }  // It may just have been launched
        guard let agent = Agent.main else { throw ModelError("Finish setting up Skylight first.") }
        try agent.begin(unattended: request)
        return .result()
    }
}

struct SkylightShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AskSkylight(), phrases: ["Ask \(.applicationName)"], shortTitle: "Ask Skylight", systemImageName: "light.recessed")
    }
}
