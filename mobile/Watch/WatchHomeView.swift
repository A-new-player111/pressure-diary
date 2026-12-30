import Foundation
import Combine
import SwiftUI
import ImageIO
#if canImport(Speech)
import Speech
#endif
#if canImport(AVFoundation)
import AVFoundation
#endif

/// A four-page Watch experience: measurement, Apple Health summary, AI advice,
/// and a DeepSeek follow-up chat. Swipe or turn the Digital Crown to move between pages.
struct WatchHomeView: View {
    @StateObject private var controller = WatchSessionController()
    @State private var showDetails = false
    @State private var hasMeasurementAttempt = false
    @State private var page = 0.0

    private var mood: WatchPressureMood {
        WatchPressureMood(rmssd: controller.state.rmssd)
    }

    private var didAttemptMeasurement: Bool {
        hasMeasurementAttempt || controller.state.validRRCount > 0 || controller.state.collectionError != nil
    }

    private var accentColor: Color {
        if !controller.state.isCollecting && controller.state.rmssd == nil && didAttemptMeasurement {
            return .orange
        }
        return mood.color
    }

    private var currentPage: Int {
        max(0, min(3, Int(page.rounded())))
    }

    private var shouldShowAI: Bool {
        currentPage == 2
    }

    private var shouldShowChat: Bool {
        currentPage == 3
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                WatchBackdrop()
                    .ignoresSafeArea()

                WatchPagedContainer(page: $page, pageCount: 4) {
                    VStack(spacing: 0) {
                        measurementPage
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .accessibilityIdentifier("watch-measurement-page")
                            .allowsHitTesting(currentPage == 0)
                        WatchHealthPage(
                            summary: controller.state.healthSummary,
                            livePressure: livePressure,
                            isLoading: controller.state.isRefreshingHealth,
                            refresh: {
                                await controller.refreshFromWatch()
                            }
                        )
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .accessibilityIdentifier("watch-health-page")
                        .allowsHitTesting(currentPage == 1)
                        WatchAIPage(
                            plan: controller.state.aiPlan,
                            error: controller.state.aiError,
                            isGenerating: controller.state.isGeneratingAI,
                            isConnected: controller.state.isConnected,
                            requestGeneration: {
                                controller.requestAIGeneration()
                            },
                            requestSync: {
                                controller.requestAISync()
                            }
                        )
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .accessibilityIdentifier("watch-ai-page")
                        .allowsHitTesting(shouldShowAI)
                        WatchAIChatPage(
                            messages: controller.state.aiChatMessages,
                            isSending: controller.state.isSendingAIChat,
                            error: controller.state.aiChatError,
                            send: { question in
                                controller.sendAIChatQuestion(question)
                            }
                        )
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .accessibilityIdentifier("watch-ai-chat-page")
                        .allowsHitTesting(shouldShowChat)
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .digitalCrownRotation(
                    $page,
                    from: 0,
                    through: 3,
                    by: 1,
                    sensitivity: .high,
                    isContinuous: false,
                    isHapticFeedbackEnabled: true
                )
            }
        }
        .sheet(isPresented: $showDetails) {
            WatchDetailsView(
                state: controller.state,
                hasAttemptedMeasurement: didAttemptMeasurement
            )
        }
        .task { await controller.startIfNeeded() }
        .onChange(of: page) { oldPage, newPage in
            let previous = max(0, min(3, Int(oldPage.rounded())))
            let next = max(0, min(3, Int(newPage.rounded())))
            guard next != previous else { return }
            if next >= 2 {
                controller.requestAISync()
            }
        }
    }

    private var livePressure: PressureSnapshot? {
        guard let rmssd = controller.state.rmssd else { return nil }
        let pressure = WatchPressureMood(rmssd: rmssd)
        let score = max(0, min(100, ((90 - rmssd) / 80) * 100))
        return PressureSnapshot(title: pressure.title, detail: pressure.subtitle, color: pressure.color, score: score)
    }

    private var measurementPage: some View {
        VStack(spacing: 0) {
            header

            Spacer(minLength: 5)

            mascotButton

            VStack(spacing: 3) {
                Text(statusTitle)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(accentColor)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)

                Text(statusDetail)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.58))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .padding(.top, 5)
            .fixedSize(horizontal: false, vertical: true)
            .layoutPriority(1)

            Group {
                if let rmssd = controller.state.rmssd, !controller.state.isCollecting {
                    resultValue(rmssd)
                } else if controller.state.isCollecting {
                    liveSignal
                }
            }
            .offset(y: -8)

            Spacer(minLength: 5)

