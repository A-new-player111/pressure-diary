import Foundation

/// The metric names intentionally match the browser data model so an export
/// from the local dashboard can be consumed by the native app later.
public enum HRVMetric: String, Codable, CaseIterable, Sendable {
    case rmssd
    case sdnn
    case restingHeartRate
}

public enum HRVValueKind: String, Codable, Sendable {
    case live
    case latest
    case unavailable
}

public enum PressureCheckTrigger: String, Codable, Sendable {
    case automatic
    case manual

    public var title: String {
        switch self {
        case .automatic: return "每 30 分钟自动检查"
        case .manual: return "手动测量"
        }
    }
}

public enum WatchMeasurementState: String, Codable, Sendable {
    case idle
    case preparing
    case measuring
    case paused
    case complete
    case ready
    case unavailable
    case offline
}

public enum PressureStatus: String, Codable, Sendable {
    case low
    case normal
    case elevated
    case insufficient

    public var title: String {
        switch self {
        case .low: return "较低"
        case .normal: return "正常"
        case .elevated: return "偏高"
        case .insufficient: return "数据不足"
        }
    }
}

public enum ReadingQualityKind: String, Codable, Sendable {
    case sourceValue
    case rrAnalysis
    case quantityCheck
    case unavailable
}

public struct HRVReading: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let date: Date
    public let source: String
    public let rmssd: Double?
    public let sdnn: Double?
    public let heartRate: Double?
    public let restingHeartRate: Double?
    public let quality: Double?
    public let qualityKind: ReadingQualityKind
    public let sampleDate: Date?

    public init(
        id: String = UUID().uuidString,
        date: Date,
        source: String,
        rmssd: Double? = nil,
        sdnn: Double? = nil,
        heartRate: Double? = nil,
        restingHeartRate: Double? = nil,
        quality: Double? = nil,
        qualityKind: ReadingQualityKind = .sourceValue,
        sampleDate: Date? = nil
    ) {
        self.id = id
        self.date = date
        self.source = source
        self.rmssd = rmssd
        self.sdnn = sdnn
        self.heartRate = heartRate
        self.restingHeartRate = restingHeartRate
        self.quality = quality
        self.qualityKind = qualityKind
        self.sampleDate = sampleDate
    }

    private enum CodingKeys: String, CodingKey {
        case id, date, source, rmssd, sdnn, heartRate, restingHeartRate, quality, qualityKind, sampleDate
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        date = try container.decode(Date.self, forKey: .date)
        source = try container.decode(String.self, forKey: .source)
        rmssd = try container.decodeIfPresent(Double.self, forKey: .rmssd)
        sdnn = try container.decodeIfPresent(Double.self, forKey: .sdnn)
        heartRate = try container.decodeIfPresent(Double.self, forKey: .heartRate)
        restingHeartRate = try container.decodeIfPresent(Double.self, forKey: .restingHeartRate)
        quality = try container.decodeIfPresent(Double.self, forKey: .quality)
        qualityKind = try container.decodeIfPresent(ReadingQualityKind.self, forKey: .qualityKind) ?? .sourceValue
        sampleDate = try container.decodeIfPresent(Date.self, forKey: .sampleDate)
    }

    public func value(for metric: HRVMetric) -> Double? {
        switch metric {
        case .rmssd: return rmssd
        case .sdnn: return sdnn
        case .restingHeartRate: return restingHeartRate
        }
    }
}

/// One timestamped pressure assessment. Automatic checks are created only
/// when Apple Health returns a HealthKit HRV sample newer than the previous
/// check, so the history never contains invented readings.
public struct PressureCheckRecord: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let checkedAt: Date
    public let sourceTimestamp: Date
    public let hrv: Double
    public let pressureScore: Double?
    public let pressureStatus: PressureStatus
    public let trigger: PressureCheckTrigger
    public let source: String
    public let note: String

    public init(
        id: String = UUID().uuidString,
        checkedAt: Date,
        sourceTimestamp: Date,
        hrv: Double,
        pressureScore: Double?,
        pressureStatus: PressureStatus,
        trigger: PressureCheckTrigger,
        source: String = "Apple Health",
        note: String = ""
    ) {
        self.id = id
        self.checkedAt = checkedAt
        self.sourceTimestamp = sourceTimestamp
        self.hrv = hrv
        self.pressureScore = pressureScore
        self.pressureStatus = pressureStatus
        self.trigger = trigger
        self.source = source
        self.note = note
    }

    public var pressureTitle: String {
        guard hrv.isFinite else { return pressureStatus.title }
        switch hrv {
        case ..<20: return "压力爆了"
        case 20..<40: return "注意压力"
        case 40..<60: return "一丝丝压力"
        default: return "毫无压力"
        }
    }
}

