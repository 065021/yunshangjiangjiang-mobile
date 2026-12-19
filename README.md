# 云上江江 · iPad / iPhone 与 Android 客户端

本仓库只包含「云上江江」的移动客户端源码。电脑端（Python 服务、Web 工作台、数据库与 AI 密钥）不在本仓库中。

- `android_app/` — 原生 Android 客户端（Java + WebView），Android 7.0+（minSdk 24），版本 2.1.0
- `ios_app/` — iPad / iPhone 原生客户端（SwiftUI + WKWebView），iOS / iPadOS 16.0+，版本 2.0.0
- `.github/workflows/` — GitHub Actions 构建流程

## GitHub Actions 自动构建

推送到 `main` 分支，或在 Actions 页面手动运行 `workflow_dispatch`：

| Workflow | Runner | 产物（Actions → Artifacts） |
| --- | --- | --- |
| Build Android APK | ubuntu-latest | `yunshangjiangjiang-android-apk`，内含 `云上江江-Android.apk`（debug 自签名，可直接侧载） |
| Build iOS IPA (unsigned) | macos-26 | `yunshangjiangjiang-ios-ipa`，内含 `CampusWorkbench-unsigned.ipa`（未签名） |

构建细节：

- Android：JDK 17 + Gradle 8.7 + Android SDK Platform 34 / Build Tools 34.0.0。CI 先用 `javac` 运行局域网地址校验测试，再 `assembleDebug`，并上传 APK（保留 30 天）。
- iOS：用 XcodeGen 从 `project.yml` 生成 Xcode 工程；独立 job 在 iOS Simulator 上运行 `ServerAddressTests`；构建 job 以 `CODE_SIGNING_ALLOWED=NO` 编译 Release `.app`，按 IPA 结构打包并上传（保留 30 天）。
- iOS 未签名 IPA 只证明源码可编译，不能直接安装到真机。需要用自己的 Apple 开发者身份签名：在 Mac 的 Xcode 中选择 Team 后 Product → Archive，或使用重签名工具。仓库不保存任何证书、描述文件或签名密钥。

## 使用前提

应用只连接你自己电脑的局域网 HTTPS 工作台：`https://<私有 IPv4>:8766`。首次使用需在设备上安装并信任电脑端生成的 CA 证书，再用电脑端生成的一次性配对码完成配对。应用不内嵌服务器地址、账号或密钥。

## 本地构建

见 `android_app/README.md`（Windows 用 `build.ps1`，Linux/macOS 用 `build.sh`）与 `ios_app/README.md`（在 Mac 上用 XcodeGen + Xcode）。