            footer
        }
        .padding(.horizontal, 10)
        .padding(.top, 4)
        .padding(.bottom, 4)
    }

    private var header: some View {
        HStack(alignment: .center) {
            HStack(spacing: 5) {
                Circle()
                    .fill(accentColor)
                    .frame(width: 7, height: 7)
                Text("HRV")
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.white)
            }

            Spacer()

            HStack(spacing: 4) {
                Circle()
                    .fill(controller.state.isConnected ? accentColor : Color.white.opacity(0.35))
                    .frame(width: 5, height: 5)
                Text(controller.state.isConnected ? "已连接" : "未连接")
                    .font(.system(size: 8, weight: .semibold, design: .rounded))
                    .foregroundStyle(controller.state.isConnected ? accentColor : Color.white.opacity(0.45))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .layoutPriority(2)
    }

    private var mascotButton: some View {
        Button {
            if !controller.state.isCollecting {
                hasMeasurementAttempt = true
            }
            controller.toggle()
        } label: {
            WatchMascotView(
                isCollecting: controller.state.isCollecting,
                mood: mood
            )
            .frame(width: 76, height: 76)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(controller.state.isCollecting ? "暂停测量" : "点击噜噜测量当前压力")
        .accessibilityHint(controller.state.isCollecting ? "再次点击暂停本次测量" : "点击后采集有效 RR 间期")
    }

    private var statusTitle: String {
        if isPermissionError { return "缺少健康权限" }
        if controller.state.isCollecting { return "正在感受你的节奏" }
        if controller.state.rmssd == nil {
            return didAttemptMeasurement ? "数据不足" : "快来测一下当前的状态"
        }
        return mood.title
    }

    private var statusDetail: String {
        if isPermissionError {
            return "请在 iPhone 健康 App 中允许读取心率和 HRV，然后重新打开手表 App"
        }
        if let error = controller.state.collectionError,
           error.localizedCaseInsensitiveContains("实时数据未返回") {
            return error
        }
        if controller.state.isCollecting {
            if let error = controller.state.collectionError { return error }
            return controller.state.rmssd == nil ? "保持手腕放松，正在获取 RR" : "正在更新你的 HRV"
        }
        if controller.state.rmssd == nil {
            if let error = controller.state.collectionError { return error }
            return didAttemptMeasurement
                ? "这次没有拿到足够有效 RR，请保持静止后再试"
                : "点一下角色，看看今天的压力"
        }
        return mood.subtitle
    }

    private var isPermissionError: Bool {
        guard let error = controller.state.collectionError?.lowercased() else { return false }
        return error.contains("not authorized")
            || error.contains("没有获得 healthkit")
            || error.contains("com.apple.developer.healthkit")
    }

    private func resultValue(_ rmssd: Double) -> some View {
        VStack(spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(Int(rmssd.rounded()))")
                    .font(.system(size: 29, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.white)
                    .contentTransition(.numericText())
                Text("ms")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.58))
            }

            pressureBar(value: rmssd)
        }
        .padding(.top, 0)
        .frame(maxWidth: .infinity)
        .layoutPriority(1)
    }

    private var liveSignal: some View {
        ProgressView()
            .progressViewStyle(.circular)
            .tint(.white.opacity(0.72))
            .padding(.top, 7)
    }

    private func pressureBar(value: Double) -> some View {
        GeometryReader { proxy in
            // HRV is plotted as a scale where lower RMSSD means more pressure.
            // The risky end is therefore on the left, while the marker moves
            // toward the recovery end as the value increases.
            let normalized = min(1, max(0, (value - 10) / 80))
            let markerX = proxy.size.width * CGFloat(1 - normalized)
            ZStack(alignment: .leading) {
                LinearGradient(
                    colors: [Color.red.opacity(0.95), Color.orange, Color.yellow, Color(red: 0.42, green: 0.88, blue: 0.68)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(height: 7)
                .clipShape(Capsule())

                Circle()
                    .fill(Color.white)
                    .frame(width: 16, height: 16)
                    .shadow(color: mood.color.opacity(0.65), radius: 7)
                    .position(x: min(proxy.size.width - 8, max(8, markerX)), y: proxy.size.height / 2)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 18)
        .padding(.horizontal, 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("HRV 压力位置")
        .accessibilityValue(mood.title)
    }



    private var footer: some View {
        HStack(spacing: 7) {
            Text(footerTitle)
            .font(.system(size: 9, weight: .medium, design: .rounded))
            .foregroundStyle(Color.white.opacity(0.5))

            Spacer()

            Button {
                showDetails = true
            } label: {
                Image(systemName: "info.circle.fill")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.72))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("测量详情")
        }
        .fixedSize(horizontal: false, vertical: true)
        .layoutPriority(2)
    }

    private var footerTitle: String {
        if controller.state.isCollecting { return "正在采集新样本" }
        if controller.state.collectionError?.localizedCaseInsensitiveContains("实时数据未返回") == true {
            return "已使用最近一次结果"
        }
        if controller.state.collectionError != nil { return "健康权限或运动会话异常" }
        if didAttemptMeasurement && controller.state.rmssd == nil { return "本次没有新的 HRV" }
        return "点击角色开始"
    }
}


private struct PressureSnapshot {
    let title: String
    let detail: String
    let color: Color
    let score: Double?
}

private struct WatchBackdrop: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color(red: 0.16, green: 0.17, blue: 0.19),
                Color(red: 0.08, green: 0.085, blue: 0.095),
                Color.black
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

/// Compact watchOS-compatible vertical pager. Apple's vertical `TabView`
/// style is not available on watchOS, so Digital Crown state offsets each
/// page directly while a vertical drag gesture performs the same transition.
private struct WatchPagedContainer<Content: View>: View {
    @Binding var page: Double
    let pageCount: Int
    let content: Content
    @State private var snapTask: Task<Void, Never>?

    init(page: Binding<Double>, pageCount: Int = 4, @ViewBuilder content: () -> Content) {
        self._page = page
        self.pageCount = max(1, pageCount)
        self.content = content()
    }

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                content
            }
            .frame(width: proxy.size.width, alignment: .top)
            .offset(y: -CGFloat(max(0, min(pageCount - 1, Int(page.rounded())))) * proxy.size.height)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
            .clipped()
            .animation(.spring(response: 0.34, dampingFraction: 0.86), value: page)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 18)
                    .onEnded { value in
                        let vertical = abs(value.translation.height)
                        let horizontal = abs(value.translation.width)
                        guard vertical > 34, vertical > horizontal else { return }
                        let direction = value.translation.height < 0 ? 1 : -1
                        let current = Int(page.rounded())
                        page = Double(max(0, min(pageCount - 1, current + direction)))
                    }
            )
            .onChange(of: page) { _, newValue in
                snapTask?.cancel()
                snapTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 180_000_000)
                    guard !Task.isCancelled else { return }
                    let target = max(0, min(Double(pageCount - 1), newValue.rounded()))
                    guard abs(page - target) > 0.001 else { return }
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.9)) {
                        page = target
                    }
                }
            }
            .onDisappear { snapTask?.cancel() }
        }
    }
}

