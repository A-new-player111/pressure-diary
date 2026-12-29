import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: RecoveryStore
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            DashboardView()
                .tabItem { Label("今天", systemImage: "waveform.path.ecg") }
                .tag(0)
            MeasurementHistoryView()
                .tabItem { Label("趋势", systemImage: "chart.xyaxis.line") }
                .tag(1)
            JournalView()
                .tabItem { Label("日志", systemImage: "book.closed") }
                .tag(2)
            AIConsultView()
                .tabItem { Label("AI 咨询", systemImage: "sparkles") }
                .tag(3)
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape") }
                .tag(4)
        }
        .preferredColorScheme(.light)
        .tint(RecoveryTheme.blue)
    }
}

struct DashboardView: View {
    @EnvironmentObject private var store: RecoveryStore
    @State private var showLiveSheet = false

    private var latest: HRVReading? { store.readings.sorted { $0.date > $1.date }.first }
    private var hrv: Double? { latest?.rmssd }
    private var baseline: Double? { store.baselineRMSSD }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    recoveryHero
                    dailySummary
                    liveWatchCard
                    aiCoachCard
                    trendCard
                    metrics
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 20)
            }
            .background(RecoveryTheme.page.ignoresSafeArea())
            .foregroundStyle(RecoveryTheme.ink)
            .navigationBarHidden(true)
            .refreshable { await store.refresh() }
            .task {
                await store.refreshIfNeeded()
                if AICoachService.shared.isConfigured {
                    await store.refreshAIStatus()
                }
            }
            .sheet(isPresented: $showLiveSheet) { LiveMeasurementView() }
        }
    }

    private var syncText: String {
        if store.isSyncing { return "同步中" }
        if store.healthFailure != nil { return "读取失败" }
        return latest == nil ? "等待数据" : "有记录"
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("RECOVERY LAB", systemImage: "chart.bar.fill").tracking(1)
                Spacer()
                Button { Task { await store.refresh() } } label: {
                    Label(syncText, systemImage: "arrow.clockwise")
                }.disabled(store.isSyncing)
            }.font(.caption.bold())
            Divider().padding(.vertical, 5)
            Text(Date.now.formatted(.dateTime.weekday(.wide).month().day()))
                .font(.caption).foregroundStyle(.secondary)
            let hour = Calendar.current.component(.hour, from: Date())
            Text(hour < 12 ? "早上好" : hour < 18 ? "下午好" : "晚上好").font(.largeTitle.bold())
            if let error = store.healthFailure {
                Text(error).font(.subheadline).foregroundStyle(RecoveryTheme.red)
            }
        }
    }

    private var recoveryHero: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("恢复参考", systemImage: "heart.fill")
                Spacer()
                if let date = latest?.date { Text(date, style: .date) }
            }.font(.caption.bold())
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.pressure.score.map { String(Int((100 - $0).rounded())) } ?? "—")
                        .font(.system(size: 62, weight: .bold, design: .rounded))
                    Text(store.pressure.score == nil ? "等待基线" : "100 − 压力分")
                        .font(.subheadline.bold()).foregroundStyle(Color(red: 1, green: 0.84, blue: 0.68))
                }
                Spacer()
                ZStack {
                    ForEach(0..<3) { index in
                        Circle().stroke(Color.indigo.opacity(0.65), lineWidth: 1).padding(CGFloat(index * 10))
                    }
                    VStack(spacing: 2) {
                        Text(hrv.map { String(format: "%.0f", $0) } ?? "—").font(.title.bold())
                        Text("HRV · ms").font(.caption2)
                    }
                }.frame(width: 112, height: 112)
            }
            Divider().overlay(Color.white.opacity(0.2))
            let points = store.readings.sorted { $0.date < $1.date }.suffix(14).compactMap { $0.rmssd }
            if points.count > 1 {
                Canvas { context, size in
                    let low = points.min() ?? 0
                    let range = max(1, (points.max() ?? 0) - low)
                    var path = Path()
                    for (i, value) in points.enumerated() {
                        let point = CGPoint(x: CGFloat(i) * size.width / CGFloat(points.count - 1),
                                            y: size.height * CGFloat(1 - (value - low) / range))
                        if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                    }
                    context.stroke(path, with: .color(Color(red: 0.76, green: 0.78, blue: 1)), lineWidth: 2.5)
                }.frame(height: 28).padding(.vertical, 4)
            }
            Text(points.count > 1 ? "最近的 RMSSD 变化" : "在 Apple Watch 上测量，查看变化趋势")
                .font(.caption).foregroundStyle(.white.opacity(0.8))
        }
        .foregroundStyle(.white).padding(20)
        .background(LinearGradient(colors: [Color(red: 0.29, green: 0.23, blue: 0.21), Color(white: 0.13), Color(red: 0.07, green: 0.07, blue: 0.11)], startPoint: .topTrailing, endPoint: .bottomLeading))
        .clipShape(RoundedRectangle(cornerRadius: 30))
        .shadow(color: .black.opacity(0.14), radius: 14, y: 8)
    }

    private var dailySummary: some View {
        let summary = store.watchState.healthSummary
        return VStack(alignment: .leading, spacing: 12) {
            Text("身体小结").font(.headline)
            HStack(spacing: 10) {
                tile("moon.fill", "昨夜睡眠", summary.sleepDurationHours.map { String(format: "%.1f h", $0) } ?? "—", RecoveryTheme.blue)
                tile("figure.walk", "今日步数", summary.stepsToday.map { $0.formatted(.number.precision(.fractionLength(0))) } ?? "—", RecoveryTheme.amber)
            }
            Label(store.pressure.reasons.first ?? "积累更多测量记录后，可查看个人趋势", systemImage: "info.circle.fill")
                .font(.subheadline).foregroundStyle(RecoveryTheme.green)
                .padding().frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.green.opacity(0.07), in: RoundedRectangle(cornerRadius: 18))
        }
    }

    private func tile(_ icon: String, _ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon).foregroundStyle(color).padding(8).background(color.opacity(0.09), in: Circle())
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title2.bold()).minimumScaleFactor(0.75).lineLimit(1)
        }.padding().frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [.white, color.opacity(0.055)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 22))
    }

    private var aiCoachCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "sparkles")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(RecoveryTheme.blue)
                    .frame(width: 38, height: 38)
                    .background(RecoveryTheme.blueSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Eyebrow(text: "AI Daily Coach")
                    Text("AI 今日教练")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(RecoveryTheme.ink)
                    Text("结合 HRV、睡眠、心率与活动，给出今天的状态解读和运动建议。")
                        .font(.caption)
                        .foregroundStyle(RecoveryTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            if let status = store.aiStatus {
                HStack(spacing: 6) {
                    Image(systemName: status.configured ? "checkmark.seal.fill" : "key.slash.fill")
                        .foregroundStyle(status.configured ? RecoveryTheme.green : RecoveryTheme.amber)
                    Text(status.configured ? "AI 教练已就绪 · \(status.providerLabel ?? status.provider) · \(status.model)" : "AI 配置尚未完成 · \(status.keyEnv ?? "API Key")")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(RecoveryTheme.muted)
                }
            }

            if let plan = store.aiPlan {
                aiPlanContent(plan)
            }

            if let error = store.aiPlanError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(RecoveryTheme.amber)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RecoveryTheme.amber.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            Button {
                Task { await store.generateTodayPlan(forceRefresh: store.aiPlan != nil) }
            } label: {
                HStack(spacing: 8) {
                    if store.aiPlanLoading {
                        ProgressView()
                            .tint(RecoveryTheme.page)
                    } else {
                        Image(systemName: store.aiPlan == nil ? "wand.and.stars" : "arrow.clockwise")
                    }
                    Text(store.aiPlanLoading ? "正在分析今天的状态…" : (store.aiPlan == nil ? "生成今日建议" : "重新生成今日建议"))
                        .font(.subheadline.weight(.bold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .foregroundStyle(RecoveryTheme.page)
                .background(RecoveryTheme.blue)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(store.aiPlanLoading)
            .accessibilityLabel(store.aiPlan == nil ? "生成 AI 今日建议" : "重新生成 AI 今日建议")
            .accessibilityHint("会把你当前汇总的 HRV、睡眠、心率和活动指标发送到你选择的 AI 服务：手机直连 DeepSeek 或本机代理")

            if !AICoachService.shared.isConfigured {
                Text(AICoachService.shared.providerMode == .deepseekDirect
                     ? "先在“设置 → AI 今日教练”填写 DeepSeek API Key；Key 会存入 iOS 钥匙串。"
                     : "先在“设置 → AI 今日教练”填写本机服务地址。")
                    .font(.caption2)
                    .foregroundStyle(RecoveryTheme.muted)
            } else {
                Text("当前通道：\(AICoachService.shared.activeProviderDescription) · \(AICoachService.shared.modelName)")
                    .font(.caption2)
                    .foregroundStyle(RecoveryTheme.muted)
            }
        }
        .recoveryCard()
    }

    @ViewBuilder
    private func aiPlanContent(_ plan: AICoachPlan) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(plan.statusLabel)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(RecoveryTheme.page)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(aiStatusTint(plan.statusLabel))
                        .clipShape(Capsule())
                    Text("置信度 \(confidenceLabel(plan.confidence))")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(RecoveryTheme.muted)
                }
                Text(plan.headline)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(RecoveryTheme.ink)
                Text(plan.statusSummary)
                    .font(.subheadline)
                    .foregroundStyle(RecoveryTheme.ink.opacity(0.82))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !plan.reasons.isEmpty {
                aiBulletGroup(title: "为什么", items: plan.reasons, symbol: "checkmark.circle.fill", tint: RecoveryTheme.green)
            }

            aiActionRow(plan.workout, badge: "推荐运动", symbol: "figure.run", tint: RecoveryTheme.blue)
            aiActionRow(plan.methods, badge: "今日方法", symbol: "leaf.fill", tint: RecoveryTheme.green)
            aiActionRow(plan.recovery, badge: "恢复安排", symbol: "bed.double.fill", tint: Color(red: 0.72, green: 0.63, blue: 1.0))

            if !plan.avoid.isEmpty {
                aiBulletGroup(title: "今天先避开", items: plan.avoid, symbol: "minus.circle.fill", tint: RecoveryTheme.amber)
            }
            if !plan.redFlags.isEmpty {
                aiBulletGroup(title: "需要留意", items: plan.redFlags, symbol: "cross.case.fill", tint: RecoveryTheme.red)
            }
            if !plan.dataGaps.isEmpty {
                aiBulletGroup(title: "数据缺口", items: plan.dataGaps, symbol: "questionmark.circle.fill", tint: RecoveryTheme.muted)
            }

            Text(plan.disclaimer)
                .font(.caption2)
                .foregroundStyle(RecoveryTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            Text("\(plan.providerLabel ?? plan.provider ?? "AI") · \(plan.model) · \(plan.dataSource) · \(plan.generatedAt)")
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundStyle(RecoveryTheme.muted.opacity(0.72))
        }
        .padding(13)
        .background(RecoveryTheme.blueSoft.opacity(0.68))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(RecoveryTheme.blue.opacity(0.18), lineWidth: 1)
        }
    }

    private func aiActionRow(_ action: AICoachAction, badge: String, symbol: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                Image(systemName: symbol)
                    .foregroundStyle(tint)
                Text(badge)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(tint)
                Spacer()
                if let minutes = action.durationMinutes, minutes > 0 {
                    Text("\(minutes) 分钟")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(RecoveryTheme.muted)
                }
            }
            Text(action.title)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(RecoveryTheme.ink)
            if !action.why.isEmpty {
                Text(action.why)
                    .font(.caption)
                    .foregroundStyle(RecoveryTheme.muted)
            }
            if !action.how.isEmpty {
                Text(action.how)
                    .font(.caption)
                    .foregroundStyle(RecoveryTheme.ink.opacity(0.82))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(11)
        .background(RecoveryTheme.panel.opacity(0.78))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func aiBulletGroup(title: String, items: [String], symbol: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(tint)
            ForEach(Array(items.prefix(5).enumerated()), id: \.offset) { _, item in
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: symbol)
                        .font(.caption2)
                        .foregroundStyle(tint)
                        .padding(.top, 2)
                    Text(item)
                        .font(.caption)
                        .foregroundStyle(RecoveryTheme.ink.opacity(0.84))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func aiStatusTint(_ status: String) -> Color {
        if status.contains("低") || status.contains("恢复良好") || status.contains("不足") { return RecoveryTheme.green }
        if status.contains("高") || status.contains("疲劳") || status.contains("预警") { return RecoveryTheme.amber }
        return RecoveryTheme.blue
    }

    private func confidenceLabel(_ confidence: String) -> String {
        switch confidence {
        case "high": return "高"
        case "medium": return "中"
        default: return "低"
        }
    }

    private var metrics: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            MetricTile(label: "HRV（RMSSD）", value: hrv.map { String(Int($0.rounded())) } ?? "—", unit: "ms", footnote: baseline.map { "基线 \(Int($0.rounded())) ms" } ?? "正在建立基线", accent: RecoveryTheme.blue)
            MetricTile(label: "静息心率", value: latest?.restingHeartRate.map { String(Int($0.rounded())) } ?? "—", unit: "bpm", footnote: "来自 HealthKit", accent: RecoveryTheme.green)
            MetricTile(label: "SDNN", value: latest?.sdnn.map { String(Int($0.rounded())) } ?? "—", unit: "ms", footnote: "原始记录", accent: RecoveryTheme.amber)
            MetricTile(label: "数据质量", value: latest?.quality.map { String(Int($0.rounded())) } ?? "—", unit: "%", footnote: latest?.quality == nil ? "未提供" : "记录检查", accent: RecoveryTheme.muted)
            MetricTile(label: "昨夜睡眠", value: store.watchState.healthSummary.sleepDurationHours.map { String(format: "%.1f", $0) } ?? "—", unit: "h", footnote: store.watchState.healthSummary.sleepScore.map { "评分 \(Int($0.rounded())) 分" } ?? "来自 HealthKit", accent: RecoveryTheme.blue)
            MetricTile(label: "今日步数", value: store.watchState.healthSummary.stepsToday.map { $0.formatted(.number.precision(.fractionLength(0))) } ?? "—", unit: "步", footnote: store.watchState.healthSummary.stepsDate.map { $0.formatted(.dateTime.month().day()) } ?? "等待 Apple Health", accent: RecoveryTheme.green)
            MetricTile(label: "晒太阳", value: store.watchState.healthSummary.daylightMinutesToday.map { String(Int($0.rounded())) } ?? "—", unit: "min", footnote: "Apple Watch 日照", accent: RecoveryTheme.amber)
        }
    }

    private var pressureCard: some View {
        HStack(spacing: 18) {
            PressureRing(score: store.pressure.score, status: store.pressure.status)
                .frame(width: 112, height: 112)
            VStack(alignment: .leading, spacing: 8) {
                Eyebrow(text: "Physiological trend")
                Text("生理压力趋势")
                    .font(.headline)
                    .foregroundStyle(RecoveryTheme.ink)
                Text(store.pressure.explanation)
                    .font(.subheadline)
                    .foregroundStyle(RecoveryTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                if let reason = store.pressure.reasons.first {
                    Label(reason, systemImage: "arrow.trend.down")
                        .font(.caption)
                        .foregroundStyle(RecoveryTheme.amber)
                }
            }
        }
        .recoveryCard()
    }

    private var trendCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Eyebrow(text: "Personal trend")
                    Text("HRV 与个人基线")
                        .font(.headline)
                }
                Spacer()
                Text("近 14 天")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(RecoveryTheme.muted)
            }
            TrendChart(points: store.trendPoints, baseline: baseline, color: RecoveryTheme.blue)
            HStack {
                Circle().fill(RecoveryTheme.blue).frame(width: 7, height: 7)
                Text("RMSSD")
                Circle().fill(RecoveryTheme.muted.opacity(0.45)).frame(width: 7, height: 7).padding(.leading, 6)
                Text("个人基线")
                Spacer()
                Text("最近 \(store.readings.count) 条")
            }
            .font(.caption2)
            .foregroundStyle(RecoveryTheme.muted)
        }
        .recoveryCard()
    }

    private var liveWatchCard: some View {
        Button { showLiveSheet = true } label: {
            HStack(spacing: 14) {
                Image(systemName: "applewatch.case.inset.filled")
                    .font(.title2)
                    .foregroundStyle(RecoveryTheme.ink)
                    .frame(width: 42, height: 42)
                    .background(RecoveryTheme.blueSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text("在 Apple Watch 上实时测量")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(RecoveryTheme.ink)
                    Text(store.watchState.statusText)
                        .font(.caption)
                        .foregroundStyle(RecoveryTheme.muted)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(RecoveryTheme.muted)
            }
            .recoveryCard()
        }
        .buttonStyle(.plain)
    }
}