public struct LatestHRVSample: Codable, Equatable, Sendable {
    public let timestamp: Date
    public let value: Double
    public let source: String

    public init(timestamp: Date, value: Double, source: String) {
        self.timestamp = timestamp
        self.value = value
        self.source = source
    }
}

public enum PressureCheckClassifier {
    /// Direct RMSSD bands used by the Watch character UI. This is a friendly
    /// display classification, separate from the 30-day personal-baseline
    /// pressure trend score.
    public static func classify(hrv: Double, baseline: Double? = nil) -> (status: PressureStatus, score: Double) {
        _ = baseline
        switch hrv {
        case ..<20: return (.elevated, 86)
        case 20..<40: return (.elevated, 66)
        case 40..<60: return (.normal, 44)
        default: return (.low, 22)
        }
    }
}

public struct HRVAnalysis: Codable, Hashable, Sendable {
    public let rmssd: Double?
    public let sdnn: Double?
    public let pnn50: Double?
    public let meanHeartRate: Double?
    public let quality: Double
    public let rawCount: Int
    public let validCount: Int
    public let duration: TimeInterval
    public let cleanDuration: TimeInterval
    public let hasEnoughIntervals: Bool

    public init(
        rmssd: Double?,
        sdnn: Double?,
        pnn50: Double?,
        meanHeartRate: Double?,
        quality: Double,
        rawCount: Int,
        validCount: Int,
        duration: TimeInterval,
        cleanDuration: TimeInterval,
        hasEnoughIntervals: Bool
    ) {
        self.rmssd = rmssd
        self.sdnn = sdnn
        self.pnn50 = pnn50
        self.meanHeartRate = meanHeartRate
        self.quality = quality
        self.rawCount = rawCount
        self.validCount = validCount
        self.duration = duration
        self.cleanDuration = cleanDuration
        self.hasEnoughIntervals = hasEnoughIntervals
    }
}

/// UI-facing name used by the native screens. Kept as an alias so the core
/// engine can retain the more descriptive `HRVAnalysis` name.
public typealias RRAnalysis = HRVAnalysis

public struct MetricSummary: Codable, Hashable, Sendable {
    public let value: Double?
    public let baseline: Double?
    public let days: Int
    public let deltaPercent: Double?
    public let count: Int

    public init(value: Double?, baseline: Double?, days: Int, deltaPercent: Double?, count: Int) {
        self.value = value
        self.baseline = baseline
        self.days = days
        self.deltaPercent = deltaPercent
        self.count = count
    }
}

public struct PressureTrend: Codable, Hashable, Sendable {
    public let status: PressureStatus
    public let score: Double?
    public let hrvMetric: HRVMetric
    public let current: [HRVMetric: Double?]
    public let baseline: [HRVMetric: Double?]
    public let deltaPercent: [HRVMetric: Double?]
    public let restingHeartRateDelta: Double?
    public let availableDays: Int
    public let requiredDays: Int
    public let reasons: [String]
    public let confidence: String

    public init(
        status: PressureStatus,
        score: Double?,
        hrvMetric: HRVMetric,
        current: [HRVMetric: Double?],
        baseline: [HRVMetric: Double?],
        deltaPercent: [HRVMetric: Double?],
        restingHeartRateDelta: Double?,
        availableDays: Int,
        requiredDays: Int,
        reasons: [String],
        confidence: String
    ) {
        self.status = status
        self.score = score
        self.hrvMetric = hrvMetric
        self.current = current
        self.baseline = baseline
        self.deltaPercent = deltaPercent
        self.restingHeartRateDelta = restingHeartRateDelta
        self.availableDays = availableDays
        self.requiredDays = requiredDays
        self.reasons = reasons
        self.confidence = confidence
    }