private struct WatchAIPage: View {
    let plan: AICoachPlan?
    let error: String?
    let isGenerating: Bool
    let isConnected: Bool
    let requestGeneration: () -> Void
    let requestSync: () -> Void

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("AI 今日建议")
                            .font(.system(size: 16, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                        Text("由 iPhone 生成 · 手表只读")
                            .font(.system(size: 8, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.white.opacity(0.46))
                    }
                    Spacer()
                    Button(action: requestSync) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.72))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("同步最新的手机 AI 建议")
                }

                if let plan {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(plan.statusLabel)
                                .font(.system(size: 8, weight: .bold, design: .rounded))
                                .foregroundStyle(Color(red: 0.82, green: 0.94, blue: 1.0))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .background(Color(red: 0.35, green: 0.45, blue: 0.95).opacity(0.5), in: Capsule())
                            Text(plan.headline)
                                .font(.system(size: 16, weight: .heavy, design: .rounded))
                                .foregroundStyle(.white)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(plan.statusSummary)
                                .font(.system(size: 9, weight: .medium, design: .rounded))
                                .foregroundStyle(Color.white.opacity(0.72))
                                .fixedSize(horizontal: false, vertical: true)

                            WatchAIAdviceRow(
                                title: "推荐运动",
                                symbol: "figure.run",
                                action: plan.workout,
                                accent: Color(red: 0.49, green: 0.72, blue: 1.0)
                            )
                            WatchAIAdviceRow(
                                title: "执行方法",
                                symbol: "leaf.fill",
                                action: plan.methods,
                                accent: Color(red: 0.42, green: 0.88, blue: 0.68)
                            )
                            WatchAIAdviceRow(
                                title: "恢复安排",
                                symbol: "bed.double.fill",
                                action: plan.recovery,
                                accent: Color(red: 0.72, green: 0.63, blue: 1.0)
                            )

                            if !plan.avoid.isEmpty {
                                Text("今日避开")
                                    .font(.system(size: 8, weight: .bold, design: .rounded))
                                    .foregroundStyle(Color.orange)
                                Text(plan.avoid.prefix(2).joined(separator: " · "))
                                    .font(.system(size: 8, weight: .medium, design: .rounded))
                                    .foregroundStyle(Color.white.opacity(0.62))
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            Text(plan.disclaimer)
                                .font(.system(size: 7, weight: .medium, design: .rounded))
                                .foregroundStyle(Color.white.opacity(0.38))
                                .fixedSize(horizontal: false, vertical: true)
                            Text("iPhone 生成 · \(plan.model)")
                                .font(.system(size: 6.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(Color.white.opacity(0.28))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, 6)
                    }

                    Button(action: requestGeneration) {
                        HStack(spacing: 5) {
                            if isGenerating {
                                ProgressView().tint(.white).scaleEffect(0.65)
                            } else {
                                Image(systemName: "wand.and.stars")
                            }
                            Text(isGenerating ? "请查看 iPhone 确认" : "让 iPhone 重新生成")
                                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .foregroundStyle(.white)
                        .background(Color.white.opacity(0.1), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(isGenerating)
                } else if isGenerating {
                    VStack(alignment: .leading, spacing: 9) {
                        ProgressView()
                            .tint(Color(red: 0.49, green: 0.72, blue: 1.0))
                        Text("已请求 iPhone 生成建议")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                        Text("请打开或查看 iPhone 上的 AI 今日教练；Key 只在 iPhone Keychain 中，不会发送到 Watch。生成完成后会自动同步到这里。")
                            .font(.system(size: 9, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.white.opacity(0.58))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                } else {
                    VStack(alignment: .leading, spacing: 9) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 25, weight: .bold))
                            .foregroundStyle(Color(red: 0.8, green: 0.78, blue: 1.0))
                        Text("还没有 AI 建议")
                            .font(.system(size: 14, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                        Text(error ?? "请先打开 iPhone 生成今日建议，随后会自动同步到这一页。")
                            .font(.system(size: 9, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.white.opacity(0.62))
                            .fixedSize(horizontal: false, vertical: true)
                        Button(action: requestGeneration) {
                            HStack(spacing: 5) {
                                Image(systemName: "wand.and.stars")
                                Text("请求 iPhone 生成")
                                    .font(.system(size: 9, weight: .bold, design: .rounded))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .foregroundStyle(Color(red: 0.08, green: 0.1, blue: 0.18))
                            .background(Color(red: 0.8, green: 0.86, blue: 1.0), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        Text(isConnected ? "iPhone 已连接" : "等待 iPhone 连接")
                            .font(.system(size: 7, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.white.opacity(0.38))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
            .padding(.horizontal, 11)
            .padding(.top, 9)
            .padding(.bottom, 7)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .toolbar(.hidden, for: .navigationBar)
        }
    }
}

#if canImport(Speech) && canImport(AVFoundation)
/// Native speech-to-text for the Watch composer. The system dictation UI and
/// hardware keyboard can also be used by focusing the TextField. This helper
/// adds an explicit mic control for voice entry and keeps the text in the same
/// private draft field before the user presses Send.
@MainActor
private final class WatchSpeechRecognizer: NSObject, ObservableObject {
    @Published var isListening = false
    @Published var error: String?

    private var hasSpeechAuthorization: Bool {
        SFSpeechRecognizer.authorizationStatus() == .authorized
    }

    private var hasMicrophonePermission: Bool {
        #if os(watchOS)
        return AVAudioSession.sharedInstance().recordPermission == .granted
        #else
        return false
        #endif
    }

    private var audioEngine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var lastTranscript = ""
    private var onTranscript: ((String) -> Void)?
    private var startGeneration = 0

    func start(onTranscript: @escaping (String) -> Void) {
        stop()
        startGeneration += 1
        let generation = startGeneration
        self.onTranscript = onTranscript
        lastTranscript = ""
        error = nil

        if hasSpeechAuthorization {
            requestMicrophoneAndStart(generation: generation)
            return
        }
        guard SFSpeechRecognizer.authorizationStatus() == .notDetermined else {
            error = "请在系统设置中允许语音识别。"
            return
        }
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            Task { @MainActor in
                guard let self, self.startGeneration == generation else { return }
                guard status == .authorized else {
                    self.error = "请在系统设置中允许语音识别。"
                    return
                }
                self.requestMicrophoneAndStart(generation: generation)
            }
        }
    }

    func stop() {
        startGeneration += 1
        audioEngine?.stop()
        if audioEngine != nil {
            audioEngine?.inputNode.removeTap(onBus: 0)
        }
        request?.endAudio()
        task?.cancel()
        audioEngine = nil
        request = nil
        task = nil
        isListening = false
    }

    private func requestMicrophoneAndStart(generation: Int) {
        #if os(watchOS)
        if hasMicrophonePermission {
            beginRecognition(generation: generation)
            return
        }
        guard AVAudioSession.sharedInstance().recordPermission == .undetermined else {
            error = "请在系统设置中允许麦克风权限。"
            return
        }
        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] allowed in
            Task { @MainActor in
                guard let self, self.startGeneration == generation else { return }
                guard allowed else {
                    self.error = "请在系统设置中允许麦克风权限。"
                    return
                }
                self.beginRecognition(generation: generation)
            }
        }
        #else
        error = "语音输入仅在 Apple Watch 上可用。"
        #endif
    }

    private func beginRecognition(generation: Int) {
        guard startGeneration == generation else { return }
        #if os(watchOS)
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN")), recognizer.isAvailable else {
            error = "当前语音识别不可用，请稍后再试。"
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: [.duckOthers])
            try session.setActive(true, options: [.notifyOthersOnDeactivation])
            let engine = AVAudioEngine()
            let node = engine.inputNode
            var format = node.outputFormat(forBus: 0)
            if format.sampleRate <= 0 || format.channelCount == 0 {
                format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 44_100, channels: 1) ?? format
            }
            guard format.sampleRate > 0, format.channelCount > 0 else {
                throw CocoaError(.fileReadUnknown)
            }
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.requiresOnDeviceRecognition = false
            node.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak request] buffer, _ in
                request?.append(buffer)
            }
            let task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                Task { @MainActor in
                    guard let self, self.startGeneration == generation else { return }
                    if let result {
                        let transcript = result.bestTranscription.formattedString
                        self.lastTranscript = transcript
                        self.onTranscript?(transcript)
                        if result.isFinal {
                            self.stop()
                        }
                    }
                    if let error, self.isListening {
                        self.error = "没有听清，请再试一次。"
                        self.stop()
                        _ = error
                    }
                }
            }
            engine.prepare()
            try engine.start()
            self.audioEngine = engine
            self.request = request
            self.task = task
            self.isListening = true
        } catch {
            error = "无法启动语音输入，请检查麦克风权限。"
            stop()
        }
        #else
        error = "语音输入仅在 Apple Watch 上可用。"
        #endif
    }
}
#else
@MainActor
private final class WatchSpeechRecognizer: ObservableObject {
    @Published var isListening = false
    @Published var error: String?

