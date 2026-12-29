import Foundation

/// Posts locally-collected Watch samples to the optional LAN development
/// bridge. The bridge is intentionally opt-in: no hard-coded host, no cloud
/// endpoint, and no outbound request when the URL is unset.
final class LocalLiveBridgeClient {
    static let shared = LocalLiveBridgeClient()

    private let defaultsKey = "recovery-lab.live-bridge-url.v1"
    private let session: URLSession
    private var lastSampleFingerprint: String?
    private var lastSampleTime: Date = .distantPast
    private let stateLock = NSLock()
    private let pendingLock = NSLock()
    private var pendingSamples: [[String: Any]] = []
    private let queue = DispatchQueue(label: "recovery-lab.live-bridge")
    private let sessionId: String = {
        let key = "recovery-lab.live-session-id.v1"
        if let stored = UserDefaults.standard.string(forKey: key), !stored.isEmpty {
            return stored
        }
        let generated = UUID().uuidString
        UserDefaults.standard.set(generated, forKey: key)
        return generated
    }()

    private var appGroupIdentifier: String? {
        let bundleIdentifier = Bundle.main.bundleIdentifier ?? "com.mini.pressurediary"
        let candidates = ["group.\(bundleIdentifier)", "group.com.mini.pressurediary"]
        return candidates.first {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil
        }
    }

    private var sharedBridgeFileURL: URL? {
        guard let appGroupIdentifier else { return nil }
        return FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupIdentifier
        )?.appendingPathComponent("live-bridge-url.txt")
    }

    var endpointURL: URL? {
        get {
            if let raw = UserDefaults.standard.string(forKey: defaultsKey)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !raw.isEmpty,
               let url = URL(string: raw),
               ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                return url
            }
            if let shared = sharedBridgeFileURL,
               let raw = try? String(contentsOf: shared, encoding: .utf8)
                    .trimmingCharacters(in: .whitespacesAndNewlines),
               !raw.isEmpty,
               let url = URL(string: raw),
               ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                return url
            }
            return nil
        }
        set {
            let trimmed = newValue?.absoluteString.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if trimmed.isEmpty {
                UserDefaults.standard.removeObject(forKey: defaultsKey)
            } else {
                UserDefaults.standard.set(trimmed, forKey: defaultsKey)
            }
            if let shared = sharedBridgeFileURL {
                try? trimmed.write(to: shared, atomically: true, encoding: .utf8)
            }
        }
    }

    private init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 5
        configuration.timeoutIntervalForResource = 10
        configuration.waitsForConnectivity = false
        self.session = URLSession(configuration: configuration)
    }

    func retryPending() {
        guard endpointURL != nil else { return }
        flushPending()
    }

    func sendBridgeUpdate(_ vitals: CurrentVitals) {
        if let rmssd = vitals.hrv, vitals.hrvKind == .live {
            sendLiveSample(
                rmssd: rmssd,
                heartRate: vitals.heartRate,
                rrCount: nil,
                source: "Apple Watch"
            )
        } else {
            sendMeasurementState(vitals.measurementState.rawValue, heartRate: vitals.heartRate)
        }
    }

    func sendHealthSummary(_ summary: WatchHealthSummary) {
        guard let url = endpointURL,
              summary.hasAnyMetric,
              summary.sourceType == "healthkit" else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        guard let summaryData = try? encoder.encode(summary),
              let summaryJSON = try? JSONSerialization.jsonObject(with: summaryData) else { return }
        // Avoid re-sending an identical HealthKit snapshot to the same bridge.
        let cache = "recovery-lab.last-bridge-health.\(url.absoluteString).v1"
        if let stored = UserDefaults.standard.data(forKey: cache), stored == summaryData {
            return
        }
        UserDefaults.standard.set(summaryData, forKey: cache)
        let payload: [String: Any] = [
            "kind": "health",
            "source": summary.sourceLabel,
            "sourceLabel": summary.sourceLabel,
            "sourceType": "healthkit",
            "sessionId": sessionId,
            "healthSummary": summaryJSON
        ]
        post(payload, to: url)
    }

    func sendMeasurementState(_ state: String, heartRate: Double? = nil, source: String = "Apple Watch") {
        guard let url = endpointURL else { return }
        var payload: [String: Any] = [
            "kind": "status",
            "source": source,
            "sourceLabel": source,
            "sessionId": sessionId,
            "measurementState": state
        ]
        if let heartRate, heartRate.isFinite, heartRate > 20, heartRate < 260 {
            payload["heartRate"] = heartRate
        }
        post(payload, to: url)
    }

    func sendLiveSample(
        rmssd: Double,
        heartRate: Double? = nil,
        rrCount: Int? = nil,
        source: String = "Apple Watch"
    ) {
        guard rmssd.isFinite, rmssd > 0 else { return }
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let fingerprint = "\(String(format: "%.3f", rmssd))"
        stateLock.lock()
        let isDuplicate = fingerprint == lastSampleFingerprint &&
            Date().timeIntervalSince(lastSampleTime) < 1.0
        if !isDuplicate {
            lastSampleFingerprint = fingerprint
            lastSampleTime = Date()
        }
        stateLock.unlock()
        guard !isDuplicate else { return }
        guard let url = endpointURL else { return }
        var payload: [String: Any] = [
            "kind": "sample",
            "source": source,
            "sourceLabel": source,
            "sessionId": sessionId,
            "measuredAt": timestamp,
            "rmssd": rmssd
        ]
        if let heartRate, heartRate.isFinite { payload["heartRate"] = heartRate }
        if let rrCount { payload["rrCount"] = max(0, rrCount) }
        post(payload, to: url)
    }

    private func post(_ payload: [String: Any], to url: URL) {
        guard JSONSerialization.isValidJSONObject(payload),
              let body = try? JSONSerialization.data(withJSONObject: payload) else { return }
        queue.async { [weak self] in
            guard let self else { return }
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
            let task = self.session.dataTask(with: request) { _, response, error in
                if let error {
                    self.rememberFailed(payload: payload)
                    #if DEBUG
                    print("Recovery Lab live bridge failed: \(error.localizedDescription)")
                    #endif
                    return
                }
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                    self.rememberFailed(payload: payload)
                    return
                }
                self.flushPending()
            }
            task.resume()
        }
    }

    private func rememberFailed(payload: [String: Any]) {
        pendingLock.lock()
        defer { pendingLock.unlock() }
        guard pendingSamples.count < 12 else { return }
        pendingSamples.append(payload)
    }

    private func flushPending() {
        queue.async { [weak self] in
            guard let self, let url = self.endpointURL else { return }
            self.pendingLock.lock()
            let pending = self.pendingSamples
            self.pendingSamples.removeAll(keepingCapacity: true)
            self.pendingLock.unlock()
            guard !pending.isEmpty else { return }
            for payload in pending {
                guard JSONSerialization.isValidJSONObject(payload),
                      let body = try? JSONSerialization.data(withJSONObject: payload) else { continue }
                var request = URLRequest(url: url)
                request.httpMethod = "POST"
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = body
                self.session.dataTask(with: request) { _, response, error in
                    if error != nil || !(response is HTTPURLResponse) ||
                        !(200..<300).contains((response as? HTTPURLResponse)?.statusCode ?? 0) {
                        self.rememberFailed(payload: payload)
                    }
                }.resume()
            }
        }
    }
}
