# 气压日记原生 iPhone + Apple Watch App

系统显示名称统一为 **气压日记**。应用图标位于 `Assets.xcassets/AppIcon.appiconset/`，使用 HRV 波形与压力环的独立品牌图形，不使用角色素材。

这个目录包含可生成 Xcode 工程的原生 App 源码：共享 HRV 算法、HealthKit 读取、WatchConnectivity、本地实时桥接、iPhone SwiftUI 首页和 watchOS 实时测量界面。最终要安装到 Apple Watch 时使用的是这里的原生目标，浏览器 `mobile-preview` 只用于界面和桥接调试。

## 目录约定

- `Shared/HRVModels.swift`：iPhone、Watch 和 SwiftUI Preview 共用的数据模型。`CurrentVitals.hrvKind` 明确区分实时计算、HealthKit 最近记录和数据不足。
- `Shared/HRVEngine.swift`：RMSSD、SDNN、pNN50、个人基线和“生理压力趋势”。与网页端 `static/hrv.js` 使用同样的 30 个有效间期、60 秒建议时长、7 天基线门槛和 HRV/RHR 权重。
- `Shared/HealthKitService.swift`：读取心率、HRV、睡眠、步数、日照，并读取 Apple Watch 实际写入的 `HKHeartbeatSeriesSample` 逐拍时间戳。
- `iPhone/`：放置 iPhone 的 SwiftUI Dashboard、HealthKit 历史读取和 WatchConnectivity 主设备端代码。
- `Watch/`：放置 watchOS 的 SwiftUI 四页 Dashboard、Workout Session 和 WatchConnectivity 手表端代码。第一页负责实时 HRV 测量；向上轻扫或转动数码表冠进入第二页健康概览，显示 HRV 趋势、当前压力、睡眠评分、步数和日照时间；第三页是 AI 今日建议；第四页是可输入问题的 DeepSeek 对话窗口。
- `Shared/LocalLiveBridgeClient.swift`：可选的本机实时桥接客户端，把 Watch 实测 RMSSD 和 HealthKit 健康快照发送到同一 Wi‑Fi 下的本地预览服务。
- `Config/Info.plist`：旧版通用配置示例；XcodeGen 工程实际使用 `Config/iOS-Info.plist` 与 `Config/Watch-Info.plist`。
- `project.yml`、`generate_xcode_project.sh`、`build_watch_app.sh`：可复现的 XcodeGen 双端工程与本地签名构建脚本。
- `XCODE_SETUP.md`：没有 Mac 时先审查源码；拿到 Mac 后创建 Xcode target、配置 capability 和真机验证的步骤。

## AI 今日教练

首页包含“AI 今日教练”，只有用户点击生成时才会把汇总后的 HRV、睡眠、心率、活动、日照和手动心情记录发给所选 AI 提供商。iPhone 设置页支持两种运行方式：

- **DeepSeek（手机直连）**：直接在手机里输入 DeepSeek API Key。Key 使用 iOS Keychain 保存，只有 iOS target 能读取，不会进入 UserDefaults、Watch 端、网页或代码仓库；手机通过 HTTPS 直接调用 DeepSeek，默认模型 `deepseek-flash`。
- **本机气压日记服务**：填写 `http://<电脑局域网 IP>:8010`，由电脑端 `.env` 的 `DEEPSEEK_API_KEY` 或 `OPENAI_API_KEY` 调用提供商。

AI 建议和 DeepSeek 对话始终经由 iPhone 处理，再通过 WatchConnectivity 同步到 Watch；Watch 只保存最近一份建议和最近 20 条对话缓存，不保存 API Key，也不直接请求 DeepSeek。可以在 Watch 第三页点击“请求 iPhone 生成”或“让 iPhone 重新生成”；滑到第四页可直接发送 600 字以内的问题，手表只把问题与最近 8 条上下文发给 iPhone，由 iPhone 附加可选健康背景并调用已配置的 DeepSeek。第四页是通用助手，可以回答 HRV、睡眠和恢复问题，也可以回答学习、写作、生活规划和其他一般问题；问题与健康无关时不会强行引用健康快照。点输入框可使用系统键盘/听写，右上角麦克风也可直接语音转文字。iPhone 底部“AI 咨询”页和 Watch 第四页共享最近 20 条问题和回复（按消息 ID 去重合并）。iPhone 会在本地保留最后一条匿名回答；如果发送问题时手表短暂离线，恢复连接后仍会补传这条回答。也可以在 iPhone 设置页更新 Key 后回到首页重新生成。


## 当前可直接体验的前端预览

项目启动后打开 `http://127.0.0.1:8000/mobile-preview/`。这个页面提供 iPhone / Apple Watch 切换、噜噜 GIF 动图角色、压力条、HRV 趋势线、实时波形和采集状态动画；iPhone 底部新增 AI 咨询页，与 Watch 的 DeepSeek 对话共享最近 20 条问题和回复缓存；Watch 有测量、健康概览、AI 建议和 DeepSeek 对话四页。没有 Watch 真机连接时，状态徽标会明确显示“导出样本 · 非实时”，演示按钮只用于体验 UI；连接原生端并推送真实 HealthKit 数据后，才会显示“Watch 实时数据”并禁用演示按钮。`LocalLiveBridgeClient` 通过本机 `/api/watch/live` 与 `/api/watch/health` 桥接，不会把演示值写成个人健康读数。

## Xcode target 建议

创建一个 iOS App 和一个 watchOS App，并把 `Shared` 目录加入两个 target。iOS target 需要开启 HealthKit 和 WatchConnectivity capability，Watch target 需要开启 HealthKit、Workout Processing 和 WatchConnectivity。权限文案至少包括：读取心率、心率变异性、静息心率、睡眠分析、步数和日照时间，以及开始锻炼会话来获得实时心率。睡眠评分由本地根据睡眠时长与深睡/REM 比例估算，并在界面中明确标注不是 Apple 官方评分。

实时数据的产品规则：Watch 端直接显示 Workout Session 提供的实时心率；只有拿到足够的 RR/NN 间期时才计算 `hrvKind = .live`。如果系统只提供心率而没有 RR 间期，显示最近一次 HealthKit HRV 或“等待 RR 数据”，不把心率伪装成实时 HRV。

## 无 Mac 时的验证顺序

1. 在当前网页中继续验证真实 Apple Health ZIP 导入、趋势和压力状态。
2. 用 `HRVEngine` 的输入输出做跨端数据契约测试，确保浏览器和 Swift 的结果一致。
3. 拿到 Mac 后运行 `./generate_xcode_project.sh`，按 [XCODE_SETUP.md](XCODE_SETUP.md) 选择个人 Team、签名并安装两个 target。
4. 在 iPhone/Watch 真机上调试授权、Workout Session、心跳序列/HRV 样本和蓝牙/手表传感器；这些步骤不能在 Ubuntu/Windows 上完成。

原生端仍然是个人使用版本，不要求发布 App Store；但每次从 Xcode 安装到自己的设备仍需要 Apple 的开发签名。