    func start(onTranscript: @escaping (String) -> Void) {
        _ = onTranscript
        error = "当前系统不支持手表内语音识别，请使用系统键盘听写输入。"
    }

    func stop() {
        isListening = false
    }
}
#endif

private struct WatchAIChatPage: View {
    let messages: [AICoachChatMessage]
    let isSending: Bool
    let error: String?
    let send: (String) -> Void

    @State private var draft = ""
    @State private var expandedMessageIDs = Set<String>()
    @FocusState private var isComposing: Bool
    @StateObject private var speech = WatchSpeechRecognizer()

    private let prompts = ["今天适合怎么练？", "帮我规划今晚", "怎么快速放松？", "讲个冷知识"]

    private var visibleMessages: [AICoachChatMessage] {
        Array(messages.suffix(8))
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .center) {
                    Text("问问 DeepSeek")
                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                    Spacer()
                    Button(action: toggleSpeechInput) {
                        Image(systemName: speech.isListening ? "stop.circle.fill" : "mic.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(speech.isListening ? Color(red: 1.0, green: 0.69, blue: 0.50) : Color(red: 0.72, green: 0.80, blue: 1.0))
                    }
                    .buttonStyle(.plain)
                    .disabled(isSending)
                    .accessibilityLabel(speech.isListening ? "停止语音输入" : "语音输入")
                }
                .padding(.trailing, 42)
                .offset(y: -14)

                if visibleMessages.isEmpty {
                    emptyState
                }

                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach(visibleMessages) { message in
                                chatBubble(message)
                                    .id(message.id)
                            }
                            if isSending {
                                HStack(spacing: 5) {
                                    ProgressView()
                                        .tint(Color(red: 0.72, green: 0.80, blue: 1.0))
                                        .scaleEffect(0.65)
                                    Text("DeepSeek 正在思考…")
                                        .font(.system(size: 8, weight: .medium, design: .rounded))
                                        .foregroundStyle(Color.white.opacity(0.58))
                                }
                                .padding(.vertical, 3)
                                .id("ai-chat-loading")
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .onChange(of: messages.last?.id) { _, newId in
                        guard let newId else { return }
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(newId, anchor: .bottom)
                        }
                    }
                    .onChange(of: isSending) { _, sending in
                        guard sending else { return }
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo("ai-chat-loading", anchor: .bottom)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let error = [error, speech.error].compactMap({ $0 }).first(where: { !$0.isEmpty }) {
                    Text(error)
                        .font(.system(size: 8, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color(red: 1.0, green: 0.69, blue: 0.46))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.13), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }

                if !messages.contains(where: { $0.isUser }) && !isSending {
                    quickPromptRow
                }

                composer
            }
            .padding(.horizontal, 11)
            .padding(.top, 0)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .toolbar(.hidden, for: .navigationBar)
            .onDisappear { speech.stop() }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("LU")
                    .font(.system(size: 17, weight: .black, design: .rounded))
                    .foregroundStyle(Color(red: 0.08, green: 0.1, blue: 0.18))
                    .frame(width: 32, height: 32)
                    .background(Color(red: 0.8, green: 0.86, blue: 1.0), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text("想问什么，都可以聊")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text("健康、学习、写作、生活规划，或任何好奇的问题。")
                        .font(.system(size: 8, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.55))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var quickPromptRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(prompts, id: \.self) { prompt in
                    Button {
                        send(prompt)
                    } label: {
                        Text(prompt)
                            .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color(red: 0.86, green: 0.9, blue: 1.0))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.1), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(isSending)
                }
            }
        }
        .frame(height: 28)
        .fixedSize(horizontal: false, vertical: true)
        .clipped()
        .layoutPriority(2)
    }

    private var composer: some View {
        HStack(spacing: 5) {
            TextField("随便聊聊…", text: $draft)
                .font(.system(size: 9.5, weight: .medium, design: .rounded))
                .lineLimit(1)
                .focused($isComposing)
                .submitLabel(.send)
                .textInputAutocapitalization(.never)
                .onSubmit {
                    speech.stop()
                    submit()
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(height: 32)
                .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            Button(action: submit) {
                Image(systemName: isSending ? "hourglass" : "arrow.up")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(Color(red: 0.08, green: 0.1, blue: 0.18))
                    .frame(width: 28, height: 28)
                    .background(Color(red: 0.8, green: 0.86, blue: 1.0), in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(isSending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .opacity(isSending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.5 : 1)
            .accessibilityLabel("发送问题")
        }
        .frame(height: 32)
        .fixedSize(horizontal: false, vertical: true)
        .layoutPriority(3)
    }

    private func submit() {
        speech.stop()
        let question = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isSending else { return }
        send(String(question.prefix(600)))
        draft = ""
        isComposing = false
    }

    private func toggleSpeechInput() {
        speech.error = nil
        if speech.isListening {
            speech.stop()
        } else {
            isComposing = false
            speech.start { transcript in
                draft = String(transcript.prefix(600))
            }
        }
    }

    private func chatBubble(_ message: AICoachChatMessage) -> some View {
        let isLong = !message.isUser && message.content.count > 160
        let isExpanded = expandedMessageIDs.contains(message.id)
        return HStack {
            if message.isUser { Spacer(minLength: 20) }
            VStack(alignment: message.isUser ? .trailing : .leading, spacing: 2) {
                Text(message.content)
                    .font(.system(size: 8.5, weight: .medium, design: .rounded))
                    .foregroundStyle(message.isUser ? Color(red: 0.07, green: 0.09, blue: 0.16) : Color.white.opacity(0.86))
                    .fixedSize(horizontal: false, vertical: true)
                    .lineLimit(isLong && !isExpanded ? 4 : nil)
                    .truncationMode(.tail)
                if isLong {
                    Text(isExpanded ? "收起" : "展开全文")
                        .font(.system(size: 7, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(red: 0.72, green: 0.80, blue: 1.0))
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
                .background(
                    message.isUser
                    ? Color(red: 0.8, green: 0.86, blue: 1.0)
                    : Color.white.opacity(0.09),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .onTapGesture {
                    guard isLong else { return }
                    if isExpanded {
                        expandedMessageIDs.remove(message.id)
                    } else {
                        expandedMessageIDs.insert(message.id)
                    }
                }
            if !message.isUser { Spacer(minLength: 20) }
        }
        .padding(.trailing, message.isUser ? 23 : 0)
    }
}

private struct WatchAIAdviceRow: View {
    let title: String
    let symbol: String
    let action: AICoachAction
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(accent)
                Text(title)
                    .font(.system(size: 8, weight: .bold, design: .rounded))
                    .foregroundStyle(accent)
                Spacer()
                if let minutes = action.durationMinutes, minutes > 0 {
                    Text("\(minutes) 分钟")
                        .font(.system(size: 7, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.45))
                }
            }
            Text(action.title)
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            Text(action.how.isEmpty ? action.why : action.how)
                .font(.system(size: 8, weight: .medium, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.58))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(8)
        .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct WatchHealthPage: View {
    let summary: WatchHealthSummary
    let livePressure: PressureSnapshot?
    let isLoading: Bool
    let refresh: () async -> Void

    private var pressureTitle: String {
        if let livePressure, livePressure.score != nil { return livePressure.title }
        switch summary.pressureStatus {
        case .low: return "恢复良好"
        case .normal: return "压力平稳"
        case .elevated: return "压力偏高"
        case .insufficient: return "数据不足"
        }
    }

    private var pressureDetail: String {
        if let livePressure, livePressure.score != nil { return livePressure.detail }
        if let score = summary.pressureScore {
            return "趋势评分 \(Int(score.rounded())) / 100"
        }
        return summary.restingHeartRate.map { "静息心率 \(Int($0.rounded())) bpm" } ?? "等待 HealthKit 数据"
    }

    private var pressureColor: Color {
        if let livePressure, livePressure.score != nil { return livePressure.color }
        switch summary.pressureStatus {
        case .low: return Color(red: 0.42, green: 0.88, blue: 0.68)
        case .normal: return Color(red: 0.62, green: 0.72, blue: 1.0)
        case .elevated: return .orange
        case .insufficient: return Color.white.opacity(0.52)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("健康概览")
                    .font(.system(size: 16, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                Spacer()
                Button {
                    Task { await refresh() }
                } label: {
                    Image(systemName: isLoading ? "arrow.triangle.2.circlepath" : "arrow.clockwise")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.72))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("刷新健康数据")
            }

            NavigationLink {
                WatchHRVHistoryView(summary: summary)
            } label: {
                WatchHRVTrendCard(
                    points: summary.hrvTrend,
                    baseline: summary.hrvBaseline,
                    latest: summary.latestHRV,
                    showsDisclosure: true
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("HRV 趋势与压力检测历史")

            HStack(spacing: 6) {
                NavigationLink {
                    WatchPressureHistoryView(summary: summary)
                } label: {
                    WatchMetricCard(
                        title: "当前压力",
                        value: pressureTitle,
                        unit: "",
                        footnote: pressureDetail,
                        symbol: "waveform.path.ecg",
                        accent: pressureColor,
                        showsDisclosure: true
                    )
                }
                .buttonStyle(.plain)
                NavigationLink {
                    WatchSleepDetailView(summary: summary)
                } label: {
                    WatchMetricCard(
                        title: "睡眠评分",
                        value: displayValue(summary.sleepScore),
                        unit: summary.sleepScore == nil ? "" : "分",
                        footnote: sleepFootnote,
                        symbol: "bed.double.fill",
                        accent: Color(red: 0.72, green: 0.63, blue: 1.0),
                        showsDisclosure: true
                    )
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 6) {
                NavigationLink {
                    WatchDailyMovementDetailView(summary: summary)
                } label: {
                    WatchMetricCard(
                        title: "步数",
                        value: summary.stepsToday.map { $0.formatted(.number.precision(.fractionLength(0))) } ?? "—",
                        unit: summary.stepsToday == nil ? "" : "步",
                        footnote: stepsFootnote,
                        symbol: "figure.walk",
                        accent: Color(red: 0.95, green: 0.68, blue: 0.26),
                        showsDisclosure: true
                    )
                }
                .buttonStyle(.plain)
                NavigationLink {
                    WatchDaylightDetailView(summary: summary)
                } label: {
                    WatchMetricCard(
                        title: "晒太阳",
                        value: durationText(summary.daylightMinutesToday),
                        unit: summary.daylightMinutesToday == nil ? "" : "分钟",
                        footnote: daylightFootnote,
                        symbol: "sun.max.fill",
                        accent: Color(red: 1.0, green: 0.78, blue: 0.29),
                        showsDisclosure: true
                    )
                }
                .buttonStyle(.plain)
            }

            Text("睡眠评分由时长与深睡/REM 估算，并非 Apple 官方评分。")
                .font(.system(size: 6.5, weight: .medium, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.32))
                .lineLimit(1)
        }
        .padding(.horizontal, 11)
        .padding(.top, 12)
        .padding(.bottom, 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var stepsFootnote: String {
        guard let date = summary.stepsDate else { return "今日暂无" }
        return Calendar.current.isDateInToday(date) ? "今日累计" : "\(date.formatted(.dateTime.month().day())) 累计"
    }

    private var daylightFootnote: String {
        guard let date = summary.daylightDate else { return "今日暂无" }
        return Calendar.current.isDateInToday(date) ? "今日累计" : "\(date.formatted(.dateTime.month().day())) 累计"
    }

    private var sleepFootnote: String {
        guard let hours = summary.sleepDurationHours else { return "昨夜暂无" }
        return String(format: "睡 %.1f 小时", hours)
    }

    private func displayValue(_ value: Double?) -> String {
        value.map { String(Int($0.rounded())) } ?? "—"
    }

    private func durationText(_ minutes: Double?) -> String {
        guard let minutes else { return "—" }
        if minutes >= 60 {
            return String(format: "%.1f", minutes / 60)
        }
        return String(Int(minutes.rounded()))
    }
}

/// Detailed HRV view with the recent trend plus every detected pressure check.
/// Automatic checks are deduplicated from Apple Health RMSSD samples; manual
/// checks are clearly tagged as manual.
private struct WatchHRVHistoryView: View {
    let summary: WatchHealthSummary

    var body: some View {
        List {
            Section {
                if summary.hrvTrend.count >= 2 {
                    WatchHRVHistoryGraph(points: summary.hrvTrend, baseline: summary.hrvBaseline)
                        .frame(height: 100)
                        .listRowInsets(EdgeInsets(top: 4, leading: 6, bottom: 4, trailing: 6))
                }
                LabeledContent("最新 RMSSD", value: summary.latestHRV.map { "\(Int($0.rounded())) ms" } ?? "—")
                LabeledContent("个人基线", value: summary.hrvBaseline.map { "\(Int($0.rounded())) ms" } ?? "—")
                if let lastCheck = summary.lastAutoCheckAt {
                    LabeledContent("上次自动检查", value: lastCheck.formatted(.dateTime.hour().minute()))
                }
            } header: {
                Text("HRV 趋势")
            }

            Section {
                if summary.pressureChecks.isEmpty {
                    ContentUnavailableView("还没有检测历史", systemImage: "waveform.path.ecg", description: Text("每 30 分钟自动检查 Apple Health 新样本，也可以在首页手动测量。"))
                } else {
                    ForEach(summary.pressureChecks) { check in
                        WatchPressureCheckRow(check: check)
                    }
                }
            } header: {
                Text("压力检测历史")
            } footer: {
                Text("自动检查只记录 Apple Health 中实际出现的新 HRV 样本；没有新样本时不会重复生成记录。")
            }
        }
        .navigationTitle("HRV 历史")
    }
}

private struct WatchHRVHistoryGraph: View {
    let points: [Double]
    let baseline: Double?

    var body: some View {
        GeometryReader { proxy in
            let values = points
            let all = baseline.map { values + [$0] } ?? values
            let minValue = max(0, (all.min() ?? 0) - 4)
            let maxValue = max((all.max() ?? 1) + 4, minValue + 1)
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(0.055))
                if let baseline {
                    let y = proxy.size.height - CGFloat((baseline - minValue) / (maxValue - minValue)) * proxy.size.height
                    Path { path in
                        path.move(to: CGPoint(x: 8, y: y))
                        path.addLine(to: CGPoint(x: proxy.size.width - 8, y: y))
                    }
                    .stroke(Color.white.opacity(0.22), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
                WatchTrendLine(points: values, minValue: minValue, maxValue: maxValue)
                    .stroke(Color(red: 0.49, green: 0.72, blue: 1.0), style: StrokeStyle(lineWidth: 2.3, lineCap: .round, lineJoin: .round))
                    .padding(8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("最近 HRV 趋势图")
        .accessibilityValue("最新 \(points.last.map { String(Int($0.rounded())) } ?? "无") 毫秒")
    }
}

private struct WatchPressureHistoryView: View {
    let summary: WatchHealthSummary

    var body: some View {
        List {
            Section {
                LabeledContent("当前压力", value: summary.pressureStatus.title)
                LabeledContent("趋势评分", value: summary.pressureScore.map { "\(Int($0.rounded())) / 100" } ?? "—")
                LabeledContent("最新 HRV", value: summary.latestHRV.map { "\(Int($0.rounded())) ms" } ?? "—")
                if let lastCheck = summary.lastAutoCheckAt {
                    LabeledContent("上次自动检查", value: lastCheck.formatted(.dateTime.hour().minute()))
                }
            } header: {
                Text("当前状态")
            }
            Section {
                if summary.pressureChecks.isEmpty {
                    Text("还没有压力检测记录")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(summary.pressureChecks) { check in
                        WatchPressureCheckRow(check: check)
                    }
                }
            } header: {
                Text("全部检测历史")
            }
        }
        .navigationTitle("压力历史")
    }
}

private struct WatchPressureCheckRow: View {
    let check: PressureCheckRecord

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(checkColor)
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(check.pressureTitle)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                Text("\(check.trigger.title) · \(check.source)")
                    .font(.system(size: 8, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(check.sourceTimestamp.formatted(.dateTime.month().day().hour().minute()))
                    .font(.system(size: 8, weight: .medium, design: .rounded))
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 4)
            Text("\(check.hrv, specifier: "%.1f") ms")
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
        }
        .padding(.vertical, 2)
    }

    private var checkColor: Color {
        switch check.hrv {
        case ..<20: return .red
        case 20..<40: return .orange
        case 40..<60: return .yellow
        default: return Color(red: 0.38, green: 0.9, blue: 0.66)
        }
    }
}

private struct WatchSleepDetailView: View {
    let summary: WatchHealthSummary

    var body: some View {
        List {
            Section {
                LabeledContent("睡眠评分", value: summary.sleepScore.map { "\(Int($0.rounded())) 分" } ?? "—")
                LabeledContent("总睡眠", value: summary.sleepDurationHours.map { String(format: "%.1f 小时", $0) } ?? "—")
                LabeledContent("深睡", value: summary.sleepDeepHours.map { String(format: "%.0f 分钟", $0 * 60) } ?? "—")
                LabeledContent("REM", value: summary.sleepREHHours.map { String(format: "%.0f 分钟", $0 * 60) } ?? "—")
                if let date = summary.sleepDate {
                    LabeledContent("睡眠日期", value: date.formatted(.dateTime.month().day()))
                }
            } header: {
                Text("昨夜睡眠")
            } footer: {
                Text("评分来自本地公式：睡眠时长 76% + 深睡比例 14% + REM 比例 14%，并非 Apple 官方评分。")
            }
        }
        .navigationTitle("睡眠详情")
    }
}

private struct WatchDailyMovementDetailView: View {
    let summary: WatchHealthSummary

    var body: some View {
        List {
            Section {
                LabeledContent("今日步数", value: summary.stepsToday.map { $0.formatted(.number.precision(.fractionLength(0))) } ?? "—")
                LabeledContent("数据来源", value: "Apple Health")
                if let date = summary.stepsDate {
                    LabeledContent("记录日期", value: date.formatted(.dateTime.month().day()))
                }
            } header: {
                Text("活动")
            } footer: {
                Text("步数来自 HealthKit 的 Step Count 汇总，只在 Apple Health 有数据时显示。")
            }
        }
        .navigationTitle("步数详情")
    }
}

private struct WatchDaylightDetailView: View {
    let summary: WatchHealthSummary

    var body: some View {
        List {
            Section {
                LabeledContent("今日日照", value: summary.daylightMinutesToday.map { "\(Int($0.rounded())) 分钟" } ?? "—")
                LabeledContent("数据来源", value: "Apple Health Time in Daylight")
                if let date = summary.daylightDate {
                    LabeledContent("记录日期", value: date.formatted(.dateTime.month().day()))
                }
            } header: {
                Text("自然光")
            } footer: {
                Text("日照时间来自 Apple Watch 的环境光传感器统计，显示 Apple Health 提供的实际累计时间。")
            }
        }
        .navigationTitle("晒太阳详情")
    }
}

private struct WatchHRVTrendCard: View {
    let points: [Double]
    let baseline: Double?
    let latest: Double?
    var showsDisclosure: Bool = false

    private var lineColor: Color { Color(red: 0.49, green: 0.72, blue: 1.0) }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text("HRV 趋势")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.64))
                Spacer()
                Text(latest.map { "\(Int($0.rounded())) ms" } ?? "—")
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .layoutPriority(1)
                if showsDisclosure {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.38))
                }
            }

            GeometryReader { proxy in
                let values = points
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.white.opacity(0.045))
                    if values.count >= 2 {
                        let minValue = (values.min() ?? 0) * 0.9
                        let maxValue = max((values.max() ?? 1) * 1.1, minValue + 1)
                        if let baseline {
                            Path { path in
                                let y = proxy.size.height - CGFloat((baseline - minValue) / (maxValue - minValue)) * proxy.size.height
                                path.move(to: CGPoint(x: 0, y: y))
                                path.addLine(to: CGPoint(x: proxy.size.width, y: y))
                            }
                            .stroke(Color.white.opacity(0.20), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        }
                        WatchTrendLine(points: values, minValue: minValue, maxValue: maxValue)
                            .stroke(lineColor, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                            .shadow(color: lineColor.opacity(0.45), radius: 3)
                        Circle()
                            .fill(lineColor)
                            .frame(width: 6, height: 6)
                            .position(x: proxy.size.width - 3, y: endpointY(in: proxy.size, values: values, minValue: minValue, maxValue: maxValue))
                    } else {
                        Text("等待 Apple Health HRV 数据")
                            .font(.system(size: 8, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.white.opacity(0.32))
                    }
                }
            }
            .frame(height: 63)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private func endpointY(in size: CGSize, values: [Double], minValue: Double, maxValue: Double) -> CGFloat {
        let last = values.last ?? minValue
        let normalized = min(1, max(0, (last - minValue) / max(maxValue - minValue, 1)))
        return size.height - CGFloat(normalized) * size.height
    }
}

private struct WatchTrendLine: Shape {
    let points: [Double]
    let minValue: Double
    let maxValue: Double

    func path(in rect: CGRect) -> Path {
        guard points.count >= 2 else { return Path() }
        var path = Path()
        let step = rect.width / CGFloat(points.count - 1)
        for (index, value) in points.enumerated() {
            let normalized = min(1, max(0, (value - minValue) / max(maxValue - minValue, 1)))
            let point = CGPoint(x: CGFloat(index) * step, y: rect.height - CGFloat(normalized) * rect.height)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}

private struct WatchMetricCard: View {
    let title: String
    let value: String
    let unit: String
    let footnote: String
    let symbol: String
    let accent: Color
    var showsDisclosure: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(accent)
                Text(title)
                    .font(.system(size: 7.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.55))
                Spacer(minLength: 0)
                if showsDisclosure {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 6, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.28))
                }
            }
            HStack(alignment: .lastTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 19, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                Text(unit)
                    .font(.system(size: 7, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.45))
            }
            Text(footnote)
                .font(.system(size: 7, weight: .medium, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.42))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.white.opacity(0.055))
                .overlay {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(accent.opacity(0.18), lineWidth: 1)
                }
        )
    }
}

private struct WatchPressureMood {
    let title: String
    let subtitle: String
    let color: Color
    let hasResult: Bool

    init(rmssd: Double?) {
        guard let rmssd else {
            title = "准备好了吗"
            subtitle = "还没有测量结果"
            color = Color(red: 0.90, green: 0.79, blue: 0.51)
            hasResult = false
            return
        }

        hasResult = true

        switch rmssd {
        case ..<20:
            title = "压力爆了"
            subtitle = "先停下来，给自己一点恢复空间"
            color = Color(red: 1.0, green: 0.37, blue: 0.46)
        case 20..<40:
            title = "注意压力"
            subtitle = "身体可能有点紧绷，试试放慢呼吸"
            color = Color.orange
        case 40..<60:
            title = "一丝丝压力"
            subtitle = "状态还不错，留意今天的节奏"
            color = Color.yellow
        default:
            title = "毫无压力"
            subtitle = "节奏很稳，继续保持这一刻"
            color = Color(red: 0.38, green: 0.9, blue: 0.66)
        }
    }
}

private enum WatchMascotState {
    case idle
    case measuring
    case high
    case notice
    case mild
    case calm
    var assetGroup: String {
        switch self {
        case .idle: return "idle"
        case .measuring: return "measuring"
        case .high: return "high"
        case .notice: return "notice"
        case .mild: return "mild"
        case .calm: return "calm"
        }
    }
}

/// Image pools are deliberately disjoint. Every state has two local frames,
/// and a missing frame falls back only within that same state pool.
private enum WatchMascotAssetCatalog {
    static let idle = ["lulu-idle-a", "lulu-idle-b"]
    static let measuring = ["lulu-measuring-a", "lulu-measuring-b"]
    static let high = ["lulu-high-1", "lulu-high-2", "lulu-high-3", "lulu-high-4"]
    static let notice = ["lulu-notice-1", "lulu-notice-2", "lulu-notice-3", "lulu-notice-4"]
    static let mild = ["lulu-mild-a", "lulu-mild-b"]
    static let calm = ["lulu-calm-a", "lulu-calm-b"]

    static func pool(for state: WatchMascotState) -> [String] {
        switch state {
        case .idle: return idle
        case .measuring: return measuring
        case .high: return high
        case .notice: return notice
        case .mild: return mild
        case .calm: return calm
        }
    }
}

/// The mascot view uses the local Lulu animation resource when present and
/// keeps a lightweight SwiftUI fallback for previews without bundled media.
private struct WatchMascotView: View {
    let isCollecting: Bool
    let mood: WatchPressureMood
    @State private var mascotIndex = 0
    @State private var mascotFrame: CGImage?
    @State private var isFloating = false

    var body: some View {
        Group {
            if let mascotFrame {
                Image(decorative: mascotFrame, scale: 2)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 88, height: 88)
                    .shadow(color: mood.color.opacity(isCollecting ? 0.62 : 0.24), radius: isCollecting ? 14 : 7)
            } else {
                fallbackMascot.scaleEffect(0.62)
            }
        }
        .frame(width: 88, height: 88)
        .offset(y: mascotAssetIsStatic ? 0 : (isFloating ? -1.5 : 1.5))
        .scaleEffect(mascotAssetIsStatic ? 1 : (isFloating ? 1.012 : 0.996))
        .rotationEffect(.degrees(mascotAssetIsStatic ? 0 : (isFloating ? 0.6 : -0.6)))
        .animation(mascotAssetIsStatic ? nil : .easeInOut(duration: 1.8).repeatForever(autoreverses: true), value: isFloating)
        .task(id: mascotAssetName) { mascotFrame = loadMascotFrame() }
        .onAppear { isFloating = true }
        .onChange(of: isCollecting) { _ in rotateMascot() }
        .onChange(of: mood.title) { _ in rotateMascot() }
    }

    /// Measurement uses its own pool and never shares a result-state image.
    private var mascotAssetPool: [String] {
        WatchMascotAssetCatalog.pool(for: mascotState)
    }

    private var mascotState: WatchMascotState {
        if isCollecting { return .measuring }
        guard mood.hasResult else { return .idle }

        switch mood.title {
        case "压力爆了": return .high
        case "注意压力": return .notice
        case "一丝丝压力": return .mild
        default: return .calm
        }
    }

    private var mascotAssetName: String {
        let selected = mascotAssetPool[mascotIndex % mascotAssetPool.count]
        if ["high", "notice"].contains(mascotState.assetGroup), resourceExists(selected, ext: "jpeg") {
            return selected
        }
        if ["high", "notice"].contains(mascotState.assetGroup), resourceExists(selected, ext: "jpg") {
            return selected
        }
        if resourceExists(selected, ext: "gif") { return selected }
        if resourceExists(selected, ext: "jpeg") { return selected }
        if resourceExists(selected, ext: "jpg") { return selected }
        return mascotAssetPool.first(where: { resourceExists($0) }) ?? selected
    }

    private func resourceExists(_ name: String) -> Bool {
        resourceExists(name, ext: "gif") || resourceExists(name, ext: "jpeg") || resourceExists(name, ext: "jpg")
    }

    private func rotateMascot() {
        mascotIndex += 1
    }

    // Loose GIF/JPEG resources may exist even when named image lookup fails.
    private func loadMascotFrame() -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 176
        ]
        for ext in ["jpeg", "jpg", "gif"] {
            guard let url = Bundle.main.url(forResource: mascotAssetName, withExtension: ext),
                  let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let frame = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            else { continue }
            return frame
        }
        return nil
    }

    /// High stress uses several static frames and minimal motion; lower-stress
    /// states use the animated GIF pool. This keeps the emotional cue legible.
    private func resourceExists(_ name: String, ext: String) -> Bool {
        Bundle.main.path(forResource: name, ofType: ext) != nil
    }

    private var mascotAssetIsStatic: Bool {
        ["high", "notice"].contains(mascotState.assetGroup)
    }

    private var fallbackMascot: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color.white.opacity(0.07))
                .frame(width: 88, height: 88)

            Capsule()
                .fill(Color(red: 0.96, green: 0.65, blue: 0.12))
                .frame(width: 22, height: 52)
                .rotationEffect(.degrees(-28))
                .offset(x: -48, y: -32)
            Capsule()
                .fill(Color(red: 0.96, green: 0.65, blue: 0.12))
                .frame(width: 22, height: 52)
                .rotationEffect(.degrees(28))
                .offset(x: 48, y: -32)

            RoundedRectangle(cornerRadius: 34, style: .continuous)
                .fill(Color(red: 1.0, green: 0.78, blue: 0.20))
                .frame(width: 91, height: 91)
                .shadow(color: mood.color.opacity(isCollecting ? 0.72 : 0.32), radius: isCollecting ? 16 : 8)

            Circle()
                .fill(Color(red: 1.0, green: 0.86, blue: 0.38))
                .frame(width: 68, height: 46)
                .offset(y: 22)

            HStack(spacing: 22) {
                mascotEye
                mascotEye
            }
            .offset(y: -7)

            HStack(spacing: 28) {
                Circle().fill(Color.pink.opacity(0.5)).frame(width: 13, height: 7)
                Circle().fill(Color.pink.opacity(0.5)).frame(width: 13, height: 7)
            }
            .offset(y: 11)

            Capsule()
                .fill(Color(red: 0.18, green: 0.35, blue: 0.25))
                .frame(width: 17, height: 8)
                .offset(y: 13)

            Circle()
                .fill(Color(red: 0.98, green: 0.78, blue: 0.31))
                .frame(width: 10, height: 10)
                .offset(x: -22, y: -48)
            Circle()
                .fill(Color(red: 0.98, green: 0.78, blue: 0.31))
                .frame(width: 10, height: 10)
                .offset(x: 22, y: -48)
        }
    }

    private var mascotEye: some View {
        Circle()
            .fill(Color(red: 0.08, green: 0.18, blue: 0.12))
            .frame(width: 10, height: 13)
            .overlay(alignment: .topLeading) {
                Circle().fill(Color.white).frame(width: 3, height: 3).offset(x: 2, y: 2)
            }
    }
}

