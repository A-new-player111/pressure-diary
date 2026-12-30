import Foundation
import Combine
import SwiftUI
#if os(watchOS)
import WatchKit
#elseif canImport(UIKit)
import UIKit
#endif

@MainActor
final class WatchSessionController: ObservableObject {
    @Published var state = WatchStateViewModel()

    private let transport = WatchConnectivityService()
    private let workout = WatchWorkoutCoordinator()
    private let healthKit = HealthKitService()
    private var rrIntervals: [Double] = []
    private let checkCacheKey = "recovery-lab.watch-pressure-checks.v1"
    private let summaryCacheKey = "recovery-lab.watch-health.v1"
    private let aiPlanCacheKey = "recovery-lab.watch-ai-plan.v1"
    private let aiFailureCacheKey = "recovery-lab.watch-ai-failed.v1"
    private let aiChatCacheKey = "recovery-lab.watch-ai-chat.v1"
    private var lastProcessedHRVTimestamp: Date?
    private var lastAutomaticCheckStartedAt: Date?
    private var measurementStartedAt: Date?
    private var measurementTimeoutTask: Task<Void, Never>?
    private var collectionGeneration = 0
    private var autoCheckTimer: Timer?
    private var sceneActivationObserver: NSObjectProtocol?
    private var aiChatTimeoutTask: Task<Void, Never>?
    private var aiGenerationTimeoutTask: Task<Void, Never>?