    /// Convenience fields for compact Watch and iPhone cards.
    public var hrvDelta: Double? { deltaPercent[hrvMetric] ?? nil }
    public var rhrDelta: Double? { restingHeartRateDelta }
    public var days: Int { availableDays }

    /// Small initializer useful for UI previews and WatchConnectivity decode
    /// tests. Production calculations should use `HRVEngine.pressureTrend`.
    public init(
        status: PressureStatus,
        score: Double?,
        hrvDelta: Double?,
        rhrDelta: Double?,
        days: Int,
        reasons: [String]
    ) {
        self.init(
            status: status,
            score: score,
            hrvMetric: .rmssd,
            current: [:],
            baseline: [:],
            deltaPercent: [.rmssd: hrvDelta, .restingHeartRate: nil],
            restingHeartRateDelta: rhrDelta,
            availableDays: days,
            requiredDays: HRVEngine.minimumBaselineDays,
            reasons: reasons,
            confidence: "preview"
        )
    }
}

/// The object sent between iPhone and Watch. `hrvKind` keeps the UI honest:
/// `live` is a rolling calculation, `latest` is a HealthKit record, and
/// `unavailable` means there are not enough RR intervals to compute a value.
public struct CurrentVitals: Codable, Equatable, Sendable {
    public let heartRate: Double?
    public let hrv: Double?
    public let hrvKind: HRVValueKind
    public let pressureScore: Double?
    public let pressureStatus: PressureStatus
    public let timestamp: Date
    public let dataQuality: Double?
    public let measurementState: WatchMeasurementState

    public init(
        heartRate: Double?,
        hrv: Double?,
        hrvKind: HRVValueKind,
        pressureScore: Double?,
        pressureStatus: PressureStatus,
        timestamp: Date = .now,
        dataQuality: Double?,
        measurementState: WatchMeasurementState = .complete
    ) {
        self.heartRate = heartRate
        self.hrv = hrv
        self.hrvKind = hrvKind
        self.pressureScore = pressureScore
        self.pressureStatus = pressureStatus
        self.timestamp = timestamp
        self.dataQuality = dataQuality
        self.measurementState = measurementState
    }

    private enum CodingKeys: String, CodingKey {
        case heartRate, hrv, hrvKind, pressureScore, pressureStatus, timestamp, dataQuality, measurementState
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        heartRate = try container.decodeIfPresent(Double.self, forKey: .heartRate)
        hrv = try container.decodeIfPresent(Double.self, forKey: .hrv)
        hrvKind = try container.decodeIfPresent(HRVValueKind.self, forKey: .hrvKind) ?? .unavailable
        pressureScore = try container.decodeIfPresent(Double.self, forKey: .pressureScore)
        pressureStatus = try container.decodeIfPresent(PressureStatus.self, forKey: .pressureStatus) ?? .insufficient
        timestamp = try container.decodeIfPresent(Date.self, forKey: .timestamp) ?? .now
        dataQuality = try container.decodeIfPresent(Double.self, forKey: .dataQuality)
        measurementState = try container.decodeIfPresent(WatchMeasurementState.self, forKey: .measurementState) ?? .unavailable
    }

    public static let unavailable = CurrentVitals(
        heartRate: nil,
        hrv: nil,
        hrvKind: .unavailable,
        pressureScore: nil,
        pressureStatus: .insufficient,
        dataQuality: nil
    )
}

/// Name used by WatchConnectivity and the Watch UI. It remains wire-compatible
/// with `CurrentVitals` so one Codable payload serves both targets.
public typealias WatchLiveState = CurrentVitals