struct PulseWaveView: View {
    let samples: [Double]
    let isActive: Bool
    @State private var phase = 0.0

    var body: some View {
        GeometryReader { proxy in
            Canvas { context, size in
                var path = Path()
                let values = samples.isEmpty ? [0.5, 0.5] : samples
                let step = size.width / CGFloat(max(values.count - 1, 1))
                for index in values.indices {
                    let x = CGFloat(index) * step
                    let y = size.height * (0.5 - CGFloat(values[index] - 0.5) * 0.8)
                    if index == values.startIndex { path.move(to: CGPoint(x: x, y: y)) }
                    else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
                context.stroke(path, with: .color(WatchRecoveryTheme.blue.opacity(0.9)), lineWidth: 2)
            }
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(WatchRecoveryTheme.blue.opacity(isActive ? 0.16 : 0))
                    .frame(width: 25)
                    .offset(x: CGFloat((phase.truncatingRemainder(dividingBy: 1)) * proxy.size.width - 25))
            }
            .clipped()
            .onAppear {
                guard isActive else { return }
                withAnimation(.linear(duration: 1.8).repeatForever(autoreverses: false)) { phase = 1 }
            }
        }
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct WatchDetailsView: View {
    let state: WatchStateViewModel
    let hasAttemptedMeasurement: Bool

    init(state: WatchStateViewModel, hasAttemptedMeasurement: Bool = false) {
        self.state = state
        self.hasAttemptedMeasurement = hasAttemptedMeasurement
    }

    var body: some View {
        List {
            LabeledContent("版本", value: appVersion)
            LabeledContent("心率", value: state.heartRate.map { "\(Int($0.rounded())) bpm" } ?? "—")
            LabeledContent("RMSSD", value: state.rmssd.map { "\(Int($0.rounded())) ms" } ?? "等待 RR")
            LabeledContent("压力", value: pressureLabel)
            LabeledContent("有效 RR", value: "\(state.validRRCount) 条")
            LabeledContent("采集", value: state.isCollecting ? "进行中" : "已暂停")
            Text("压力文案按 RMSSD 的毫秒值分档，用于观察自己的生理趋势。它不是心理或医疗诊断。实时 HRV 仅在手表提供有效 RR 间期时计算。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .navigationTitle("测量详情")
    }

    private var pressureLabel: String {
        if state.rmssd == nil && (hasAttemptedMeasurement || state.validRRCount > 0) {
            return "数据不足"
        }
        if state.rmssd == nil { return "未开始" }
        return WatchPressureMood(rmssd: state.rmssd).title
    }

    private var appVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
        return "\(version) (\(build))"
    }
}
