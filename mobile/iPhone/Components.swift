import SwiftUI

struct Eyebrow: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(.recoveryEyebrow)
            .tracking(1.2)
            .foregroundStyle(RecoveryTheme.muted)
    }
}

struct MetricTile: View {
    let label: String
    let value: String
    let unit: String
    let footnote: String
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(RecoveryTheme.muted)
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text(value)
                    .font(.recoveryMetric)
                    .foregroundStyle(RecoveryTheme.ink)
                    .contentTransition(.numericText())
                Text(unit)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(RecoveryTheme.muted)
            }
            HStack {
                Text(footnote)
                Spacer(minLength: 4)
                Circle().fill(accent).frame(width: 7, height: 7)
            }
            .font(.caption2)
            .foregroundStyle(RecoveryTheme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RecoveryTheme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(alignment: .top) {
            Rectangle().fill(accent).frame(height: 3)
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 12, topTrailingRadius: 12))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(RecoveryTheme.line, lineWidth: 1)
        }
    }
}

struct TrendChart: View {
    let points: [Double]
    let baseline: Double?
    let color: Color
    @State private var drawProgress = 0.0

    var body: some View {
        GeometryReader { proxy in
            let values = points.isEmpty ? [0] : points
            let minValue = (values.min() ?? 0) * 0.9
            let maxValue = max((values.max() ?? 1) * 1.1, minValue + 1)
            ZStack {
                VStack {
                    ForEach(0..<3, id: \.self) { _ in
                        Divider().overlay(RecoveryTheme.line)
                        Spacer()
                    }
                }
                if let baseline {
                    Path { path in
                        let y = proxy.size.height - CGFloat((baseline - minValue) / (maxValue - minValue)) * proxy.size.height
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: proxy.size.width, y: y))
                    }
                    .stroke(RecoveryTheme.muted.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
                TrendLine(points: values, minValue: minValue, maxValue: maxValue)
                    .trim(from: 0, to: drawProgress)
                    .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .onAppear {
                withAnimation(.easeOut(duration: 0.9)) { drawProgress = 1 }
            }
            .onChange(of: points) { _ in
                drawProgress = 0
                withAnimation(.easeOut(duration: 0.9)) { drawProgress = 1 }
            }
        }
        .frame(height: 180)
    }
}

private struct TrendLine: Shape {
    let points: [Double]
    let minValue: Double
    let maxValue: Double

    func path(in rect: CGRect) -> Path {
        guard !points.isEmpty else { return Path() }
        var path = Path()
        let step = points.count > 1 ? rect.width / CGFloat(points.count - 1) : rect.width
        for (index, value) in points.enumerated() {
            let x = CGFloat(index) * step
            let normalized = CGFloat((value - minValue) / max(maxValue - minValue, 1))
            let y = rect.height - normalized * rect.height
            let point = CGPoint(x: x, y: y)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}

struct PressureRing: View {
    let score: Double?
    let status: PressureStatus
    @State private var animatedScore = 0.0

    private var tint: Color {
        switch status {
        case .low: return RecoveryTheme.green
        case .normal: return RecoveryTheme.blue
        case .elevated: return RecoveryTheme.amber
        case .insufficient: return RecoveryTheme.muted
        }
    }

    var body: some View {
        ZStack {
            Circle().stroke(RecoveryTheme.line, lineWidth: 12)
            Circle()
                .trim(from: 0, to: animatedScore / 100)
                .stroke(tint, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 2) {
                Text(score.map { String(Int($0.rounded())) } ?? "—")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(RecoveryTheme.ink)
                    .contentTransition(.numericText())
                Text(status.label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(RecoveryTheme.muted)
            }
        }
        .onAppear { withAnimation(.easeOut(duration: 0.8)) { animatedScore = score ?? 0 } }
        .onChange(of: score) { newValue in
            withAnimation(.spring(response: 0.55, dampingFraction: 0.8)) { animatedScore = newValue ?? 0 }
        }
    }
}

struct SyncBadge: View {
    let text: String
    let isActive: Bool

    var body: some View {
        Label(text, systemImage: isActive ? "dot.radiowaves.left.and.right" : "checkmark.circle")
            .font(.caption.weight(.semibold))
            .foregroundStyle(isActive ? RecoveryTheme.blue : RecoveryTheme.green)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background((isActive ? RecoveryTheme.blueSoft : RecoveryTheme.green.opacity(0.10)))
            .clipShape(Capsule())
    }
}