struct MeasurementHistoryView: View {
    @EnvironmentObject private var store: RecoveryStore

    var body: some View {
        NavigationStack {
            List {
                Section("趋势") {
                    TrendChart(points: store.trendPoints, baseline: store.baselineRMSSD, color: RecoveryTheme.blue)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .padding(.vertical, 8)
                }
                Section("全部测量 · \(store.readings.count) 条") {
                    ForEach(store.readings.sorted { $0.date > $1.date }) { reading in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(reading.date.formatted(.dateTime.month(.abbreviated).day().hour().minute()))
                                    .font(.subheadline.weight(.semibold))
                                Text(reading.source)
                                    .font(.caption)
                                    .foregroundStyle(RecoveryTheme.muted)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 4) {
                                Text(reading.rmssd.map { "\(Int($0.rounded())) ms" } ?? "—")
                                    .font(.headline.monospacedDigit())
                                Text(reading.quality.map { "记录检查 \(Int($0.rounded()))%" } ?? "未提供")
                                    .font(.caption2)
                                    .foregroundStyle(RecoveryTheme.muted)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("测量与趋势")
            .scrollContentBackground(.hidden)
            .background(RecoveryTheme.page.ignoresSafeArea())
            .refreshable { await store.refresh() }
        }
    }
}

struct AIConsultView: View {
    @EnvironmentObject private var store: RecoveryStore
    @State private var draft = ""
    @FocusState private var isComposing: Bool

    private let prompts = ["今天适合怎么练？", "帮我规划今晚", "怎么快速放松？", "讲个冷知识"]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        if store.aiChatMessages.isEmpty {
                            emptyState
                                .padding(.horizontal, 18)
                                .padding(.top, 22)
                        } else {
                            LazyVStack(spacing: 10) {
                                ForEach(store.aiChatMessages) { message in
                                    messageBubble(message)
                                        .id(message.id)
                                }
                                if store.isSendingAIChat {
                                    HStack(spacing: 8) {
                                        ProgressView()
                                            .tint(RecoveryTheme.blue)
                                        Text("DeepSeek 正在思考…")
                                            .font(.caption)
                                            .foregroundStyle(RecoveryTheme.muted)
                                        Spacer()
                                    }
                                    .padding(.horizontal, 18)
                                    .id("phone-ai-loading")
                                }
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 14)
                        }
                    }
                    .onChange(of: store.aiChatMessages.last?.id) { _, id in
                        guard let id else { return }
                        withAnimation(.easeOut(duration: 0.22)) {
                            proxy.scrollTo(id, anchor: .bottom)
                        }
                    }
                    .onChange(of: store.isSendingAIChat) { _, sending in
                        guard sending else { return }
                        withAnimation(.easeOut(duration: 0.22)) {
                            proxy.scrollTo("phone-ai-loading", anchor: .bottom)
                        }
                    }
                }

                if !store.aiChatMessages.isEmpty && store.aiChatMessages.last?.isUser == true && !store.isSendingAIChat {
                    quickPromptRow
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                }

                if let error = store.aiChatError, !error.isEmpty {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(RecoveryTheme.amber)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(RecoveryTheme.amber.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                }

                composer
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                    .padding(.bottom, 8)
                    .background(.ultraThinMaterial)
            }
            .background(RecoveryTheme.page.ignoresSafeArea())
            .navigationTitle("AI 咨询")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                if AICoachService.shared.isConfigured {
                    await store.refreshAIStatus()
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(RecoveryTheme.blueSoft)
                    .frame(width: 72, height: 72)
                Image(systemName: "bubble.left.and.bubble.right.fill")
                    .font(.system(size: 27, weight: .bold))
                    .foregroundStyle(RecoveryTheme.blue)
            }
            VStack(spacing: 6) {
                Text("想问什么，都可以聊")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(RecoveryTheme.ink)
                Text("健康、学习、写作、生活规划，或任何你好奇的问题。")
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(RecoveryTheme.muted)
            }
            quickPromptRow
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(22)
        .background(RecoveryTheme.panel, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(RecoveryTheme.line, lineWidth: 1)
        }
    }

