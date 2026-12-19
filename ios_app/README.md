# 云上江江 iPad / iPhone 客户端

SwiftUI 和 WKWebView 共用电脑端工作台界面及 API，适配 iPad Air 第三代、iPadOS 26.3，也支持 iOS/iPadOS 16.0 及以上。iPad 支持横竖屏和系统文件选择、分享面板。

## 在 Mac 构建和安装

本目录是可生成 Xcode 工程的源代码。Windows 本机没有 Xcode、Apple SDK 和设备签名环境，因此这里没有已签名 IPA，也没有完成真机编译或安装。

将 `ios_app` 整个目录复制到 Mac，使用已安装的 Xcode 及 XcodeGen，在 Terminal 进入该目录执行：

```bash
xcodegen generate
open CampusWorkbench.xcodeproj
```

1. 在 Xcode 的 Signing & Capabilities 选择自己的 Team，必要时改用唯一的 Bundle Identifier。
2. 连接 iPad，允许设备信任电脑，并按照系统提示启用开发者模式。
3. 选择该 iPad 为运行目标，使用 Product → Run 真机安装。
4. 如需 IPA，通过 Product → Archive → Distribute App 按 Apple 的设备签名和分发规则导出。签名必须由你有权限使用的 Apple 开发者账户完成。

不需要把电脑数据库、API 密钥或服务器证书私钥复制到 iPad。局域网地址通过首次连接页面输入。

若先验证源代码和测试，在 Mac 上可运行：

```bash
xcodegen generate
xcodebuild -project CampusWorkbench.xcodeproj -scheme CampusWorkbench -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcrun simctl list devices available
```

用已安装的模拟器名称或 UDID 指定 `xcodebuild test -destination 'platform=iOS Simulator,id=<UDID>'`，运行 `ServerAddressTests`。连接策略测试使用虚构地址，不访问正式电脑数据。

## 使用和信任

- 启动自己的 Windows 工作台，在系统设置找到类似 `https://192.168.1.100:8766/` 的地址。iPad 必须与电脑同一局域网，电脑可被该设备访问。
- 从电脑工作台系统设置下载自己的 `campus-ca.crt`，用可信传输方式安装至 iPad。在系统设置的「通用 → VPN 与设备管理」按提示安装描述文件，再在「通用 → 关于本机 → 证书信任设置」确认该 CA 并启用完全信任。
- 打开原生应用，输入电脑的私有 IPv4 地址。客户端只接受 HTTPS 8766，证书和主机名由 iPadOS 原生验证。证书错误不会被跳过。
- 在页面内输入电脑生成的配对码。原生应用使用其独立的 WebKit Cookie 存储，曾在 Safari 或 PWA 配对不代表本客户端已经配对。改变电脑地址或忘记连接会清除该应用的网页会话；可在电脑端独立撤销设备访问权限。
- 原始政策和官方资料外部 HTTPS 链接经确认交给系统浏览器。本客户端不会将工作台页面的 Cookie 交给外部浏览器。
- 文件上传通过 WebKit 的系统文件和照片选择器，导出使用系统分享面板，可选择「存储到文件」。应用内文件分享限 32 MiB，暂时保存在系统保护的临时目录。特别大的资料可直接在电脑端处理。

## 实际边界

所有数据、政策版本、AI 费用及会话权限均由同一后台控制。断网时客户端提示重连，后台工作不受客户端退出影响。iPad 原生客户端尚未真机验证，Web Push 后台提醒仍以此前的 Safari/PWA 方案及系统授权为准；原生 APNs、锁屏 Live Activity 与应用分发签名另行完成。未给普通 WKWebView 声称具备 Safari PWA 的后台通知能力。

参考 Apple 的 [WKDownload API](https://developer.apple.com/documentation/webkit/wkdownloaddelegate) 处理原生下载和 blob 响应；网页端的 `campusDownload` 分享桥仅允许已连接、同源的主页面发送有大小限制的文件内容。
