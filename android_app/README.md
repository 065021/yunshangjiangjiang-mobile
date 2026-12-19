# 云上江江 Android 客户端

Android 7.0 及以上的原生客户端。应用负责连接电脑端 HTTPS 工作台、保护同源会话、处理系统文件选取和导出分享。资料、学业档案、AI 配置、爬取和定时任务由电脑端统一保存和运行，手机端无需另建数据库。

## 首次连接

1. 电脑端正常启动云上江江，进入系统设置，查看局域网地址并下载本机 CA 证书。
2. 手机和电脑连入同一个可信局域网。通过手机系统设置将自己的电脑 CA 安装为用户信任证书。一加的系统设置可搜索“安装证书”或“CA 证书”。
3. 打开 Android 应用，输入电脑端显示的 IPv4 或完整 `https://192.168.x.x:8766` 地址。应用只接受 RFC1918 私有 IPv4 的 HTTPS 8766 端口，并严格验证证书。
4. 在工作台的网页内完成设备配对。更换电脑地址时可从应用顶部“连接”重新配置；“重连”用于电脑重启或网络恢复。

支持系统文件选择上传、同源工作台导航、HTTPS 外部资料在浏览器打开，以及本机导出文件的保存、分享。导出容器最多暂存一个 64 MiB 文件，用户完成保存后删除；分享临时文件在下次启动时清理超过一日的副本。系统 WebView 需支持 AndroidX 的同源 WebMessage Listener，否则使用系统浏览器里的工作台进行导出。

WebView 的后台 Web Push 支持由系统组件决定，若不能启用通知，请使用同源 PWA 通知或工作台提供的 HTTPS 日历订阅。系统日历订阅与后台提醒仍依赖电脑服务在线和对应权限。

## 本机构建

使用 JDK 17、Gradle 8.7 与 Android SDK Platform 34 / Build Tools 34.0.0。可通过 Android Studio 的 SDK Manager 安装 SDK，或在已有的 Android SDK 目录中使用 `sdkmanager "platforms;android-34" "build-tools;34.0.0"`。按终端提示审核 Android SDK 许可。

设置 `JAVA_HOME`、`ANDROID_HOME`（或者使用项目 `.tools` 下解压的 JDK、SDK 和 Gradle），然后在 `android_app` 目录执行：

```powershell
powershell -ExecutionPolicy Bypass -File .\build.ps1
```

脚本先执行局域网地址验证测试，再构建自签名调试 APK 并复制到项目 `dist/Android/云上江江-Android.apk`。调试 APK 可以通过系统文件管理器侧载到一加手机，系统可能要求允许当前安装来源。发布签名需另行使用用户自己的密钥；构建产物和版本库都不应该包含用户的密码、证书私钥或签名密钥。

## Linux / GitHub Actions 构建

准备 JDK 17、Gradle 8.7、Android SDK，并安装平台 34 和 Build Tools 34.0.0 后，在仓库根目录调用 `bash android_app/build.sh`。脚本执行相同的局域网地址验证并输出 `dist/Android/云上江江-Android.apk`。GitHub Actions 可使用官方 `actions/setup-java`（Temurin 17）和 `gradle/actions/setup-gradle`（Gradle 8.7），随后使用预安装的 `sdkmanager` 准备 SDK。
