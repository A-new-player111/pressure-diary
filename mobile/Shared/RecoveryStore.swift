import Foundation
import Combine
#if canImport(AppKit)
import AppKit
#endif
#if os(iOS)
import UIKit
#endif

struct WatchStateViewModel {
    var vitals: CurrentVitals = .unavailable
    var isCollecting = false
    var pulseSamples: [Double] = []
    var validRRCount = 0
    var healthSummary: WatchHealthSummary = .empty
    var aiPlan: AICoachPlan?
    var aiError: String?
    var isGeneratingAI = false
    var aiRequestedAt: Date?
    var aiChatMessages: [AICoachChatMessage] = []
    var isSendingAIChat = false
    var aiChatError: String?
    var pendingAIChatRequestId: String?
    var isRefreshingHealth = false
    var collectionError: String?
    var pressureChecks: [PressureCheckRecord] { healthSummary.pressureChecks }

    var heartRate: Double? { vitals.heartRate }
    var rmssd: Double? { vitals.hrv }
    var isConnected = false
    var pressureScore: Double? { vitals.pressureScore }
    var pressureLabel: String { vitals.pressureStatus.title }
    var statusText: String {
        if isCollecting { return rmssd == nil ? "正在等待手表 HRV 样本" : "正在更新实时 HRV" }
        if let collectionError { return collectionError }
        return rmssd == nil ? "点击开始，从 Apple Watch 获取实时心率" : "最近一次测量已同步"
    }
}

@MainActor
final class RecoveryStore: ObservableObject {
    @Published var readings: [HRVReading] = []
    @Published var healthFailure: String?

    private func reportHealthError(_ error: Error) {
        healthFailure = error.localizedDescription.contains("com.apple.developer.healthkit")
            ? "签名缺少 HealthKit，请重新签名安装" : "健康数据读取失败，请检查健康授权"
    }

    @Published var pressure = PressureTrend(status: .insufficient, score: nil, hrvDelta: nil, rhrDelta: nil, days: 0, reasons: [])
    @Published var watchState = WatchStateViewModel()
    @Published var isSyncing = false
    @Published var liveEnabled = true
    @Published var aiPlan: AICoachPlan?
    @Published var aiPlanLoading = false
    @Published var aiPlanError: String?
    @Published var aiPlanGeneratedAt: Date?
    @Published var aiStatus: AICoachStatus?
    @Published private(set) var aiChatMessages: [AICoachChatMessage] = []
    @Published var isSendingAIChat = false
    @Published var aiChatError: String?
    @Published var pendingAIChatRequestId: String?
    private var activeChatRequestIds = Set<String>()
    private var completedChatRequestIds: Set<String> = []
    private var completedChatRequestOrder: [String] = []

    private let healthKit = HealthKitService()
    private let watch = WatchConnectivityService()
    private var didAttemptInitialLoad = false
    private let cacheKey = "recovery-lab.readings.v1"
    private let checkCacheKey = "recovery-lab.pressure-checks.v1"
    private let aiChatCacheKey = "recovery-lab.phone-ai-chat.v1"
    private var aiChatTimeoutTask: Task<Void, Never>?
    private var lastProcessedHRVTimestamp: Date?
    private var lastAutomaticCheckStartedAt: Date?
    private var autoCheckTimer: Timer?
    private var backgroundObserver: NSObjectProtocol?
    private var liveHRVObserver: HealthKitService.HKObserverHandle?

