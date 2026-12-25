import SwiftUI

enum RecoveryTheme {
    static let ink = Color(red: 0.96, green: 0.99, blue: 0.98)
    static let muted = Color.white.opacity(0.56)
    static let line = Color.white.opacity(0.12)
    static let page = Color(red: 0.055, green: 0.082, blue: 0.10)
    static let panel = Color(red: 0.09, green: 0.145, blue: 0.19)
    static let blue = Color(red: 0.55, green: 0.66, blue: 1.0)
    static let blueSoft = Color(red: 0.10, green: 0.16, blue: 0.23)
    static let green = Color(red: 0.40, green: 0.90, blue: 0.78)
    static let amber = Color(red: 1.0, green: 0.60, blue: 0.48)
    static let red = Color(red: 1.0, green: 0.35, blue: 0.32)

    static let cardShadow = Color.black.opacity(0.06)
}

extension Font {
    static let recoveryEyebrow = Font.system(size: 10, weight: .bold, design: .rounded)
    static let recoveryMetric = Font.system(size: 34, weight: .bold, design: .rounded)
    static let recoveryTitle = Font.system(size: 28, weight: .bold, design: .rounded)
}

struct RecoveryCardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .background(RecoveryTheme.panel)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(RecoveryTheme.line, lineWidth: 1)
            }
            .shadow(color: RecoveryTheme.cardShadow, radius: 16, y: 8)
    }
}

extension View {
    func recoveryCard() -> some View { modifier(RecoveryCardModifier()) }
}

extension PressureStatus {
    var label: String { title }
}

extension PressureTrend {
    var explanation: String {
        switch status {
        case .low: return "今天的 HRV 和静息心率整体优于个人基线。"
        case .normal: return "当前生理负荷接近你的个人基线。"
        case .elevated: return "HRV 或静息心率偏离个人基线，适合留意恢复。"
        case .insufficient: return "还需要至少 7 个有效日期来建立个人基线。"
        }
    }
}