/// Compact, source-backed health summary shown on the second Watch page.
/// Fields stay optional so missing Apple Health permissions or records render
/// as unavailable rather than as invented values.
public struct WatchHealthSummary: Codable, Equatable, Sendable {
    public let generatedAt: Date
    public let hrvTrend: [Double]
    public let hrvBaseline: Double?
    public let latestHRV: Double?
    public let pressureScore: Double?
    public let pressureStatus: PressureStatus
    public let restingHeartRate: Double?
    public let sleepDurationHours: Double?
    public let sleepScore: Double?
    public let sleepDeepHours: Double?
    public let sleepREHHours: Double?
    public let sleepDate: Date?
    public let stepsToday: Double?
    public let stepsDate: Date?
    public let daylightMinutesToday: Double?
    public let daylightDate: Date?
    public let pressureChecks: [PressureCheckRecord]
    public let lastAutoCheckAt: Date?
    public let sourceLabel: String
    public let sourceType: String

    public init(
        generatedAt: Date = .now,
        hrvTrend: [Double] = [],
        hrvBaseline: Double? = nil,
        latestHRV: Double? = nil,
        pressureScore: Double? = nil,
        pressureStatus: PressureStatus = .insufficient,
        restingHeartRate: Double? = nil,
        sleepDurationHours: Double? = nil,
        sleepScore: Double? = nil,
        sleepDeepHours: Double? = nil,
        sleepREHHours: Double? = nil,
        sleepDate: Date? = nil,
        stepsToday: Double? = nil,
        stepsDate: Date? = nil,
        daylightMinutesToday: Double? = nil,
        daylightDate: Date? = nil,
        pressureChecks: [PressureCheckRecord] = [],
        lastAutoCheckAt: Date? = nil,
        sourceLabel: String = "Apple Health",
        sourceType: String = "healthkit"
    ) {
        self.generatedAt = generatedAt
        self.hrvTrend = hrvTrend
        self.hrvBaseline = hrvBaseline
        self.latestHRV = latestHRV
        self.pressureScore = pressureScore
        self.pressureStatus = pressureStatus
        self.restingHeartRate = restingHeartRate
        self.sleepDurationHours = sleepDurationHours
        self.sleepScore = sleepScore
        self.sleepDeepHours = sleepDeepHours
        self.sleepREHHours = sleepREHHours
        self.sleepDate = sleepDate
        self.stepsToday = stepsToday
        self.stepsDate = stepsDate
        self.daylightMinutesToday = daylightMinutesToday
        self.daylightDate = daylightDate
        self.pressureChecks = pressureChecks
        self.lastAutoCheckAt = lastAutoCheckAt
        self.sourceLabel = sourceLabel
        self.sourceType = sourceType
    }

    private enum CodingKeys: String, CodingKey {
        case generatedAt, hrvTrend, hrvBaseline, latestHRV, pressureScore, pressureStatus
        case restingHeartRate, sleepDurationHours, sleepScore, sleepDeepHours, sleepREHHours, sleepDate
        case stepsToday, stepsDate, daylightMinutesToday, daylightDate, pressureChecks, lastAutoCheckAt, sourceLabel, sourceType
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        generatedAt = try container.decode(Date.self, forKey: .generatedAt)
        hrvTrend = try container.decodeIfPresent([Double].self, forKey: .hrvTrend) ?? []
        hrvBaseline = try container.decodeIfPresent(Double.self, forKey: .hrvBaseline)
        latestHRV = try container.decodeIfPresent(Double.self, forKey: .latestHRV)
        pressureScore = try container.decodeIfPresent(Double.self, forKey: .pressureScore)
        pressureStatus = try container.decodeIfPresent(PressureStatus.self, forKey: .pressureStatus) ?? .insufficient
        restingHeartRate = try container.decodeIfPresent(Double.self, forKey: .restingHeartRate)
        sleepDurationHours = try container.decodeIfPresent(Double.self, forKey: .sleepDurationHours)
        sleepScore = try container.decodeIfPresent(Double.self, forKey: .sleepScore)
        sleepDeepHours = try container.decodeIfPresent(Double.self, forKey: .sleepDeepHours)
        sleepREHHours = try container.decodeIfPresent(Double.self, forKey: .sleepREHHours)
        sleepDate = try container.decodeIfPresent(Date.self, forKey: .sleepDate)
        stepsToday = try container.decodeIfPresent(Double.self, forKey: .stepsToday)
        stepsDate = try container.decodeIfPresent(Date.self, forKey: .stepsDate)
        daylightMinutesToday = try container.decodeIfPresent(Double.self, forKey: .daylightMinutesToday)
        daylightDate = try container.decodeIfPresent(Date.self, forKey: .daylightDate)
        pressureChecks = try container.decodeIfPresent([PressureCheckRecord].self, forKey: .pressureChecks) ?? []
        lastAutoCheckAt = try container.decodeIfPresent(Date.self, forKey: .lastAutoCheckAt)
        sourceLabel = try container.decodeIfPresent(String.self, forKey: .sourceLabel) ?? "Apple Health"
        sourceType = try container.decodeIfPresent(String.self, forKey: .sourceType) ?? "healthkit"
    }

