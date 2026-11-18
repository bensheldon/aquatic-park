package home.portal.frame;

import android.annotation.SuppressLint;
import android.content.Context;
import android.graphics.Color;
import android.os.Handler;
import android.os.Looper;
import android.webkit.WebChromeClient;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;

/**
 * Muted live video from the South End Rowing Club webcam at Aquatic Park
 * (https://serc.com/webcam). That page embeds a YouTube live stream; we embed the same
 * stream directly. Loaded with serc.com as the base URL so YouTube sees a normal embed
 * origin. Reloads every 30 minutes in case the stream restarts.
 */
final class WebcamView extends WebView {
  static final String YOUTUBE_ID = "SRke6xyWHwU";
  private static final long RELOAD_MS = 30 * 60_000;
  private final Handler handler = new Handler(Looper.getMainLooper());
  private final Runnable reload = this::load;

  @SuppressLint("SetJavaScriptEnabled")
  WebcamView(Context c) {
    super(c);
    setBackgroundColor(Color.BLACK);
    WebSettings s = getSettings();
    s.setJavaScriptEnabled(true);
    s.setMediaPlaybackRequiresUserGesture(false);
    s.setDomStorageEnabled(true);
    setWebViewClient(new WebViewClient());
    setWebChromeClient(new WebChromeClient());
    setVerticalScrollBarEnabled(false);
    setHorizontalScrollBarEnabled(false);
    // The frame isn't for browsing: ignore touches so taps don't open YouTube.
    setOnTouchListener((v, e) -> true);
    load();
  }

  private void load() {
    handler.removeCallbacks(reload);
    String html = "<!doctype html><html><head><meta name=viewport content='width=device-width,initial-scale=1'>"
        + "<style>html,body{margin:0;height:100%;background:#000;overflow:hidden}"
        + "iframe{border:0;width:100%;height:100%}</style></head><body>"
        + "<iframe src='https://www.youtube.com/embed/" + YOUTUBE_ID
        + "?autoplay=1&mute=1&controls=0&playsinline=1&rel=0&modestbranding=1'"
        + " allow='autoplay; encrypted-media'></iframe></body></html>";
    loadDataWithBaseURL("https://serc.com/webcam", html, "text/html", "UTF-8", null);
    handler.postDelayed(reload, RELOAD_MS);
  }

  @Override
  public void destroy() {
    handler.removeCallbacksAndMessages(null);
    super.destroy();
  }
}
