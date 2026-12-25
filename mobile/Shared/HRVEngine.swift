import Foundation

/// Shared, dependency-free HRV calculations for iOS, watchOS and previews.
/// The implementation follows the browser prototype: remove obvious RR
/// artefacts, calculate RMSSD/SDNN/pNN50, then compare daily medians with a
/// personal baseline. It is a physiological trend signal, not a diagnosis.
public enum HRVEngine {
    public static let minimumIntervals = 30
    public static let minimumDuration: TimeInterval = 60
    public static let minimumBaselineDays = 7

    public static func analyze(rr: [Double]) -> HRVAnalysis {
        let raw = rr.filter { $0.isFinite && $0 > 0 && $0 <= 10_000 }
        let valid = cleanIntervals(raw)
        let differences = zip(valid, valid.dropFirst()).map { $1 - $0 }
        let duration = raw.reduce(0, +) / 1_000
        let cleanDuration = valid.reduce(0, +) / 1_000
        // A 30-beat burst can happen in ~20 seconds; it is useful for a rolling
        // preview, but a standalone reading must represent at least 60 seconds
        // of cleaned beat-to-beat data before it can become a pressure result.
        let usable = valid.count >= minimumIntervals
            && differences.count >= minimumIntervals - 1
            && cleanDuration >= minimumDuration
        let mean = valid.isEmpty ? nil : valid.reduce(0, +) / Double(valid.count)
        let qualityRatio = raw.isEmpty ? 0 : Double(valid.count) / Double(raw.count) * 100
        let quality = min(qualityRatio, cleanDuration < minimumDuration ? 70 : 100)

        guard usable else {
            return HRVAnalysis(
                rmssd: nil,
                sdnn: nil,
                pnn50: nil,
                meanHeartRate: mean.map { 60_000 / $0 },
                quality: quality.rounded(),
                rawCount: raw.count,
                validCount: valid.count,
                duration: duration,
                cleanDuration: cleanDuration,
                hasEnoughIntervals: false
            )
        }

        let rmssd = sqrt(differences.reduce(0) { $0 + $1 * $1 } / Double(differences.count))
        let sdnn = sampleStandardDeviation(valid)
        let pnn50 = Double(differences.filter { abs($0) > 50 }.count) / Double(differences.count) * 100
        return HRVAnalysis(
            rmssd: rmssd,
            sdnn: sdnn,
            pnn50: pnn50,
            meanHeartRate: mean.map { 60_000 / $0 },
            quality: min(quality, cleanDuration >= minimumDuration ? quality : 70).rounded(),
            rawCount: raw.count,
            validCount: valid.count,
            duration: duration,
            cleanDuration: cleanDuration,
            hasEnoughIntervals: true
        )
    }