    init() {
        transport.activate()
        transport.onVitals = { [weak self] vitals in
            Task { @MainActor in
                guard let self else { return }
                // The Watch owns live measurement. Ignore stale echoes from
                // the iPhone while a live collection session is running.
                guard !self.state.isCollecting, vitals.hrvKind == .live else { return }
                self.state.vitals = vitals
                self.state.isConnected = true
            }
        }
        transport.onCommand = { [weak self] command in
            Task { @MainActor in
                guard let self else { return }
                switch command {
                case "start": self.start()
                case "stop": self.stop()
                case "refreshHealth": await self.refreshHealthSummary()
                case "aiRequested":
                    self.state.isGeneratingAI = true
                    self.state.aiError = nil
                case "aiFailed":
                    self.aiGenerationTimeoutTask?.cancel()
                    self.aiGenerationTimeoutTask = nil
                    self.state.isGeneratingAI = false
                    if self.state.pendingAIChatRequestId == nil {
                        self.state.aiError = "iPhone 没有生成 AI 建议。请确认 iPhone 已完成 DeepSeek 配置后再试。"
                        UserDefaults.standard.set(self.state.aiError, forKey: self.aiFailureCacheKey)
                    }
                case "aiReady":
                    self.aiGenerationTimeoutTask?.cancel()
                    self.aiGenerationTimeoutTask = nil
                    if self.state.pendingAIChatRequestId == nil {
                        self.state.isGeneratingAI = false
                        self.state.aiError = nil
                        UserDefaults.standard.removeObject(forKey: self.aiFailureCacheKey)
                    }
                default: break
                }
            }
        }
        transport.onAIPlan = { [weak self] plan in
            Task { @MainActor in
                guard let self else { return }
                self.state.aiPlan = plan
                self.state.aiError = nil
                self.state.isGeneratingAI = false
                self.state.aiRequestedAt = nil
                self.aiGenerationTimeoutTask?.cancel()
                self.aiGenerationTimeoutTask = nil
                self.state.isConnected = true
                self.persistChecks()
            }
        }
        transport.onAIChatResponse = { [weak self] response in
            Task { @MainActor in
                self?.acceptAIChatResponse(response)
            }
        }
        transport.onAIChatTranscript = { [weak self] transcript in
            Task { @MainActor in
                self?.mergeAIChatTranscript(transcript)
            }
        }
        transport.onReachabilityChanged = { [weak self] reachable in
            Task { @MainActor in
                self?.state.isConnected = reachable
            }
        }
        transport.onReady = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                if self.state.aiPlan != nil || self.state.isGeneratingAI {
                    self.transport.sendCommand("refreshAI")
                }
            }
        }
        transport.onHealthSummary = { [weak self] summary in
            Task { @MainActor in
                guard let self else { return }
                let retained = self.state.healthSummary.pressureChecks
                var mergedChecks = Dictionary(uniqueKeysWithValues: retained.map { ($0.sourceTimestamp, $0) })
                for check in summary.pressureChecks { mergedChecks[check.sourceTimestamp] = check }
                self.state.healthSummary = summary.with(
                    pressureChecks: Array(mergedChecks.values.sorted { $0.sourceTimestamp > $1.sourceTimestamp }.prefix(180))
                )
                self.lastProcessedHRVTimestamp = self.state.healthSummary.pressureChecks.map(\.sourceTimestamp).max()
                self.state.isConnected = true
                self.persistChecks()
            }
        }
        if let data = UserDefaults.standard.data(forKey: checkCacheKey),
           let checks = try? JSONDecoder().decode([PressureCheckRecord].self, from: data) {
            state.healthSummary = state.healthSummary.with(pressureChecks: checks)
            lastProcessedHRVTimestamp = checks.map(\.sourceTimestamp).max()
        }
        if let data = UserDefaults.standard.data(forKey: summaryCacheKey),
           let cached = try? JSONDecoder().decode(WatchHealthSummary.self, from: data) {
            state.healthSummary = cached.with(
                pressureChecks: cached.pressureChecks.isEmpty ? state.healthSummary.pressureChecks : cached.pressureChecks
            )
            lastProcessedHRVTimestamp = state.healthSummary.pressureChecks.map(\.sourceTimestamp).max()
            updateDisplayedHRVFromLatestSample()
        }
        if let data = UserDefaults.standard.data(forKey: aiPlanCacheKey),
           let cached = try? JSONDecoder().decode(AICoachPlan.self, from: data) {
            state.aiPlan = cached
        }
        if let message = UserDefaults.standard.string(forKey: aiFailureCacheKey), !message.isEmpty {
            state.aiError = message
        }
        if let data = UserDefaults.standard.data(forKey: aiChatCacheKey),
           let cachedMessages = try? JSONDecoder().decode([AICoachChatMessage].self, from: data) {
            state.aiChatMessages = Array(cachedMessages.suffix(20))
        }
        workout.onHeartRate = { [weak self] bpm in
            guard let self, self.state.isCollecting else { return }
            self.handleLiveHeartRate(bpm)
        }
        workout.onRRInterval = { [weak self] milliseconds in
            guard let self, self.state.isCollecting else { return }
            self.ingestRR(milliseconds: milliseconds)
        }
        workout.onRRValue = { [weak self] value, timestamp in
            guard let self, self.state.isCollecting else { return }
            self.ingestMeasuredHRV(value, timestamp: timestamp)
        }
        workout.onError = { [weak self] message in
            guard let self else { return }
            self.measurementTimeoutTask?.cancel()
            self.measurementTimeoutTask = nil
            self.state.isCollecting = false
            self.state.collectionError = message
            self.measurementStartedAt = nil
        }
        workout.onSessionEnded = { [weak self] in
            guard let self else { return }
            self.measurementTimeoutTask?.cancel()
            self.measurementTimeoutTask = nil
            self.collectionGeneration += 1
            self.state.isCollecting = false
            self.measurementStartedAt = nil
        }
        RecoveryLabRuntime.shared.register(self)
        recoverActiveWorkoutIfAvailable()
    }

    func recoverActiveWorkoutIfAvailable() {
        Task { @MainActor [weak self] in
            guard let self, !self.state.isCollecting else { return }
            if await self.workout.recoverActiveSessionIfNeeded() {
                self.state.isCollecting = true
                self.measurementStartedAt = .now
                LocalLiveBridgeClient.shared.sendMeasurementState("measuring")
                try? await self.healthKit.requestAuthorization()
            }
        }
    }

    func startIfNeeded() async {
        state.isConnected = transport.isReachable
        startAutomaticPressureChecks()
        await refreshHealthSummary()
        await syncPressureCheckHistory(days: 14)
    }

    func refreshHealthSummary() async {
        guard !state.isRefreshingHealth else { return }
        state.isRefreshingHealth = true
        defer { state.isRefreshingHealth = false }
        do {
            try await healthKit.requestAuthorization()
            let summary = try await healthKit.fetchWatchHealthSummary(days: 14)
            if summary.hasAnyMetric {
                var mergedChecks = Dictionary(uniqueKeysWithValues: state.healthSummary.pressureChecks.map { ($0.sourceTimestamp, $0) })
                for check in summary.pressureChecks { mergedChecks[check.sourceTimestamp] = check }
                state.healthSummary = summary.with(
                    pressureChecks: Array(mergedChecks.values.sorted { $0.sourceTimestamp > $1.sourceTimestamp }.prefix(180)),
                    setLastAutoCheckAt: summary.lastAutoCheckAt,
                    clearLastAutoCheckAt: summary.lastAutoCheckAt == nil
                )
                lastProcessedHRVTimestamp = state.healthSummary.pressureChecks.map(\.sourceTimestamp).max()
                persistChecks()
                updateDisplayedHRVFromLatestSample()
            }
            if summary.latestHRV != nil || summary.pressureScore != nil || summary.sleepScore != nil || summary.stepsToday != nil || summary.daylightMinutesToday != nil {
                state.isConnected = true
            }
        } catch {
            state.isConnected = state.isConnected || transport.isReachable
        }
    }

    /// Automatic 30-minute HealthKit polling. No new history record is created
    /// unless HealthKit has an HRV sample newer than the local cursor.
    func startAutomaticPressureChecks() {
        autoCheckTimer?.invalidate()
        autoCheckTimer = Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in await self?.runAutomaticPressureCheck() }
        }
        if sceneActivationObserver == nil {
            #if os(watchOS)
            sceneActivationObserver = NotificationCenter.default.addObserver(
                forName: WKExtension.applicationWillEnterForegroundNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in await self?.runAutomaticPressureCheck() }
            }
            #else
            sceneActivationObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.willEnterForegroundNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in await self?.runAutomaticPressureCheck() }
            }
            #endif
        }
        Task { @MainActor [weak self] in await self?.runAutomaticPressureCheck() }
    }

    func runAutomaticPressureCheck() async {
        do {
            try await healthKit.requestAuthorization()
            let checkStartedAt = Date()
            let previousTimestamp = lastProcessedHRVTimestamp
            let queryStart = max(lastAutomaticCheckStartedAt ?? previousTimestamp?.addingTimeInterval(-1) ?? checkStartedAt.addingTimeInterval(-30 * 60), checkStartedAt.addingTimeInterval(-30 * 60))
            let candidates = try await healthKit.fetchWatchRMSSD(start: queryStart, end: checkStartedAt)
            let sample = candidates.last { $0.timestamp > (previousTimestamp ?? .distantPast) }
            lastAutomaticCheckStartedAt = checkStartedAt
            guard let sample else {
                state.healthSummary = state.healthSummary.with(setLastAutoCheckAt: checkStartedAt)
                persistChecks()
                transport.send(state.healthSummary)
                return
            }
            let classification = PressureCheckClassifier.classify(hrv: sample.value)
            let record = PressureCheckRecord(
                checkedAt: .now,
                sourceTimestamp: sample.timestamp,
                hrv: sample.value,
                pressureScore: classification.score,
                pressureStatus: classification.status,
                trigger: .automatic,
                source: sample.source,
                note: "Apple Health 新 HRV 样本"
            )
            var checks = state.healthSummary.pressureChecks
            checks.removeAll { $0.sourceTimestamp == record.sourceTimestamp }
            checks.insert(record, at: 0)
            checks = Array(checks.prefix(180))
            state.healthSummary = state.healthSummary.with(
                latestHRV: record.hrv,
                pressureScore: record.pressureScore,
                pressureStatus: record.pressureStatus,
                pressureChecks: checks,
                setLastAutoCheckAt: record.checkedAt
            )
            lastProcessedHRVTimestamp = record.sourceTimestamp
            updateDisplayedHRVFromLatestSample()
            persistChecks()
            transport.send(state.healthSummary)
        } catch {
            // Permission may be granted later; retain cached history while
            // still recording that the automatic check attempted to run.
            state.healthSummary = state.healthSummary.with(setLastAutoCheckAt: .now)
            persistChecks()
            transport.send(state.healthSummary)
        }
    }

    func syncPressureCheckHistory(days: Int = 14) async {
        do {
            let historical = try await healthKit.fetchPressureCheckHistory(days: days)
            guard !historical.isEmpty else { return }
            var existing = Dictionary(uniqueKeysWithValues: state.healthSummary.pressureChecks.map { ($0.sourceTimestamp, $0) })
            for record in historical { existing[record.sourceTimestamp] = record }
            let merged = existing.values.sorted { $0.sourceTimestamp > $1.sourceTimestamp }
            state.healthSummary = state.healthSummary.with(pressureChecks: Array(merged.prefix(180)))
            lastProcessedHRVTimestamp = merged.first?.sourceTimestamp
            updateDisplayedHRVFromLatestSample()
            if let data = try? JSONEncoder().encode(state.healthSummary) {
                UserDefaults.standard.set(data, forKey: summaryCacheKey)
            }
            persistChecks()
        } catch {
            // Keep existing local history when HealthKit is unavailable.
        }
    }

    private func persistChecks() {
        if let data = try? JSONEncoder().encode(state.healthSummary.pressureChecks) {
            UserDefaults.standard.set(data, forKey: checkCacheKey)
        }
        if let data = try? JSONEncoder().encode(state.healthSummary) {
            UserDefaults.standard.set(data, forKey: summaryCacheKey)
        }
        if let plan = state.aiPlan, let data = try? JSONEncoder().encode(plan) {
            UserDefaults.standard.set(data, forKey: aiPlanCacheKey)
        }
        if let error = state.aiError, !error.isEmpty {
            UserDefaults.standard.set(error, forKey: aiFailureCacheKey)
        } else {
            UserDefaults.standard.removeObject(forKey: aiFailureCacheKey)
        }
        if let data = try? JSONEncoder().encode(state.aiChatMessages) {
            UserDefaults.standard.set(data, forKey: aiChatCacheKey)
        }
    }

    private func updateDisplayedHRVFromLatestSample() {
        guard !state.isCollecting, state.vitals.hrv == nil, let hrv = state.healthSummary.latestHRV else { return }
        state.vitals = CurrentVitals(
            heartRate: state.healthSummary.restingHeartRate,
            hrv: hrv,
            hrvKind: .latest,
            pressureScore: state.healthSummary.pressureScore,
            pressureStatus: state.healthSummary.pressureStatus,
            dataQuality: nil
        )
        transport.send(state.vitals)
    }

    func requestAIGeneration() {
        guard !state.isGeneratingAI else { return }
        state.aiError = nil
        state.aiRequestedAt = .now
        state.isGeneratingAI = true
        transport.sendCommand("generateAI")
        aiGenerationTimeoutTask?.cancel()
        aiGenerationTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 45_000_000_000)
            guard !Task.isCancelled, let self, self.state.isGeneratingAI else { return }
            self.state.isGeneratingAI = false
            self.state.aiError = self.state.isConnected
                ? "iPhone 没有返回 AI 建议，请重试一次。"
                : "iPhone 未连接，请把两台设备靠近后重试。"
        }
        // The phone answers with either `aiPlan` (success), `aiRequested`
        // (generation already running), or `aiFailed` (configuration missing).
    }

    func requestHealthSummaryRefresh() {
        transport.sendCommand("refreshHealth")
    }

    /// Manual refresh from the Watch health screen: checks HealthKit locally
    /// first, then asks the paired iPhone to refresh and transfer its summary.
    func refreshFromWatch() async {
        await refreshHealthSummary()
        await runAutomaticPressureCheck()
        transport.sendCommand("refreshHealth")
    }

    func requestAISync() {
        transport.sendCommand("refreshAI")
    }

    /// Sends a question to the paired iPhone. The Watch stores its own short
    /// transcript, but never stores or transmits an API key.
    func sendAIChatQuestion(_ rawQuestion: String) {
        let trimmedQuestion = rawQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuestion.isEmpty else {
            state.aiChatError = "先输入想问的内容。"
            return
        }
        guard trimmedQuestion.count <= 600 else {
            state.aiChatError = "问题最多 600 个字符，请缩短后再试。"
            return
        }
        let question = trimmedQuestion
        guard !state.isSendingAIChat else { return }
        var history = Array(state.aiChatMessages.suffix(8).map {
            AICoachChatHistoryItem(role: $0.role, content: String($0.content.prefix(1_200)))
        })
        // A failed or abandoned turn leaves the last transcript entry as a
        // user message. Remove it so the model does not receive the same
        // question twice (once as history and once as the current prompt).
        if history.last?.role == "user" { history.removeLast() }
        let requestId = UUID().uuidString
        state.aiChatError = nil
        state.aiChatMessages.append(AICoachChatMessage(
            id: "user-\(requestId)",
            role: "user",
            content: question,
            generatedAt: .now
        ))
        state.aiChatMessages = Array(state.aiChatMessages.suffix(20))
        state.isSendingAIChat = true
        state.pendingAIChatRequestId = requestId
        persistChecks()
        _ = transport.sendAIChatTranscript(AICoachChatTranscript.make(from: state.aiChatMessages))
        let request = AICoachChatRequest(requestId: requestId, question: question, history: Array(history))
        _ = transport.sendAIChatRequest(request)
        aiChatTimeoutTask?.cancel()
        aiChatTimeoutTask = Task { @MainActor [weak self] in
            // Match the iPhone URLSession plus upstream processing margin so a slow
            // DeepSeek response is not discarded early.
            try? await Task.sleep(nanoseconds: 135_000_000_000)
            guard !Task.isCancelled, let self else { return }
            guard self.state.pendingAIChatRequestId == requestId else { return }
            self.completeAIChatRequest(
                requestId: requestId,
                error: "iPhone 还没回复。请确认手机 App 已打开并配置好 DeepSeek，然后再试。"
            )
        }
    }

    private func mergeAIChatTranscript(_ transcript: AICoachChatTranscript) {
        let merged = AICoachChatTranscript.merge(local: state.aiChatMessages, incoming: transcript.messages)
        guard merged != state.aiChatMessages else { return }
        state.aiChatMessages = merged
        state.isConnected = true
        persistChecks()
        // Relay the merge once so a device that only had a truncated context
        // snapshot can receive the fuller local transcript; fingerprints stop
        // this from becoming a sync loop.
        _ = transport.sendAIChatTranscript(AICoachChatTranscript.make(from: merged))
    }

    private func acceptAIChatResponse(_ response: AICoachChatResponse) {
        if response.requestId == "cache" {
            guard !state.isSendingAIChat,
                  let reply = response.reply?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !reply.isEmpty else { return }
            let cachedContent = String(reply.prefix(2_800))
            if state.aiChatMessages.last?.role == "assistant",
               state.aiChatMessages.last?.content == cachedContent {
                state.aiChatError = nil
                state.isConnected = true
                return
            }
            state.aiChatMessages.append(AICoachChatMessage(
                id: "assistant-cached-\(UUID().uuidString)",
                role: "assistant",
                content: cachedContent,
                generatedAt: .now
            ))
            state.aiChatMessages = Array(state.aiChatMessages.suffix(20))
            state.aiChatError = nil
            state.isConnected = true
            persistChecks()
            _ = transport.sendAIChatTranscript(AICoachChatTranscript.make(from: state.aiChatMessages))
            return
        }
        guard let pendingId = state.pendingAIChatRequestId,
              response.requestId == pendingId else { return }
        if let reply = response.reply?.trimmingCharacters(in: .whitespacesAndNewlines), !reply.isEmpty {
            let assistantId = "assistant-\(response.requestId)"
            if let existingIndex = state.aiChatMessages.firstIndex(where: { $0.id == assistantId }) {
                state.aiChatMessages[existingIndex] = AICoachChatMessage(
                    id: assistantId,
                    role: "assistant",
                    content: String(reply.prefix(2_800)),
                    generatedAt: state.aiChatMessages[existingIndex].generatedAt
                )
            } else {
                state.aiChatMessages.append(AICoachChatMessage(
                    id: assistantId,
                    role: "assistant",
                    content: String(reply.prefix(2_800)),
                    generatedAt: .now
                ))
            }
            state.aiChatMessages = Array(state.aiChatMessages.suffix(20))
            state.aiChatError = nil
            state.isConnected = true
            _ = transport.sendAIChatTranscript(AICoachChatTranscript.make(from: state.aiChatMessages))
        } else {
            let error = response.error?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                ? response.error
                : "DeepSeek 没有返回内容，请稍后重试。"
            state.aiChatError = error
            state.aiError = error
            state.isGeneratingAI = false
        }
        state.isSendingAIChat = false
        state.pendingAIChatRequestId = nil
        aiChatTimeoutTask?.cancel()
        aiChatTimeoutTask = nil
        persistChecks()
    }

    private func completeAIChatRequest(requestId: String, error: String) {
        guard state.pendingAIChatRequestId == requestId else { return }
        state.aiChatError = error
        state.aiError = error
        state.isGeneratingAI = false
        state.isSendingAIChat = false
        state.pendingAIChatRequestId = nil
        aiChatTimeoutTask?.cancel()
        aiChatTimeoutTask = nil
        persistChecks()
    }

    func toggle() {
        if state.isCollecting { stop() } else { start() }
    }

    func start() {
        collectionGeneration += 1
        let generation = collectionGeneration
        let startedAt = Date()
        measurementStartedAt = startedAt
        state.isCollecting = true
        state.collectionError = nil
        state.validRRCount = 0
        rrIntervals = []
        state.pulseSamples = []
        state.vitals = CurrentVitals(
            heartRate: nil,
            hrv: nil,
            hrvKind: .unavailable,
            pressureScore: nil,
            pressureStatus: .insufficient,
            timestamp: .now,
            dataQuality: nil,
            measurementState: .preparing
        )
        measurementTimeoutTask?.cancel()
        measurementTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            guard !Task.isCancelled, let self,
                  generation == self.collectionGeneration,
                  self.state.isCollecting else { return }
            self.finishMeasurementWithLatestSample()
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                // Ask once for the full HealthKit set, including heartbeat
                // series, before starting the workout session.
                try await self.healthKit.requestAuthorization()
                try await self.workout.start(startedAt: startedAt)
                guard generation == self.collectionGeneration, self.state.isCollecting else {
                    self.workout.stop()
                    return
                }
            } catch {
                guard generation == self.collectionGeneration else { return }
                self.workout.stop()
                self.measurementTimeoutTask?.cancel()
                self.measurementTimeoutTask = nil
                self.state.isCollecting = false
                self.measurementStartedAt = nil
                let detail = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                self.state.collectionError = detail.isEmpty
                    ? "无法启动 Apple Watch 实时采集，请检查 HealthKit 与运动会话权限"
                    : detail
                self.transport.send(
                    CurrentVitals(
                        heartRate: self.state.heartRate,
                        hrv: self.state.rmssd,
                        hrvKind: self.state.rmssd == nil ? .unavailable : .live,
                        pressureScore: self.state.pressureScore,
                        pressureStatus: self.state.vitals.pressureStatus,
                        timestamp: .now,
                        dataQuality: self.state.vitals.dataQuality,
                        measurementState: .unavailable
                    )
                )
            }
        }
    }

    func stop() {
        measurementTimeoutTask?.cancel()
        measurementTimeoutTask = nil
        collectionGeneration += 1
        workout.stop()
        state.isCollecting = false
        measurementStartedAt = nil
        let stoppedVitals = CurrentVitals(
            heartRate: state.heartRate,
            hrv: state.rmssd,
            hrvKind: state.rmssd == nil ? .unavailable : .live,
            pressureScore: state.pressureScore,
            pressureStatus: state.vitals.pressureStatus,
            timestamp: .now,
            dataQuality: state.vitals.dataQuality,
            measurementState: state.rmssd == nil ? .paused : .complete
        )
        state.vitals = stoppedVitals
        transport.send(stoppedVitals)
    }

    /// Handles real heart-rate samples from HKLiveWorkoutBuilder. Heart rate
    /// alone never becomes HRV; it only drives the pulse display until valid
    /// RR intervals are available.
    private func handleLiveHeartRate(_ bpm: Double) {
        guard bpm.isFinite, bpm > 20, bpm < 260 else { return }
        state.pulseSamples.append(min(1, max(0, (bpm - 45) / 120)))
        state.pulseSamples = Array(state.pulseSamples.suffix(48))
        state.vitals = CurrentVitals(
            heartRate: bpm,
            hrv: state.rmssd,
            hrvKind: state.rmssd == nil ? .unavailable : .live,
            pressureScore: state.pressureScore,
            pressureStatus: state.vitals.pressureStatus,
            timestamp: .now,
            dataQuality: state.vitals.dataQuality,
            measurementState: .measuring
        )
        transport.send(state.vitals)
    }

    /// Uses a genuine HealthKit RMSSD result produced by the Watch sensor.
    /// Unlike `ingestRR`, this path receives an already computed RMSSD value
    /// from an HKQuantitySample; it does not manufacture RR intervals from
    /// heart rate.
    func ingestMeasuredHRV(_ rmssd: Double, timestamp: Date) {
        guard rmssd.isFinite, rmssd > 0, state.isCollecting,
              let measurementStartedAt,
              timestamp >= measurementStartedAt.addingTimeInterval(-1) else { return }
        measurementTimeoutTask?.cancel()
        measurementTimeoutTask = nil
        let classification = PressureCheckClassifier.classify(hrv: rmssd)
        state.vitals = CurrentVitals(
            heartRate: state.heartRate,
            hrv: rmssd,
            hrvKind: .live,
            pressureScore: classification.score,
            pressureStatus: classification.status,
            timestamp: timestamp,
            dataQuality: nil,
            measurementState: .complete
        )
        var checks = state.healthSummary.pressureChecks
        checks.removeAll { abs($0.sourceTimestamp.timeIntervalSince(timestamp)) < 0.5 }
        checks.insert(PressureCheckRecord(
            checkedAt: .now,
            sourceTimestamp: timestamp,
            hrv: rmssd,
            pressureScore: classification.score,
            pressureStatus: classification.status,
            trigger: .manual,
            source: "Apple Watch 实时 HRV",
            note: "Workout Session 期间由 Apple Watch 写入的 RMSSD 样本"
        ), at: 0)
        state.healthSummary = state.healthSummary.with(
            latestHRV: rmssd,
            pressureScore: classification.score,
            pressureStatus: classification.status,
            pressureChecks: Array(checks.prefix(180))
        )
        persistChecks()
        transport.send(state.healthSummary)
        transport.send(state.vitals)
    }

    /// Hook for a real RR/NN source (HealthKit heartbeat series or an external
    /// BLE heart-rate strap). It leaves HRV empty until enough valid intervals
    /// are available, so heart rate is never shown as fake HRV.
    func ingestRR(milliseconds: Double) {
        guard milliseconds.isFinite, milliseconds > 250, milliseconds < 2_500 else { return }
        rrIntervals.append(milliseconds)
        rrIntervals = Array(rrIntervals.suffix(120))
        let analysis = HRVEngine.analyze(rr: rrIntervals)
        state.validRRCount = analysis.validCount
        guard let rmssd = analysis.rmssd else {
            guard state.isCollecting else { return }
            state.vitals = CurrentVitals(
                heartRate: state.heartRate,
                hrv: nil,
                hrvKind: .unavailable,
                pressureScore: state.pressureScore,
                pressureStatus: state.vitals.pressureStatus,
                timestamp: .now,
                dataQuality: analysis.quality,
                measurementState: .measuring
            )
            transport.send(state.vitals)
            return
        }
        measurementTimeoutTask?.cancel()
        measurementTimeoutTask = nil
        guard state.isCollecting else { return }
        let classification = PressureCheckClassifier.classify(hrv: rmssd)
        state.vitals = CurrentVitals(
            heartRate: state.heartRate,
            hrv: rmssd,
            hrvKind: .live,
            pressureScore: classification.score,
            pressureStatus: classification.status,
            timestamp: .now,
            dataQuality: analysis.quality,
            measurementState: .measuring
        )
        let record = PressureCheckRecord(
            checkedAt: .now,
            sourceTimestamp: .now,
            hrv: rmssd,
            pressureScore: classification.score,
            pressureStatus: classification.status,
            trigger: .manual,
            source: "Apple Watch 实时 RR",
            note: "由 HealthKit 心跳序列/外部 RR 源计算滚动 RMSSD"
        )
        var checks = state.healthSummary.pressureChecks
        // Keep one rolling result per manual session instead of appending a
        // history row for every newly received RR beat.
        checks.removeAll { $0.source == "Apple Watch 实时 RR" && $0.trigger == .manual }
        checks.insert(record, at: 0)
        state.healthSummary = state.healthSummary.with(
            latestHRV: rmssd,
            pressureScore: classification.score,
            pressureStatus: classification.status,
            pressureChecks: Array(checks.prefix(180))
        )
        persistChecks()
        transport.send(state.vitals)
    }

    private func finishMeasurementWithLatestSample() {
        workout.stop()
        state.isCollecting = false
        measurementStartedAt = nil
        measurementTimeoutTask?.cancel()
        measurementTimeoutTask = nil
        if let hrv = state.healthSummary.latestHRV {
            state.vitals = CurrentVitals(
                heartRate: state.healthSummary.restingHeartRate,
                hrv: hrv,
                hrvKind: .latest,
                pressureScore: state.healthSummary.pressureScore,
                pressureStatus: state.healthSummary.pressureStatus,
                timestamp: .now,
                dataQuality: nil,
                measurementState: .complete
            )
            state.collectionError = "实时数据未返回，已显示最近一次 HRV"
        } else {
            state.collectionError = "实时数据未返回，Apple Health 也暂无历史 HRV"
        }
        transport.send(state.vitals)
    }
}

