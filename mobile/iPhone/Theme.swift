import SwiftUI

enum RecoveryTheme {
    static let ink = Color(white: 0.13)
    static let muted = Color(white: 0.38)
    static let line = Color.black.opacity(0.07)
    static let page = Color(red: 0.975, green: 0.968, blue: 0.956)
    static let panel = Color.white
    static let blue = Color(red: 0.33, green: 0.33, blue: 0.73)
    static let blueSoft = blue.opacity(0.09)
    static let green = Color(red: 0.09, green: 0.44, blue: 0.33)
    static let amber = Color(red: 0.64, green: 0.33, blue: 0.07)
    static let red = Color(red: 0.75, green: 0.17, blue: 0.21)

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
