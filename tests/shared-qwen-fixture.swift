import Foundation

struct ModelError: Error { init(_ reason: String) {} }

@main
enum Fixture {
    @MainActor static func main() async throws {
        if Engine.isOff {
            let engine = Engine(sharedProbe: { _ in preconditionFailure("Probed while Local AI was off") })
            let handled = await engine.preferShared()
            precondition(handled && engine.state == .off)
            print("PASS Local AI off suppresses shared discovery")
            return
        }
        let pack = Pack.all[0]
        let supported = Pack.all.map(\.repo)
        func payload(_ state: String, upstream: String? = pack.repo, secondID: String = "other") -> Data {
            var row = ["id": "qwen4-35b", "owned_by": "sushi", "state": state]
            row["upstream_model"] = upstream
            return try! JSONSerialization.data(withJSONObject: ["server": "local-models", "protocol": 1, "data": [row, ["id": secondID, "owned_by": "other", "aliases": [pack.repo]]]])
        }
        for state in ["ready", "loading", "unloaded"] {
            precondition(SharedQwen.offer(data: payload(state), status: 200, supported: supported) == .available(pack: pack.repo, id: "qwen4-35b"))
        }
        precondition(SharedQwen.offer(data: payload("ready", upstream: nil), status: 200, supported: supported) == .needsUpgrade)
        precondition(SharedQwen.offer(data: payload("ready"), status: 403, supported: supported) == .absent)
        precondition(SharedQwen.offer(data: payload("ready", secondID: "QWEN4-35B"), status: 200, supported: supported) == .ambiguous)
        var offer = SharedQwen.Offer.available(pack: pack.repo, id: "qwen4-35b")
        let engine = Engine(sharedProbe: { _ in offer })
        engine.download() // An existing download click must recheck the proxy before starting a pull.
        try await engine.waitUntilReady()
        precondition(engine.hasSharedOffer && Engine.base == SharedQwen.base)
        precondition(Engine.requestModel == "qwen4-35b" && Engine.pack.repo == pack.repo)
        offer = .absent
        do { try await engine.waitUntilReady(); preconditionFailure("Proxy disappeared") }
        catch { precondition(engine.hasSharedOffer) }
        offer = .available(pack: pack.repo, id: "qwen4-35b")
        try await engine.waitUntilReady()
        precondition(Engine.base == SharedQwen.base)
        var pending: CheckedContinuation<SharedQwen.Offer, Never>?
        let interrupted = Engine(sharedProbe: { _ in
            await withCheckedContinuation { pending = $0 }
        })
        let oldProbe = Task { await interrupted.preferShared() }
        while pending == nil { await Task.yield() }
        let oldGeneration = LocalAIWork.generation
        LocalAIWork.revoke()
        pending?.resume(returning: .available(pack: pack.repo, id: "old"))
        _ = await oldProbe.value
        precondition(!interrupted.hasSharedOffer && Engine.requestModel == "qwen4-35b")
        do {
            try LocalAIWork.check(oldGeneration)
            preconditionFailure("Revoked response generation remained valid")
        } catch is CancellationError {}
        print("PASS revoked probe and response generations")
        print("PASS shared ready/cold/older proxy, download suppression and recovery")
    }
}