#if canImport(HealthKit)
import HealthKit

@MainActor
private final class WatchWorkoutCoordinator: NSObject, HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {
    private static let hrvRMSSDType = HKObjectType.quantityType(
        forIdentifier: HKQuantityTypeIdentifier(
            rawValue: "HKQuantityTypeIdentifierHeartRateVariabilityRMSSD"
        )
    )
    private let healthStore = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var rrObserver: HKObserverQuery?
    private var rrAnchor: HKQueryAnchor?
    private var recentRRDates = Set<String>()
    private var handledHeartbeatSeriesStart: Date?
    private var lastHeartRateSampleDate: Date?
    private var lastRRPublishAt: Date?
    private var measurementStartedAt: Date?
    var onHeartRate: ((Double) -> Void)?
    var onRRInterval: ((Double) -> Void)?
    var onRRValue: ((Double, Date) -> Void)?
    var onError: ((String) -> Void)?
    var onSessionEnded: (() -> Void)?

    func recoverActiveSessionIfNeeded() async -> Bool {
        guard session == nil,
              let active = try? await healthStore.recoverActiveWorkoutSession() else { return false }
        let recoveredBuilder = active.associatedWorkoutBuilder()
        recoveredBuilder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: active.workoutConfiguration)
        active.delegate = self
        recoveredBuilder.delegate = self
        session = active
        builder = recoveredBuilder
        measurementStartedAt = .now
        startRRMonitor()
        return true
    }

    func start(startedAt: Date) async throws {
        guard HKHealthStore.isHealthDataAvailable() else { throw WorkoutError.unavailable }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .other
        configuration.locationType = .indoor
        // Keep the non-Sendable HealthKit workout objects on the main actor.
        let session = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
        let builder = session.associatedWorkoutBuilder()
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: configuration)
        session.delegate = self
        builder.delegate = self
        let start = startedAt
        measurementStartedAt = startedAt
        // Keep the non-Sendable HealthKit objects actor-isolated by starting
        // them here and only passing a Sendable result across the callback.
        session.startActivity(with: start)
        let succeeded: Bool = try await withCheckedThrowingContinuation { continuation in
            builder.beginCollection(withStart: start) { success, error in
                DispatchQueue.main.async {
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: success)
                    }
                }
            }
        }
        guard succeeded else {
            session.end()
            throw WorkoutError.startFailed
        }
        self.session = session
        self.builder = builder
        startRRMonitor()
    }

    func stop() {
        if let rrObserver { healthStore.stop(rrObserver) }
        rrObserver = nil
        rrAnchor = nil
        recentRRDates.removeAll()
        handledHeartbeatSeriesStart = nil
        lastHeartRateSampleDate = nil
        lastRRPublishAt = nil
        measurementStartedAt = nil
        builder?.endCollection(withEnd: Date()) { [weak self] _, _ in
            self?.session?.end()
            self?.session = nil
            self?.builder = nil
        }
    }

    /// watchOS can deliver new RR/HRV samples into HealthKit only after they
    /// are stored as HKQuantitySamples. This observer forwards each genuinely
    /// new sample to WatchSessionController; it never invents an RR interval
    /// from a heart-rate value.
    private func startRRMonitor() {
        guard let hrvType = Self.hrvRMSSDType else { return }
        if let rrObserver { healthStore.stop(rrObserver) }
        let observer = HKObserverQuery(sampleType: hrvType, predicate: nil) { [weak self] query, completion, error in
            defer { completion() }
            guard let self else { return }
            if let error {
                Task { @MainActor in self.onError?("读取 Apple Watch HRV 新样本失败：\(error.localizedDescription)") }
                return
            }
            Task { @MainActor in await self.fetchNewRRAnchors() }
        }
        rrObserver = observer
        // Establish an anchor before starting the observer. Only HRV samples
        // arriving after the workout begins should update the live UI.
        primeRRAnchor { [weak self] anchor in
            guard let self else { return }
            self.rrAnchor = anchor
            self.healthStore.execute(observer)
            Task { @MainActor in await self.fetchNewRRAnchors() }
        }
    }

    private func publishRRBatches(_ rr: [Double]) {
        guard !rr.isEmpty else { return }
        if let lastRRPublishAt, Date().timeIntervalSince(lastRRPublishAt) < 15 { return }
        lastRRPublishAt = Date()
        for value in rr { onRRInterval?(value) }
    }

    /// Resolve a genuine HealthKit heartbeat series once when the Watch
    /// finishes an HRV measurement. Returns false when HealthKit did not store
    /// a series, allowing the authoritative RMSSD quantity sample to be used.
    private func emitHeartbeatSeriesIfNeeded(around date: Date) async -> Bool {
        let seriesType = HKObjectType.seriesType(forIdentifier: HKDataTypeIdentifierHeartbeatSeries)
        guard let seriesType, let measurementStartedAt else { return false }
        let lowerBound = max(date.addingTimeInterval(-180), measurementStartedAt)
        guard lowerBound < date.addingTimeInterval(30) else { return false }
        let predicate = HKQuery.predicateForSamples(withStart: lowerBound, end: date.addingTimeInterval(30), options: [.strictStartDate, .strictEndDate])
        let sort = [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)]
        let handledStart = handledHeartbeatSeriesStart
        let minimumSampleStart = measurementStartedAt
        let rr: [Double] = await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: seriesType, predicate: predicate, limit: 1, sortDescriptors: sort) { [healthStore] _, samples, _ in
                guard let series = (samples as? [HKHeartbeatSeriesSample])?.first,
                      series.startDate >= minimumSampleStart,
                      series.startDate != handledStart else {
                    continuation.resume(returning: [])
                    return
                }
                var timestamps: [TimeInterval] = []
                var finished = false
                let heartbeatQuery = HKHeartbeatSeriesQuery(heartbeatSeries: series) { _, timeSinceSeriesStart, precededByGap, done, error in
                    DispatchQueue.main.async {
                        if error != nil {
                            if !finished { finished = true; continuation.resume(returning: []) }
                            return
                        }
                        if !precededByGap {
                            timestamps.append(timeSinceSeriesStart)
                        } else {
                            timestamps.removeAll(keepingCapacity: true)
                        }
                        if done, !finished {
                            finished = true
                            let rr = zip(timestamps.dropFirst(), timestamps).map { current, previous in
                                (current - previous) * 1_000
                            }.filter { $0.isFinite && $0 > 250 && $0 < 2_500 }
                            continuation.resume(returning: rr)
                        }
                    }
                }
                healthStore.execute(heartbeatQuery)
            }
            healthStore.execute(query)
        }
        guard !rr.isEmpty else { return false }
        handledHeartbeatSeriesStart = date
        publishRRBatches(rr)
        return true
    }

    private func primeRRAnchor(completion: @escaping (HKQueryAnchor?) -> Void) {
        guard let hrvType = Self.hrvRMSSDType else {
            completion(nil)
            return
        }
        let handler: (HKAnchoredObjectQuery, [HKSample]?, [HKDeletedObject]?, HKQueryAnchor?, Error?) -> Void = { [weak self] _, _, _, newAnchor, _ in
            Task { @MainActor in
                self?.rrAnchor = newAnchor
                completion(newAnchor)
            }
        }
        let query = HKAnchoredObjectQuery(type: hrvType, predicate: nil, anchor: nil, limit: HKObjectQueryNoLimit, resultsHandler: handler)
        healthStore.execute(query)
    }

    private func fetchNewRRAnchors() async {
        guard let hrvType = Self.hrvRMSSDType else { return }
        let anchor = rrAnchor
        let previousHeartRateDate = lastHeartRateSampleDate
        let handler: (HKAnchoredObjectQuery, [HKSample]?, [HKDeletedObject]?, HKQueryAnchor?, Error?) -> Void = { [weak self] _, samples, _, newAnchor, error in
            guard let self else { return }
            if let error {
                Task { @MainActor in self.onError?("读取 Apple Watch HRV 新样本失败：\(error.localizedDescription)") }
                return
            }
            guard let newAnchor else { return }
            Task { @MainActor in
                self.rrAnchor = newAnchor
                if previousHeartRateDate == nil && self.lastHeartRateSampleDate == nil {
                    self.lastHeartRateSampleDate = .now
                }
                // HRV samples from a manual/background Apple Watch measurement
                // are authoritative summaries. Use their real HealthKit value
                // rather than constructing RR intervals from heart rate.
                let fresh = (samples as? [HKQuantitySample] ?? [])
                    .filter {
                        $0.startDate >= (self.measurementStartedAt ?? Date())
                            && $0.sourceRevision.source.name.range(of: "iphone", options: [.caseInsensitive]) == nil
                    }
                    .sorted { $0.startDate < $1.startDate }
                for sample in fresh {
                    let key = "\(sample.startDate.timeIntervalSince1970)-\(sample.endDate.timeIntervalSince1970)"
                    guard !self.recentRRDates.contains(key) else { continue }
                    self.recentRRDates.insert(key)
                    let value = sample.quantity.doubleValue(for: HKUnit.secondUnit(with: .milli))
                    guard value.isFinite, value > 0 else { continue }
                    // A heartbeat series, when present, is the more faithful
                    // source for rolling RMSSD. Do not double-count the same
                    // measurement as both an RR series and an RMSSD result.
                    if await self.emitHeartbeatSeriesIfNeeded(around: sample.startDate) {
                        continue
                    }
                    self.onRRValue?(value, sample.startDate)
                }
            }
        }
        let query = HKAnchoredObjectQuery(type: hrvType, predicate: nil, anchor: anchor, limit: HKObjectQueryNoLimit, resultsHandler: handler)
        healthStore.execute(query)
    }

    func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState, from fromState: HKWorkoutSessionState, date: Date) {
        if toState == .ended || toState == .stopped {
            onSessionEnded?()
        }
    }
    func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        onError?("Apple Watch 运动会话失败：\(error.localizedDescription)")
    }
    func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        guard let heartRateType = HKObjectType.quantityType(forIdentifier: .heartRate), collectedTypes.contains(heartRateType), let quantity = workoutBuilder.statistics(for: heartRateType)?.mostRecentQuantity() else { return }
        let bpm = quantity.doubleValue(for: HKUnit.count().unitDivided(by: HKUnit.minute()))
        Task { @MainActor in
            self.lastHeartRateSampleDate = .now
            self.onHeartRate?(bpm)
        }
    }

    private enum WorkoutError: LocalizedError {
        case unavailable, denied, startFailed
        var errorDescription: String? { "无法启动 Apple Watch Workout Session" }
    }
}
#else
@MainActor
private final class WatchWorkoutCoordinator {
    var onHeartRate: ((Double) -> Void)?
    var onRRInterval: ((Double) -> Void)?
    var onRRValue: ((Double, Date) -> Void)?
    var onError: ((String) -> Void)?
    var onSessionEnded: (() -> Void)?
    func recoverActiveSessionIfNeeded() async -> Bool { false }
    func start(startedAt: Date) async throws {}
    func stop() {}
}
#endif

extension WatchStateViewModel {
    var pressureColor: Color {
        switch vitals.pressureStatus {
        case .low: return WatchRecoveryTheme.green
        case .normal: return WatchRecoveryTheme.blue
        case .elevated: return WatchRecoveryTheme.amber
        case .insufficient: return WatchRecoveryTheme.muted
        }
    }

    var statusColor: Color { isCollecting ? WatchRecoveryTheme.blue : WatchRecoveryTheme.muted }
}
