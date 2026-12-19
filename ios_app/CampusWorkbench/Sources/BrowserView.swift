import SwiftUI
import WebKit

@MainActor
struct BrowserView: UIViewRepresentable {
    let address: ServerAddress
    @ObservedObject var model: SessionModel

    func makeCoordinator() -> Coordinator { Coordinator(address: address, model: model) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.userContentController.add(context.coordinator, name: Coordinator.downloadHandlerName)
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        view.allowsBackForwardNavigationGestures = true
        view.scrollView.contentInsetAdjustmentBehavior = .automatic
        model.webView = view
        view.load(URLRequest(url: address.url, timeoutInterval: 20))
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.stopLoading()
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: Coordinator.downloadHandlerName)
        uiView.navigationDelegate = nil
        uiView.uiDelegate = nil
        coordinator.discardDownloads()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, WKDownloadDelegate {
        static let downloadHandlerName = "campusDownload"
        let address: ServerAddress
        weak var model: SessionModel?
        private var pendingDownloads: [ObjectIdentifier: SharedFile] = [:]

        init(address: ServerAddress, model: SessionModel) {
            self.address = address
            self.model = model
        }

        private func isCurrent(_ webView: WKWebView) -> Bool {
            model?.address == address && model?.webView === webView
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard isCurrent(webView), let url = action.request.url else { decisionHandler(.cancel); return }
            if action.shouldPerformDownload && action.sourceFrame.isMainFrame && address.permitsDownload(url) {
                decisionHandler(.download)
            } else if address.contains(url) {
                if action.targetFrame == nil {
                    decisionHandler(.cancel)
                    webView.load(action.request)
                } else {
                    decisionHandler(.allow)
                }
            } else {
                decisionHandler(.cancel)
                // External pages never load in the workbench's WebView. A deliberate system-browser handoff is required.
                if action.sourceFrame.isMainFrame && (action.navigationType == .linkActivated || action.targetFrame == nil) {
                    model?.requestExternal(url)
                }
            }
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            guard isCurrent(webView), action.sourceFrame.isMainFrame, let url = action.request.url else { return nil }
            if address.contains(url) {
                webView.load(action.request)
            } else if !action.shouldPerformDownload {
                model?.requestExternal(url)
            }
            return nil
        }

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                     decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            guard isCurrent(webView), let url = response.response.url, address.permitsDownload(url) else {
                decisionHandler(.cancel)
                return
            }
            let disposition = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition") ?? ""
            if response.isForMainFrame && (!response.canShowMIMEType || disposition.lowercased().contains("attachment")) {
                decisionHandler(.download)
            } else {
                decisionHandler(address.contains(url) ? .allow : .cancel)
            }
        }

        // Use WebKit and iPadOS system TLS trust, with normal certificate and hostname checks.
        // Never accept serverTrust through URLCredential or override a certificate error.
        func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge,
                     completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            completionHandler(.performDefaultHandling, nil)
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            model?.status(.connecting, from: webView)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard let url = webView.url, address.contains(url) else { return }
            model?.status(.ready, from: webView)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handleFailure(error, webView: webView)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handleFailure(error, webView: webView)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            model?.status(.failed("页面进程已停止，点击重连。"), from: webView)
        }

        private func handleFailure(_ error: Error, webView: WKWebView) {
            let nsError = error as NSError
            guard nsError.code != NSURLErrorCancelled else { return }
            // WebKit can interrupt navigation when policy deliberately switches to a download.
            guard !(nsError.domain == "WebKitErrorDomain" && nsError.code == 102) else { return }
            let tlsErrors = [NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateHasBadDate,
                             NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasUnknownRoot,
                             NSURLErrorServerCertificateNotYetValid]
            let text = tlsErrors.contains(nsError.code)
                ? "HTTPS 证书验证失败。请在电脑核对工作台 CA，安装到 iPad 并开启完全信任后重连。"
                : "暂时无法连接。请确认电脑服务正在运行、设备处于同一局域网并已允许本机网络访问。"
            model?.status(.failed(text), from: webView)
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == Self.downloadHandlerName, message.frameInfo.isMainFrame,
                  let webView = message.webView, isCurrent(webView), model?.phase == .ready,
                  let currentURL = webView.url, address.contains(currentURL) else { return }
            let origin = message.frameInfo.securityOrigin
            guard origin.protocol == "https", origin.host == address.host, origin.port == 8766,
                  let body = message.body as? [String: Any],
                  let filename = body["filename"] as? String, !filename.isEmpty, filename.utf8.count <= 512,
                  let mime = body["mime"] as? String, mime.utf8.count <= 128,
                  let encoded = body["data"] as? String, let data = DownloadRules.decode(encoded) else {
                model?.error = "文件格式无效或超过 32 MiB 的应用分享限制。"
                return
            }
            guard model?.sharedFile == nil else { return }
            var directory: URL?
            do {
                let created = try SessionModel.newDownloadDirectory()
                directory = created
                let url = created.appendingPathComponent(DownloadRules.safeFileName(filename), isDirectory: false)
                try data.write(to: url, options: [.atomic, .completeFileProtection])
                model?.share(SharedFile(url: url, directory: created))
            } catch {
                if let directory { try? FileManager.default.removeItem(at: directory) }
                model?.error = "无法准备下载文件，请重试。"
            }
        }

        func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
            download.delegate = self
            model?.status(.ready, from: webView)
        }

        func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
            download.delegate = self
            model?.status(.ready, from: webView)
        }

        func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                      suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
            guard model?.address == address, let url = response.url, address.permitsDownload(url),
                  pendingDownloads.count < 2, response.expectedContentLength <= Int64(DownloadRules.maximumBytes) else {
                completionHandler(nil)
                model?.error = "无法保存该文件或文件超过 32 MiB 的应用分享限制。"
                return
            }
            do {
                let directory = try SessionModel.newDownloadDirectory()
                let file = directory.appendingPathComponent(DownloadRules.safeFileName(suggestedFilename))
                pendingDownloads[ObjectIdentifier(download)] = SharedFile(url: file, directory: directory)
                completionHandler(file)
            } catch {
                completionHandler(nil)
                model?.error = "无法准备下载文件。"
            }
        }

        func download(_ download: WKDownload, willPerformHTTPRedirection response: HTTPURLResponse,
                      newRequest request: URLRequest, decisionHandler: @escaping (WKDownload.RedirectPolicy) -> Void) {
            let permitted = request.url.map(address.contains) ?? false
            decisionHandler(permitted ? .allow : .cancel)
        }

        func download(_ download: WKDownload, didReceive challenge: URLAuthenticationChallenge,
                      completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            completionHandler(.performDefaultHandling, nil)
        }

        func downloadDidFinish(_ download: WKDownload) {
            guard let file = pendingDownloads.removeValue(forKey: ObjectIdentifier(download)) else { return }
            let size = (try? file.url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? Int.max
            guard model?.address == address, size <= DownloadRules.maximumBytes else {
                try? FileManager.default.removeItem(at: file.directory)
                model?.error = "下载文件超出应用分享限制。"
                return
            }
            model?.share(file)
        }

        func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
            if let file = pendingDownloads.removeValue(forKey: ObjectIdentifier(download)) {
                try? FileManager.default.removeItem(at: file.directory)
            }
            model?.error = "下载未完成，请重试。"
        }

        func discardDownloads() {
            for file in pendingDownloads.values { try? FileManager.default.removeItem(at: file.directory) }
            pendingDownloads.removeAll()
        }
    }
}
