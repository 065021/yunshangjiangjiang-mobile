# 云上江江 iPad / iPhone 客户端（原生 SwiftUI）

2.1.0 起，「云上江江」是纯原生 SwiftUI 应用：全部页面由 SwiftUI 控件构建，直接调用电脑工作台的 JSON API，不再加载 WKWebView，也不内嵌网页工作台。支持 iPad 与 iPhone，最低 iOS / iPadOS 16.0，版本 2.1.0（build 2）。

## 原生页面

- **总览**：采集与同步概况、待处理提醒、最近快照，以及进入常用页面的入口。
- **官方信息**：每日 AI 简报、官方通知与政策搜索、来源状态和原文详情；外部 HTTPS 链接交给系统浏览器打开。
- **日程与校历**：原生月历、所选日期的事件列表、提醒忽略、自然语言创建日程、事件编辑/删除、校历同步，以及 ICS 导出与系统分享。
- **个人档案**：推免与综合测评两种口径、绩点与规则卡、材料记录、学业数据的原生查看与编辑。
- **简历工坊**：按保研/考研/就业生成草稿，原生编辑段落并确认审核，审核后导出 PDF/DOCX，通过系统分享面板保存。
- **AI 助手**：原生对话界面，回答附参考来源。若本次 AI 调用可能需要付费，应用先弹出费用确认；取消不会发出请求，确认后只携带服务器签发的一次性确认凭据重试一次。
- **连接与设置**：局域网工作台地址、配对状态、TLS 与令牌说明、AI 用量与费用、客户端版本，以及“断开并忘记此电脑”。

### 结构

- `CampusWorkbench/Sources/CampusWorkbenchApp.swift`：应用入口与共享的安全区/连接流程。
- `SessionModel.swift` / `APIClient.swift`：原生 `URLSession` 客户端；钥匙串保存每个服务器独立的设备令牌；处理 401 重新配对、费用确认重试与文件分享。
- `Support.swift`：松类型 JSON 读取辅助、共享 SwiftUI 组件，以及固定使用北京时间（Asia/Shanghai）的 `CampusDate`。
- `MainShellView.swift`：`NavigationSplitView` 侧边栏 + 每个目的地独立的 `NavigationStack`。
- 各 `*View.swift`：首页、官方信息、日程校历、个人档案、简历、助手、设置；没有任何 `WKWebView` 或远程页面。

## 在 Mac 构建和安装

本目录是可生成 Xcode 工程的源代码。Windows 本机没有 Xcode、Apple SDK 和设备签名环境，因此仓库里没有已签名 IPA。GitHub Actions 会在 macOS runner 上用 XcodeGen 生成工程、跑单元测试并构建未签名 IPA。

将 `ios_app` 整个目录复制到 Mac，使用已安装的 Xcode 及 XcodeGen，在 Terminal 进入该目录执行：

```bash
xcodegen generate
open CampusWorkbench.xcodeproj
```

1. 在 Xcode 的 Signing & Capabilities 选择自己的 Team，必要时改用唯一的 Bundle Identifier。
2. 连接 iPad，允许设备信任电脑，并按照系统提示启用开发者模式。
3. 选择该 iPad 为运行目标，使用 Product → Run 真机安装。
4. 如需可安装的 IPA，通过 Product → Archive → Distribute App 按 Apple 的设备签名和分发规则导出。签名必须由你有权限使用的 Apple 开发者账户完成。

不需要把电脑数据库、API 密钥或服务器证书私钥复制到 iPad。局域网地址通过首次连接页面输入。

若先验证源代码和测试，在 Mac 上可运行：

```bash
xcodegen generate
xcodebuild -project CampusWorkbench.xcodeproj -scheme CampusWorkbench -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcrun simctl list devices available
```

用已安装的模拟器名称或 UDID 指定 `xcodebuild test -destination 'platform=iOS Simulator,id=<UDID>'`，运行 `ServerAddressTests` 与 `NativeSupportTests`。测试使用虚构地址和 JSON 样例，不访问正式电脑数据。

## 使用和信任

- 启动自己的 Windows 工作台，在系统设置找到类似 `https://192.168.1.100:8766/` 的地址。iPad 必须与电脑同一局域网，电脑可被该设备访问。
- 从电脑工作台系统设置下载自己的 `campus-ca.crt`，用可信传输方式安装至 iPad。在系统设置的「通用 → VPN 与设备管理」按提示安装描述文件，再在「通用 → 关于本机 → 证书信任设置」确认该 CA 并启用完全信任。
- 打开原生应用，输入电脑的私有 IPv4 地址。客户端只接受 HTTPS 8766，证书和主机名由 iPadOS 原生验证（系统信任评估），证书错误不会被跳过，也没有 ATS 例外或自定义信任绕过。
- 在连接页输入电脑生成的 8 位配对码。客户端把服务器签发的设备令牌保存在系统钥匙串，按服务器地址隔离；在 Safari 或 PWA 中配对不代表本客户端已配对，反之亦然。改变电脑地址或“断开并忘记此电脑”会清除本机保存的令牌；“断开并忘记”还会尽力通知电脑端撤销该设备。
- 连接成功后进入原生主界面。断网或令牌失效时，应用回到原生连接页：前者可直接重试，后者用新配对码重新配对。电脑端也可独立撤销设备访问权限。
- 从个人档案导出的 PDF/DOCX、从日程导出的 ICS 以及分享文件会先写入应用临时目录，再打开系统分享面板，可选择「存储到文件」。不再通过 WebKit 下载或网页分享桥。

## 实际边界

- 所有数据、政策版本、AI 费用及设备权限由电脑工作台控制。iOS 客户端是局域网直连客户端，不是离线镜像。
- 模型、API 密钥、预算上限、生成配对码、设备撤销、价格更新、证书下载、云上江江网页工作台里的教务授权与文件上传/OCR，目前仍只在电脑端操作。已配对的 iPad 只能读取用量；电脑端的 `settings`、`configure` 等权限规则未被放宽。
- 应用内提醒来自电脑端返回的提醒数据；不使用 Web Push、APNs 或锁屏 Live Activity，除应用前台刷新外不会在后台主动提醒。
- 未签名 IPA 只证明源代码可在 CI 上编译，不能直接安装到真机；必须用自己的 Apple 开发者身份签名。仓库不保存任何证书、描述文件或签名密钥。
