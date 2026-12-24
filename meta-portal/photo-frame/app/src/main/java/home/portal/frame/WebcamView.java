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
 * South End Rowing Club rooftop webcam at Aquatic Park (https://serc.com/webcam): live video
 * from its YouTube stream, over a still image refreshed every minute. The stream's ID comes
 * from the Aquatic Park API; the video and the still come straight from YouTube.
 */
final class WebcamView extends android.widget.FrameLayout {
  /** Last known stream ID; SERC starts a new YouTube stream now and then. */
  private static final String DEFAULT_ID = "pIcWHvl_1SE";
  private volatile String youtubeId = DEFAULT_ID;
  private String imageUrl() { return "https://i.ytimg.com/vi/" + youtubeId + "/hqdefault_live.jpg"; }
  private static final long REFRESH_MS = 60_000;

  private final Handler handler = new Handler(Looper.getMainLooper());
  private final ExecutorService io = Executors.newSingleThreadExecutor();
  private final Runnable refresh = this::refresh;
  private Bitmap shown;
  private Runnable onTap;
  private Runnable onStall;

  void setOnTap(Runnable r) { onTap = r; }

  /** Called when the video stalls, to look for a new stream ID. */
  void setOnStall(Runnable r) { onStall = r; }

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


  private static final String EMBED_PARAMS = "?autoplay=1&mute=1&controls=0&playsinline=1&rel=0&modestbranding=1";
  /** Check every minute that the video is advancing; reload if it stalled. */
  private static final long WATCHDOG_MS = 60_000;
  /** Reload anyway every few hours: long-running live players drift or freeze. */
  private static final long FORCE_RELOAD_MS = 3 * 60 * 60_000L;
  private double lastTime = -2;
  private int stalls;
  private long loadedAt;
  private final Runnable watchdog = this::checkVideo;

  /** Switches to a stream, if it isn't the one that's loaded. */
  void setStreamId(String id) {
    if (id.equals(youtubeId)) return;
    android.util.Log.i("Webcam", "stream id " + youtubeId + " -> " + id);
    youtubeId = id;
    liveFrames = false;
    handler.post(refresh);
    loadVideo();
  }

  /** Reloads a stalled video, and asks for a new stream ID in case SERC started a new stream. */
  private void reloadStalled() {
    loadVideo();
    if (onStall != null) onStall.run();
  }

  private void loadVideo() {
    java.util.Map<String, String> h = new java.util.HashMap<>();
    h.put("Referer", "https://serc.com/");
    video.loadUrl("https://www.youtube.com/embed/" + youtubeId + EMBED_PARAMS, h);
    loadedAt = System.currentTimeMillis();
    lastTime = -2;
    stalls = 0;
    checking = false;
    grabbing = false;
    handler.removeCallbacks(watchdog);
    handler.postDelayed(watchdog, WATCHDOG_MS);
    handler.removeCallbacks(grab);
    handler.postDelayed(grab, grabMs());
  }

  /** Frame copy rate while small (1 fps; the camera scene changes slowly). */
  private static final long GRAB_MS = 1000;
  /** Copy rate while shown big (~15 fps at 640 px; slow grabs just drop frames). */
  private static final long GRAB_MS_BIG = 66;
  private boolean big;

  void setBig(boolean b) {
    big = b;
    handler.removeCallbacks(grab); // switch rate now, not after the pending 1 s tick
    handler.post(grab);
  }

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

  /** True while a watchdog JS check is waiting for its reply. */
  private boolean checking;

  private void checkVideo() {
    if (System.currentTimeMillis() - loadedAt > FORCE_RELOAD_MS) { loadVideo(); return; }
    // Schedule the next check first, so a WebView whose JS thread hangs (never calls
    // back) still gets checked, counted as stalled, and reloaded.
    handler.postDelayed(watchdog, WATCHDOG_MS);
    if (checking) {
      stalls++;
      android.util.Log.w("Webcam", "watchdog: no JS reply, stalls=" + stalls);
      if (stalls >= 2) reloadStalled();
      return;
    }
    checking = true;
    video.evaluateJavascript(
        "(function(){var v=document.querySelector('video');"
            + "if(!v)return -1;if(v.paused)v.play();return v.currentTime;})()",
        result -> {
          checking = false;
          double t;
          try { t = Double.parseDouble(result); } catch (Exception e) { t = -1; }
          // Not advancing (or no video element) for 2 checks in a row: reload.
          stalls = (t < 0 || t == lastTime) ? stalls + 1 : 0;
          lastTime = t;
          android.util.Log.i("Webcam", "watchdog t=" + t + " stalls=" + stalls);
          if (stalls >= 2) reloadStalled();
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
        HttpURLConnection c = (HttpURLConnection) new URL(imageUrl() + "?t=" + System.currentTimeMillis() / REFRESH_MS).openConnection();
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
