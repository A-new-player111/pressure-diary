import Foundation

#if canImport(HealthKit)
import HealthKit

final class HealthKitService {
    private let healthStore = HKHealthStore()

    // HealthKit exposes this identifier as a raw string on watchOS rather than
    // as a static member. Constructing it by raw value keeps RMSSD reads on the
    // actual RMSSD data type on both iOS and watchOS.
    private static let hrvRMSSDIdentifier = HKQuantityTypeIdentifier(
        rawValue: "HKQuantityTypeIdentifierHeartRateVariabilityRMSSD"
    )

    private static let hrvRMSSDType = HKObjectType.quantityType(
        forIdentifier: hrvRMSSDIdentifier
    )

    private var readTypes: Set<HKObjectType> {
        var types = Set<HKObjectType>()
        let identifiers: [HKQuantityTypeIdentifier] = [
            .heartRate,
            .restingHeartRate,
            .heartRateVariabilitySDNN,
            .stepCount,
            .timeInDaylight
        ]
        for identifier in identifiers {
            if let type = HKObjectType.quantityType(forIdentifier: identifier) { types.insert(type) }
        }
        if let rmssdType = Self.hrvRMSSDType { types.insert(rmssdType) }
        if let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) { types.insert(sleep) }
        return types
    }

    /// Heartbeat series are opt-in: reading them exposes beat-to-beat timing
    /// when Apple Watch has actually written a series sample. We never create
    /// or synthesize one from a plain heart-rate sample.
    private var heartbeatReadType: HKSeriesType? {
        HKObjectType.seriesType(forIdentifier: HKDataTypeIdentifierHeartbeatSeries)
    }

    func requestAuthorization() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { throw HealthKitError.unavailable }
        var authorizationTypes = readTypes
        if let heartbeatReadType { authorizationTypes.insert(heartbeatReadType) }
        var shareTypes = Set<HKSampleType>()
        #if os(watchOS)
        shareTypes.insert(HKObjectType.workoutType())
        #endif
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            var didResume = false
            healthStore.requestAuthorization(toShare: shareTypes, read: authorizationTypes) { success, error in
                guard !didResume else { return }
                didResume = true
                if let error {
                    if error.localizedDescription.lowercased().contains("authoriz") {
                        continuation.resume(throwing: HealthKitError.denied)
                    } else {
                        continuation.resume(throwing: error)
                    }
                }
                else if success { continuation.resume() }
                else { continuation.resume(throwing: HealthKitError.denied) }
            }
        }
    }

    /// Read the newest HealthKit RMSSD sample without a lower bound. Useful
    /// for initial population and explicit full refreshes.
    func fetchLatestHRVSample(now: Date = .now) async throws -> LatestHRVSample? {
        guard let type = Self.hrvRMSSDType else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: nil, end: now, options: [])
        let sort = [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)]
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: 1, sortDescriptors: sort) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let sample = (samples as? [HKQuantitySample])?.first else {
                    continuation.resume(returning: nil)
                    return
                }
                let value = sample.quantity.doubleValue(for: HKUnit.secondUnit(with: .milli))
                guard value.isFinite, value > 0 else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: LatestHRVSample(timestamp: sample.startDate, value: value, source: sample.sourceRevision.source.name))
            }
            healthStore.execute(query)
        }
    }

    /// Live 30-minute checks use only samples that arrived after the previous
    /// automatic check. This distinguishes "checked now, but no new sensor
    /// reading" from real new data instead of replaying older HealthKit rows.
    func fetchLatestHRVSample(since: Date, now: Date = .now) async throws -> LatestHRVSample? {
        guard let type = Self.hrvRMSSDType else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: since, end: now, options: [.strictStartDate, .strictEndDate])
        let sort = [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)]
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: 1, sortDescriptors: sort) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let sample = (samples as? [HKQuantitySample])?.first else {
                    continuation.resume(returning: nil)
                    return
                }
                let value = sample.quantity.doubleValue(for: HKUnit.secondUnit(with: .milli))
                guard value.isFinite, value > 0 else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: LatestHRVSample(timestamp: sample.startDate, value: value, source: sample.sourceRevision.source.name))
            }
            healthStore.execute(query)
        }
    }

    /// Reads the latest Apple Watch heartbeat-series sample, when one exists,
    /// and derives consecutive RR intervals from beat timestamps. This is a
    /// genuine beat-to-beat signal and is never synthesized from a plain heart
    /// rate reading. The caller should fall back to the RMSSD quantity sample
    /// when HealthKit has not written a heartbeat series (for example because
    /// the Watch had not yet completed a 1-minute HRV measurement).
    func fetchLatestHeartbeatRR(since: Date, end: Date = .now) async throws -> [Double] {
        guard let seriesType = heartbeatReadType else { return [] }
        guard since < end else { return [] }
        let predicate = HKQuery.predicateForSamples(withStart: since, end: end, options: [.strictStartDate, .strictEndDate])
        let sort = [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)]
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[Double], Error>) in
            var queryFinished = false
            let seriesQuery = HKSampleQuery(sampleType: seriesType, predicate: predicate, limit: 1, sortDescriptors: sort) { [healthStore] _, samples, error in
                if let error {
                    if !queryFinished { queryFinished = true; continuation.resume(throwing: error) }
                    return
                }
                guard let series = (samples as? [HKHeartbeatSeriesSample])?.first else {
                    if !queryFinished { queryFinished = true; continuation.resume(returning: []) }
                    return
                }
                var timestamps: [TimeInterval] = []
                var didFinish = false
                let query = HKHeartbeatSeriesQuery(heartbeatSeries: series) { _, timeSinceSeriesStart, precededByGap, done, error in
                    if let error {
                        DispatchQueue.main.async {
                            guard !didFinish, !queryFinished else { return }
                            didFinish = true
                            queryFinished = true
                            continuation.resume(throwing: error)
                        }
                        return
                    }
                    DispatchQueue.main.async {
                        if !precededByGap {
                            timestamps.append(timeSinceSeriesStart)
                        } else {
                            // Do not calculate an interval across a detector gap.
                            timestamps.removeAll(keepingCapacity: true)
                        }
                        if done, !didFinish {
                            didFinish = true
                            queryFinished = true
                            let rr = zip(timestamps.dropFirst(), timestamps).map { current, previous in
                                (current - previous) * 1_000
                            }.filter { $0.isFinite && $0 > 250 && $0 < 2_500 }
                            continuation.resume(returning: rr)
                        }
                    }
                }
                healthStore.execute(query)
            }
            healthStore.execute(seriesQuery)
        }
    }

    /// Returns timestamped RMSSD samples in chronological order for the local
    /// check history. No RR interval or pressure value is invented here.
    func fetchRecentHRVSamples(days: Int = 14, now: Date = .now) async throws -> [LatestHRVSample] {
        let start = Calendar.current.date(byAdding: .day, value: -days, to: now) ?? now.addingTimeInterval(-Double(days) * 86_400)
        let values = try await readQuantity(Self.hrvRMSSDIdentifier, unit: HKUnit.secondUnit(with: .milli), start: start, now: now, metric: .rmssd)
        return values.map { LatestHRVSample(timestamp: $0.date, value: $0.value, source: $0.source) }
    }

    /// Returns only RMSSD samples genuinely recorded on an Apple Watch. The
    /// Watch UI should never present an unrelated iPhone/manual HealthKit
    /// entry as live sensor output.
    func fetchWatchRMSSD(start: Date, end: Date) async throws -> [LatestHRVSample] {
        guard HKHealthStore.isHealthDataAvailable() else { throw HealthKitError.unavailable }
        guard let type = Self.hrvRMSSDType else { return [] }
        let boundedStart = max(start, end.addingTimeInterval(-14 * 86_400))
        let predicate = HKQuery.predicateForSamples(
            withStart: boundedStart,
            end: end,
            options: [.strictStartDate, .strictEndDate]
        )
        let sort = [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: type,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: sort
            ) { _, rawSamples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let samples = (rawSamples as? [HKQuantitySample] ?? []).compactMap { sample -> LatestHRVSample? in
                    let value = sample.quantity.doubleValue(for: HKUnit.secondUnit(with: .milli))
                    guard value.isFinite, value > 0 else { return nil }
                    // On watchOS all HealthKit samples visible here normally
                    // originate from the paired Watch; still exclude explicit
                    // iPhone/manual records by source when possible.
                    #if os(watchOS)
                    let sourceName = sample.sourceRevision.source.name
                    if sourceName.range(of: "iphone", options: [.caseInsensitive]) != nil { return nil }
                    #else
                    guard self.isAppleWatchSource(sample) else { return nil }
                    #endif
                    return LatestHRVSample(
                        timestamp: sample.startDate,
                        value: value,
                        source: sample.sourceRevision.source.name
                    )
                }
                continuation.resume(returning: samples)
            }
            healthStore.execute(query)
        }
    }

    /// Starts a HealthKit observer + anchored query for newly added RMSSD
    /// samples. Used by the iPhone to pick up measurements written by the
    /// Apple Watch without waiting for a manual refresh.
    func startHRVUpdates(
        onSample: @escaping (LatestHRVSample) -> Void,
        onError: @escaping (Error) -> Void
    ) -> HKObserverHandle? {
        guard let type = Self.hrvRMSSDType else { return nil }
        var anchor: HKQueryAnchor?
        var seen = Set<String>()
        let observer = HKObserverQuery(sampleType: type, predicate: nil) { query, completion, error in
            defer { completion() }
            if let error { onError(error); return }
            let anchored = HKAnchoredObjectQuery(type: type, predicate: nil, anchor: anchor, limit: HKObjectQueryNoLimit) { _, samples, _, newAnchor, queryError in
                if let queryError { onError(queryError); return }
                if let newAnchor { anchor = newAnchor }
                for sample in (samples as? [HKQuantitySample] ?? []).sorted(by: { $0.startDate < $1.startDate }) {
                    let key = "\(sample.startDate.timeIntervalSince1970)-\(sample.endDate.timeIntervalSince1970)"
                    guard seen.insert(key).inserted else { continue }
                    let value = sample.quantity.doubleValue(for: HKUnit.secondUnit(with: .milli))
                    guard value.isFinite, value > 0 else { continue }
                    onSample(LatestHRVSample(timestamp: sample.startDate, value: value, source: sample.sourceRevision.source.name))
                }
            }
            self.healthStore.execute(anchored)
        }
        healthStore.execute(observer)
        return HKObserverHandle(observer: observer, healthStore: healthStore)
    }

    func fetchReadings(days: Int = 30, now: Date = .now) async throws -> [HRVReading] {
        let start = Calendar.current.date(byAdding: .day, value: -days, to: now) ?? now.addingTimeInterval(-Double(days) * 86_400)
        async let rmssd = readQuantity(Self.hrvRMSSDIdentifier, unit: HKUnit.secondUnit(with: .milli), start: start, now: now, metric: .rmssd, watchOnly: true)
        async let sdnn = readQuantity(.heartRateVariabilitySDNN, unit: HKUnit.secondUnit(with: .milli), start: start, now: now, metric: .sdnn, watchOnly: true)
        async let heartRate = readQuantity(.heartRate, unit: HKUnit.count().unitDivided(by: HKUnit.minute()), start: start, now: now, metric: .heartRate, watchOnly: true)
        async let resting = readQuantity(.restingHeartRate, unit: HKUnit.count().unitDivided(by: HKUnit.minute()), start: start, now: now, metric: .restingHeartRate, watchOnly: true)
        let (rmssdValues, sdnnValues, heartRateValues, restingValues) = try await (rmssd, sdnn, heartRate, resting)

        let all = rmssdValues + sdnnValues + heartRateValues + restingValues
        let grouped = Dictionary(grouping: all) { Calendar.current.startOfDay(for: $0.date) }
        return grouped.keys.sorted(by: >).map { day in
            let values = grouped[day] ?? []
            let rmssdValue = values.filter { $0.metric == .rmssd }.map(\.value).last
            let sdnnValue = values.filter { $0.metric == .sdnn }.map(\.value).last
            let restingValue = values.filter { $0.metric == .restingHeartRate }.map(\.value).last
            let heartRateSamples = values.filter { $0.metric == .heartRate }
            let averageHeartRate = heartRateSamples.isEmpty ? nil : heartRateSamples.map(\.value).reduce(0, +) / Double(heartRateSamples.count)
            return HRVReading(
                date: day,
                source: "Apple Health / HealthKit",
                rmssd: rmssdValue,
                sdnn: sdnnValue,
                heartRate: averageHeartRate,
                restingHeartRate: restingValue,
                quality: nil,
                qualityKind: .unavailable
            )
        }
    }

    /// Reads the non-HRV fields that can be displayed on the Watch health page.
    /// Sleep is evaluated against wake-up day (the day on which the sample ends)
    /// so an overnight sleep block is reported as last night's recovery.
    func fetchWatchHealthSummary(days: Int = 14, now: Date = .now) async throws -> WatchHealthSummary {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let trendStart = calendar.date(byAdding: .day, value: -(days - 1), to: today) ?? today
        let sleepStart = calendar.date(byAdding: .day, value: -10, to: today) ?? today

        async let readingsTask = fetchReadings(days: 30, now: now)
        async let stepsTask = readDailySums(.stepCount, unit: .count(), start: trendStart, now: now)
        async let daylightTask = readDailySums(.timeInDaylight, unit: .minute(), start: trendStart, now: now)
        async let sleepTask = readSleepSummaries(start: sleepStart, now: now)
        let readings: [HRVReading]
        do { readings = try await readingsTask } catch { readings = [] }
        let stepsByDay: [Date: Double]
        do { stepsByDay = try await stepsTask } catch { stepsByDay = [:] }
        let daylightByDay: [Date: Double]
        do { daylightByDay = try await daylightTask } catch { daylightByDay = [:] }
        let sleepByWakeDay: [Date: SleepTotals]
        do { sleepByWakeDay = try await sleepTask } catch { sleepByWakeDay = [:] }

        let pressure = HRVEngine.pressureTrend(readings: readings, date: now)
        let rmssdSummary = HRVEngine.summary(readings: readings, metric: .rmssd, date: now)
        let sdnnSummary = HRVEngine.summary(readings: readings, metric: .sdnn, date: now)
        let selectedHRV = rmssdSummary.value ?? sdnnSummary.value

        let trendPoints: [Double] = stride(from: days - 1, through: 0, by: -1).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let rmssd = HRVEngine.summary(readings: readings, metric: .rmssd, date: day, calendar: calendar).value
            return rmssd ?? HRVEngine.summary(readings: readings, metric: .sdnn, date: day, calendar: calendar).value
        }

        let latestResting: Double? = readings
            .filter { $0.restingHeartRate != nil }
            .sorted { $0.date > $1.date }
            .first?
            .restingHeartRate

        let latestSleepEntry = sleepByWakeDay
            .filter { $0.key <= today && $0.value.asleepHours > 0 }
            .max(by: { $0.key < $1.key })
        let latestSleep = latestSleepEntry.map {
            LatestSleep(date: $0.key, duration: $0.value.asleepHours, deep: $0.value.deepHours, rem: $0.value.remHours)
        }
        let sleepScore = latestSleep.flatMap {
            WatchSleepScoreCalculator.score(durationHours: $0.duration, deepHours: $0.deep, remHours: $0.rem)
        }

        return WatchHealthSummary(
            generatedAt: now,
            hrvTrend: trendPoints,
            hrvBaseline: rmssdSummary.baseline ?? sdnnSummary.baseline,
            latestHRV: selectedHRV,
            pressureScore: pressure.score,
            pressureStatus: pressure.status,
            restingHeartRate: latestResting,
            sleepDurationHours: latestSleep?.duration,
            sleepScore: sleepScore,
            sleepDeepHours: latestSleep?.deep,
            sleepREHHours: latestSleep?.rem,
            sleepDate: latestSleep?.date,
            stepsToday: stepsByDay[today] ?? latestDayValue(in: stepsByDay, onOrBefore: today),
            stepsDate: stepsByDay[today] != nil ? today : latestDayDate(in: stepsByDay, onOrBefore: today),
            daylightMinutesToday: daylightByDay[today] ?? latestDayValue(in: daylightByDay, onOrBefore: today),
            daylightDate: daylightByDay[today] != nil ? today : latestDayDate(in: daylightByDay, onOrBefore: today),
            sourceLabel: "Apple Health",
            sourceType: "healthkit"
        )
    }

    /// Build local pressure-check history from the recent Apple Health RMSSD
    /// samples. This is safe to call again: the caller deduplicates by
    /// `sourceTimestamp`. Only actual HRV samples become records.
    func fetchPressureCheckHistory(days: Int = 14, now: Date = .now) async throws -> [PressureCheckRecord] {
        let samples = try await fetchRecentHRVSamples(days: days, now: now)
        return samples.reversed().map { sample in
            let classification = PressureCheckClassifier.classify(hrv: sample.value)
            return PressureCheckRecord(
                checkedAt: sample.timestamp,
                sourceTimestamp: sample.timestamp,
                hrv: sample.value,
                pressureScore: classification.score,
                pressureStatus: classification.status,
                trigger: .automatic,
                source: sample.source,
                note: "Apple Health HRV 样本（历史同步）"
            )
        }
    }

    private func latestDayValue(in values: [Date: Double], onOrBefore day: Date) -> Double? {
        values.filter { $0.key <= day && $0.value > 0 }.max(by: { $0.key < $1.key })?.value
    }

    private func latestDayDate(in values: [Date: Double], onOrBefore day: Date) -> Date? {
        values.filter { $0.key <= day && $0.value > 0 }.max(by: { $0.key < $1.key })?.key
    }

    private enum HealthMetric: CaseIterable { case rmssd, sdnn, restingHeartRate, heartRate }
    private struct DatedValue { let date: Date; let value: Double; let metric: HealthMetric; let source: String }
    private struct LatestSleep { let date: Date; let duration: Double; let deep: Double?; let rem: Double? }
    private struct SleepTotals { var asleepHours = 0.0; var deepHours: Double? = nil; var remHours: Double? = nil }
    private struct RawSleepSegment { let start: Date; let end: Date; let value: HKCategoryValueSleepAnalysis }

    private func readQuantity(
        _ identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        start: Date,
        now: Date,
        metric: HealthMetric,
        watchOnly: Bool = false
    ) async throws -> [DatedValue] {
        guard let type = HKObjectType.quantityType(forIdentifier: identifier) else { return [] }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: now, options: .strictStartDate)
        return try await withCheckedThrowingContinuation { continuation in
            var didResume = false
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]) { _, samples, error in
                guard !didResume else { return }
                didResume = true
                if let error { continuation.resume(throwing: error); return }
                let values = (samples as? [HKQuantitySample] ?? []).compactMap { (sample: HKQuantitySample) -> DatedValue? in
                    if watchOnly && !self.isAppleWatchSource(sample) { return nil }
                    return DatedValue(
                        date: sample.startDate,
                        value: sample.quantity.doubleValue(for: unit),
                        metric: metric,
                        source: sample.sourceRevision.source.name
                    )
                }
                continuation.resume(returning: values)
            }
            healthStore.execute(query)
        }
    }

    private func readDailySums(
        _ identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        start: Date,
        now: Date
    ) async throws -> [Date: Double] {
        guard let type = HKObjectType.quantityType(forIdentifier: identifier) else { return [:] }
        let calendar = Calendar.current
        let anchor = calendar.startOfDay(for: start)
        let predicate = HKQuery.predicateForSamples(withStart: start, end: now, options: .strictStartDate)
        let query = HKStatisticsCollectionQuery(
            quantityType: type,
            quantitySamplePredicate: predicate,
            options: [.cumulativeSum],
            anchorDate: anchor,
            intervalComponents: DateComponents(day: 1)
        )
        return try await withCheckedThrowingContinuation { continuation in
            var didResume = false
            query.initialResultsHandler = { _, collection, error in
                guard !didResume else { return }
                didResume = true
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                var totals: [Date: Double] = [:]
                collection?.enumerateStatistics(from: start, to: now) { statistics, _ in
                    if let sum = statistics.sumQuantity()?.doubleValue(for: unit) {
                        totals[calendar.startOfDay(for: statistics.startDate)] = max(0, sum)
                    }
                }
                continuation.resume(returning: totals)
            }
            healthStore.execute(query)
        }
    }

    private func readSleepSummaries(start: Date, now: Date) async throws -> [Date: SleepTotals] {
        guard let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else { return [:] }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: now, options: .strictStartDate)
        let sort = [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(sampleType: sleepType, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: sort) { _, samples, error in
                if let error { continuation.resume(throwing: error); return }
                let typed = samples as? [HKCategorySample] ?? []
                let segments: [RawSleepSegment] = typed.compactMap { sample in
                    guard let value = HKCategoryValueSleepAnalysis(rawValue: sample.value) else { return nil }
                    let isAsleep = value == .asleepUnspecified || value == .asleepCore || value == .asleepDeep || value == .asleepREM
                    guard isAsleep else { return nil }
                    return RawSleepSegment(start: sample.startDate, end: sample.endDate, value: value)
                }
                var byDay: [Date: SleepTotals] = [:]
                let grouped = Dictionary(grouping: segments) { Calendar.current.startOfDay(for: $0.end) }
                for (wakeDay, rawSegments) in grouped {
                    let ordered = rawSegments.sorted { $0.start < $1.start }
                    var merged: [RawSleepSegment] = []
                    for segment in ordered {
                        if let last = merged.last, segment.start < last.end {
                            let end = max(last.end, segment.end)
                            let winningValue = segment.value == .asleepDeep || segment.value == .asleepREM ? segment.value : last.value
                            merged[merged.count - 1] = RawSleepSegment(start: min(last.start, segment.start), end: end, value: winningValue)
                        } else {
                            merged.append(segment)
                        }
                    }
                    var totals = SleepTotals()
                    for segment in merged {
                        let hours = segment.end.timeIntervalSince(segment.start) / 3_600
                        guard hours > 0, hours < 24 else { continue }
                        totals.asleepHours += hours
                        if segment.value == .asleepDeep { totals.deepHours = (totals.deepHours ?? 0) + hours }
                        if segment.value == .asleepREM { totals.remHours = (totals.remHours ?? 0) + hours }
                    }
                    if totals.asleepHours >= 0.25 && totals.asleepHours <= 16 { byDay[wakeDay] = totals }
                }
                continuation.resume(returning: byDay)
            }
            healthStore.execute(query)
        }
    }

    final class HKObserverHandle {
        private let observer: HKObserverQuery
        private let healthStore: HKHealthStore
        init(observer: HKObserverQuery, healthStore: HKHealthStore) {
            self.observer = observer
            self.healthStore = healthStore
        }
        func stop() { healthStore.stop(observer) }
    }

    private func isAppleWatchSource(_ sample: HKQuantitySample) -> Bool {
        let sourceName = sample.sourceRevision.source.name
        if sourceName.range(of: "watch", options: [.caseInsensitive, .diacriticInsensitive]) != nil {
            return true
        }
        // Newer HealthKit revisions can expose the hardware model while the
        // display name is localized. Only trust model identifiers that start
        // with "Watch" (e.g. Watch7,1); do not match unrelated names.
        let model = (sample.device?.model ?? "").lowercased()
        if model.hasPrefix("watch") || model.contains("applewatch") {
            return true
        }
        return false
    }

    enum HealthKitError: LocalizedError {
        case unavailable
        case denied
        var errorDescription: String? {
            switch self {
            case .unavailable: return "当前设备没有 HealthKit"
            case .denied: return "没有获得 HealthKit 读取权限"
            }
        }
    }
}
#else
final class HealthKitService {
    final class HKObserverHandle { func stop() {} }
    func requestAuthorization() async throws {}
    func startHRVUpdates(
        onSample: @escaping (LatestHRVSample) -> Void,
        onError: @escaping (Error) -> Void
    ) -> HKObserverHandle? { nil }
    func fetchLatestHRVSample(now: Date = .now) async throws -> LatestHRVSample? { nil }
    func fetchLatestHRVSample(since: Date, now: Date = .now) async throws -> LatestHRVSample? { nil }
    func fetchLatestHeartbeatRR(since: Date, end: Date = .now) async throws -> [Double] { [] }
    func fetchWatchRMSSD(start: Date, end: Date) async throws -> [LatestHRVSample] { [] }
    func fetchRecentHRVSamples(days: Int = 14, now: Date = .now) async throws -> [LatestHRVSample] { [] }
    func fetchPressureCheckHistory(days: Int = 14, now: Date = .now) async throws -> [PressureCheckRecord] { [] }
    func fetchReadings(days: Int = 30, now: Date = .now) async throws -> [HRVReading] { [] }
    func fetchWatchHealthSummary(days: Int = 14, now: Date = .now) async throws -> WatchHealthSummary { .empty }
}
#endif