    private var quickPromptRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(prompts, id: \.self) { prompt in
                    Button(prompt) {
                        store.sendAIChatQuestion(prompt)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(RecoveryTheme.ink)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RecoveryTheme.blueSoft, in: Capsule())
                    .disabled(store.isSendingAIChat)
                }
            }
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("随便聊聊…", text: $draft, axis: .vertical)
                .font(.body)
                .lineLimit(1...4)
                .focused($isComposing)
                .submitLabel(.send)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(false)
                .onSubmit(submit)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(RecoveryTheme.panel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(RecoveryTheme.line, lineWidth: 1)
                }
            Button(action: submit) {
                Image(systemName: store.isSendingAIChat ? "hourglass" : "arrow.up")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(RecoveryTheme.page)
                    .frame(width: 42, height: 42)
                    .background(RecoveryTheme.blue, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(store.isSendingAIChat || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .opacity(store.isSendingAIChat || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
            .accessibilityLabel("发送问题")
        }
    }

    private func messageBubble(_ message: AICoachChatMessage) -> some View {
        HStack {
            if message.isUser { Spacer(minLength: 42) }
            Text(message.content)
                .font(.subheadline)
                .foregroundStyle(message.isUser ? RecoveryTheme.page : RecoveryTheme.ink)
                .textSelection(.enabled)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    message.isUser ? RecoveryTheme.blue : RecoveryTheme.panel,
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                )
                .overlay {
                    if !message.isUser {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(RecoveryTheme.line, lineWidth: 1)
                    }
                }
            if !message.isUser { Spacer(minLength: 42) }
        }
    }

    private func submit() {
        let question = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !store.isSendingAIChat else { return }
        store.sendAIChatQuestion(String(question.prefix(600)))
        draft = ""
        isComposing = false
    }
}