    init() {
        if let data = UserDefaults.standard.data(forKey: cacheKey), let cached = try? JSONDecoder().decode([HRVReading].self, from: data) {
            readings = cached
            pressure = HRVEngine.pressureTrend(readings: cached)
        }
        aiPlan = AICoachService.shared.cachedPlan()
        if let data = UserDefaults.standard.data(forKey: aiChatCacheKey),
           let cachedMessages = try? JSONDecoder().decode([AICoachChatMessage].self, from: data) {
            aiChatMessages = Array(cachedMessages.suffix(AICoachChatTranscript.maximumMessages))
        }
        watch.onVitals = { [weak self] vitals in
            guard let self else { return }
            let recentlyMeasuring = self.watchState.isCollecting
                && Date().timeIntervalSince(vitals.timestamp) < 3
            self.watchState.vitals = vitals
            // HealthKit may write an RMSSD sample after the Watch session has
            // finished. Replaying that late value as "complete" must not
            // clear the measurement state the user is currently watching.
            if vitals.measurementState != .complete || !recentlyMeasuring {
                self.watchState.isCollecting = vitals.measurementState == .measuring || vitals.measurementState == .preparing
                if self.watchState.healthSummary.sourceType == "healthkit" || vitals.measurementState == .measuring || vitals.measurementState == .complete {
                    LocalLiveBridgeClient.shared.sendBridgeUpdate(vitals)
                }
            }
            self.watchState.collectionError = nil
            self.watchState.isConnected = true
            // Keep the iPhone dashboard fed by live Watch measurements, not
            // only by HealthKit's delayed historical sync.
            if vitals.hrvKind == .live {
                self.mergeLiveVitals(vitals)
            }
        }
        watch.onCommand = { [weak self] command in
            guard let self else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch command {
                case "generateAI":
                    self.watch.sendCommand("aiRequested")
                    if !AICoachService.shared.isConfigured {
                        self.aiPlanError = AICoachService.shared.providerMode == .deepseekDirect
                            ? "iPhone 尚未保存 DeepSeek API Key，请先在设置中配置。"
                            : "Phone AI 服务尚未配置。"
                        self.watch.sendCommand("aiFailed")
                        return
                    }
                    if self.aiPlanLoading {
                        return
                    }
                    await self.generateTodayPlan(forceRefresh: true)
                case "refreshAI":
                    if self.aiPlanLoading {
                        self.watch.sendCommand("aiRequested")
                    } else if let plan = self.aiPlan {
                        self.watch.queue(plan)
                        self.watch.sendCommand("aiReady")
                    } else if AICoachService.shared.isConfigured {
                        self.watch.sendCommand("aiRequested")
                        await self.generateTodayPlan(forceRefresh: false)
                    } else {
                        self.watch.sendCommand("aiFailed")
                    }
                default:
                    break
                }
            }
        }
        watch.onHealthSummary = { [weak self] summary in
            guard let self else { return }
            let retained = self.watchState.healthSummary.pressureChecks
            var mergedChecks = Dictionary(uniqueKeysWithValues: retained.map { ($0.sourceTimestamp, $0) })
            for check in summary.pressureChecks { mergedChecks[check.sourceTimestamp] = check }
            let combined = mergedChecks.values.sorted { $0.sourceTimestamp > $1.sourceTimestamp }
            self.watchState.healthSummary = summary.with(
                pressureChecks: Array(combined.prefix(180))
            )
            self.lastProcessedHRVTimestamp = self.watchState.healthSummary.pressureChecks.map(\.sourceTimestamp).max()
            self.watchState.isConnected = true
            LocalLiveBridgeClient.shared.sendHealthSummary(self.watchState.healthSummary)
        }
        if let data = UserDefaults.standard.data(forKey: "recovery-lab.watch-health.v1"),
           let cached = try? JSONDecoder().decode(WatchHealthSummary.self, from: data) {
            watchState.healthSummary = cached
        }
        if let data = UserDefaults.standard.data(forKey: checkCacheKey),
           let checks = try? JSONDecoder().decode([PressureCheckRecord].self, from: data) {
            watchState.healthSummary = watchState.healthSummary.with(pressureChecks: checks)
            lastProcessedHRVTimestamp = checks.map(\.sourceTimestamp).max()
        }
        watch.onAIPlan = { [weak self] plan in
            guard let self else { return }
            self.aiPlan = plan
            self.aiPlanError = nil
            self.watchState.isConnected = true
            self.watch.queue(plan)
            self.watch.sendCommand("aiReady")
        }
        watch.onAIChatRequest = { [weak self] request in
            guard let self else { return }
            // This closure is invoked on the main queue by
            // WatchConnectivityService; the store is @MainActor. Bridge
            // explicitly so Swift's concurrency checker sees the isolation.
            Task { @MainActor [weak self] in
                await self?.handleAIChatRequest(request)
            }
        }
        watch.onAIChatTranscript = { [weak self] transcript in
            Task { @MainActor [weak self] in
                self?.mergeAIChatMessages(transcript.messages)
            }
        }
        watch.onReady = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let cachedChat = AICoachService.shared.cachedChatResponse() {
                    self.watch.sendAIChatResponse(cachedChat)
                }
                if !self.aiChatMessages.isEmpty {
                    self.watch.sendAIChatTranscript(AICoachChatTranscript.make(from: self.aiChatMessages))
                }
                if self.aiPlanLoading {
                    return
                }
                if let plan = self.aiPlan {
                    self.watch.queue(plan)
                }
                self.watch.sendCommand("aiReady")
            }
        }
        watch.activate()
        Task { @MainActor [weak self] in
            guard let self else { return }
            do { try await self.healthKit.requestAuthorization() } catch { self.reportHealthError(error); return }
            self.liveHRVObserver = self.healthKit.startHRVUpdates(
                onSample: { [weak self] sample in
                    Task { @MainActor in await self?.acceptLiveHealthKitSample(sample) }
                },
                onError: { _ in }
            )
        }
    }

    private func acceptLiveHealthKitSample(_ sample: LatestHRVSample) async {
        let classification = PressureCheckClassifier.classify(hrv: sample.value)
        let record = PressureCheckRecord(
            checkedAt: .now,
            sourceTimestamp: sample.timestamp,
            hrv: sample.value,
            pressureScore: classification.score,
            pressureStatus: classification.status,
            trigger: .automatic,
            source: sample.source,
            note: "Apple Watch 新写入的 HealthKit HRV"
        )
        if lastProcessedHRVTimestamp == sample.timestamp { return }
        lastProcessedHRVTimestamp = sample.timestamp
        lastAutomaticCheckStartedAt = sample.timestamp
        var checks = watchState.healthSummary.pressureChecks
        checks.removeAll { $0.sourceTimestamp == sample.timestamp }
        checks.insert(record, at: 0)
        watchState.healthSummary = watchState.healthSummary.with(
            latestHRV: sample.value,
            pressureScore: classification.score,
            pressureStatus: classification.status,
            pressureChecks: Array(checks.prefix(180)),
            setLastAutoCheckAt: record.checkedAt
        )
        watchState.vitals = CurrentVitals(
            heartRate: watchState.heartRate,
            hrv: sample.value,
            hrvKind: .latest,
            pressureScore: classification.score,
            pressureStatus: classification.status,
            timestamp: sample.timestamp,
            dataQuality: nil
        )
        persistHealthSummary()
        await refresh()
    }

    private func mergeLiveVitals(_ vitals: CurrentVitals) {
        guard let hrv = vitals.hrv, hrv.isFinite, hrv > 0 else { return }
        let source = "Apple Watch 实时测量"
        var merged = readings.filter { $0.id != "watch-live-session" }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: vitals.timestamp)
        merged.removeAll { calendar.startOfDay(for: $0.date) == today && $0.source == source }
        merged.append(HRVReading(
            id: "watch-live-session",
            date: vitals.timestamp,
            source: source,
            rmssd: hrv,
            sdnn: nil,
            heartRate: vitals.heartRate,
            restingHeartRate: nil,
            quality: vitals.dataQuality,
            qualityKind: vitals.dataQuality == nil ? .sourceValue : .rrAnalysis,
            sampleDate: vitals.timestamp
        ))
        readings = merged.sorted { $0.date > $1.date }
        pressure = HRVEngine.pressureTrend(readings: readings, date: vitals.timestamp)
        if let data = try? JSONEncoder().encode(readings) {
            UserDefaults.standard.set(data, forKey: cacheKey)
        }
    }

    static func preview() -> RecoveryStore {
        let store = RecoveryStore()
        let calendar = Calendar.current
        store.readings = (0..<14).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: .now) else { return nil }
            let wave = 50 + sin(Double(offset) * 0.55) * 8 + Double(offset % 3)
            return HRVReading(
                date: date,
                source: "演示 / Apple Health",
                rmssd: wave,
                sdnn: wave + 10,
                heartRate: 61 + Double(offset % 4),
                restingHeartRate: 58 + Double(offset % 3),
                quality: nil,
                qualityKind: .quantityCheck
            )
        }
        store.pressure = HRVEngine.pressureTrend(readings: store.readings)
        let now = Date()
        let check = PressureCheckRecord(
            checkedAt: now,
            sourceTimestamp: now.addingTimeInterval(-1_800),
            hrv: 19,
            pressureScore: 86,
            pressureStatus: .elevated,
            trigger: .automatic,
            note: "演示：健康数据自动检查"
        )
        store.watchState.healthSummary = WatchHealthSummary(
            generatedAt: .now,
            hrvTrend: store.trendPoints,
            hrvBaseline: store.baselineRMSSD,
            latestHRV: store.readings.sorted { $0.date > $1.date }.first?.rmssd,
            pressureScore: store.pressure.score,
            pressureStatus: store.pressure.status,
            restingHeartRate: store.readings.sorted { $0.date > $1.date }.first?.restingHeartRate,
            sleepDurationHours: 7.2,
            sleepScore: WatchSleepScoreCalculator.score(durationHours: 7.2, deepHours: 1.0, remHours: 1.8),
            stepsToday: 8240,
            stepsDate: .now,
            daylightMinutesToday: 32,
            daylightDate: .now,
            pressureChecks: [check],
            lastAutoCheckAt: now,
            sourceLabel: "Preview",
            sourceType: "preview"
        )
        return store
    }

    var baselineRMSSD: Double? {
        HRVEngine.summary(readings: readings, metric: .rmssd).baseline
    }

    var trendPoints: [Double] {
        let calendar = Calendar.current
        return (0..<14).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: .now) else { return nil }
            return HRVEngine.summary(readings: readings, metric: .rmssd, date: day).value
        }
    }

    private func isValidHRV(_ value: Double?) -> Bool {
        guard let value else { return false }
        return value.isFinite && value > 0 && value <= 500
    }

    /// Builds the privacy-minimal payload the local AI server expects. Free
    /// text fields are intentionally limited to short user-entered context.
    var aiCoachContext: AICoachContext {
        let latestReading = readings.sorted { $0.date > $1.date }.first
        let summary = watchState.healthSummary
        let latestHRV = watchState.vitals.hrvKind == .live ? watchState.vitals.hrv : (latestReading?.rmssd ?? summary.latestHRV)
        let dailyValues = readings.filter { Calendar.current.isDate($0.date, inSameDayAs: .now) }.compactMap(\.rmssd)
        let sortedDaily = dailyValues.sorted()
        let dailyMedian: Double?
        if sortedDaily.isEmpty {
            dailyMedian = nil
        } else if sortedDaily.count.isMultiple(of: 2) {
            dailyMedian = (sortedDaily[sortedDaily.count / 2 - 1] + sortedDaily[sortedDaily.count / 2]) / 2
        } else {
            dailyMedian = sortedDaily[sortedDaily.count / 2]
        }
        let sourceType: String
        if watchState.vitals.hrvKind == .live || summary.sourceType == "healthkit" {
            sourceType = "watch-healthkit"
        } else if latestReading != nil || summary.hasAnyMetric {
            sourceType = summary.sourceType
        } else {
            sourceType = "unavailable"
        }
        let freshness = summary.hasAnyMetric ? summary.generatedAt.formatted(.dateTime.month(.abbreviated).day().hour().minute()) : nil
        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withFullDate]
        return AICoachContext(
            date: isoFormatter.string(from: .now),
            latestHRV: isValidHRV(latestHRV) ? latestHRV : nil,
            hrvBaseline: isValidHRV(baselineRMSSD ?? summary.hrvBaseline) ? (baselineRMSSD ?? summary.hrvBaseline) : nil,
            hrvDailyMedian: isValidHRV(dailyMedian) ? dailyMedian : nil,
            hrvTrend: trendPoints.filter { isValidHRV($0) }.isEmpty ? nil : trendPoints.filter { isValidHRV($0) },
            pressureScore: pressure.score ?? summary.pressureScore,
            pressureLabel: pressure.status.title,
            restingHeartRate: latestReading?.restingHeartRate ?? summary.restingHeartRate,
            latestHeartRate: latestReading?.heartRate ?? watchState.heartRate,
            sdnn: latestReading?.sdnn,
            sleepDurationHours: summary.sleepDurationHours,
            sleepScore: summary.sleepScore,
            sleepDeepHours: summary.sleepDeepHours,
            sleepREMHours: summary.sleepREHHours,
            stepsToday: summary.stepsToday,
            daylightMinutesToday: summary.daylightMinutesToday,
            sourceType: sourceType == "unavailable" ? nil : sourceType,
            dataFreshness: freshness
        ).trimmedForTransport()
    }

    func refreshAIStatus() async {
        do {
            aiStatus = try await AICoachService.shared.fetchStatus()
            aiPlanError = nil
        } catch {
            aiStatus = nil
            aiPlanError = (error as? LocalizedError)?.errorDescription
            watch.sendCommand("aiFailed")
        }
    }

    func generateTodayPlan(forceRefresh: Bool = false) async {
        guard !aiPlanLoading else { return }
        let context = aiCoachContext
        if !forceRefresh, let cached = AICoachService.shared.cachedPlan(for: context) {
            aiPlan = cached
            aiPlanError = nil
            aiPlanGeneratedAt = nil
            watch.queue(cached)
            watch.sendCommand("aiReady")
            return
        }
        aiPlanLoading = true
        aiPlanError = nil
        defer { aiPlanLoading = false }
        do {
            let plan = try await AICoachService.shared.generatePlan(context: context)
            aiPlan = plan
            aiPlanGeneratedAt = .now
            aiPlanError = nil
            watch.queue(plan)
            watch.sendCommand("aiReady")
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? "生成 AI 今日建议失败，请稍后重试。"
            aiPlanError = message
            watch.sendCommand("aiFailed")
        }
    }

    /// Sends a message from the iPhone AI consultation tab. It uses the same
    /// provider configuration and transcript as the Watch.
    func sendAIChatQuestion(_ rawQuestion: String) {
        let trimmed = rawQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            aiChatError = "先输入想问的内容。"
            return
        }
        guard trimmed.count <= 600 else {
            aiChatError = "问题最多 600 个字符，请缩短后再试。"
            return
        }
        guard !isSendingAIChat else { return }
        let question = trimmed
        let history = chatHistoryBeforeNewQuestion()
        let requestId = UUID().uuidString
        aiChatError = nil
        var updated = aiChatMessages
        updated.append(AICoachChatMessage(
            id: "user-\(requestId)",
            role: "user",
            content: question,
            generatedAt: .now
        ))
        mergeAIChatMessages(updated)
        isSendingAIChat = true
        pendingAIChatRequestId = requestId
        aiChatTimeoutTask?.cancel()
        aiChatTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 135_000_000_000)
            guard !Task.isCancelled, let self else { return }
            guard self.pendingAIChatRequestId == requestId else { return }
            self.completePhoneAIChatRequest(
                requestId: requestId,
                error: "DeepSeek 还没回复，请检查网络或 Key 配置后重试。"
            )
        }
        let request = AICoachChatRequest(
            requestId: requestId,
            question: question,
            history: Array(history.suffix(8))
        )
        Task { @MainActor [weak self] in
            await self?.handleAIChatRequest(request)
        }
    }

    private func handleAIChatRequest(_ request: AICoachChatRequest) async {
        guard !request.requestId.isEmpty else { return }
        if completedChatRequestIds.contains(request.requestId), !activeChatRequestIds.contains(request.requestId) {
            return
        }
        if !activeChatRequestIds.insert(request.requestId).inserted {
            // WatchConnectivity can redeliver the same request after a
            // transient disconnect. Never run the same model request twice.
            return
        }
        defer { activeChatRequestIds.remove(request.requestId) }
        defer { markChatRequestCompleted(request.requestId) }
        let question = request.question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else {
            let error = "问题内容不能为空。"
            finishAIChatFailure(requestId: request.requestId, error: error)
            watch.sendAIChatResponse(AICoachChatResponse(
                requestId: request.requestId, reply: nil,
                error: error, model: nil, provider: nil, generatedAt: nil
            ))
            return
        }
        guard question.count <= 600 else {
            let error = "问题最多 600 个字符，请缩短后再试。"
            finishAIChatFailure(requestId: request.requestId, error: error)
            watch.sendAIChatResponse(AICoachChatResponse(
                requestId: request.requestId, reply: nil,
                error: error, model: nil, provider: nil, generatedAt: nil
            ))
            return
        }
        let existingUser = aiChatMessages.first { $0.id == "user-\(request.requestId)" }
        var updated = aiChatMessages
        let userMessage = existingUser ?? AICoachChatMessage(
            id: "user-\(request.requestId)",
            role: "user",
            content: question,
            generatedAt: .now
        )
        updated = replacingOrAppending(updated, with: userMessage)
        mergeAIChatMessages(updated)
        if pendingAIChatRequestId == nil || pendingAIChatRequestId == request.requestId {
            pendingAIChatRequestId = "watch-\(request.requestId)"
            isSendingAIChat = true
        }
        let history = chatHistoryBeforeNewQuestion(requestId: request.requestId)
        guard AICoachService.shared.isConfigured else {
            let message = AICoachService.shared.providerMode == .deepseekDirect
                ? "iPhone 尚未配置 DeepSeek API Key，请先在手机设置中完成配置。"
                : "iPhone 尚未配置 AI 本机服务地址，请先在手机设置中完成配置。"
            finishAIChatFailure(requestId: request.requestId, error: message)
            watch.sendAIChatResponse(AICoachChatResponse(
                requestId: request.requestId, reply: nil,
                error: message, model: nil, provider: nil, generatedAt: nil
            ))
            return
        }
        do {
            var response = try await AICoachService.shared.answerChat(
                question: question,
                history: Array(history.suffix(8)),
                context: phoneChatContext
            )
            response = AICoachChatResponse(
                requestId: request.requestId,
                reply: response.reply,
                error: nil,
                model: response.model,
                provider: response.provider,
                generatedAt: response.generatedAt
            )
            AICoachService.shared.cacheChatResponse(response)
            finishAIChatSuccess(requestId: request.requestId, reply: response.reply ?? "")
            watch.sendAIChatResponse(response)
            if self.aiPlanError?.contains("DeepSeek") == true {
                self.aiPlanError = nil
            }
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? "DeepSeek 暂时无法回答，请稍后再试。"
            self.aiPlanError = nil
            finishAIChatFailure(requestId: request.requestId, error: message)
            watch.sendAIChatResponse(AICoachChatResponse(
                requestId: request.requestId, reply: nil,
                error: message, model: nil, provider: nil, generatedAt: nil
            ))
        }
    }

    private func chatHistoryBeforeNewQuestion() -> [AICoachChatHistoryItem] {
        var history = Array(aiChatMessages.suffix(8).map {
            AICoachChatHistoryItem(role: $0.role, content: String($0.content.prefix(1_200)))
        })
        if history.last?.role == "user" { history.removeLast() }
        return history
    }

    private func chatHistoryBeforeNewQuestion(requestId: String) -> [AICoachChatHistoryItem] {
        let excludedId = "user-\(requestId)"
        var history = Array(aiChatMessages.filter { $0.id != excludedId }.suffix(8).map {
            AICoachChatHistoryItem(role: $0.role, content: String($0.content.prefix(1_200)))
        })
        if history.last?.role == "user" { history.removeLast() }
        return history
    }

    private func finishAIChatSuccess(requestId: String, reply: String) {
        let trimmedReply = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedReply.isEmpty else {
            finishAIChatFailure(requestId: requestId, error: "AI 没有返回有效内容，请稍后重试。")
            return
        }
        let assistant = AICoachChatMessage(
            id: "assistant-\(requestId)",
            role: "assistant",
            content: String(trimmedReply.prefix(2_800)),
            generatedAt: .now
        )
        mergeAIChatMessages(replacingOrAppending(aiChatMessages, with: assistant))
        if pendingAIChatRequestId == requestId {
            isSendingAIChat = false
            pendingAIChatRequestId = nil
            aiChatError = nil
            aiChatTimeoutTask?.cancel()
            aiChatTimeoutTask = nil
        } else if pendingAIChatRequestId == "watch-\(requestId)" {
            isSendingAIChat = false
            pendingAIChatRequestId = nil
        }
    }

    private func finishAIChatFailure(requestId: String, error: String) {
        if pendingAIChatRequestId == requestId {
            aiChatError = error
            isSendingAIChat = false
            pendingAIChatRequestId = nil
            aiChatTimeoutTask?.cancel()
            aiChatTimeoutTask = nil
        } else if pendingAIChatRequestId == "watch-\(requestId)" {
            aiChatError = error
            isSendingAIChat = false
            pendingAIChatRequestId = nil
        }
        mergeAIChatMessages(aiChatMessages)
    }

    private func completePhoneAIChatRequest(requestId: String, error: String) {
        guard pendingAIChatRequestId == requestId else { return }
        aiChatError = error
        isSendingAIChat = false
        pendingAIChatRequestId = nil
        aiChatTimeoutTask?.cancel()
        aiChatTimeoutTask = nil
        mergeAIChatMessages(aiChatMessages)
    }

    private func replacingOrAppending(_ messages: [AICoachChatMessage], with message: AICoachChatMessage) -> [AICoachChatMessage] {
        var result = messages.filter { $0.id != message.id }
        result.append(message)
        return result.sorted {
            if $0.generatedAt == $1.generatedAt { return $0.id < $1.id }
            return $0.generatedAt < $1.generatedAt
        }
    }

    /// Merges transcripts from either device using stable IDs, so echoed
    /// packets and retransmits never duplicate a message.
    func mergeAIChatMessages(_ incoming: [AICoachChatMessage]) {
        let merged = AICoachChatTranscript.merge(local: aiChatMessages, incoming: incoming)
        let didChange = merged != aiChatMessages
        aiChatMessages = merged
        if didChange {
            persistAIChatMessages()
            watch.sendAIChatTranscript(AICoachChatTranscript.make(from: merged))
        }
    }

    /// Rebuilds the privacy-minimal context used for chat. HealthKit metrics
    /// are optional, so a user can ask a general question before permission
    /// or before any HRV sample has arrived.
    var phoneChatContext: AICoachContext {
        let summary = watchState.healthSummary
        let latest = readings.sorted { $0.date > $1.date }.first
        return AICoachContext(
            date: ISO8601DateFormatter().string(from: .now),
            latestHRV: latest?.rmssd ?? summary.latestHRV,
            hrvBaseline: baselineRMSSD ?? summary.hrvBaseline,
            hrvDailyMedian: nil,
            hrvTrend: trendPoints.isEmpty ? nil : trendPoints,
            pressureScore: pressure.score ?? summary.pressureScore,
            pressureLabel: pressure.status.title,
            restingHeartRate: latest?.restingHeartRate ?? summary.restingHeartRate,
            latestHeartRate: latest?.heartRate ?? watchState.heartRate,
            sdnn: latest?.sdnn,
            sleepDurationHours: summary.sleepDurationHours,
            sleepScore: summary.sleepScore,
            sleepDeepHours: summary.sleepDeepHours,
            sleepREMHours: summary.sleepREHHours,
            stepsToday: summary.stepsToday,
            daylightMinutesToday: summary.daylightMinutesToday,
            sourceType: summary.sourceType,
            dataFreshness: summary.generatedAt.formatted(.dateTime.month(.abbreviated).day().hour().minute())
        ).trimmedForTransport()
    }

    private func persistAIChatMessages() {
        if let data = try? JSONEncoder().encode(aiChatMessages) {
            UserDefaults.standard.set(data, forKey: aiChatCacheKey)
        }
    }

    private func markChatRequestCompleted(_ requestId: String) {
        completedChatRequestIds.insert(requestId)
        completedChatRequestOrder.append(requestId)
        if completedChatRequestOrder.count > 100 {
            let expired = Array(completedChatRequestOrder.prefix(completedChatRequestOrder.count - 50))
            completedChatRequestOrder.removeFirst(expired.count)
            completedChatRequestIds.subtract(expired)
        }
    }

    func refreshIfNeeded() async {
        guard !didAttemptInitialLoad else { return }
        didAttemptInitialLoad = true
        startAutomaticPressureChecks()
        await refresh()
        await syncPressureCheckHistory(days: 14)
    }

    /// Start a foreground 30-minute cadence plus an immediate check. The
    /// actual record is inserted only when HealthKit exposes a newer RMSSD
    /// sample; checking the same sample again is a no-op for history.
    func startAutomaticPressureChecks() {
        autoCheckTimer?.invalidate()
        autoCheckTimer = Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in await self?.runAutomaticPressureCheck() }
        }
        if backgroundObserver == nil {
            #if os(iOS)
            backgroundObserver = NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in await self?.runAutomaticPressureCheck() }
            }
            #elseif canImport(AppKit)
            backgroundObserver = NotificationCenter.default.addObserver(forName: NSApplication.willBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in await self?.runAutomaticPressureCheck() }
            }
            #endif
        }
        Task { @MainActor [weak self] in await self?.runAutomaticPressureCheck() }
    }

    /// Backfill the recent HealthKit HRV samples into the local pressure-check
    /// history. Existing records are never overwritten, and samples are
    /// deduplicated by their source timestamp.
    func syncPressureCheckHistory(days: Int = 14) async {
        do {
            let historical = try await healthKit.fetchPressureCheckHistory(days: days)
            guard !historical.isEmpty else { return }
            var existing = Dictionary(uniqueKeysWithValues: watchState.healthSummary.pressureChecks.map { ($0.sourceTimestamp, $0) })
            for record in historical { existing[record.sourceTimestamp] = record }
            let merged = existing.values.sorted { $0.sourceTimestamp > $1.sourceTimestamp }
            watchState.healthSummary = watchState.healthSummary.with(pressureChecks: Array(merged.prefix(180)))
            lastProcessedHRVTimestamp = merged.first?.sourceTimestamp
            persistHealthSummary()
            watch.send(watchState.healthSummary)
        } catch {
            // A missing HealthKit permission should not erase local history.
        }
    }

    /// Runs without a manual trigger. In the background iOS decides precisely
    /// when Timer can fire; the immediate check on foreground and every 30 min
    /// while active keeps the local history current.
    func runAutomaticPressureCheck() async {
        do {
            try await healthKit.requestAuthorization()
            let checkStartedAt = Date()
            let cursor = lastProcessedHRVTimestamp
            let queryStart = max(lastAutomaticCheckStartedAt ?? cursor?.addingTimeInterval(-1) ?? checkStartedAt.addingTimeInterval(-30 * 60), checkStartedAt.addingTimeInterval(-30 * 60))
            let sample = try await healthKit.fetchLatestHRVSample(since: queryStart, now: checkStartedAt)
            lastAutomaticCheckStartedAt = checkStartedAt
            guard let sample, sample.timestamp > (cursor ?? .distantPast) else {
                watchState.healthSummary = watchState.healthSummary.with(setLastAutoCheckAt: checkStartedAt)
                watch.send(watchState.healthSummary)
                persistHealthSummary()
                return
            }
            let classification = PressureCheckClassifier.classify(hrv: sample.value)
            appendCheckIfNew(
                PressureCheckRecord(
                    checkedAt: .now,
                    sourceTimestamp: sample.timestamp,
                    hrv: sample.value,
                    pressureScore: classification.score,
                    pressureStatus: classification.status,
                    trigger: .automatic,
                    source: sample.source,
                    note: "Apple Health 新 HRV 样本"
                ),
                previousTimestamp: cursor
            )
        } catch {
            // Permission can be granted later; keep the cached history intact.
        }
    }

    private func appendCheckIfNew(_ record: PressureCheckRecord, previousTimestamp: Date?) {
        guard previousTimestamp != record.sourceTimestamp else {
            watchState.healthSummary = watchState.healthSummary.with(setLastAutoCheckAt: record.checkedAt)
            watch.send(watchState.healthSummary)
            persistHealthSummary()
            return
        }
        var checks = watchState.healthSummary.pressureChecks
        checks.removeAll { $0.sourceTimestamp == record.sourceTimestamp }
        checks.append(record)
        checks.sort { $0.sourceTimestamp > $1.sourceTimestamp }
        checks = Array(checks.prefix(180))
        watchState.healthSummary = watchState.healthSummary.with(
            latestHRV: record.hrv,
            pressureScore: record.pressureScore,
            pressureStatus: record.pressureStatus,
            pressureChecks: checks,
            setLastAutoCheckAt: record.checkedAt
        )
        lastProcessedHRVTimestamp = record.sourceTimestamp
        watch.send(watchState.healthSummary)
        persistHealthSummary()
    }

    private func persistHealthSummary() {
        if let data = try? JSONEncoder().encode(watchState.healthSummary) {
            UserDefaults.standard.set(data, forKey: "recovery-lab.watch-health.v1")
        }
        if let data = try? JSONEncoder().encode(watchState.healthSummary.pressureChecks) {
            UserDefaults.standard.set(data, forKey: checkCacheKey)
        }
    }

    func refresh() async {
        healthFailure = nil
        isSyncing = true
        defer { isSyncing = false }
        do {
            try await healthKit.requestAuthorization()
            let fetchedReadings = try await healthKit.fetchReadings(days: 30)
            if !fetchedReadings.isEmpty {
                readings = fetchedReadings
                pressure = HRVEngine.pressureTrend(readings: readings)
                if let data = try? JSONEncoder().encode(readings) { UserDefaults.standard.set(data, forKey: cacheKey) }
            }
            watchState.isRefreshingHealth = true
            do {
                let summary = try await healthKit.fetchWatchHealthSummary(days: 14)
                if summary.hasAnyMetric {
                    var mergedChecks = Dictionary(uniqueKeysWithValues: watchState.healthSummary.pressureChecks.map { ($0.sourceTimestamp, $0) })
                    for check in summary.pressureChecks { mergedChecks[check.sourceTimestamp] = check }
                    let combined = mergedChecks.values.sorted { $0.sourceTimestamp > $1.sourceTimestamp }
                    let merged = summary.with(
                        pressureChecks: Array(combined.prefix(180)),
                        setLastAutoCheckAt: summary.lastAutoCheckAt,
                        clearLastAutoCheckAt: summary.lastAutoCheckAt == nil
                    )
                    watchState.healthSummary = merged
                    lastProcessedHRVTimestamp = merged.pressureChecks.map(\.sourceTimestamp).max()
                    if watchState.vitals.hrv == nil {
                        watchState.vitals = CurrentVitals(
                            heartRate: watchState.heartRate,
                            hrv: merged.latestHRV,
                            hrvKind: merged.latestHRV == nil ? .unavailable : .latest,
                            pressureScore: merged.pressureScore,
                            pressureStatus: merged.pressureStatus,
                            dataQuality: nil
                        )
                    }
                }
                watchState.isConnected = true
                persistHealthSummary()
                LocalLiveBridgeClient.shared.sendHealthSummary(watchState.healthSummary)
                watch.send(watchState.healthSummary)
            } catch {
                reportHealthError(error)
            }
            watchState.isRefreshingHealth = false
        } catch {
            reportHealthError(error)
        }
    }

    func toggleLiveMeasurement() {
        guard liveEnabled else { return }
        watchState.isCollecting.toggle()
        watchState.vitals = CurrentVitals(
            heartRate: watchState.heartRate,
            hrv: watchState.rmssd,
            hrvKind: watchState.rmssd == nil ? .unavailable : .live,
            pressureScore: watchState.pressureScore ?? watchState.healthSummary.pressureScore,
            pressureStatus: watchState.pressureScore == nil ? watchState.healthSummary.pressureStatus : watchState.vitals.pressureStatus,
            dataQuality: watchState.vitals.dataQuality,
            measurementState: watchState.isCollecting ? .measuring : .complete
        )
        if watchState.isCollecting {
            LocalLiveBridgeClient.shared.sendMeasurementState("measuring")
        }
        watch.sendCommand(watchState.isCollecting ? "start" : "stop")
        if !watchState.isCollecting {
            if let hrv = watchState.rmssd {
                let classification = PressureCheckClassifier.classify(hrv: hrv)
                var checks = watchState.healthSummary.pressureChecks
                checks.insert(PressureCheckRecord(
                    checkedAt: .now,
                    sourceTimestamp: .now,
                    hrv: hrv,
                    pressureScore: classification.score,
                    pressureStatus: classification.status,
                    trigger: .manual,
                    source: "Apple Watch 手动测量",
                    note: "用户手动触发"
                ), at: 0)
                checks = Array(checks.prefix(180))
                watchState.healthSummary = watchState.healthSummary.with(pressureChecks: checks)
                watch.send(watchState.healthSummary)
                persistHealthSummary()
            }
        }
    }
}
