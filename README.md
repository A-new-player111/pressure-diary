# 气压日记：本地个人恢复仪表盘

这是一个面向个人使用的本地 HRV 工具。它不需要 App Store、不需要开发者账号，健康数据保存在本机。普通数据保存在当前浏览器的本机存储中：小数据使用 `localStorage`，数据量较大时会自动切换到 IndexedDB，可以从“数据与设置”导出 JSON 备份。只有你在“AI 今日教练”中主动点击生成时，汇总后的健康字段才会发送给你配置的 DeepSeek 或 OpenAI。

## 现在能做什么

- 使用“AI 今日教练”根据汇总后的个人健康数据生成今日状态解读、运动建议和恢复方法。
- 导入 CSV 或 JSON 测量数据。
- 直接导入 Apple Health 导出的 ZIP，自动读取主 XML 中的 HRV、普通心率和静息心率，并读取 `electrocardiograms/*.csv` 中的心律分类。
- 对 ECG CSV 中的真实波形估算信号质量，并在“心律”页标注“估算”；XML 数量记录则根据数值范围、时间、来源和同类离群程度估算数据合理性，并在“测量”页标注“估算”。
- 手动录入 RMSSD、SDNN、静息心率。
- 粘贴 RR/NN 间期，在本机计算 RMSSD、SDNN、pNN50 和平均心率。
- 对明显异常 RR 间期做轻量清洗，并显示数据质量。
- 按天取中位数，使用最近 30 天、至少 7 个有效日期建立个人基线。
- 查看近 7/14/30 天趋势。
- 根据当天 HRV（优先 RMSSD，缺失时使用 SDNN）和静息心率相对个人基线的变化，估算“生理压力趋势”，输出较低、正常、偏高或数据不足，并列出触发原因。
- 记录睡眠、能量、心情、训练和咖啡因背景。
- 导出和清空本机数据。
- 支持作为网页应用添加到主屏幕（PWA）。

## 启动

要求：Python 3.10 或更高版本。项目只使用 Python 标准库和浏览器原生 API，不需要 `pip install`。

```bash
python3 app.py
```

