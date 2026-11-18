package home.portal.frame;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Color;
import android.os.Handler;
import android.os.Looper;
import android.widget.ImageView;

import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * South End Rowing Club rooftop webcam at Aquatic Park (https://serc.com/webcam), as a
 * still image refreshed every minute. The live video is a YouTube stream, which the
 * Portal's WebView can't play (it gets redirected to m.youtube.com, which refuses to be
 * framed). YouTube's live thumbnail updates every few minutes and is a plain JPEG.
 */
final class WebcamView extends android.widget.FrameLayout {
  static final String YOUTUBE_ID = "SRke6xyWHwU";
  private static final String IMAGE_URL = "https://i.ytimg.com/vi/" + YOUTUBE_ID + "/hqdefault_live.jpg";
  private static final long REFRESH_MS = 60_000;

  private final Handler handler = new Handler(Looper.getMainLooper());
  private final ExecutorService io = Executors.newSingleThreadExecutor();
  private final Runnable refresh = this::refresh;
  private Bitmap shown;
  private Runnable onTap;

  void setOnTap(Runnable r) { onTap = r; }

  private final ImageView still;
  private final android.webkit.WebView video;

  @android.annotation.SuppressLint("SetJavaScriptEnabled")
  WebcamView(Context c) {
    super(c);
    setBackgroundColor(Color.BLACK);
    // Still frame underneath (fallback); live video WebView on top once it plays.
    still = new ImageView(c);
    still.setScaleType(ImageView.ScaleType.CENTER_CROP);
    video = new android.webkit.WebView(c);
    video.setBackgroundColor(Color.TRANSPARENT);
    android.webkit.WebSettings ws = video.getSettings();
    ws.setJavaScriptEnabled(true);
    ws.setDomStorageEnabled(true);
    ws.setMediaPlaybackRequiresUserGesture(false);
    // A desktop UA keeps YouTube from redirecting the embed to m.youtube.com.
    ws.setUserAgentString("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 "
        + "(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36");
    video.setWebViewClient(new android.webkit.WebViewClient());
    video.setWebChromeClient(new android.webkit.WebChromeClient() {
      @Override public boolean onConsoleMessage(android.webkit.ConsoleMessage m) {
        android.util.Log.i("Webcam", "console: " + m.message());
        return true;
      }
    });
    // Taps go to onTap; YouTube itself never gets them.
    video.setOnTouchListener((v, e) -> true);
    addView(video, new LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT));
    // The Portal's WebView decodes the video but never puts new frames on screen, so we
    // copy frames out of the <video> element (it's an MSE blob, same-origin, so the canvas
    // isn't tainted) and show them here, on top of the WebView.
    addView(still, new LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT));
    still.setOnTouchListener((v, e) -> {
      if (e.getActionMasked() == android.view.MotionEvent.ACTION_UP && onTap != null) onTap.run();
      return true;
    });
    loadVideo();
  }

  private static final String EMBED_URL = "https://www.youtube.com/embed/" + YOUTUBE_ID
      + "?autoplay=1&mute=1&controls=0&playsinline=1&rel=0&modestbranding=1";
  /** Check every minute that the video is advancing; reload if it stalled. */
  private static final long WATCHDOG_MS = 60_000;
  /** Reload anyway every few hours: long-running live players drift or freeze. */
  private static final long FORCE_RELOAD_MS = 3 * 60 * 60_000L;
  private double lastTime = -2;
  private int stalls;
  private long loadedAt;
  private final Runnable watchdog = this::checkVideo;

  private void loadVideo() {
    java.util.Map<String, String> h = new java.util.HashMap<>();
    h.put("Referer", "https://serc.com/");
    video.loadUrl(EMBED_URL, h);
    loadedAt = System.currentTimeMillis();
    lastTime = -2;
    stalls = 0;
    handler.removeCallbacks(watchdog);
    handler.postDelayed(watchdog, WATCHDOG_MS);
    handler.removeCallbacks(grab);
    handler.postDelayed(grab, grabMs());
  }

  /** Frame copy rate (~2 fps; the camera scene changes slowly). */
  private static final long GRAB_MS = 1000;
  /** Faster copying while shown big (the WebView handles ~4 fps at 640 px). */
  private static final long GRAB_MS_BIG = 125;
  private boolean big;

  void setBig(boolean b) { big = b; }

  private long grabMs() { return big ? GRAB_MS_BIG : GRAB_MS; }
  private long grabStarted;
  private int frames;
  private boolean grabbing;
  private final Runnable grab = this::grabFrame;
  private static final String GRAB_JS =
      "(function(){var v=document.querySelector('video');"
      + "if(!v||v.readyState<2||!v.videoWidth)return '';"
      + "var c=window.__pfc||(window.__pfc=document.createElement('canvas'));"
      + "var w=Math.min(640,v.videoWidth);c.width=w;c.height=Math.round(w*v.videoHeight/v.videoWidth);"
      + "try{c.getContext('2d').drawImage(v,0,0,c.width,c.height);return c.toDataURL('image/jpeg',0.7);}"
      + "catch(e){return 'ERR:'+e;}})()";

  private void grabFrame() {
    handler.postDelayed(grab, grabMs());
    // A JS call that never returns would otherwise stop grabbing forever.
    if (grabbing && System.currentTimeMillis() - grabStarted < 5000) return;
    grabbing = true;
    grabStarted = System.currentTimeMillis();
    video.evaluateJavascript(GRAB_JS, result -> {
      grabbing = false;
      if (result == null || result.length() < 30) return;
      String r = result.substring(1, result.length() - 1); // strip JSON quotes
      if (r.startsWith("ERR:")) { android.util.Log.w("Webcam", r); return; }
      int comma = r.indexOf(',');
      if (comma < 0) return;
      io.execute(() -> {
        try {
          byte[] jpg = android.util.Base64.decode(r.substring(comma + 1), android.util.Base64.DEFAULT);
          Bitmap b = BitmapFactory.decodeByteArray(jpg, 0, jpg.length);
          if (b != null) handler.post(() -> showFrame(b));
        } catch (Exception ignored) { }
      });
    });
  }

  private void showFrame(Bitmap b) {
    Bitmap old = shown;
    shown = b;
    still.setImageBitmap(b);
    if (old != null) old.recycle();
    liveFrames = true;
    if (++frames % 40 == 1) android.util.Log.i("Webcam", "frames=" + frames + (big ? " big" : ""));
  }

  /** True once frames from the live video are showing (thumbnail refresh stops then). */
  private boolean liveFrames;

  private void checkVideo() {
    if (System.currentTimeMillis() - loadedAt > FORCE_RELOAD_MS) { loadVideo(); return; }
    video.evaluateJavascript(
        "(function(){var v=document.querySelector('video');"
            + "if(!v)return -1;if(v.paused)v.play();return v.currentTime;})()",
        result -> {
          double t;
          try { t = Double.parseDouble(result); } catch (Exception e) { t = -1; }
          // Not advancing (or no video element) for 2 checks in a row: reload.
          stalls = (t < 0 || t == lastTime) ? stalls + 1 : 0;
          lastTime = t;
          android.util.Log.i("Webcam", "watchdog t=" + t + " stalls=" + stalls);
          if (stalls >= 2) loadVideo();
          else handler.postDelayed(watchdog, WATCHDOG_MS);
        });
  }

  @Override
  protected void onAttachedToWindow() {
    super.onAttachedToWindow();
    handler.post(refresh);
  }

  // No cleanup on detach: tapping to resize moves this view between parents, which
  // detaches it briefly. FrameActivity.onDestroy calls destroy().

  void destroy() {
    handler.removeCallbacksAndMessages(null);
    io.shutdownNow();
    video.destroy();
  }

  private void refresh() {
    handler.removeCallbacks(refresh);
    if (io.isShutdown()) return;
    io.execute(() -> {
      Bitmap bmp = null;
      try {
        // Cache-buster: the CDN otherwise serves a stale frame for a while.
        HttpURLConnection c = (HttpURLConnection) new URL(IMAGE_URL + "?t=" + System.currentTimeMillis() / REFRESH_MS).openConnection();
        c.setConnectTimeout(15_000);
        c.setReadTimeout(20_000);
        c.setUseCaches(false);
        try (InputStream in = c.getInputStream()) {
          bmp = BitmapFactory.decodeStream(in);
        } finally {
          c.disconnect();
        }
      } catch (Exception ignored) {
        // keep the last frame
      }
      final Bitmap fb = bmp;
      handler.post(() -> {
        if (fb != null && !liveFrames) {
          Bitmap old = shown;
          shown = fb;
          still.setImageBitmap(fb);
          if (old != null) old.recycle();
        }
      });
    });
    handler.postDelayed(refresh, REFRESH_MS);
  }
}
