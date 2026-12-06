package com.tarekmarket.app.admin;

import android.Manifest;
import android.app.DownloadManager;
import android.content.ActivityNotFoundException;
import android.content.ContentValues;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Bitmap;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.Uri;
import android.net.http.SslError;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;
import android.provider.MediaStore;
import android.util.Base64;
import android.util.Log;
import android.view.View;
import android.webkit.CookieManager;
import android.webkit.DownloadListener;
import android.webkit.JavascriptInterface;
import android.webkit.MimeTypeMap;
import android.webkit.SslErrorHandler;
import android.webkit.URLUtil;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.TextView;
import android.widget.Toast;

import androidx.activity.ComponentActivity;
import androidx.activity.OnBackPressedCallback;
import androidx.activity.result.ActivityResultLauncher;
import androidx.activity.result.contract.ActivityResultContracts;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.swiperefreshlayout.widget.SwipeRefreshLayout;

import java.io.File;
import java.io.FileOutputStream;
import java.io.OutputStream;
import java.util.ArrayList;
import java.util.List;

/**
 * غلاف أندرويد صغير للوحة إدارة لاقينو: يفتح https://laqino.tech/admin.html
 * داخل WebView مضبوط للموبايل، وبيقفل الشاشة لو النت قطع بدل صفحة الخطأ بتاعة المتصفح.
 */
public class MainActivity extends ComponentActivity {

    private static final String TAG = "LaqinoAdmin";
    private static final String START_URL = "https://laqino.tech/admin.html";
    private static final String HOST = "laqino.tech";
    private static final String HOST_WWW = "www.laqino.tech";
    static final String EXTRA_TAB = "admin_tab";

    /** يبلّغ الأبلكيشن بتوكن جلسة الإدارة (sessionStorage 'at') كل ما يتغيّر — تسجيل/خروج. */
    private static final String AUTH_HOOK = """
            (function () {
              if (window.__laqinoAdminAuthHook) return;
              window.__laqinoAdminAuthHook = true;
              var last = null;
              function push() {
                try {
                  var t = sessionStorage.getItem('at') || '';
                  if (t !== last && window.LaqinoAdmin && window.LaqinoAdmin.auth) {
                    last = t;
                    window.LaqinoAdmin.auth(t);
                  }
                } catch (e) {}
              }
              push();
              setInterval(push, 3000);
            })();
            """;

    private static final String BLOB_DOWNLOAD_SHIM = """
            (function () {
              if (window.__laqinoAdminDownloadHook) return;
              window.__laqinoAdminDownloadHook = true;
              function send(href, name) {
                try {
                  fetch(href).then(function (r) { return r.blob(); }).then(function (b) {
                    var reader = new FileReader();
                    reader.onloadend = function () {
                      if (window.LaqinoAdmin && window.LaqinoAdmin.saveDataUrl) {
                        window.LaqinoAdmin.saveDataUrl(String(reader.result), name || 'download');
                      }
                    };
                    reader.readAsDataURL(b);
                  }).catch(function () {});
                } catch (e) {}
              }
              function blobName(a) {
                return (a.getAttribute && a.getAttribute('download')) || 'download';
              }
              document.addEventListener('click', function (e) {
                var a = e.target && e.target.closest ? e.target.closest('a[download]') : null;
                if (!a) return;
                var href = a.href || '';
                if (href.indexOf('blob:') !== 0) return;
                e.preventDefault();
                e.stopPropagation();
                send(href, blobName(a));
              }, true);
              var origClick = HTMLAnchorElement.prototype.click;
              HTMLAnchorElement.prototype.click = function () {
                var href = this.href || '';
                if (href.indexOf('blob:') === 0) {
                  send(href, blobName(this));
                  return;
                }
                return origClick.apply(this, arguments);
              };
            })();
            """;

    private WebView web;
    private SwipeRefreshLayout swipe;
    private ProgressBar progress;
    private LinearLayout errorPanel;
    private TextView errorText;

    private ValueCallback<Uri[]> pendingFileCallback;
    private long lastBackMs = 0L;
    private String pendingTab;

