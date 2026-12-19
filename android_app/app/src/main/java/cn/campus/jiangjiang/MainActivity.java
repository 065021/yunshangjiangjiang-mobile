package cn.campus.jiangjiang;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ClipData;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.Color;
import android.net.Uri;
import android.net.http.SslError;
import android.os.Bundle;
import android.os.Message;
import android.text.InputType;
import android.util.Base64;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.webkit.CookieManager;
import android.webkit.SslErrorHandler;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;

import androidx.core.content.FileProvider;
import androidx.webkit.WebViewCompat;
import androidx.webkit.WebViewFeature;

import org.json.JSONObject;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.Collections;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public final class MainActivity extends Activity {
    private static final int UPLOAD = 110, SAVE = 111;
    private static final long MAX_BYTES = 64L * 1024 * 1024;
    private static final int CHUNK_BYTES = 256 * 1024;
    private static final String BRIDGE = "CampusNativeDownload";
    private final ExecutorService writer = Executors.newSingleThreadExecutor();
    private SharedPreferences preferences;
    private LinearLayout root;
    private WebView web;
    private TextView addressLabel;
    private String origin;
    private ValueCallback<Uri[]> uploadCallback;
    private boolean failed, bridgeReady;
    private Transfer transfer;
    private Download staged;

    private static final class Download {
        final File file;
        final String filename, mime;
        Download(File file, String filename, String mime) {
            this.file = file; this.filename = filename; this.mime = mime;
        }
    }

    private static final class Transfer {
        final String id;
        final Download download;
        final long expected;
        final OutputStream out;
        int next;
        long written;
        Transfer(String id, Download download, long expected) throws Exception {
            this.id = id; this.download = download; this.expected = expected;
            out = new FileOutputStream(download.file);
        }
    }

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        preferences = getSharedPreferences("campus_connection", MODE_PRIVATE);
        cleanupExports();
        root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        setContentView(root);
        String remembered = normalizeAddress(preferences.getString("origin", ""));
        if (remembered == null) showConnection("", "首次使用，请先连接电脑工作台。");
        else connect(remembered);
    }

    /** The desktop listener only accepts RFC1918 IPv4 addresses at HTTPS 8766. */
    static String normalizeAddress(String input) { return NetworkAddress.normalize(input); }

    private boolean sameOrigin(Uri uri) {
        if (origin == null || uri == null || uri.getUserInfo() != null) return false;
        return "https".equalsIgnoreCase(uri.getScheme()) && uri.getPort() == 8766
                && origin.equals("https://" + uri.getHost() + ":8766");
    }

    private int dp(int value) { return Math.round(value * getResources().getDisplayMetrics().density); }

    private TextView label(String value, int size) {
        TextView view = new TextView(this);
        view.setText(value); view.setTextSize(size); view.setPadding(0, dp(8), 0, dp(8));
        return view;
    }

    private void showConnection(String current, String message) {
        destroyWeb();
        root.removeAllViews();
        LinearLayout panel = new LinearLayout(this);
        panel.setOrientation(LinearLayout.VERTICAL);
        panel.setPadding(dp(24), dp(22), dp(24), dp(24));
        root.addView(panel, new LinearLayout.LayoutParams(-1, -1));
        panel.addView(label("云上江江", 30));
        panel.addView(label(message, 15));
        panel.addView(label("电脑端保持运行，手机和电脑连到同一个可信网络。先在电脑系统设置下载本机 CA 证书，再通过一加系统设置安装为 CA 证书。应用会验证 HTTPS 证书。", 14));
        EditText input = new EditText(this);
        input.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
        input.setSingleLine(true);
        input.setHint("192.168.1.101 或 https://192.168.1.101:8766");
        input.setText(current);
        panel.addView(input, new LinearLayout.LayoutParams(-1, -2));
        Button start = new Button(this);
        start.setText("连接电脑工作台");
        panel.addView(start, new LinearLayout.LayoutParams(-1, -2));
        start.setOnClickListener(v -> {
            String next = normalizeAddress(input.getText().toString());
            if (next == null) { input.setError("仅支持局域网 IPv4 的 HTTPS 8766 地址"); return; }
            connect(next);
        });
        panel.addView(label("连接后在网页内输入电脑提供的配对信息。数据、AI 设置和定时任务由同一台电脑管理。", 14));
    }

    private void connect(String next) {
        destroyWeb();
        root.removeAllViews();
        String previous = preferences.getString("origin", "");
        origin = next;
        if (!previous.isEmpty() && !previous.equals(next)) CookieManager.getInstance().removeAllCookies(null);
        preferences.edit().putString("origin", next).apply();
        failed = false;
        LinearLayout bar = new LinearLayout(this);
        bar.setOrientation(LinearLayout.HORIZONTAL);
        bar.setGravity(Gravity.CENTER_VERTICAL);
        bar.setPadding(dp(12), 0, dp(6), 0);
        addressLabel = label("云上江江 · " + Uri.parse(origin).getHost(), 13);
        addressLabel.setSingleLine(true);
        bar.addView(addressLabel, new LinearLayout.LayoutParams(0, -2, 1));
        Button reload = new Button(this);
        reload.setText("重连");
        reload.setOnClickListener(v -> { failed = false; web.loadUrl(origin + "/"); });
        bar.addView(reload, new LinearLayout.LayoutParams(-2, -2));
        Button switchServer = new Button(this);
        switchServer.setText("连接");
        switchServer.setOnClickListener(v -> showConnection(origin, "调整连接地址"));
        bar.addView(switchServer, new LinearLayout.LayoutParams(-2, -2));
        root.addView(bar, new LinearLayout.LayoutParams(-1, -2));
        web = new WebView(this);
        root.addView(web, new LinearLayout.LayoutParams(-1, 0, 1));
        WebView.setWebContentsDebuggingEnabled(false);
        WebSettings settings = web.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(true); // necessary for user-selected content URIs
        settings.setAllowFileAccessFromFileURLs(false);
        settings.setAllowUniversalAccessFromFileURLs(false);
        settings.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        settings.setSupportMultipleWindows(true);
        settings.setJavaScriptCanOpenWindowsAutomatically(false);
        CookieManager.getInstance().setAcceptCookie(true);
        CookieManager.getInstance().setAcceptThirdPartyCookies(web, false);
        if (android.os.Build.VERSION.SDK_INT >= 26) settings.setSafeBrowsingEnabled(true);
        bridgeReady = WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER);
        if (bridgeReady) {
            WebViewCompat.addWebMessageListener(web, BRIDGE, Collections.singleton(origin),
                    (view, message, source, mainFrame, reply) -> {
                        if (view == web && mainFrame && view.getUrl() != null && sameOrigin(source) && sameOrigin(Uri.parse(view.getUrl()))) {
                            receiveDownload(message.getData());
                        }
                    });
        }
        web.setWebViewClient(new WebViewClient() {
            @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest req) {
                if (!req.isForMainFrame()) return !sameOrigin(req.getUrl());
                if (sameOrigin(req.getUrl())) return false;
                if (req.hasGesture()) openExternal(req.getUrl());
                return true;
            }
            @Override public void onReceivedSslError(WebView view, SslErrorHandler handler, SslError error) {
                handler.cancel();
                if (sameOrigin(Uri.parse(error.getUrl()))) showFailure("证书验证失败。请安装电脑工作台的本机 CA，并核对电脑 IP 与证书是否一致。");
            }
            @Override public void onReceivedError(WebView view, WebResourceRequest request, WebResourceError error) {
                if (request.isForMainFrame()) showFailure("电脑工作台连接失败。确认同一网络、电脑服务已启动，并重新连接。");
            }
            @Override public void onReceivedHttpError(WebView view, WebResourceRequest request, WebResourceResponse response) {
                if (request.isForMainFrame() && response.getStatusCode() >= 500) showFailure("电脑工作台暂不可用，请稍后重连。");
            }
            @Override public void onPageFinished(WebView view, String url) {
                if (sameOrigin(Uri.parse(url)) && !failed) CookieManager.getInstance().flush();
            }
        });
        web.setWebChromeClient(new WebChromeClient() {
            @Override public boolean onShowFileChooser(WebView view, ValueCallback<Uri[]> callback, FileChooserParams params) {
                if (web != view || !sameOrigin(Uri.parse(view.getUrl()))) { callback.onReceiveValue(null); return true; }
                if (uploadCallback != null) uploadCallback.onReceiveValue(null);
                uploadCallback = callback;
                try { startActivityForResult(params.createIntent(), UPLOAD); }
                catch (Exception ex) { callback.onReceiveValue(null); uploadCallback = null; notice("没有可用的系统文件选择器"); }
                return true;
            }
            @Override public boolean onCreateWindow(WebView view, boolean dialog, boolean userGesture, Message message) {
                if (!userGesture || view != web || !sameOrigin(Uri.parse(view.getUrl()))) return false;
                WebView popup = new WebView(MainActivity.this);
                popup.getSettings().setJavaScriptEnabled(false);
                popup.getSettings().setAllowFileAccess(false);
                popup.setWebViewClient(new WebViewClient() {
                    @Override public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest req) {
                        if (sameOrigin(req.getUrl())) web.loadUrl(req.getUrl().toString());
                        else openExternal(req.getUrl());
                        root.post(popup::destroy);
                        return true;
                    }
                });
                WebView.WebViewTransport transport = (WebView.WebViewTransport) message.obj;
                transport.setWebView(popup); message.sendToTarget(); return true;
            }
        });
        web.setDownloadListener((url, ua, disposition, mime, length) -> {
            // The normal application export uses the origin-bound JSON bridge. Never hand a private URL to another app.
            notice(bridgeReady ? "请使用工作台的导出按钮保存文件" : "请更新 Android System WebView 后重新下载，或使用浏览器工作台");
        });
        web.loadUrl(origin + "/");
    }

    private void showFailure(String message) {
        if (failed || web == null) return;
        failed = true;
        String current = origin;
        root.post(() -> { if (failed && current.equals(origin)) showConnection(current, message); });
    }

    private void openExternal(Uri uri) {
        if (uri == null || !"https".equalsIgnoreCase(uri.getScheme()) || uri.getHost() == null || uri.getUserInfo() != null) {
            notice("只允许在浏览器打开 HTTPS 资料"); return;
        }
        try { startActivity(new Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE)); }
        catch (Exception ex) { notice("没有可用的浏览器"); }
    }

    private File exportDirectory() {
        File dir = new File(getCacheDir(), "exports");
        if (!dir.exists() && !dir.mkdirs()) throw new IllegalStateException("无法创建导出缓存");
        return dir;
    }

    private String safeFilename(String name) {
        String cleaned = name.replaceAll("[\\\\/:*?\"<>|\\p{Cntrl}]", "_").trim();
        if (cleaned.isEmpty() || cleaned.equals(".") || cleaned.equals("..")) cleaned = "campus-export";
        return cleaned.length() > 150 ? cleaned.substring(0, 150) : cleaned;
    }

    private String safeMime(String mime) {
        return mime.matches("[a-zA-Z0-9.+-]+/[a-zA-Z0-9.+-]+") ? mime : "application/octet-stream";
    }

    private Download createDownload(String filename, String mime) throws Exception {
        String safe = safeFilename(filename);
        int dot = safe.lastIndexOf('.');
        String extension = dot >= 0 && safe.substring(dot + 1).matches("[A-Za-z0-9]{1,12}") ? safe.substring(dot) : ".export";
        return new Download(File.createTempFile("campus-", extension, exportDirectory()), safe, safeMime(mime));
    }

    private void receiveDownload(String raw) {
        if (raw == null || raw.length() > 750000) { notice("导出消息过大"); return; }
        try {
            JSONObject msg = new JSONObject(raw);
            String kind = msg.optString("kind");
            if (kind.isEmpty()) {
                if (staged != null || transfer != null) throw new IllegalStateException();
                byte[] bytes = Base64.decode(msg.getString("data"), Base64.DEFAULT);
                if (bytes.length > 512 * 1024) throw new IllegalArgumentException();
                Download download = createDownload(msg.getString("filename"), msg.optString("mime"));
                try (OutputStream out = new FileOutputStream(download.file)) { out.write(bytes); }
                present(download);
            } else if (kind.equals("begin")) {
                if (transfer != null || staged != null) throw new IllegalStateException();
                String id = msg.getString("id"); long size = msg.getLong("size");
                if (!id.matches("[A-Za-z0-9_-]{8,80}") || size < 0 || size > MAX_BYTES) throw new IllegalArgumentException();
                transfer = new Transfer(id, createDownload(msg.getString("filename"), msg.optString("mime")), size);
            } else {
                if (transfer == null || !transfer.id.equals(msg.getString("id"))) throw new IllegalArgumentException();
                if (kind.equals("chunk")) {
                    int index = msg.getInt("index");
                    byte[] bytes = Base64.decode(msg.getString("data"), Base64.DEFAULT);
                    if (index != transfer.next || bytes.length > CHUNK_BYTES || transfer.written + bytes.length > transfer.expected) throw new IllegalArgumentException();
                    transfer.out.write(bytes); transfer.written += bytes.length; transfer.next++;
                } else if (kind.equals("end")) {
                    if (transfer.written != transfer.expected) throw new IllegalArgumentException();
                    Transfer complete = transfer;
                    complete.out.close(); transfer = null;
                    present(complete.download);
                } else if (kind.equals("cancel")) { abortTransfer(); }
                else throw new IllegalArgumentException();
            }
        } catch (Exception ex) {
            abortTransfer(); notice("导出失败或文件超过 64 MB，请重试或在电脑端导出");
        }
    }

    private void abortTransfer() {
        if (transfer != null) {
            try { transfer.out.close(); } catch (Exception ignored) { }
            transfer.download.file.delete(); transfer = null;
        }
    }

    private void present(Download download) {
        staged = download;
        new AlertDialog.Builder(this).setTitle("文件已准备好").setMessage(download.filename)
                .setPositiveButton("保存", (dialog, which) -> saveDocument(download))
                .setNeutralButton("分享", (dialog, which) -> shareDocument(download))
                .setNegativeButton("取消", (dialog, which) -> discardStaged())
                .setOnCancelListener(dialog -> discardStaged()).show();
    }

    private void saveDocument(Download download) {
        try {
            Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT);
            intent.setType(download.mime).addCategory(Intent.CATEGORY_OPENABLE).putExtra(Intent.EXTRA_TITLE, download.filename);
            startActivityForResult(intent, SAVE);
        } catch (Exception ex) { notice("无法打开系统保存窗口"); discardStaged(); }
    }

    private void shareDocument(Download download) {
        try {
            Uri uri = FileProvider.getUriForFile(this, getPackageName() + ".exports", download.file, download.filename);
            Intent intent = new Intent(Intent.ACTION_SEND).setType(download.mime).putExtra(Intent.EXTRA_STREAM, uri);
            intent.setClipData(ClipData.newRawUri(download.filename, uri));
            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            startActivity(Intent.createChooser(intent, "分享导出的资料"));
            staged = null; // receiver reads the temporary copy; clean on future startup
        } catch (Exception ex) { notice("分享失败"); discardStaged(); }
    }

    private void discardStaged() {
        if (staged != null) { staged.file.delete(); staged = null; }
    }

    @Override protected void onActivityResult(int request, int result, Intent data) {
        super.onActivityResult(request, result, data);
        if (request == UPLOAD && uploadCallback != null) {
            Uri[] selection = WebChromeClient.FileChooserParams.parseResult(result, data);
            if (selection != null) for (Uri uri : selection) if (!"content".equals(uri.getScheme())) { selection = null; break; }
            uploadCallback.onReceiveValue(selection); uploadCallback = null;
        } else if (request == SAVE && staged != null) {
            Download download = staged; staged = null;
            if (result != RESULT_OK || data == null || data.getData() == null) { download.file.delete(); return; }
            Uri target = data.getData();
            writer.execute(() -> {
                try (InputStream in = new FileInputStream(download.file); OutputStream out = getContentResolver().openOutputStream(target)) {
                    if (out == null) throw new IllegalStateException();
                    byte[] buffer = new byte[64 * 1024]; int count;
                    while ((count = in.read(buffer)) != -1) out.write(buffer, 0, count);
                    runOnUiThread(() -> notice("文件已保存"));
                } catch (Exception ex) { runOnUiThread(() -> notice("文件保存失败")); }
                finally { download.file.delete(); }
            });
        }
    }

    private void cleanupExports() {
        File[] files = exportDirectory().listFiles();
        if (files != null) for (File file : files) if (file.isFile() && System.currentTimeMillis() - file.lastModified() > 86400000L) file.delete();
    }

    private void notice(String message) { Toast.makeText(this, message, Toast.LENGTH_LONG).show(); }

    private void destroyWeb() {
        abortTransfer(); discardStaged();
        if (uploadCallback != null) { uploadCallback.onReceiveValue(null); uploadCallback = null; }
        if (web != null) {
            if (bridgeReady) WebViewCompat.removeWebMessageListener(web, BRIDGE);
            web.stopLoading(); ((ViewGroup) web.getParent()).removeView(web); web.destroy(); web = null;
        }
    }

    @Override public void onBackPressed() {
        if (web != null && web.canGoBack()) web.goBack();
        else super.onBackPressed();
    }

    @Override protected void onDestroy() {
        destroyWeb(); writer.shutdown(); super.onDestroy();
    }
}
