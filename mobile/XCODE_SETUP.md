# 在 Mac 上构建并安装到自己的 Apple Watch

项目现在带有可复现的 XcodeGen 配置。推荐完整链路是 **iPhone App + 配套 Watch App**：Watch 做实时采集，iPhone 负责汇总和趋势，数据通过 WatchConnectivity 点对点同步；可选的本机 HTTP 桥接只用于把真机样本送到同一 Wi-Fi 下的网页预览。

当前环境是 Ubuntu，没有 Xcode/Swift 编译器，所以本机只完成了配置、权限清单和脚本的静态校验。真机编译和签名必须在 Mac 上完成。

## 准备

1. 使用 macOS，安装 Xcode 26 或更新版本，支持 iOS 26 / watchOS 26 SDK（当前用户设备是 watchOS 27.0.1）。
2. 安装 [XcodeGen](https://github.com/yonaskolb/XcodeGen)：`brew install xcodegen`。
3. 用 Apple ID 登录 Xcode。个人 Apple ID 即可做本地自己设备安装，不需要上架 App Store，也不要求付费开发者账号。
4. 把 iPhone 与 Apple Watch 配对，并让两者登录同一个 Apple ID。
5. 允许 iPhone 通过 USB 或同一 Wi-Fi 连接，打开 Xcode 的 Developer Mode。

## 生成工程

在项目根目录执行：

```bash
cd mobile
./generate_xcode_project.sh
open RecoveryLab.xcodeproj
```

会生成 `RecoveryLab.xcodeproj`，里面有两个 target（系统显示名均为“气压日记”）：

- `RecoveryLab`：iPhone App，部署目标 iOS 26。
- `RecoveryLab Watch App`：Watch 配套 App，部署目标 watchOS 26，并嵌入 iPhone App。工程使用 `recoverActiveWorkoutSession()` 接回崩溃/重启前的活动运动会话，因此最低系统设为 watchOS 26。

工程会加入：

- `mobile/Shared/`：HRV 模型、算法、HealthKit、WatchConnectivity、本机实时桥接客户端与 AI 今日教练客户端。
- `mobile/iPhone/`：iPhone SwiftUI 页面。
- `mobile/Watch/`：Watch SwiftUI 页面、Workout Session、HealthKit 实时 HRV 监听和噜噜资源。
- `mobile/Config/`：HealthKit、Workout、本地网络权限和 Watch 后台模式。
- `mobile/Assets.xcassets/`：iPhone 应用图标；Watch 图标在 `mobile/Watch/Resources/Assets.xcassets/`。图标是独立的 HRV 波形与压力环品牌图形，不使用噜噜角色。

## 设置签名

1. 在 Xcode 左侧选择工程 `RecoveryLab`。
2. 分别选择 `RecoveryLab` 和 `RecoveryLab Watch App` 两个 target。
3. 在 **Signing & Capabilities** 中勾选 **Automatically manage signing**，选择你的 Team。
4. 如果 Xcode 提示默认 Bundle ID 已被占用，把两个 Bundle ID 改为你自己唯一的名称，保持共享前缀一致；例如：
   - iPhone：`com.yourname.recoverylab`
   - Watch：`com.yourname.recoverylab.watchkitapp`
   - 同时把 `mobile/Config/Watch-Info.plist` 的 `WKCompanionAppBundleIdentifier` 改为新的 iPhone Bundle ID。
5. 确认 Capabilities 包含：
   - **HealthKit**：iPhone 与 Watch。
   - **Background Modes**：Watch 勾选 **Workout processing**。
   - **WatchConnectivity** 由 Watch companion 配置自动启用；若 Xcode 未显示该能力，保持两个 target 是配套关系即可。
   - **App Groups**：`group.com.mini.pressurediary` 已写入两个 entitlements，用于把 iPhone 设置里的本机桥接地址共享给 Watch；如果 Xcode 提示权限冲突，在 Signing & Capabilities 中分别添加同名 App Group。
   - **Local Network**：只有在启用本机网页桥接且使用局域网 IP 时才需要允许本地网络；默认的 WatchConnectivity 同步不依赖它。
6. 如果使用命令行构建，先导出 Team ID：

```bash
DEVELOPMENT_TEAM=XXXXXXXXXX ./build_watch_app.sh
```

`XXXXXXXXXX` 可在 Apple 开发者账号页面或 Xcode Signing & Capabilities 中看到。

## 真机安装

1. 选中 `RecoveryLab` scheme 和你的 iPhone。
2. 点击 Run，先安装并打开 iPhone App。
3. 在 Xcode 的 Devices and Simulators 中选择你的 Apple Watch，安装 `RecoveryLab Watch App`；也可以在 iPhone 的 Watch App 里找到配对安装项。
4. 首次运行按提示授予 HealthKit 读取权限：
   - 心率
   - 心率变异性
   - 心跳序列（如果系统在授权列表里单独显示）
   - 静息心率
   - 睡眠分析
   - 步数
   - 日照时间
5. 在 Watch 端点击噜噜开始一次测量。App 会启动 Workout Session 持续接收心率；在 HealthKit 已经保存心跳序列时优先读取逐拍时间戳并计算滚动 RMSSD，没有心跳序列时监听 Apple Watch 写入的新 RMSSD 样本作为回退。结果会实时同步到 iPhone。
6. 从 Watch App 再次打开时，如果 Workout Session 仍在运行，会调用 `recoverActiveWorkoutSession()` 接回采集，避免息屏后丢失会话。
7. Watch 共四页：测量页、健康概览页、AI 今日建议页和 DeepSeek 对话页。轻扫屏幕或转动数码表冠翻页；第三页会请求 iPhone 同步已缓存的 AI 建议，也可以触发 iPhone 重新生成；第四页输入问题后由 iPhone 使用现有 Keychain/本机服务配置请求 DeepSeek，再把回复同步回来。手表只缓存最近对话，不保存 Key。

## 实时数据的能力边界

Apple Watch 的公开 HealthKit / Workout API 可以持续给 App 提供 **实时心率**。逐拍数据只有在 Apple Watch 实际把 `HKHeartbeatSeriesSample` 写入 HealthKit 后，App 才能通过 `HKHeartbeatSeriesQuery` 读取；第三方 App 不能直接驱动或读取光学传感器的原始波形，也不能保证每次测量都生成心跳序列。因此：

- Watch 页面会实时显示 Workout Session 返回的心率波形。
- 如果 HealthKit 存在真实心跳序列，App 会由逐拍时间戳计算滚动 RMSSD，并在达到至少 30 个有效 RR 后显示实时 HRV。
- 若没有心跳序列，App 会监听 Apple Watch 新写入的 RMSSD 样本；没有新样本时明确显示“等待手表 HRV 样本”，不会把心率换算成 HRV。
- **HRV 刷新频率由 watchOS/HealthKit 决定**，不能承诺每秒都有新 RMSSD。
- 若希望获得更稳定的逐拍来源，可以在 `WatchSessionController.ingestRR(milliseconds:)` 接入支持标准 BLE Heart Rate Measurement RR 字段的胸带。

## 启用 AI 今日教练

### 方式 A：在手机端直接配置 DeepSeek（推荐）

1. 在 iPhone 打开 App，进入“设置 → AI 今日教练”。
2. 选择 **DeepSeek（手机直连）**。
3. 在 `DeepSeek API Key` 安全输入框粘贴 Key，模型保持 `deepseek-flash`，点击“保存并验证”。
4. Key 会保存到 iOS Keychain（`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`），不会写入 UserDefaults、日志、Watch 端或网页。默认并锁定使用官方 `https://api.deepseek.com`；健康摘要只发送白名单字段。
5. “保存并验证”会发送一条最小 JSON 测试请求；验证成功后回到概览，点击“生成今日建议”。同一台手机无需电脑服务即可工作；不要使用已经泄露或共享的 Key。
6. 生成后的建议会经 WatchConnectivity 同步到 Watch 第三页。Watch 第四页的问答应由 iPhone 在线转发；手表不持有 API Key，也不直接访问 DeepSeek；若 iPhone 未连接，则显示明确提示，并保留最近对话缓存。

### 方式 B：通过电脑本机服务

1. 在项目根目录创建 `.env`，推荐先使用 DeepSeek：

   ```dotenv
   AI_PROVIDER=deepseek
   DEEPSEEK_API_KEY=sk-你的_DeepSeek_API_Key
   DEEPSEEK_MODEL=deepseek-flash
   ```

2. 启动允许局域网访问的服务：

   ```bash
   python3 app.py --host 0.0.0.0 --port 8010
   ```

3. 把 iPhone 和电脑连接到同一个 Wi‑Fi，并确认电脑防火墙允许本机端口 8010。
4. 在 iPhone App 的“设置 → AI 今日教练”选择 **本机气压日记服务**，填写 `http://<电脑局域网 IP>:8010` 并保存。
5. 回到概览，点击“生成今日建议”。App 只向本机服务发送聚合后的健康数值和心情记录；本机服务再访问 DeepSeek（或 `AI_PROVIDER=openai` 时访问 OpenAI）。

手机端和服务端都没有配置 Key 时，App 会显示明确错误，不会伪造 AI 结果。DeepSeek 默认模型是 `deepseek-flash`，可用 `DEEPSEEK_MODEL=deepseek-v4-pro` 切换；OpenAI 默认模型是 `gpt-6.3-astra`。如果使用官方之外的 DeepSeek 兼容网关，同时设置 `DEEPSEEK_BASE_URL`（包括需要的 `/v1` 路径）。

## 可选的本地网页实时桥

网页预览不能自己访问 Apple Watch 传感器。若要把真机样本送到电脑预览页：

1. 在电脑启动：`python3 app.py --host 0.0.0.0 --port 8000`。
2. 在 iPhone App 的“设置 → 本机实时桥接地址”填写 `http://<电脑局域网 IP>:8000/api/watch/live`。
3. 真机采集到实际 HRV 样本或状态变化后，会用 `POST /api/watch/live` 推送到本机；预览页每 1.5 秒读取一次并显示“Watch 实时数据”。
4. 这条桥接只在可信的家庭 Wi-Fi 中使用，不要把端口开放到公网。默认情况下不填写地址，只使用 WatchConnectivity，不产生局域网请求。

## 当前未能在 Linux 上自动验证的部分

- Swift 源码实际编译。
- HealthKit 真机授权弹窗与能力签名。
- Watch Workout Session 后台运行。
- `HKObserverQuery` 收到 Watch 新 RMSSD 样本的实际延迟。
- 不同 watchOS 版本是否实际写入 `HKHeartbeatSeriesSample`；如果未写入，App 会自动回退到 RMSSD 样本流。
- 真机安装和首次配对流程。

这些都需要 Mac + Xcode + 配对真机完成。若 Xcode 在首次生成工程后提示 target 或 Bundle ID 配置问题，优先检查两个 target 的 Signed Capabilities 与 `WKCompanionAppBundleIdentifier` 是否一致。