struct JournalView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView("还没有生活日志", systemImage: "book.closed", description: Text("在这里记录睡眠、训练、咖啡因和主观能量，让 HRV 有生活背景可读。"))
                .navigationTitle("生活日志")
                .foregroundStyle(RecoveryTheme.ink)
                .background(RecoveryTheme.page.ignoresSafeArea())
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var store: RecoveryStore
    @State private var liveBridgeURL = LocalLiveBridgeClient.shared.endpointURL?.absoluteString ?? ""
    @State private var localBridgeSavedAt: Date?
    @State private var aiProviderMode = AICoachService.shared.providerMode
    @State private var aiEndpointURL = AICoachService.shared.endpointURL?.absoluteString ?? ""
    @State private var aiEndpointSavedAt: Date?
    @State private var deepSeekAPIKey = ""
    @State private var deepSeekModel = AICoachService.shared.modelName
    @State private var deepSeekBaseURL = AICoachService.shared.directBaseURL?.absoluteString ?? "https://api.deepseek.com"
    @State private var hasSavedDeepSeekKey = AICoachService.shared.hasSavedAPIKey
    @State private var deepSeekSavedAt: Date?
    @State private var aiConfigurationMessage: String?
    @State private var aiConfigurationError: String?

    var body: some View {
        NavigationStack {
            List {
                Section("数据") {
                    Label("HealthKit", systemImage: "heart.text.square")
                    Button { Task { await store.refresh() } } label: {
                        Label(store.isSyncing ? "正在同步" : "同步健康数据", systemImage: "arrow.triangle.2.circlepath")
                    }.disabled(store.isSyncing)
                    if let error = store.healthFailure { Text(error).foregroundStyle(RecoveryTheme.red) }
                    Text("本应用只读取并保存在本机的健康数据。不会把 HRV 直接解释成心理压力诊断。")
                        .font(.caption)
                        .foregroundStyle(RecoveryTheme.muted)
                }
                Section("AI 今日教练") {
                    Picker("运行方式", selection: $aiProviderMode) {
                        ForEach(AICoachProviderMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.menu)
                    .onChange(of: aiProviderMode) { _, newValue in
                        AICoachService.shared.setProviderMode(newValue)
                        AICoachService.shared.clearCachedPlan()
                        store.aiPlan = nil
                        store.aiPlanError = nil
                        store.aiStatus = nil
                        aiConfigurationMessage = nil
                        aiConfigurationError = nil
                        if AICoachService.shared.isConfigured {
                            Task { await store.refreshAIStatus() }
                        }
                    }

                    if aiProviderMode == .deepseekDirect {
                        Text("在手机本机配置。API Key 只存入 iOS 钥匙串，不发送到电脑。")
                            .font(.caption2)
                            .foregroundStyle(RecoveryTheme.muted)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("DeepSeek API Key")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(RecoveryTheme.ink)
                            SecureField("粘贴 sk- 开头的 API Key", text: $deepSeekAPIKey)
                                .textFieldStyle(.roundedBorder)
                                .textContentType(.newPassword)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .onSubmit { saveDeepSeekConfiguration() }
                            if !deepSeekAPIKey.isEmpty {
                                Text("已输入 \(deepSeekAPIKey.count) 个字符，尚未保存")
                                    .font(.caption2)
                                    .foregroundStyle(RecoveryTheme.amber)
                            } else {
                                Text(hasSavedDeepSeekKey ? "Key 已保存在本机钥匙串；输入新 Key 可覆盖" : "尚未保存 Key")
                                    .font(.caption2)
                                    .foregroundStyle(hasSavedDeepSeekKey ? RecoveryTheme.green : RecoveryTheme.amber)
                            }
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("模型")
                                .font(.caption.weight(.semibold))
                            TextField("deepseek-flash", text: $deepSeekModel)
                                .textFieldStyle(.roundedBorder)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .onSubmit { saveDeepSeekConfiguration() }
                        }
                        Text("默认 deepseek-flash。也可填写 DeepSeek 兼容模型名。")
                            .font(.caption2)
                            .foregroundStyle(RecoveryTheme.muted)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("API 地址")
                                .font(.caption.weight(.semibold))
                            TextField("https://api.deepseek.com", text: $deepSeekBaseURL)
                                .textFieldStyle(.roundedBorder)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.URL)
                                .onSubmit { saveDeepSeekConfiguration() }
                        }
                        HStack {
                            Button("保存并验证") { saveDeepSeekConfiguration() }
                                .disabled(!hasSavedDeepSeekKey && deepSeekAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            Spacer()
                            Button("删除 Key", role: .destructive) { clearDeepSeekAPIKey() }
                                .disabled(!hasSavedDeepSeekKey && deepSeekAPIKey.isEmpty)
                        }
                        Text("手机将通过 HTTPS 直连 api.deepseek.com；Key 仅存本机钥匙串，不会进入代码、日志、网页或 Apple Watch。")
                            .font(.caption2)
                            .foregroundStyle(RecoveryTheme.muted)
                    } else {
                        TextField("本机 AI 服务地址", text: $aiEndpointURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .onSubmit { applyAIEndpointURL() }
                        Button("保存本机服务地址并验证") { applyAIEndpointURL() }
                        Text("示例：http://192.168.1.20:8010。电脑端请在 .env 配置 DEEPSEEK_API_KEY 或 OPENAI_API_KEY。")
                            .font(.caption2)
                            .foregroundStyle(RecoveryTheme.muted)
                    }

                    if aiProviderMode == .deepseekDirect {
                        Text(hasSavedDeepSeekKey
                             ? "Key 已安全保存在本机 iOS 钥匙串；密钥不会同步到 Watch 或网页。"
                             : "DeepSeek 未配置：填写 Key 后保存并验证。")
                            .font(.caption2)
                            .foregroundStyle(hasSavedDeepSeekKey ? RecoveryTheme.green : RecoveryTheme.amber)
                    }
                    if let status = store.aiStatus {
                        Text(status.configured
                             ? "已就绪 · \(status.providerLabel ?? status.provider) · \(status.model)"
                             : "尚未完成配置 · \(status.keyEnv.map { "需要 \($0)" } ?? "需要 API Key")")
                            .font(.caption)
                            .foregroundStyle(status.configured ? RecoveryTheme.green : RecoveryTheme.amber)
                    }
                    if let aiConfigurationMessage {
                        Text(aiConfigurationMessage)
                            .font(.caption)
                            .foregroundStyle(RecoveryTheme.green)
                    }
                    if let aiConfigurationError {
                        Text(aiConfigurationError)
                            .font(.caption)
                            .foregroundStyle(RecoveryTheme.amber)
                    }
                    if let deepSeekSavedAt {
                        Text("DeepSeek 配置已保存 · \(deepSeekSavedAt.formatted(.dateTime.hour().minute().second()))")
                            .font(.caption)
                            .foregroundStyle(RecoveryTheme.green)
                    }
                    if let aiEndpointSavedAt {
                        Text("本机服务地址已保存 · \(aiEndpointSavedAt.formatted(.dateTime.hour().minute().second()))")
                            .font(.caption)
                            .foregroundStyle(RecoveryTheme.green)
                    }
                }
                Section("Apple Watch") {
                    Toggle("允许实时测量", isOn: $store.liveEnabled)
                    Text("Watch 端通过 Workout Session 获取实时心率，并在 HealthKit 产生真实 RMSSD 样本时显示结果。仅有心率时不会伪造 HRV。")
                        .font(.caption)
                        .foregroundStyle(RecoveryTheme.muted)
                    TextField("本机实时桥接地址（可选）", text: $liveBridgeURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .onSubmit { applyLiveBridgeURL() }
                    Button("保存实时桥接地址") { applyLiveBridgeURL() }
                    Button("发送 Watch 采集开始/停止") {
                        store.toggleLiveMeasurement()
                    }
                    Text(store.watchState.isConnected ? "Watch 连接：已连接" : "Watch 连接：等待连接")
                        .font(.caption)
                        .foregroundStyle(store.watchState.isConnected ? RecoveryTheme.green : RecoveryTheme.muted)
                    if let localBridgeSavedAt {
                        Text("桥接地址已保存 · \(localBridgeSavedAt.formatted(.dateTime.hour().minute().second()))")
                            .font(.caption)
                            .foregroundStyle(RecoveryTheme.green)
                    }
                    Text("仅当你希望把 Watch 真机样本显示到同一 Wi‑Fi 下的本地网页时填写，例如 http://192.168.1.20:8000/api/watch/live。留空后只走 WatchConnectivity。")
                        .font(.caption)
                        .foregroundStyle(RecoveryTheme.muted)
                }
            }
            .navigationTitle("设置")
            .scrollContentBackground(.hidden)
            .background(RecoveryTheme.page.ignoresSafeArea())
            .onAppear {
                aiProviderMode = AICoachService.shared.providerMode
                deepSeekModel = AICoachService.shared.modelName
                deepSeekBaseURL = AICoachService.shared.directBaseURL?.absoluteString ?? "https://api.deepseek.com"
                hasSavedDeepSeekKey = AICoachService.shared.hasSavedAPIKey
                if aiProviderMode == .localServer, AICoachService.shared.endpointURL != nil {
                    Task { await store.refreshAIStatus() }
                } else if aiProviderMode == .deepseekDirect, AICoachService.shared.hasSavedAPIKey {
                    Task { await store.refreshAIStatus() }
                }
            }
        }
    }

    private func saveDeepSeekConfiguration() {
        aiConfigurationMessage = nil
        aiConfigurationError = nil
        store.aiStatus = nil
        let trimmedModel = deepSeekModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBase = deepSeekBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let modelValue = trimmedModel.isEmpty ? "deepseek-flash" : trimmedModel
        let baseValue = trimmedBase.isEmpty ? "https://api.deepseek.com" : trimmedBase
        guard modelValue.range(of: #"^[A-Za-z0-9][A-Za-z0-9_.:/-]*$"#, options: .regularExpression) != nil else {
            aiConfigurationError = "模型名称格式无效。"
            return
        }
        guard let url = URL(string: baseValue),
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              ["api.deepseek.com", "api.deepseek.com.cn"].contains(host),
              url.user == nil,
              url.password == nil else {
            aiConfigurationError = "API 地址必须是 https://api.deepseek.com 官方地址。"
            return
        }
        let candidateKey = deepSeekAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if candidateKey.utf8.count > 4096 || candidateKey.contains(where: { $0.isWhitespace || $0.isNewline }) {
            aiConfigurationError = "API Key 格式异常，请检查是否复制了完整 Key。"
            return
        }
        if !candidateKey.isEmpty && candidateKey.utf8.count < 8 {
            aiConfigurationError = "API Key 长度异常，请检查是否复制了完整 Key。"
            return
        }
        if !candidateKey.isEmpty && !candidateKey.hasPrefix("sk-") {
            aiConfigurationError = "DeepSeek API Key 应以 sk- 开头，请检查是否复制正确。"
            return
        }
        do {
            if !candidateKey.isEmpty {
                try AICoachService.shared.saveAPIKey(candidateKey)
                deepSeekAPIKey = ""
            }
            guard AICoachService.shared.hasSavedAPIKey else {
                aiConfigurationError = "请先填写 DeepSeek API Key。"
                return
            }
            hasSavedDeepSeekKey = true
            AICoachService.shared.setProviderMode(.deepseekDirect)
            AICoachService.shared.modelName = modelValue
            AICoachService.shared.directBaseURL = url
            AICoachService.shared.clearCachedPlan()
            deepSeekModel = modelValue
            deepSeekBaseURL = url.absoluteString
            deepSeekSavedAt = Date()
            store.aiPlan = nil
            store.aiPlanError = nil
            aiConfigurationMessage = "已安全保存到 iOS 钥匙串，正在验证 DeepSeek Key…"
            Task {
                do {
                    store.aiStatus = try await AICoachService.shared.testDeepSeekConnection()
                    aiConfigurationMessage = "DeepSeek Key 验证成功 · \(AICoachService.shared.modelName)"
                    aiConfigurationError = nil
                } catch {
                    store.aiStatus = nil
                    aiConfigurationMessage = nil
                    aiConfigurationError = "配置已保存，但验证失败：\((error as? LocalizedError)?.errorDescription ?? "请检查网络或 Key")"
                }
            }
        } catch {
            aiConfigurationError = (error as? LocalizedError)?.errorDescription ?? "无法保存 DeepSeek 配置。"
        }
    }

    private func clearDeepSeekAPIKey() {
        do {
            try AICoachService.shared.clearAPIKey()
            deepSeekAPIKey = ""
            hasSavedDeepSeekKey = false
            AICoachService.shared.clearAllCachedAIState()
            aiProviderMode = .deepseekDirect
            AICoachService.shared.setProviderMode(.deepseekDirect)
            aiEndpointURL = ""
            deepSeekModel = "deepseek-flash"
            deepSeekBaseURL = "https://api.deepseek.com"
            aiConfigurationMessage = nil
            aiConfigurationError = nil
            deepSeekSavedAt = nil
            store.aiStatus = nil
            store.aiPlan = nil
            store.aiPlanError = nil
            aiConfigurationMessage = "已从 iOS 钥匙串删除 DeepSeek API Key。"
            aiConfigurationError = nil
        } catch {
            aiConfigurationError = (error as? LocalizedError)?.errorDescription ?? "无法删除 API Key。"
        }
    }

    private func applyAIEndpointURL() {
        let trimmed = aiEndpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            AICoachService.shared.endpointURL = nil
            AICoachService.shared.clearCachedPlan()
            aiEndpointURL = ""
            store.aiStatus = nil
            store.aiPlan = nil
            store.aiPlanError = nil
            return
        }
        guard let url = URL(string: trimmed),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              url.host != nil,
              url.user == nil,
              url.password == nil else {
            aiConfigurationError = "本机 AI 服务地址格式无效。"
            return
        }
        AICoachService.shared.setProviderMode(.localServer)
        AICoachService.shared.endpointURL = url
        AICoachService.shared.clearCachedPlan()
        aiEndpointURL = url.absoluteString
        aiEndpointSavedAt = Date()
        aiConfigurationMessage = "本机服务地址已保存，正在验证…"
        aiConfigurationError = nil
        store.aiPlan = nil
        store.aiPlanError = nil
        Task {
            await store.refreshAIStatus()
            if store.aiStatus?.configured == true {
                aiConfigurationMessage = "本机 AI 服务已就绪 · \(store.aiStatus?.providerLabel ?? store.aiStatus?.provider ?? "AI")"
            } else {
                aiConfigurationError = "已连接本机服务，但电脑端 AI Key 尚未配置。"
            }
        }
    }

    private func applyLiveBridgeURL() {
        let trimmed = liveBridgeURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            LocalLiveBridgeClient.shared.endpointURL = nil
            liveBridgeURL = ""
            return
        }
        guard let url = URL(string: trimmed),
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return }
        LocalLiveBridgeClient.shared.endpointURL = url
        localBridgeSavedAt = Date()
        liveBridgeURL = url.absoluteString
        LocalLiveBridgeClient.shared.retryPending()
        Task {
            await store.refresh()
            let summary = store.watchState.healthSummary
            if summary.hasAnyMetric {
                LocalLiveBridgeClient.shared.sendHealthSummary(summary)
            }
        }
    }
}