    public static func summary(
        readings: [HRVReading],
        metric: HRVMetric,
        date: Date = .now,
        calendar: Calendar = .current
    ) -> MetricSummary {
        let target = calendar.startOfDay(for: date)
        let today = readings.filter { calendar.startOfDay(for: $0.date) == target }
        let todayValues = today.compactMap { eligibleValue($0, metric: metric) }
        let dailyValues = (1...30).compactMap { offset -> Double? in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: target) else { return nil }
            let values = readings
                .filter { calendar.startOfDay(for: $0.date) == day }
                .compactMap { eligibleValue($0, metric: metric) }
            return values.isEmpty ? nil : median(values)
        }
        let current = todayValues.isEmpty ? nil : median(todayValues)
        let baseline = dailyValues.count >= minimumBaselineDays ? median(dailyValues) : nil
        let delta: Double? = if let current, let baseline, baseline != 0 {
            (current - baseline) / baseline * 100
        } else {
            nil
        }
        return MetricSummary(
            value: current,
            baseline: baseline,
            days: dailyValues.count,
            deltaPercent: delta,
            count: todayValues.count
        )
    }

    public static func pressureTrend(
        readings: [HRVReading],
        date: Date = .now,
        calendar: Calendar = .current
    ) -> PressureTrend {
        let rmssd = summary(readings: readings, metric: .rmssd, date: date, calendar: calendar)
        let sdnn = summary(readings: readings, metric: .sdnn, date: date, calendar: calendar)
        let rhr = summary(readings: readings, metric: .restingHeartRate, date: date, calendar: calendar)
        let hrvMetric: HRVMetric = rmssd.value != nil && rmssd.baseline != nil ? .rmssd : .sdnn
        let hrv = hrvMetric == .rmssd ? rmssd : sdnn
        let hasHRV = hrv.value != nil && hrv.baseline != nil && (hrv.baseline ?? 0) > 0
        let hasRHR = rhr.value != nil && rhr.baseline != nil && (rhr.baseline ?? 0) > 0
        let availableDays = max(hrv.days, rhr.days)
        let current = [
            HRVMetric.rmssd: rmssd.value,
            HRVMetric.sdnn: sdnn.value,
            HRVMetric.restingHeartRate: rhr.value,
        ]
        let baseline = [
            HRVMetric.rmssd: rmssd.baseline,
            HRVMetric.sdnn: sdnn.baseline,
            HRVMetric.restingHeartRate: rhr.baseline,
        ]
        let deltas = [
            HRVMetric.rmssd: rmssd.deltaPercent,
            HRVMetric.sdnn: sdnn.deltaPercent,
            HRVMetric.restingHeartRate: rhr.deltaPercent,
        ]
        let rhrDelta: Double? = if hasRHR { (rhr.value ?? 0) - (rhr.baseline ?? 0) } else { nil }

        guard availableDays >= minimumBaselineDays, hasHRV || hasRHR else {
            return PressureTrend(
                status: .insufficient,
                score: nil,
                hrvMetric: hrvMetric,
                current: current,
                baseline: baseline,
                deltaPercent: deltas,
                restingHeartRateDelta: rhrDelta,
                availableDays: availableDays,
                requiredDays: minimumBaselineDays,
                reasons: [],
                confidence: "insufficient"
            )
        }

        var weightedChanges: [(value: Double, weight: Double)] = []
        if hasHRV {
            weightedChanges.append((-(hrv.deltaPercent ?? 0).clamped(to: -50...50), hasRHR ? 0.65 : 1))
        }
        if hasRHR {
            weightedChanges.append(((rhr.deltaPercent ?? 0).clamped(to: -50...50), hasHRV ? 0.35 : 1))
        }
        let totalWeight = weightedChanges.reduce(0) { $0 + $1.weight }
        let pressureChange = weightedChanges.reduce(0) { $0 + $1.value * $1.weight } / max(totalWeight, 1)
        let score = (50 + pressureChange * 1.25).clamped(to: 0...100).rounded()
        let status: PressureStatus = score < 30 ? .low : score < 65 ? .normal : .elevated

        var reasons: [String] = []
        if let delta = hrv.deltaPercent, abs(delta) >= 5 {
            reasons.append(delta < 0
                ? "\(hrvMetric.rawValue.uppercased()) 低于个人基线 \(abs(delta).roundedString)%"
                : "\(hrvMetric.rawValue.uppercased()) 高于个人基线 \(abs(delta).roundedString)%")
        }
        if let rhrDelta, abs(rhrDelta) >= 2 {
            reasons.append(rhrDelta > 0
                ? "静息心率高于个人基线 \(abs(rhrDelta).roundedString) bpm"
                : "静息心率低于个人基线 \(abs(rhrDelta).roundedString) bpm")
        }
        if reasons.isEmpty { reasons = ["HRV 和静息心率接近个人基线"] }
        return PressureTrend(
            status: status,
            score: score,
            hrvMetric: hrvMetric,
            current: current,
            baseline: baseline,
            deltaPercent: deltas,
            restingHeartRateDelta: rhrDelta,
            availableDays: availableDays,
            requiredDays: minimumBaselineDays,
            reasons: reasons,
            confidence: weightedChanges.count > 1 ? "normal" : "limited"
        )
    }

    private static func eligibleValue(_ reading: HRVReading, metric: HRVMetric) -> Double? {
        guard let value = reading.value(for: metric), value.isFinite, value > 0 else { return nil }
        if let quality = reading.quality, quality < 80 { return nil }
        return value
    }

    private static func cleanIntervals(_ raw: [Double]) -> [Double] {
        let physiological = raw.filter { $0 >= 300 && $0 <= 2_000 }
        guard physiological.count >= 3 else { return physiological }
        let center = median(physiological)
        let deviations = physiological.map { abs($0 - center) }
        let mad = median(deviations)
        let threshold = max(center * 0.25, mad * 6, 80)
        return physiological.filter { abs($0 - center) <= threshold }
    }

    private static func sampleStandardDeviation(_ values: [Double]) -> Double {
        guard values.count >= 2 else { return 0 }
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.reduce(0) { $0 + pow($1 - mean, 2) } / Double(values.count - 1)
        return sqrt(variance)
    }

    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2)
            ? (sorted[middle - 1] + sorted[middle]) / 2
            : sorted[middle]
    }
}

private extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        min(max(self, range.lowerBound), range.upperBound)
    }

    var roundedString: String {
        let rounded = rounded()
        return rounded == self ? String(Int(rounded)) : String(format: "%.1f", self)
    }
}
