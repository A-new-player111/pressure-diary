import Foundation
import Combine

#if canImport(WatchConnectivity)
import WatchConnectivity

final class WatchConnectivityService: NSObject, ObservableObject {
    @Published private(set) var isReachable = false
    var onVitals: ((CurrentVitals) -> Void)?
    var onHealthSummary: ((WatchHealthSummary) -> Void)?
    var onAIPlan: ((AICoachPlan) -> Void)?
    var onAIChatRequest: ((AICoachChatRequest) -> Void)?
    var onAIChatResponse: ((AICoachChatResponse) -> Void)?
    var onAIChatTranscript: ((AICoachChatTranscript) -> Void)?
    var onCommand: ((String) -> Void)?
    var onReady: (() -> Void)?
    var onReachabilityChanged: ((Bool) -> Void)?
    private var pendingChatRequestData: Data?
    private var pendingChatResponseData: Data?
    private var pendingChatTranscriptData: Data?
    private let lastChatTranscriptKey = "recovery-lab.last-watch-transcript.v1"

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
        isReachable = session.isReachable
        LocalLiveBridgeClient.shared.retryPending()
    }

    func send(_ vitals: CurrentVitals) {
        // Only attempt WatchConnectivity on a supported session. Local bridge
        // updates can still work even when WatchConnectivity is unavailable.
        LocalLiveBridgeClient.shared.sendBridgeUpdate(vitals)
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        let session = WCSession.default
        if let data = try? JSONEncoder().encode(vitals) {
            if session.isReachable {
                session.sendMessage(["vitals": data], replyHandler: nil)
            }
            do {
                try session.updateApplicationContext([
                    "vitals": data,
                    "updatedAt": Date().timeIntervalSince1970
                ])
            } catch {
                // Application context is the reliable fallback while the
                // counterpart app is not reachable.
                session.transferUserInfo(["vitals": data])
            }
        }
    }

    func send(_ summary: WatchHealthSummary) {
        LocalLiveBridgeClient.shared.sendHealthSummary(summary)
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        let session = WCSession.default
        guard let data = try? JSONEncoder().encode(summary) else { return }
        if session.isReachable {
            session.sendMessage(["healthSummary": data], replyHandler: nil)
        }
        do {
            try session.updateApplicationContext([
                "healthSummary": data,
                "updatedAt": Date().timeIntervalSince1970
            ])
        } catch {
            session.transferUserInfo(["healthSummary": data])
        }
    }

    /// Sends the latest phone-generated AI advice to the Watch. The plan may
    /// easily fit in an application context, but fall back to transferable
    /// user info if the context payload exceeds its size limit.
    func send(_ plan: AICoachPlan) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        let session = WCSession.default
        guard let data = try? JSONEncoder().encode(plan) else { return }
        if session.isReachable {
            session.sendMessage(["aiPlan": data], replyHandler: nil)
        }
        if data.count <= 12 * 1024 {
            do {
                try session.updateApplicationContext([
                    "aiPlan": data,
                    "updatedAt": Date().timeIntervalSince1970
                ])
                return
            } catch {
                // Fall through to transferable user info.
            }
        }
        session.transferUserInfo(["aiPlan": data])
    }

    /// Queues a plan for the Watch without assuming an active session yet.
    /// The watchKit app receives it through `transferUserInfo` or the retained
    /// application context even when the wearable wakes later.
    func queue(_ plan: AICoachPlan) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard let data = try? JSONEncoder().encode(plan) else { return }
        if session.isReachable {
            session.sendMessage(["aiPlan": data], replyHandler: nil)
        }
        if data.count <= 12 * 1024 {
            do {
                try session.updateApplicationContext([
                    "aiPlan": data,
                    "updatedAt": Date().timeIntervalSince1970
                ])
            } catch {
                session.transferUserInfo(["aiPlan": data])
            }
        } else {
            session.transferUserInfo(["aiPlan": data])
        }
    }

    /// Sends a Watch question to the paired iPhone. The payload contains only
    /// the question and a short transcript; it never contains an API key.
    @discardableResult
    func sendAIChatRequest(_ request: AICoachChatRequest) -> Bool {
        guard WCSession.isSupported(),
              let data = try? JSONEncoder().encode(request) else { return false }
        let session = WCSession.default
        guard session.activationState == .activated else {
            pendingChatRequestData = data
            activate()
            return true
        }
        deliverChatRequest(data, through: session)
        return true
    }

    private func deliverChatRequest(_ data: Data, through session: WCSession) {
        if session.isReachable {
            session.sendMessage(["aiChatRequest": data], replyHandler: nil) { [weak self] error in
                guard error != nil else { return }
                // Retry through the durable queue if the interactive message
                // could not be delivered after WCSession reported reachability.
                DispatchQueue.main.async {
                    self?.deliverChatRequestDurably(data, through: session)
                }
            }
        } else {
            deliverChatRequestDurably(data, through: session)
        }
    }

    private func deliverChatRequestDurably(_ data: Data, through session: WCSession) {
        // The iPhone deduplicates by requestId, so a request delivered via both
        // paths is still answered only once.
        session.transferUserInfo(["aiChatRequest": data])
    }

    /// Synchronizes the recent phone/Watch transcript. Immediate delivery is
    /// used when reachable; otherwise the transcript is queued reliably for
    /// the next activation. Fixed message IDs make repeated syncs idempotent.
    @discardableResult
    func sendAIChatTranscript(_ transcript: AICoachChatTranscript) -> Bool {
        let bounded = AICoachChatTranscript.make(from: transcript.messages)
        guard WCSession.isSupported(),
              let data = try? JSONEncoder().encode(bounded) else { return false }
        let fingerprint = bounded.fingerprint
        let key = fingerprintKey(for: bounded)
        guard UserDefaults.standard.string(forKey: key) != fingerprint else { return true }
        UserDefaults.standard.set(fingerprint, forKey: key)
        let session = WCSession.default
        guard session.activationState == .activated else {
            pendingChatTranscriptData = data
            activate()
            return true
        }
        if session.isReachable {
            session.sendMessage(["aiChatTranscript": data], replyHandler: nil)
            return true
        }
        // Application context stores only the latest bounded snapshot, so an
        // offline Watch can catch up without replaying an ever-growing queue.
        deliverChatTranscriptDurably(data, through: session)
        return true
    }

    private var transcriptDirectionKey: String {
        #if os(watchOS)
        return "watch-to-phone"
        #else
        return "phone-to-watch"
        #endif
    }

    private func fingerprintKey(for transcript: AICoachChatTranscript) -> String {
        // Include the endpoint direction because iPhone and Watch share the
        // same bundle/user defaults container. A transcript relayed one way
        // must still be eligible to relay back exactly once when it differs.
        "\(lastChatTranscriptKey).\(transcriptDirectionKey)"
    }

    private func deliverChatTranscriptDurably(_ data: Data, through session: WCSession) {
        // Application context stores only the latest bounded snapshot, so a
        // reconnect cannot replay an ever-growing queue of old transcripts.
        do {
            try session.updateApplicationContext([
                "aiChatTranscript": data,
                "updatedAt": Date().timeIntervalSince1970
            ])
        } catch {
            // The next local chat change will retry via the fingerprint gate.
        }
    }

    /// Sends the phone-generated answer back to the Watch. Short replies are
    /// also retained in the application context so a briefly disconnected
    /// Watch can hydrate the latest answer on its next activation.
    @discardableResult
    func sendAIChatResponse(_ response: AICoachChatResponse) -> Bool {
        guard WCSession.isSupported(),
              let data = try? JSONEncoder().encode(response) else { return false }
        let session = WCSession.default
        guard session.activationState == .activated else {
            pendingChatResponseData = data
            activate()
            return true
        }
        deliverChatResponse(data, through: session)
        return true
    }

    private func deliverChatResponse(_ data: Data, through session: WCSession) {
        if session.isReachable {
            session.sendMessage(["aiChatResponse": data], replyHandler: nil)
        }
        var didStoreContext = false
        if data.count <= 12 * 1024 {
            do {
                try session.updateApplicationContext([
                    "aiChatResponse": data,
                    "updatedAt": Date().timeIntervalSince1970
                ])
                didStoreContext = true
            } catch {
                // Fall through to the queued user-info path.
            }
        }
        // Queue this exact turn as a durable fallback when the Watch is not
        // reachable; application context only retains one latest snapshot.
        if !session.isReachable || !didStoreContext {
            session.transferUserInfo(["aiChatResponse": data])
        }
    }

    func sendCommand(_ command: String) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        if session.isReachable {
            session.sendMessage(["command": command], replyHandler: nil)
        } else {
            session.transferUserInfo(["command": command])
        }
    }
}

