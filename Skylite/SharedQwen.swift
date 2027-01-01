import Foundation

enum SharedQwen {
    static let base = URL(string: "http://127.0.0.1:4000")!
    enum Offer: Equatable {
        case absent, needsUpgrade, ambiguous
        case available(pack: String, id: String)
    }

    // Listing is side-effect free. A cold model is available for the first
    // request even though its weights have not been loaded yet.
    static func offer(data: Data, status: Int, supported: [String]) -> Offer {
        guard status == 200,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["server"] as? String == "local-models",
              let rows = object["data"] as? [[String: Any]] else { return .absent }
        var matches: [(pack: String, id: String)] = []
        for row in rows {
            guard row["owned_by"] as? String == "sushi",
                  let upstream = row["upstream_model"] as? String,
                  let match = supported.first(where: { $0.caseInsensitiveCompare(upstream) == .orderedSame }),
                  ["ready", "loading", "unloaded"].contains(row["state"] as? String ?? "") else { continue }
            guard let id = row["id"] as? String, !id.isEmpty,
                  rows.filter({ ($0["id"] as? String)?.lowercased() == id.lowercased() }).count == 1
            else { return .ambiguous }
            matches.append((match, id))
        }
        if matches.count > 1 { return .ambiguous }
        if let match = matches.first { return .available(pack: match.pack, id: match.id) }
        // Old proxies advertised only the alias. Suppress local downloads,
        // but don't send screen-derived prompts to an unrecognized launcher.
        return rows.contains { $0["id"] as? String == "qwen4-35b" } ? .needsUpgrade : .absent
    }

    static func probe(supported: [String], session: URLSession = localSession) async -> Offer {
        var request = URLRequest(url: base.appendingPathComponent("v1/models"), timeoutInterval: 2)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (bytes, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse, http.url == request.url else { return .absent }
        return offer(data: bytes, status: http.statusCode, supported: supported)
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    static let localSession = URLSession(configuration: .ephemeral, delegate: NoRedirects(), delegateQueue: nil)
}

/// A switch cycle invalidates work even if Local AI is enabled again before it returns.
@MainActor
enum LocalAIWork {
    private(set) static var generation = UUID()
    private static var active: [UUID: () -> Void] = [:]

    static func revoke() {
        generation = UUID()
        for cancel in active.values { cancel() }
        active.removeAll()
    }

    static func check(_ expected: UUID) throws {
        try Task.checkCancellation()
        guard generation == expected else { throw CancellationError() }
    }

    static func run<T: Sendable>(_ expected: UUID, operation: @escaping @MainActor () async throws -> T) async throws -> T {
        try check(expected)
        let id = UUID()
        let task = Task { @MainActor in
            try check(expected)
            return try await operation()
        }
        active[id] = { task.cancel() }
        defer { active[id] = nil }
        let value = try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
        try check(expected)
        return value
    }
}