    public func with(
        latestHRV: Double?? = nil,
        pressureScore: Double?? = nil,
        pressureStatus: PressureStatus? = nil,
        pressureChecks: [PressureCheckRecord]? = nil,
        setLastAutoCheckAt: Date? = nil,
        clearLastAutoCheckAt: Bool = false
    ) -> WatchHealthSummary {
        let resolvedLatestHRV: Double?
        if let latestHRV { resolvedLatestHRV = latestHRV } else { resolvedLatestHRV = self.latestHRV }
        let resolvedPressureScore: Double?
        if let pressureScore { resolvedPressureScore = pressureScore } else { resolvedPressureScore = self.pressureScore }
        let resolvedLastAutoCheckAt: Date?
        if clearLastAutoCheckAt {
            resolvedLastAutoCheckAt = nil
        } else if let setLastAutoCheckAt {
            resolvedLastAutoCheckAt = setLastAutoCheckAt
        } else {
            resolvedLastAutoCheckAt = self.lastAutoCheckAt
        }
        return WatchHealthSummary(
            generatedAt: generatedAt,
            hrvTrend: hrvTrend,
            hrvBaseline: hrvBaseline,
            latestHRV: resolvedLatestHRV,
            pressureScore: resolvedPressureScore,
            pressureStatus: pressureStatus ?? self.pressureStatus,
            restingHeartRate: restingHeartRate,
            sleepDurationHours: sleepDurationHours,
            sleepScore: sleepScore,
            sleepDeepHours: sleepDeepHours,
            sleepREHHours: sleepREHHours,
            sleepDate: sleepDate,
            stepsToday: stepsToday,
            stepsDate: stepsDate,
            daylightMinutesToday: daylightMinutesToday,
            daylightDate: daylightDate,
            pressureChecks: pressureChecks ?? self.pressureChecks,
            lastAutoCheckAt: resolvedLastAutoCheckAt,
            sourceLabel: sourceLabel,
            sourceType: sourceType
        )
    }

    public static let empty = WatchHealthSummary()

    public var hasAnyMetric: Bool {
        latestHRV != nil || pressureScore != nil || sleepScore != nil
            || stepsToday != nil || daylightMinutesToday != nil || !pressureChecks.isEmpty
    }
}

public enum WatchSleepScoreCalculator {
    /// A transparent personal recovery score derived from Apple Health sleep
    /// samples. This is not an Apple-provided official score.
    public static func score(
        durationHours: Double?,
        deepHours: Double? = nil,
        remHours: Double? = nil
    ) -> Double? {
        guard let durationHours = durationHours, durationHours.isFinite, durationHours > 0 else { return nil }
        let durationComponent = min(100, max(0, (durationHours / 8.0) * 100))
        var weighted = durationComponent * 0.76
        var weight = 0.76

        if let deepHours = deepHours, deepHours.isFinite, durationHours > 0 {
            let deepRatio = min(1, max(0, deepHours / durationHours))
            weighted += min(100, deepRatio / 0.20 * 100) * 0.14
            weight += 0.14
        }
        if let remHours = remHours, remHours.isFinite, durationHours > 0 {
            let remRatio = min(1, max(0, remHours / durationHours))
            weighted += min(100, remRatio / 0.22 * 100) * 0.14
            weight += 0.14
        }
        return (weighted / max(weight, 0.01)).rounded().clampedWatchScore
    }
}

private extension Double {
    var clampedWatchScore: Double { min(100, max(0, self)) }
}
