# GitHub Actions 云构建（无 Mac）

项目已有 `project.yml`，可以在 GitHub Actions 的 macOS runner 上生成未签名 IPA，
再交给 Watch 兼容版 SideStore 使用免费 Apple ID 重签并安装。

## 触发

把项目推送到 GitHub 仓库后，进入 Actions，手动运行：

```text
build-unsigned-ipa
```

成功后在该次运行的 artifact 中下载：

```text
PressureDiary-unsigned.ipa
PressureDiary-unsigned.ipa.sha256
```

## 当前构建参数

- runner：`macos-26-intel`（GitHub 官方 Intel 标准 runner，预装 Xcode 26.6 / iOS 26.5 / watchOS 26.5 SDK；项目目标为 iOS 26 / watchOS 26）；
- `xcodegen generate` 在 `mobile/` 生成 `RecoveryLab.xcodeproj`；
- `xcodebuild` 使用 `-destination 'generic/platform=iOS'` 编译真实设备产物；
- `CODE_SIGNING_ALLOWED=NO` 只生成未签名包；
- `mobile/scripts/package_unsigned_ipa.py` 检查 iPhone App、嵌入 Watch App、
  Bundle ID 父子关系、版本号和可执行文件后打包成 IPA。

## 推送到 SideStore 前需要改的 ID

当前源码中的占位 ID：

```text
iPhone:     com.mini.pressurediary
Watch:      com.mini.pressurediary.watchkitapp
App Group:  group.com.mini.pressurediary
```

如果 Apple 提示 Bundle ID 已存在或签名冲突，请同时修改以下位置：

1. `mobile/project.yml` 中两个 `PRODUCT_BUNDLE_IDENTIFIER`；
2. `mobile/project.yml` 中 `WK_COMPANION_APP_BUNDLE_IDENTIFIER`；
3. `mobile/Config/Watch-Info.plist` 中 `WKCompanionAppBundleIdentifier`；
4. 两个 entitlements 文件中的 `com.apple.security.application-groups`；
5. Watch 目标里的 `WATCHOS_DEPLOYMENT_TARGET` 与项目 deploymentTarget 保持一致。

修改时保持：

```text
Watch ID = iPhone ID + .watchkitapp
```

## 安装前提

这个 IPA 是未签名的，不能直接安装。需要：

- iPhone + 已配对 Apple Watch；
- 免费 Apple ID（生成个人签名）；
- LocalDevVPN；
- 普通 SideStore + Fairway 的 Watch 兼容版 SideStore；
- 通过 WatchInfo 工具注册 Watch UDID 并完成 Watch 配对；
- 在 SideStore 的 `My Apps → +` 中选择 `PressureDiary-unsigned.ipa`。

如果 `macos-26` runner 的 Xcode/watchOS SDK 版本与项目目标不匹配，
先查看 Actions 日志中的 `xcodebuild -showsdks`，再调整 `mobile/project.yml` 的部署目标或 runner 标签。