struct LiveMeasurementView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: RecoveryStore

    var body: some View {
        NavigationStack {
            VStack(spacing: 28) {
                Spacer()
                ZStack {
                    Circle().stroke(RecoveryTheme.blueSoft, lineWidth: 18)
                    Circle().stroke(RecoveryTheme.blue.opacity(0.25), lineWidth: 3)
                        .scaleEffect(store.watchState.isCollecting ? 1.12 : 1)
                        .opacity(store.watchState.isCollecting ? 0 : 1)
                        .animation(.easeOut(duration: 1.3).repeatForever(autoreverses: false), value: store.watchState.isCollecting)
                    VStack(spacing: 4) {
                        Text(store.watchState.rmssd.map { "\(Int($0.rounded()))" } ?? "—")
                            .font(.system(size: 54, weight: .bold, design: .rounded))
                            .contentTransition(.numericText())
                        Text("RMSSD · ms")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(RecoveryTheme.muted)
                    }
                }
                .frame(width: 220, height: 220)
                Text(store.watchState.statusText)
                    .font(.headline)
                    .foregroundStyle(RecoveryTheme.ink)
                Text("测量时保持坐姿、手腕放松。HRV 只有在收到有效 RR 间期后才会显示。")
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(RecoveryTheme.muted)
                    .padding(.horizontal, 30)
                Button(store.watchState.isCollecting ? "暂停测量" : "开始测量") {
                    store.toggleLiveMeasurement()
                }
                .buttonStyle(.borderedProminent)
                .tint(RecoveryTheme.ink)
                Spacer()
            }
            .frame(maxWidth: .infinity)
            .background(RecoveryTheme.page.ignoresSafeArea())
            .navigationTitle("实时测量")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
        }
    }
}