extension WatchConnectivityService: WCSessionDelegate {
    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let context = session.receivedApplicationContext
        DispatchQueue.main.async {
            self.isReachable = session.isReachable
            self.onReady?()
            // Hydrate the latest Watch state when the iPhone app resumes;
            // updateApplicationContext is retained by WatchConnectivity.
            if let data = context["healthSummary"] as? Data,
               let summary = try? JSONDecoder().decode(WatchHealthSummary.self, from: data) {
                self.onHealthSummary?(summary)
            }
            if let data = context["vitals"] as? Data,
               let vitals = try? JSONDecoder().decode(CurrentVitals.self, from: data) {
                self.onVitals?(vitals)
            }
            if let data = context["aiPlan"] as? Data,
               let plan = try? JSONDecoder().decode(AICoachPlan.self, from: data) {
                self.onAIPlan?(plan)
            }
            if let data = context["aiChatResponse"] as? Data,
               let response = try? JSONDecoder().decode(AICoachChatResponse.self, from: data) {
                self.onAIChatResponse?(response)
            }
            if let data = context["aiChatTranscript"] as? Data,
               let transcript = try? JSONDecoder().decode(AICoachChatTranscript.self, from: data) {
                self.onAIChatTranscript?(transcript)
            }
            if let pending = self.pendingChatRequestData {
                self.pendingChatRequestData = nil
                self.deliverChatRequest(pending, through: session)
            }
            if let pending = self.pendingChatResponseData {
                self.pendingChatResponseData = nil
                self.deliverChatResponse(pending, through: session)
            }
            if let pending = self.pendingChatTranscriptData {
                self.pendingChatTranscriptData = nil
                self.deliverChatTranscriptDurably(pending, through: session)
            }
        }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        DispatchQueue.main.async {
            self.isReachable = session.isReachable
            self.onReachabilityChanged?(session.isReachable)
        }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        receive(message)
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        receive(userInfo)
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        receive(applicationContext)
    }

    private func receive(_ message: [String: Any]) {
        if let data = message["vitals"] as? Data, let vitals = try? JSONDecoder().decode(CurrentVitals.self, from: data) {
            DispatchQueue.main.async { self.onVitals?(vitals) }
        }
        if let data = message["healthSummary"] as? Data, let summary = try? JSONDecoder().decode(WatchHealthSummary.self, from: data) {
            DispatchQueue.main.async { self.onHealthSummary?(summary) }
        }
        if let data = message["aiPlan"] as? Data,
           let plan = try? JSONDecoder().decode(AICoachPlan.self, from: data) {
            DispatchQueue.main.async { self.onAIPlan?(plan) }
        }
        if let data = message["aiChatRequest"] as? Data,
           let request = try? JSONDecoder().decode(AICoachChatRequest.self, from: data) {
            DispatchQueue.main.async { self.onAIChatRequest?(request) }
        }
        if let data = message["aiChatResponse"] as? Data,
           let response = try? JSONDecoder().decode(AICoachChatResponse.self, from: data) {
            DispatchQueue.main.async { self.onAIChatResponse?(response) }
        }
        if let data = message["aiChatTranscript"] as? Data,
           let transcript = try? JSONDecoder().decode(AICoachChatTranscript.self, from: data) {
            DispatchQueue.main.async { self.onAIChatTranscript?(transcript) }
        }
        if let command = message["command"] as? String {
            DispatchQueue.main.async { self.onCommand?(command) }
        }
    }

    #if os(iOS)
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    #endif
}
#else
final class WatchConnectivityService: ObservableObject {
    @Published private(set) var isReachable = false
    var onVitals: ((CurrentVitals) -> Void)?
    var onHealthSummary: ((WatchHealthSummary) -> Void)?
    var onAIPlan: ((AICoachPlan) -> Void)?
    var onAIChatRequest: ((AICoachChatRequest) -> Void)?
    var onAIChatResponse: ((AICoachChatResponse) -> Void)?
    var onAIChatTranscript: ((AICoachChatTranscript) -> Void)?
    var onCommand: ((String) -> Void)?
    var onReady: (() -> Void)?
    var onReachabilityChanged: ((Bool) -> Void)?
    func activate() {}
    func send(_ vitals: CurrentVitals) {}
    func send(_ summary: WatchHealthSummary) {}
    func send(_ plan: AICoachPlan) {}
    func queue(_ plan: AICoachPlan) {}
    @discardableResult
    func sendAIChatRequest(_ request: AICoachChatRequest) -> Bool { false }
    @discardableResult
    func sendAIChatResponse(_ response: AICoachChatResponse) -> Bool { false }
    @discardableResult
    func sendAIChatTranscript(_ transcript: AICoachChatTranscript) -> Bool { false }
    func sendCommand(_ command: String) {}
}
#endif