然后打开 [http://127.0.0.1:8000](http://127.0.0.1:8000)。

也可以指定端口：

```bash
python3 app.py --port 8765
```

如果想在同一个 Wi-Fi 下用 iPhone 打开，可以让服务监听局域网：

```bash
python3 app.py --host 0.0.0.0
```

然后在 iPhone Safari 打开这台电脑的局域网 IP，例如 `http://192.168.1.20:8000`。电脑和 iPhone 必须连接同一个 Wi-Fi。这个模式没有登录和 HTTPS，只适合可信的家庭网络，不要把端口暴露到公网。

## CSV 格式

最简单的单行格式：

```csv
date,time,source,label,rmssd,sdnn,heart_rate,rhr,quality
2026-12-24,07:10,胸带,晨间静息,42.5,55.0,58,94
```

如果导出的是 RR/NN 间期，可以使用 `rr_intervals` 列，数字之间用逗号、空格或分号分隔：

```csv
date,time,source,rr_intervals
2026-12-24,07:10,胸带,"812, 820, 805, 818, 829, 814"
```

### Apple Health 导入

在 iPhone 的“健康”App 中使用“导出所有健康数据”，可以直接在本页面选择导出的 ZIP。应用会读取文件中的主 XML（文件名通常是 `export.xml` 或 `导出.xml`，不会选择 `export_cda.xml`）以及 `electrocardiograms/*.csv`。XML 中的 HRV RMSSD、HRV SDNN、普通心率和静息心率按原始记录分别保存；ECG CSV 中的“窦性心律”等分类会显示在“心律”页，不会被转换成 HRV 指标。没有提供的字段保持为空，不会用其他指标代替。导入真实数据后，页面会自动移除内置演示数据，避免演示值混入个人基线。

ECG 的“波形质量”是基于 CSV 中真实采样点的估算值，综合有效采样比例、动态振幅范围、平线比例和相邻采样突变比例。它只描述波形是否适合观察，不代表 Apple Health 的官方质量字段，也不判断心律分类是否正确，更不是医疗诊断。Apple Health XML 的 HRV、普通心率和静息心率记录只包含最终数值，没有 RR 间期或原始波形，因此“测量”页显示的是数值合理性估算：检查指标范围、时间和来源是否完整，并用同类记录的稳健离群程度做轻量修正。这个分数不是原始信号质量，也不是医疗诊断。

建议一次测量至少 60 秒，并在安静、姿势一致的状态下完成。运动后、睡眠不足、酒精、咖啡因、呼吸节奏和接触质量都会影响结果。

### 生理压力趋势

压力模块只使用导入或手动录入的真实 RMSSD、SDNN 和静息心率。它先按天取中位数，再把当天值与之前最多 30 天的个人基线比较；少于 7 个不同历史日期时显示“数据不足”。HRV 下降会提高压力指数，静息心率上升会提高压力指数；RMSSD 可用时优先使用，缺失时回退到 SDNN。这个指数描述的是生理负荷趋势，不能直接判断心理压力，也不能替代医疗评估。

## AI 今日教练

“AI 今日教练”只会在你点击生成时工作。它把汇总后的 HRV/RMSSD、个人基线、静息心率、睡眠、步数、日照以及你手动选择的心情/咖啡因信息发给你选择的 AI 服务（原生 iPhone 可直连 DeepSeek，或通过自己运行的本机服务代理），返回：

- 今日状态解读与置信度
- 判断依据和数据缺口
- 推荐运动（含原因、做法、时长）
- 可执行的方法与恢复安排
- 今天尽量避免的事项与需要留意的症状
- 非医疗诊断声明

目前支持 **DeepSeek** 和 **OpenAI**。电脑服务和浏览器预览会自动优先使用 DeepSeek（只要设置了 `DEEPSEEK_API_KEY`）；原生 iPhone App 还提供了“DeepSeek（手机直连）”模式，可以直接在手机的“设置 → AI 今日教练”里输入 Key、模型并保存，Key 只保存到 iOS Keychain，不需要电脑服务。

### 电脑服务使用 DeepSeek（推荐）

在项目根目录创建 `.env`（已被 `.gitignore` 忽略）：

```dotenv
AI_PROVIDER=deepseek
DEEPSEEK_API_KEY=sk-你的_DeepSeek_API_Key
DEEPSEEK_MODEL=deepseek-flash
```

然后启动：

```bash
python3 app.py --host 0.0.0.0 --port 8010
```

也可以不改文件，直接用环境变量：

```bash
export DEEPSEEK_API_KEY="sk-你的_DeepSeek_API_Key"
export DEEPSEEK_MODEL="deepseek-flash"
python3 app.py --host 0.0.0.0 --port 8010
```

DeepSeek 请求走官方 `https://api.deepseek.com/chat/completions`，默认模型是 `deepseek-flash`（DeepSeek 官方文档标注当前由 V4.1 Flash 提供服务），也支持通过 `DEEPSEEK_MODEL=deepseek-v4-pro` 切换。DeepSeek 的 JSON 输出再经过本机严格字段校验；如需推理模式，可设置 `DEEPSEEK_THINKING=1`，但会更慢且消耗更多 token。

### 继续使用 OpenAI

```dotenv
AI_PROVIDER=openai
OPENAI_API_KEY=你的_OpenAI_API_Key
OPENAI_MODEL=gpt-6.3-astra
```

OpenAI 路径继续使用 Responses API 与 Structured Outputs。服务端环境变量/`.env` Key 不会出现在浏览器、iPhone App、Watch App 或页面源码中。手机直连模式的 DeepSeek Key 只存在 iOS Keychain；网页预览中通过小栏填写的 DeepSeek Key 只保存在本机服务进程内存，不写磁盘、不进入浏览器本地存储，重启服务后需要重新填写。三种模式都只发送白名单内的匿名健康摘要，不接收姓名、定位、原始波形或 Apple 账号信息。

打开 [手机预览](http://127.0.0.1:8010/mobile-preview/) 后，点“设置 → AI 今日教练”展开小栏，粘贴 DeepSeek API Key，点击“保存并验证”，再回首页点击“生成我的今日计划”。Watch 第四页“DeepSeek 对话”可以把问题和最近上下文发送到同一个本机服务 `/api/ai/chat`，由服务端使用已配置的 Key 回答；既可以问 HRV、睡眠和恢复，也可以问学习、写作、生活规划和其他一般问题，健康数据会作为可选背景。iPhone 底部新增“AI 咨询”页，与 Watch 第四页同步最近 20 条问题与回复；Watch 输入框支持系统键盘/听写，并提供右上角语音输入按钮。回复会显示在两端聊天页；Key 不会出现在浏览器或手表端。iPhone 原生端会暂存最后一条匿名回答，Watch 短暂离线后恢复连接也会补收。如果用原生 iPhone App：

- 推荐在“设置 → AI 今日教练”选择 **DeepSeek（手机直连）**，输入 DeepSeek API Key 并保存，手机会通过 HTTPS 直连 DeepSeek；不需要电脑、局域网或本地服务。
- 也可以选择 **本机气压日记服务**，填写 `http://<电脑局域网 IP>:8010`，由电脑端调用已配置的提供商。

没有配置 Key 时接口会明确返回“AI 服务未配置”，不会生成假建议。

## Apple Watch 实时 HRV

本地网页本身不能直接访问 Apple Watch 传感器；网页预览会明确标记为“导出样本”，不会把内置的演示读数伪装成实时数据。实时链路由原生 Watch App 通过 HealthKit Workout Session 获取实时心率；若 HealthKit 已保存 Apple Watch 的 `HKHeartbeatSeriesSample`，会优先读取逐拍时间戳计算滚动 RMSSD，否则监听新写入的 RMSSD 样本，再通过 WatchConnectivity 同步到 iPhone。第三方 App 无法直接读取光学传感器原始波形，也不能保证每次测量都有新的逐拍 HRV。可选的本地桥接还会把这些真实样本推送到同一 Wi-Fi 下的本机预览：

```bash
python3 app.py --host 0.0.0.0 --port 8000 --live-ingest-url http://<电脑局域网 IP>:8000/api/watch/live
```

预览页每 1.5 秒读取 `GET /api/watch/live`。原生端通过 `LocalLiveBridgeClient` 把本机地址写入配置后，用 `POST /api/watch/live` 发送真实样本；如果正在实时采集或已收到真实结果，演示按钮会自动禁用，数据来源标签会切换到“Watch 实时数据”。没有 Watch 真机推送时，页面保持“导出样本 · 非实时”，不会伪造 HRV 或压力值。这套本机 HTTP 桥接只适合可信家庭网络，不要把端口暴露到公网。

这个版本不需要上架 App Store，但开发和安装原生 App 需要 Xcode 以及个人签名；正式长期分发、TestFlight 或公开上架才会涉及 Apple Developer Program。

当前项目已经把数据格式、指标计算和基线逻辑拆成独立模块，后续原生端可以复用同一套字段和测试样例。

## iPhone + Apple Watch 原生前端

当前工作区还包含原生端源码：`mobile/Shared/` 是 iPhone 和 Watch 共用的数据模型、HRV 算法、HealthKit、WatchConnectivity 和本机实时桥接客户端，`mobile/iPhone/` 是 SwiftUI 手机首页、趋势、压力卡片和实时测量页，`mobile/Watch/` 是 Watch 端实时心率、HealthKit HRV 监听、压力动画、健康概览、AI 建议和 DeepSeek 对话页。`mobile/project.yml` 与生成脚本可以创建 iPhone + Watch 的 Xcode 工程，权限、签名和真机安装步骤见 [mobile/XCODE_SETUP.md](mobile/XCODE_SETUP.md)。

在没有 Mac 时可以先打开 [手机与 Apple Watch 前端预览](http://127.0.0.1:8000/mobile-preview/)，验收手机和手表两套界面与动画。真正安装到 iPhone / Apple Watch 仍需要 Mac + Xcode 做签名；不发布 App Store 也可以用个人 Apple ID 安装，但需要定期重新签名。

## 测试

```bash
npm test
node --check static/app.js
node --check static/hrv.js
python3 -m py_compile app.py
python3 -m unittest -v tests/test_app.py
```

HRV 只作为生理趋势参考，不是医疗诊断。需要医疗判断时请咨询专业人士。