    private String pendingDownloadUrl;
    private String pendingDownloadUserAgent;
    private String pendingDownloadDisposition;
    private String pendingDownloadMime;

    private byte[] pendingBytes;
    private String pendingBytesName;
    private String pendingBytesMime;

    private final ActivityResultLauncher<Intent> filePicker =
            registerForActivityResult(new ActivityResultContracts.StartActivityForResult(), result -> {
                ValueCallback<Uri[]> callback = pendingFileCallback;
                pendingFileCallback = null;
                if (callback == null) return;
                Uri[] uris = null;
                Intent data = result.getData();
                if (result.getResultCode() == RESULT_OK && data != null) {
                    if (data.getClipData() != null) {
                        int count = data.getClipData().getItemCount();
                        uris = new Uri[count];
                        for (int i = 0; i < count; i++) {
                            uris[i] = data.getClipData().getItemAt(i).getUri();
                        }
                    } else if (data.getData() != null) {
                        uris = new Uri[]{data.getData()};
                    }
                }
                callback.onReceiveValue(uris);
            });

    private final ActivityResultLauncher<String> notificationsPermission =
            registerForActivityResult(new ActivityResultContracts.RequestPermission(), granted -> {
            });

    private final ActivityResultLauncher<String> storagePermission =
            registerForActivityResult(new ActivityResultContracts.RequestPermission(), granted -> {
                if (!granted) {
                    toast(getString(R.string.storage_needed));
                    pendingDownloadUrl = null;
                    pendingBytes = null;
                    return;
                }
                if (pendingDownloadUrl != null) {
                    startDownload(pendingDownloadUrl, pendingDownloadUserAgent,
                            pendingDownloadDisposition, pendingDownloadMime);
                    pendingDownloadUrl = null;
                } else if (pendingBytes != null) {
                    saveBytes(pendingBytesName, pendingBytesMime, pendingBytes);
                    pendingBytes = null;
                }
            });

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_main);

        web = findViewById(R.id.web);
        swipe = findViewById(R.id.swipe);
        progress = findViewById(R.id.progress);
        errorPanel = findViewById(R.id.error_panel);
        errorText = findViewById(R.id.error_text);
        Button retry = findViewById(R.id.retry);

        applyWindowInsets(findViewById(R.id.root));
        configureWebView();
        Notifications.ensureChannel(this);
        pendingTab = getIntent() == null ? null : getIntent().getStringExtra(EXTRA_TAB);
        askNotificationPermission();

        swipe.setColorSchemeColors(getColor(R.color.brand_orange));
        swipe.setOnRefreshListener(() -> {
            if (!isOnline()) {
                swipe.setRefreshing(false);
                showError(getString(R.string.offline_title));
                return;
            }
            hideError();
            web.reload();
        });

        retry.setOnClickListener(v -> {
            if (!isOnline()) {
                toast(getString(R.string.offline_title));
                return;
            }
            hideError();
            web.loadUrl(START_URL);
        });

        getOnBackPressedDispatcher().addCallback(this, new OnBackPressedCallback(true) {
            @Override
            public void handleOnBackPressed() {
                if (web != null && web.canGoBack()) {
                    web.goBack();
                    return;
                }
                long now = System.currentTimeMillis();
                if (now - lastBackMs < 2000L) {
                    finish();
                    return;
                }
                lastBackMs = now;
                toast(getString(R.string.exit_hint));
            }
        });

        if (savedInstanceState == null) {
            if (isOnline()) {
                web.loadUrl(START_URL);
            } else {
                showError(getString(R.string.offline_title));
            }
        }
    }

    private void askNotificationPermission() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return;
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            notificationsPermission.launch(Manifest.permission.POST_NOTIFICATIONS);
        }
    }

    private void openPendingTab() {
        if (pendingTab == null || web == null) return;
        final String tab = pendingTab.replace("'", "");
        pendingTab = null;
        web.evaluateJavascript("(function(){try{gotoTab('" + tab + "')}catch(e){}})();", null);
    }

    private void applyWindowInsets(View root) {
        ViewCompat.setOnApplyWindowInsetsListener(root, (view, insets) -> {
            androidx.core.graphics.Insets bars = insets.getInsets(
                    WindowInsetsCompat.Type.systemBars() | WindowInsetsCompat.Type.displayCutout());
            view.setPadding(bars.left, bars.top, bars.right, bars.bottom);
            return insets;
        });
        ViewCompat.requestApplyInsets(root);
    }

    @SuppressWarnings("SetJavaScriptEnabled")
    private void configureWebView() {
        WebSettings settings = web.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setDatabaseEnabled(true);
        settings.setUseWideViewPort(true);
        settings.setLoadWithOverviewMode(false);
        settings.setBuiltInZoomControls(false);
        settings.setDisplayZoomControls(false);
        settings.setSupportZoom(true);
        settings.setCacheMode(WebSettings.LOAD_DEFAULT);
        settings.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(true);
        settings.setGeolocationEnabled(false);
        settings.setSupportMultipleWindows(false);
        settings.setJavaScriptCanOpenWindowsAutomatically(false);
        settings.setMediaPlaybackRequiresUserGesture(true);
        settings.setUserAgentString(settings.getUserAgentString() + " LaqinoAdminApp/1.0");

        CookieManager cookies = CookieManager.getInstance();
        cookies.setAcceptCookie(true);
        cookies.setAcceptThirdPartyCookies(web, false);

        web.setBackgroundColor(getColor(R.color.page_bg));
        web.addJavascriptInterface(new DownloadBridge(), "LaqinoAdmin");
        web.setWebViewClient(new AdminWebViewClient());
        web.setWebChromeClient(new AdminChromeClient());
        web.setDownloadListener(new AdminDownloadListener());
    }

    private final class AdminWebViewClient extends WebViewClient {
        @Override
        public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
            Uri uri = request.getUrl();
            String scheme = uri.getScheme() == null ? "" : uri.getScheme().toLowerCase();
            String host = uri.getHost() == null ? "" : uri.getHost().toLowerCase();
            if (("https".equals(scheme) || "http".equals(scheme))
                    && (HOST.equals(host) || HOST_WWW.equals(host))) {
                return false;
            }
            openExternally(uri);
            return true;
        }

        @Override
        public void onPageStarted(WebView view, String url, Bitmap favicon) {
            progress.setVisibility(View.VISIBLE);
            progress.setProgress(0);
        }

        @Override
        public void onPageFinished(WebView view, String url) {
            progress.setVisibility(View.GONE);
            swipe.setRefreshing(false);
            CookieManager.getInstance().flush();
            view.evaluateJavascript(BLOB_DOWNLOAD_SHIM, null);
            view.evaluateJavascript(AUTH_HOOK, null);
            openPendingTab();
        }

        @Override
        public void onReceivedError(WebView view, WebResourceRequest request, WebResourceError error) {
            if (request != null && request.isForMainFrame()) {
                progress.setVisibility(View.GONE);
                swipe.setRefreshing(false);
                showError(getString(R.string.offline_title));
            }
        }

        @Override
        public void onReceivedSslError(WebView view, SslErrorHandler handler, SslError error) {
            handler.cancel();
            showError(getString(R.string.ssl_error));
        }
    }

    private final class AdminChromeClient extends WebChromeClient {
        @Override
        public void onProgressChanged(WebView view, int newProgress) {
            progress.setProgress(newProgress);
            progress.setVisibility(newProgress >= 100 ? View.GONE : View.VISIBLE);
        }

        @Override
        public boolean onShowFileChooser(WebView view, ValueCallback<Uri[]> callback,
                                         FileChooserParams params) {
            if (pendingFileCallback != null) {
                pendingFileCallback.onReceiveValue(null);
            }
            pendingFileCallback = callback;
            try {
                filePicker.launch(buildFileChooserIntent(params));
            } catch (ActivityNotFoundException e) {
                pendingFileCallback = null;
                toast(getString(R.string.no_app));
                return false;
            }
            return true;
        }
    }

    private Intent buildFileChooserIntent(WebChromeClient.FileChooserParams params) {
        Intent intent = new Intent(Intent.ACTION_GET_CONTENT);
        intent.addCategory(Intent.CATEGORY_OPENABLE);
        if (params != null && params.getMode() == WebChromeClient.FileChooserParams.MODE_OPEN_MULTIPLE) {
            intent.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true);
        }
        List<String> mimes = new ArrayList<>();
        boolean anyType = false;
        String[] acceptTypes = params == null ? null : params.getAcceptTypes();
        if (acceptTypes != null) {
            for (String raw : acceptTypes) {
                if (raw == null) continue;
                String type = raw.trim();
                if (type.isEmpty()) continue;
                if (type.startsWith(".")) {
                    String mime = MimeTypeMap.getSingleton()
                            .getMimeTypeFromExtension(type.substring(1).toLowerCase());
                    if (mime == null) {
                        anyType = true;
                    } else if (!mimes.contains(mime)) {
                        mimes.add(mime);
                    }
                } else if (type.contains("/")) {
                    if ("*/*".equals(type)) {
                        anyType = true;
                    } else if (!mimes.contains(type)) {
                        mimes.add(type);
                    }
                } else {
                    anyType = true;
                }
            }
        }
        if (anyType || mimes.isEmpty()) {
            intent.setType("*/*");
        } else if (mimes.size() == 1) {
            intent.setType(mimes.get(0));
        } else {
            intent.setType("*/*");
            intent.putExtra(Intent.EXTRA_MIME_TYPES, mimes.toArray(new String[0]));
        }
        return intent;
    }

    private final class AdminDownloadListener implements DownloadListener {
        @Override
        public void onDownloadStart(String url, String userAgent, String contentDisposition,
                                    String mimeType, long contentLength) {
            if (url == null) return;
            if (url.startsWith("data:")) {
                saveDataUrl(url, URLUtil.guessFileName(url, contentDisposition, mimeType));
                return;
            }
            if (needsStoragePermission()) {
                pendingDownloadUrl = url;
                pendingDownloadUserAgent = userAgent;
                pendingDownloadDisposition = contentDisposition;
                pendingDownloadMime = mimeType;
                storagePermission.launch(Manifest.permission.WRITE_EXTERNAL_STORAGE);
                return;
            }
            startDownload(url, userAgent, contentDisposition, mimeType);
        }
    }

    private boolean needsStoragePermission() {
        return Build.VERSION.SDK_INT <= Build.VERSION_CODES.P
                && checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE)
                != PackageManager.PERMISSION_GRANTED;
    }

    private void startDownload(String url, String userAgent, String contentDisposition, String mimeType) {
        try {
            String fileName = URLUtil.guessFileName(url, contentDisposition, mimeType);
            DownloadManager.Request request = new DownloadManager.Request(Uri.parse(url));
            if (userAgent != null) {
                request.addRequestHeader("User-Agent", userAgent);
            }
            String cookie = CookieManager.getInstance().getCookie(url);
            if (cookie != null) {
                request.addRequestHeader("Cookie", cookie);
            }
            if (mimeType != null && !mimeType.isEmpty()) {
                request.setMimeType(mimeType);
            }
            request.setTitle(fileName);
            request.setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED);
            request.setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, fileName);
            DownloadManager manager = (DownloadManager) getSystemService(Context.DOWNLOAD_SERVICE);
            if (manager == null) {
                toast(getString(R.string.download_failed));
                return;
            }
            manager.enqueue(request);
            toast(getString(R.string.download_started));
        } catch (Exception e) {
            Log.w(TAG, "startDownload failed", e);
            toast(getString(R.string.download_failed));
        }
    }

    private final class DownloadBridge {
        @JavascriptInterface
        public void saveDataUrl(String dataUrl, String fileName) {
            MainActivity.this.saveDataUrl(dataUrl, fileName);
        }

        @JavascriptInterface
        public void auth(String sessionToken) {
            runOnUiThread(() -> FcmRegistrar.onAuthToken(MainActivity.this, sessionToken));
        }
    }

    private void saveDataUrl(String dataUrl, String fileName) {
        try {
            int comma = dataUrl.indexOf(',');
            if (comma < 0) {
                toast(getString(R.string.download_failed));
                return;
            }
            String meta = dataUrl.substring(5, comma);
            String payload = dataUrl.substring(comma + 1);
            byte[] bytes;
            if (meta.contains(";base64")) {
                bytes = Base64.decode(payload, Base64.DEFAULT);
            } else {
                bytes = Uri.decode(payload).getBytes("UTF-8");
            }
            String mime = meta.split(";")[0];
            if (mime == null || mime.isEmpty()) {
                mime = "application/octet-stream";
            }
            String safeName = (fileName == null || fileName.trim().isEmpty()) ? "laqino-download" : fileName;
            if (needsStoragePermission()) {
                pendingBytes = bytes;
                pendingBytesName = safeName;
                pendingBytesMime = mime;
                storagePermission.launch(Manifest.permission.WRITE_EXTERNAL_STORAGE);
                return;
            }
            saveBytes(safeName, mime, bytes);
        } catch (Exception e) {
            Log.w(TAG, "saveDataUrl failed", e);
            toast(getString(R.string.download_failed));
        }
    }

    private void saveBytes(String fileName, String mime, byte[] bytes) {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                ContentValues values = new ContentValues();
                values.put(MediaStore.Downloads.DISPLAY_NAME, fileName);
                values.put(MediaStore.Downloads.MIME_TYPE, mime);
                values.put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/Laqino");
                Uri uri = getContentResolver().insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values);
                if (uri == null) {
                    throw new IllegalStateException("MediaStore insert returned null");
                }
                try (OutputStream out = getContentResolver().openOutputStream(uri)) {
                    if (out == null) {
                        throw new IllegalStateException("MediaStore stream is null");
                    }
                    out.write(bytes);
                }
            } else {
                File dir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS);
                if (dir != null && !dir.exists()) {
                    //noinspection ResultOfMethodCallIgnored
                    dir.mkdirs();
                }
                File target = new File(dir, fileName);
                try (OutputStream out = new FileOutputStream(target)) {
                    out.write(bytes);
                }
                sendBroadcast(new Intent(Intent.ACTION_MEDIA_SCANNER_SCAN_FILE, Uri.fromFile(target)));
            }
            toast(getString(R.string.download_saved));
        } catch (Exception e) {
            Log.w(TAG, "saveBytes failed", e);
            toast(getString(R.string.download_failed));
        }
    }

    private void openExternally(Uri uri) {
        try {
            Intent intent = new Intent(Intent.ACTION_VIEW, uri);
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            startActivity(intent);
        } catch (ActivityNotFoundException e) {
            toast(getString(R.string.no_app));
        }
    }

    private boolean isOnline() {
        ConnectivityManager manager = (ConnectivityManager) getSystemService(Context.CONNECTIVITY_SERVICE);
        if (manager == null) return true;
        Network network = manager.getActiveNetwork();
        if (network == null) return false;
        NetworkCapabilities capabilities = manager.getNetworkCapabilities(network);
        return capabilities != null
                && capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET);
    }

    private void showError(String message) {
        errorText.setText(message);
        errorPanel.setVisibility(View.VISIBLE);
        progress.setVisibility(View.GONE);
        web.setVisibility(View.GONE);
    }

    private void hideError() {
        errorPanel.setVisibility(View.GONE);
        web.setVisibility(View.VISIBLE);
    }

    private void toast(String message) {
        runOnUiThread(() -> Toast.makeText(MainActivity.this, message, Toast.LENGTH_SHORT).show());
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        if (intent != null && intent.getStringExtra(EXTRA_TAB) != null) {
            pendingTab = intent.getStringExtra(EXTRA_TAB);
            openPendingTab();
        }
    }

    @Override
    protected void onPause() {
        super.onPause();
        CookieManager.getInstance().flush();
        if (web != null) web.onPause();
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (web != null) web.onResume();
    }

    @Override
    protected void onDestroy() {
        if (web != null) {
            web.setWebChromeClient(null);
            web.destroy();
            web = null;
        }
        super.onDestroy();
    }
}
