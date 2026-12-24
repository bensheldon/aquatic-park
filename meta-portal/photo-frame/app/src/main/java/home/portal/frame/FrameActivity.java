package home.portal.frame;

import android.app.Activity;
import android.app.PendingIntent;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageInstaller;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Color;
import android.graphics.Matrix;
import android.graphics.drawable.GradientDrawable;
import android.media.ExifInterface;
import android.media.MediaPlayer;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.util.Base64;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.Surface;
import android.view.TextureView;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import android.view.animation.DecelerateInterpolator;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

import com.google.zxing.BarcodeFormat;
import com.google.zxing.common.BitMatrix;
import com.google.zxing.qrcode.QRCodeWriter;

import java.io.File;
import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Full-screen slideshow of the photos and videos in this app's external files dir
 * (/sdcard/Android/data/home.portal.frame/files/photos), uploaded from a phone via
 * the QR code page. The folder is rescanned each cycle. Videos play muted.
 */
public class FrameActivity extends Activity {
  private static final long INTERVAL_MS = 30_000;
  private static final long FADE_MS = 1_000;
  private static final long QR_VISIBLE_MS = 30_000;
  /** Longer videos are cut off here and the slideshow moves on. */
  private static final long MAX_VIDEO_MS = 60_000;
  /**
   * Zoom-to-fill is capped so that at most this fraction of the photo/video is cropped
   * away (split evenly between the two edges). Landscape content close to the screen's
   * shape fills it completely. Portrait content is never cropped, just letterboxed.
   */
  private static final float MAX_CROP = 0.20f;

  private final Handler handler = new Handler(Looper.getMainLooper());
  private final ExecutorService decoder = Executors.newSingleThreadExecutor();
  private final List<File> queue = new ArrayList<>();
  /**
   * Slides shown so far, for going back. A slide is one photo/video, or two portrait
   * photos side by side. historyPos is the slide on screen.
   */
  private final List<List<File>> history = new ArrayList<>();
  /** Cached "is this a portrait photo?" answers, keyed by path. */
  private final java.util.Map<String, Boolean> portraitCache = new java.util.HashMap<>();
  private int historyPos = -1;
  /** Bumped on every navigation so a slow decode can't overwrite a newer choice. */
  private int generation;
  private ImageView front;
  private ImageView back;
  private TextView empty;
  private File photosDir;
  private Bitmap shown;
  private TextureView videoView;
  private int mediaW, sidebarW;
  private WebcamView webcam;
  private InfoBar infoBarRef;
  private MediaPlayer player;
  private Surface playerSurface;
  private LinearLayout qrPanel;
  private Button quitButton;
  private ImageView qrImage;
  private TextView qrCaption;
  private UploadServer server;
  private String token;
  private boolean hasPhotos;

  private final Runnable hideQr = () -> { if (hasPhotos) setControlsVisible(false); };

  private final Runnable tick = this::showNext;

  @Override
  protected void onCreate(Bundle savedInstanceState) {
    super.onCreate(savedInstanceState);
    getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);

    photosDir = new File(getExternalFilesDir(null), "photos");
    photosDir.mkdirs();

    FrameLayout root = new FrameLayout(this);
    root.setBackgroundColor(Color.BLACK);
    back = newImageView();
    front = newImageView();
    empty = new TextView(this);
    empty.setTextColor(Color.GRAY);
    empty.setTextSize(20);
    empty.setPadding(48, 48, 48, 48);
    empty.setText("No photos or videos yet.\n\nScan the QR code with your phone to add some.");
    // Photos keep the display's aspect ratio, just smaller: the area above the info bar
    // is (screen height - bar) tall, and as wide as that aspect allows. The current
    // sidebar takes the remaining width on the left.
    android.util.DisplayMetrics dm = new android.util.DisplayMetrics();
    getWindowManager().getDefaultDisplay().getRealMetrics(dm);
    int screenW = Math.max(dm.widthPixels, dm.heightPixels), screenH = Math.min(dm.widthPixels, dm.heightPixels);
    int mediaH = screenH - InfoBar.HEIGHT;
    mediaW = Math.round(mediaH * (float) screenW / screenH);
    sidebarW = screenW - mediaW;
    FrameLayout.LayoutParams mediaLp = new FrameLayout.LayoutParams(mediaW, mediaH, Gravity.TOP | Gravity.END);
    root.addView(back, new FrameLayout.LayoutParams(mediaLp));
    root.addView(front, new FrameLayout.LayoutParams(mediaLp));
    videoView = new TextureView(this);
    videoView.setAlpha(0f);
    root.addView(videoView, new FrameLayout.LayoutParams(mediaLp));
    // Persistent tide/water/weather bar along the bottom, currents in a left sidebar.
    // South End Rowing Club live webcam (YouTube), bottom-right of the bar.
    // Left column, full height: labeled webcam panel on top, current chart below. The
    // panel matches the sidebar (same background, 16px margins, same label style).
    int m = InfoBar.MARGIN, labelH = 44;
    int videoW = sidebarW - 2 * m, videoH = videoW * 9 / 16;
    int camH = labelH + videoH + m / 2;
    FrameLayout camPanel = new FrameLayout(this);
    camPanel.setBackgroundColor(Color.BLACK);
    TextView camLabel = new TextView(this);
    camLabel.setText("SERC WEBCAM");
    camLabel.setTextColor(Color.rgb(0x9A, 0x9A, 0x9A));
    camLabel.setTextSize(android.util.TypedValue.COMPLEX_UNIT_PX, 15);
    camLabel.setLetterSpacing(0.06f);
    camLabel.setIncludeFontPadding(false);
    FrameLayout.LayoutParams labelLp = new FrameLayout.LayoutParams(
        FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT);
    labelLp.setMargins(m, 14, m, 0);
    camPanel.addView(camLabel, labelLp);
    FrameLayout.LayoutParams camLp = new FrameLayout.LayoutParams(videoW, videoH);
    camLp.setMargins(m, labelH, m, 0);
    webcam = new WebcamView(this);
    InfoBar infoBar = new InfoBar(this);
    infoBarRef = infoBar;
    infoBar.setOnStreamId(webcam::setStreamId);
    webcam.setOnStall(infoBar::refresh);
    // Bar spans the width to the right of the left column.
    root.addView(infoBar, new FrameLayout.LayoutParams(
        screenW - sidebarW, InfoBar.HEIGHT, Gravity.BOTTOM | Gravity.END));
    camPanel.addView(webcam, camLp);
    // Tap the webcam to show it over the whole photo area; tap again to put it back.
    final FrameLayout.LayoutParams smallLp = camLp;
    final FrameLayout.LayoutParams bigLp = new FrameLayout.LayoutParams(mediaW, mediaH, Gravity.TOP | Gravity.END);
    // While big, a "Minimize" button fills the webcam's usual spot.
    TextView minimize = new TextView(this);
    minimize.setText("Minimize");
    minimize.setTextColor(Color.rgb(0xDA, 0xDA, 0xDA));
    minimize.setTextSize(android.util.TypedValue.COMPLEX_UNIT_PX, 18);
    minimize.setGravity(Gravity.CENTER);
    android.graphics.drawable.GradientDrawable box = new android.graphics.drawable.GradientDrawable();
    box.setColor(Color.argb(255, 0x26, 0x26, 0x26));
    box.setStroke(2, Color.argb(90, 255, 255, 255));
    box.setCornerRadius(8);
    minimize.setBackground(box);
    minimize.setVisibility(View.GONE);
    camPanel.addView(minimize, new FrameLayout.LayoutParams(smallLp));
    Runnable toggle = () -> {
      boolean big = webcam.getParent() == root;
      ((android.view.ViewGroup) webcam.getParent()).removeView(webcam);
      if (big) camPanel.addView(webcam, smallLp);
      else root.addView(webcam, root.indexOfChild(infoBarRef), bigLp); // below bar/QR/Quit
      minimize.setVisibility(big ? View.GONE : View.VISIBLE);
      webcam.setBig(!big);
    };
    webcam.setOnTap(toggle);
    minimize.setOnClickListener(v -> toggle.run());
    root.addView(camPanel, new FrameLayout.LayoutParams(sidebarW, camH, Gravity.TOP | Gravity.START));
    FrameLayout.LayoutParams sideLp = new FrameLayout.LayoutParams(
        sidebarW, screenH - camH, Gravity.TOP | Gravity.START);
    sideLp.topMargin = camH;
    root.addView(new CurrentSidebar(this, infoBar), sideLp);
    root.addView(empty);

    qrPanel = new LinearLayout(this);
    qrPanel.setOrientation(LinearLayout.VERTICAL);
    qrPanel.setGravity(Gravity.CENTER_HORIZONTAL);
    // Same translucent dark style as the Quit button, with an inverted (white-on-dark)
    // QR code. The panel padding doubles as the code's quiet zone.
    qrPanel.setBackground(controlBackground(32));
    qrPanel.setPadding(24, 24, 24, 16);
    qrImage = new ImageView(this);
    qrPanel.addView(qrImage, new LinearLayout.LayoutParams(352, 352));
    qrCaption = new TextView(this);
    qrCaption.setTextColor(Color.rgb(0xF0, 0xF0, 0xF0));
    qrCaption.setTextSize(15);
    qrCaption.setGravity(Gravity.CENTER);
    qrCaption.setPadding(0, 12, 0, 0);
    qrPanel.addView(qrCaption);
    // Swallow taps on the panel itself so they don't trigger the tap zones behind it.
    qrPanel.setClickable(true);
    FrameLayout.LayoutParams qlp = new FrameLayout.LayoutParams(
        FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT,
        Gravity.BOTTOM | Gravity.END);
    qlp.setMargins(32, 32, 32, 32 + InfoBar.HEIGHT);
    root.addView(qrPanel, qlp);

    // Quit lives in the upper-left corner and shows/hides along with the QR code.
    quitButton = new Button(this);
    quitButton.setText("Quit");
    quitButton.setAllCaps(false);
    quitButton.setTextSize(18);
    quitButton.setTextColor(Color.rgb(0xF0, 0xF0, 0xF0));
    quitButton.setBackground(controlBackground(48));
    quitButton.setPadding(48, 0, 48, 0);
    quitButton.setMinHeight(104);
    quitButton.setOnClickListener(v -> finishAndRemoveTask());
    FrameLayout.LayoutParams quitLp = new FrameLayout.LayoutParams(
        FrameLayout.LayoutParams.WRAP_CONTENT, 104, Gravity.TOP | Gravity.START);
    quitLp.setMargins(sidebarW + 32, 32, 32, 32);
    root.addView(quitButton, quitLp);

    // Tap zones: left third = back, middle = toggle QR, right third = next.
    root.setOnTouchListener((v, ev) -> {
      if (ev.getActionMasked() == MotionEvent.ACTION_UP) {
        float x = (ev.getX() - sidebarW) / mediaW; // zones split the photo area; sidebar taps count as "back"
        if (x < 1f / 3) showPrevious();
        else if (x > 2f / 3) showNext();
        else toggleQr();
      }
      return true;
    });
    setContentView(root);

    token = loadToken();
    String page;
    // InputStream.readAllBytes() needs API 33; the Portal is API 29.
    try (java.io.InputStream in = getAssets().open("upload.html")) {
      java.io.ByteArrayOutputStream buf = new java.io.ByteArrayOutputStream();
      byte[] chunk = new byte[8192];
      for (int n; (n = in.read(chunk)) > 0; ) buf.write(chunk, 0, n);
      page = buf.toString("UTF-8");
    } catch (java.io.IOException e) {
      page = "Upload page missing";
    }
    server = new UploadServer(photosDir, token, page, this::onPhotosChanged, this::installUpdate);
    try {
      server.start();
    } catch (Exception e) {
      qrCaption.setText("Upload server failed: " + e.getMessage());
    }
    // Start with the controls hidden; they appear on a middle tap, or automatically
    // when there's nothing to show yet.
    showQr();
    handler.removeCallbacks(hideQr);
    setControlsVisible(false);
  }

  private String loadToken() {
    SharedPreferences prefs = getSharedPreferences("frame", MODE_PRIVATE);
    String t = prefs.getString("token", null);
    if (t == null) {
      byte[] b = new byte[12];
      new SecureRandom().nextBytes(b);
      t = Base64.encodeToString(b, Base64.URL_SAFE | Base64.NO_WRAP | Base64.NO_PADDING);
      prefs.edit().putString("token", t).apply();
    }
    return t;
  }

  private static final String ACTION_INSTALL_STATUS = "home.portal.frame.INSTALL_STATUS";

  /**
   * Self-update: installs an APK pushed to /api/update via PackageInstaller. Android shows
   * a confirmation dialog on the Portal. The app needs the "install unknown apps" app-op,
   * granted once via adb (see notes/photo-frame.md). APKs must be signed with the same key.
   */
  private void installUpdate(File apk) {
    runOnUiThread(() -> {
      try {
        PackageInstaller pi = getPackageManager().getPackageInstaller();
        PackageInstaller.SessionParams params =
            new PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL);
        int id = pi.createSession(params);
        try (PackageInstaller.Session session = pi.openSession(id)) {
          try (java.io.InputStream in = new java.io.FileInputStream(apk);
               java.io.OutputStream out = session.openWrite("update.apk", 0, apk.length())) {
            byte[] buf = new byte[64 * 1024];
            for (int n; (n = in.read(buf)) > 0; ) out.write(buf, 0, n);
            session.fsync(out);
          }
          Intent status = new Intent(this, FrameActivity.class).setAction(ACTION_INSTALL_STATUS);
          PendingIntent pending = PendingIntent.getActivity(this, 0, status,
              PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_MUTABLE);
          session.commit(pending.getIntentSender());
        }
        qrCaption.setText("Installing update…");
      } catch (Exception e) {
        qrCaption.setText("Update failed: " + e.getMessage());
        setControlsVisible(true);
      } finally {
        apk.delete();
      }
    });
  }

  @Override
  protected void onNewIntent(Intent intent) {
    super.onNewIntent(intent);
    if (!ACTION_INSTALL_STATUS.equals(intent.getAction())) return;
    int status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE);
    if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
      Intent confirm = intent.getParcelableExtra(Intent.EXTRA_INTENT);
      if (confirm != null) startActivity(confirm);
    } else if (status != PackageInstaller.STATUS_SUCCESS) {
      qrCaption.setText("Update failed: "
          + intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE));
      setControlsVisible(true);
    }
  }

  /** Called from the server thread after an upload (file) or delete (null). */
  private void onPhotosChanged(File uploaded) {
    runOnUiThread(() -> {
      if (uploaded == null || isDestroyed()) return;
      // Show the new photo/video right away.
      queue.add(0, uploaded);
      historyPos = history.size() - 1;
      showNext();
    });
  }

  /** Translucent dark rounded background shared by the on-screen controls. */
  private static GradientDrawable controlBackground(float radius) {
    GradientDrawable d = new GradientDrawable();
    d.setColor(Color.argb(235, 0x2B, 0x2B, 0x2B));
    d.setCornerRadius(radius);
    return d;
  }

  private void setControlsVisible(boolean visible) {
    int v = visible ? View.VISIBLE : View.GONE;
    qrPanel.setVisibility(v);
    quitButton.setVisibility(v);
  }

  private void toggleQr() {
    if (qrPanel.getVisibility() == View.VISIBLE && hasPhotos) {
      handler.removeCallbacks(hideQr);
      setControlsVisible(false);
    } else {
      showQr();
    }
  }

  /** Regenerates the QR (the IP may have changed) and shows it; auto-hides if there are photos. */
  private void showQr() {
    String ip = UploadServer.lanAddress();
    if (ip == null) {
      qrImage.setImageDrawable(null);
      qrCaption.setText("Not connected to Wi-Fi");
    } else {
      String url = "http://" + ip + ":" + UploadServer.PORT + "/?t=" + token;
      qrImage.setImageBitmap(qrBitmap(url, 320));
      qrCaption.setText("Scan to add photos & videos");
    }
    setControlsVisible(true);
    handler.removeCallbacks(hideQr);
    handler.postDelayed(hideQr, QR_VISIBLE_MS);
  }

  private static Bitmap qrBitmap(String text, int size) {
    try {
      BitMatrix m = new QRCodeWriter().encode(text, BarcodeFormat.QR_CODE, size, size);
      int[] px = new int[size * size];
      for (int y = 0; y < size; y++) {
        for (int x = 0; x < size; x++) {
          px[y * size + x] = m.get(x, y) ? Color.WHITE : Color.TRANSPARENT;
        }
      }
      return Bitmap.createBitmap(px, size, size, Bitmap.Config.ARGB_8888);
    } catch (Exception e) {
      return null;
    }
  }

  private ImageView newImageView() {
    ImageView v = new ImageView(this);
    v.setScaleType(ImageView.ScaleType.MATRIX);
    v.setLayoutParams(new FrameLayout.LayoutParams(
        FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));
    return v;
  }

  @Override
  protected void onResume() {
    super.onResume();
    hideSystemUi();
    handler.removeCallbacks(tick);
    handler.post(tick);
  }

  @Override
  protected void onPause() {
    super.onPause();
    handler.removeCallbacks(tick);
    // Invalidate any in-flight load and stop video; onResume advances to the next item.
    generation++;
    releasePlayer();
  }

  @Override
  protected void onDestroy() {
    super.onDestroy();
    handler.removeCallbacksAndMessages(null);
    if (server != null) server.stop();
    releasePlayer();
    if (webcam != null) webcam.destroy();
    decoder.shutdownNow();
  }

  @Override
  public void onWindowFocusChanged(boolean hasFocus) {
    super.onWindowFocusChanged(hasFocus);
    if (hasFocus) hideSystemUi();
  }

  @SuppressWarnings("deprecation")
  private void hideSystemUi() {
    View decor = getWindow().getDecorView();
    if (android.os.Build.VERSION.SDK_INT >= 30) {
      WindowInsetsController c = decor.getWindowInsetsController();
      if (c != null) {
        c.hide(WindowInsets.Type.systemBars());
        c.setSystemBarsBehavior(WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
      }
    } else {
      decor.setSystemUiVisibility(View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
          | View.SYSTEM_UI_FLAG_FULLSCREEN
          | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
          | View.SYSTEM_UI_FLAG_LAYOUT_STABLE
          | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
          | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION);
    }
  }

  /** Goes forward in history if we went back, otherwise picks a new slide. */
  private void showNext() {
    pruneHistory();
    List<File> next;
    if (historyPos < history.size() - 1) {
      next = history.get(++historyPos);
    } else {
      next = nextSlide();
      if (next != null) {
        history.add(next);
        if (history.size() > 100) history.remove(0);
        historyPos = history.size() - 1;
      }
    }
    display(next);
  }

  /** Drops deleted files from history; a pair with one deleted photo becomes a single. */
  private void pruneHistory() {
    List<List<File>> kept = new ArrayList<>();
    for (List<File> slide : history) {
      List<File> alive = new ArrayList<>();
      for (File f : slide) if (f.exists()) alive.add(f);
      if (!alive.isEmpty()) kept.add(alive);
    }
    history.clear();
    history.addAll(kept);
    historyPos = Math.min(historyPos, history.size() - 1);
  }

  /** Next slide from the queue: a portrait photo is paired with another queued portrait. */
  private List<File> nextSlide() {
    File first = nextFile();
    if (first == null) return null;
    List<File> slide = new ArrayList<>();
    slide.add(first);
    if (isPortraitPhoto(first)) {
      for (int i = 0; i < queue.size(); i++) {
        File candidate = queue.get(i);
        if (!candidate.equals(first) && isPortraitPhoto(candidate)) {
          slide.add(queue.remove(i));
          break;
        }
      }
    }
    return slide;
  }

  /** True for still photos taller than wide (after EXIF rotation). Cached per file. */
  private boolean isPortraitPhoto(File f) {
    if (!isImage(f.getName())) return false;
    Boolean cached = portraitCache.get(f.getPath());
    if (cached != null) return cached;
    boolean portrait = false;
    try {
      BitmapFactory.Options o = new BitmapFactory.Options();
      o.inJustDecodeBounds = true;
      BitmapFactory.decodeFile(f.getPath(), o);
      int w = o.outWidth, h = o.outHeight;
      int deg = exifDegrees(f);
      if (deg == 90 || deg == 270) { int t = w; w = h; h = t; }
      portrait = w > 0 && h > w;
    } catch (Exception ignored) {
    }
    portraitCache.put(f.getPath(), portrait);
    return portrait;
  }

  private void showPrevious() {
    pruneHistory();
    if (historyPos <= 0) {
      // Nothing earlier; just restart the timer on the current photo.
      handler.removeCallbacks(tick);
      handler.postDelayed(tick, INTERVAL_MS);
      return;
    }
    display(history.get(--historyPos));
  }

  /** Decodes the slide off the UI thread, crossfades to it, and schedules the next advance. */
  private void display(List<File> slide) {
    handler.removeCallbacks(tick);
    int gen = ++generation;
    if (slide == null) {
      hasPhotos = false;
      setControlsVisible(true);
      empty.setVisibility(View.VISIBLE);
      front.setImageDrawable(null);
      back.setImageDrawable(null);
      recycleShown(null);
      fadeOutVideo();
      handler.postDelayed(tick, 5_000);
      return;
    }
    File next = slide.get(0);
    if (isVideo(next.getName())) {
      playVideo(next, gen);
      return;
    }
    int w = front.getWidth() > 0 ? front.getWidth() : 1280;
    int h = front.getHeight() > 0 ? front.getHeight() : 800;
    decoder.execute(() -> {
      Bitmap bmp = slide.size() == 2
          ? composePair(slide.get(0), slide.get(1), w, h)
          : decode(next, Math.max(w, 1280), Math.max(h, 1280));
      runOnUiThread(() -> {
        if (isDestroyed() || gen != generation) {
          if (bmp != null) bmp.recycle();
          return;
        }
        if (bmp != null) {
          crossfade(bmp);
          fadeOutVideo();
        }
        handler.postDelayed(tick, bmp != null ? INTERVAL_MS : 0);
      });
    });
  }

  private File nextFile() {
    // Drop entries deleted since the last scan.
    queue.removeIf(f -> !f.exists());
    if (queue.isEmpty()) {
      File[] files = photosDir.listFiles(f -> f.isFile() && isMedia(f.getName()));
      if (files == null || files.length == 0) return null;
      queue.addAll(Arrays.asList(files));
      Collections.shuffle(queue);
    }
    return queue.remove(0);
  }

  static boolean isImage(String name) {
    String n = name.toLowerCase();
    return n.endsWith(".jpg") || n.endsWith(".jpeg") || n.endsWith(".png")
        || n.endsWith(".webp") || n.endsWith(".heic") || n.endsWith(".heif");
  }

  static boolean isVideo(String name) {
    String n = name.toLowerCase();
    return n.endsWith(".mp4") || n.endsWith(".mov") || n.endsWith(".m4v")
        || n.endsWith(".3gp") || n.endsWith(".webm");
  }

  static boolean isMedia(String name) {
    return isImage(name) || isVideo(name);
  }

  /**
   * Plays a video muted, fading it in over whatever is on screen. Advances when the
   * video ends, after MAX_VIDEO_MS, or immediately if it can't be played.
   */
  private void playVideo(File file, int gen) {
    releasePlayer();
    if (!videoView.isAvailable()) {
      // Surface not ready yet (first layout); try again shortly.
      handler.postDelayed(() -> { if (gen == generation) playVideo(file, gen); }, 100);
      return;
    }
    MediaPlayer mp = new MediaPlayer();
    player = mp;
    Surface surface = new Surface(videoView.getSurfaceTexture());
    playerSurface = surface;
    try {
      mp.setDataSource(file.getPath());
      mp.setSurface(surface);
      mp.setVolume(0f, 0f);
      mp.setOnVideoSizeChangedListener((m, w, h) -> fitVideo(w, h));
      mp.setOnPreparedListener(m -> {
        if (gen != generation || player != m) return;
        fitVideo(m.getVideoWidth(), m.getVideoHeight());
        m.start();
        onMediaShown();
        empty.setVisibility(View.GONE);
        // Fade the video in and the photos out.
        videoView.animate().cancel();
        videoView.animate().alpha(1f).setDuration(FADE_MS).start();
        front.animate().cancel();
        back.animate().cancel();
        front.animate().alpha(0f).setDuration(FADE_MS).withEndAction(() -> {
          if (gen != generation) return;
          front.setImageDrawable(null);
          back.setImageDrawable(null);
          shown = null;
        }).start();
        back.animate().alpha(0f).setDuration(FADE_MS).start();
        int dur = m.getDuration();
        long playFor = dur > 0 ? Math.min(dur, MAX_VIDEO_MS) : MAX_VIDEO_MS;
        handler.postDelayed(tick, playFor);
      });
      mp.setOnCompletionListener(m -> {
        if (gen != generation) return;
        handler.removeCallbacks(tick);
        handler.post(tick);
      });
      mp.setOnErrorListener((m, what, extra) -> {
        if (gen == generation) {
          handler.removeCallbacks(tick);
          handler.post(tick);
        }
        return true;
      });
      mp.prepareAsync();
    } catch (Exception e) {
      releasePlayer();
      handler.post(tick);
    }
  }

  /**
   * Scale for content (cw x ch) on a screen (sw x sh): as close to fill as possible
   * while cropping at most MAX_CROP of the content.
   */
  static float zoomScale(int cw, int ch, int sw, int sh) {
    float fit = Math.min((float) sw / cw, (float) sh / ch);
    if (ch > cw) return fit;  // portrait: show the whole thing
    float fill = Math.max((float) sw / cw, (float) sh / ch);
    return Math.min(fill, fit / (1f - MAX_CROP));
  }

  /** Centers and scales a photo in the ImageView per zoomScale. */
  private Matrix imageMatrix(int bw, int bh) {
    int sw = front.getWidth(), sh = front.getHeight();
    Matrix m = new Matrix();
    if (sw <= 0 || sh <= 0) return m;
    float s = zoomScale(bw, bh, sw, sh);
    m.setScale(s, s);
    m.postTranslate((sw - bw * s) / 2f, (sh - bh * s) / 2f);
    return m;
  }

  /** Scales the video per zoomScale inside the TextureView (which otherwise stretches it). */
  private void fitVideo(int vw, int vh) {
    int w = videoView.getWidth(), h = videoView.getHeight();
    if (vw <= 0 || vh <= 0 || w <= 0 || h <= 0) return;
    float scale = zoomScale(vw, vh, w, h);
    Matrix m = new Matrix();
    m.setScale(vw * scale / w, vh * scale / h, w / 2f, h / 2f);
    videoView.setTransform(m);
  }

  /** Fades the video layer out (when switching to a photo) and stops playback. */
  private void fadeOutVideo() {
    if (player == null) return;
    MediaPlayer mp = player;
    Surface surface = playerSurface;
    player = null;
    playerSurface = null;
    videoView.animate().cancel();
    videoView.animate().alpha(0f).setDuration(FADE_MS).withEndAction(() -> {
      try {
        mp.release();
      } catch (Exception ignored) {
      }
      if (surface != null) surface.release();
    }).start();
  }

  private void releasePlayer() {
    videoView.animate().cancel();
    if (player != null) {
      try {
        player.release();
      } catch (Exception ignored) {
      }
      player = null;
    }
    if (playerSurface != null) {
      playerSurface.release();
      playerSurface = null;
    }
  }

  /** First photo/video on screen: start the QR auto-hide countdown. */
  private void onMediaShown() {
    if (!hasPhotos) {
      hasPhotos = true;
      handler.removeCallbacks(hideQr);
      handler.postDelayed(hideQr, QR_VISIBLE_MS);
    }
  }

  private void crossfade(Bitmap bmp) {
    onMediaShown();
    empty.setVisibility(View.GONE);
    // True crossfade: the old photo fades out while the new one fades in, so
    // the old one never lingers in the new photo's letterbox bars.
    front.animate().cancel();
    back.animate().cancel();
    back.setImageMatrix(front.getImageMatrix());
    back.setImageBitmap(shown);
    back.setAlpha(shown == null ? 0f : 1f);
    front.setImageBitmap(bmp);
    front.setImageMatrix(imageMatrix(bmp.getWidth(), bmp.getHeight()));
    front.setAlpha(0f);
    shown = bmp;
    DecelerateInterpolator ease = new DecelerateInterpolator();
    back.animate().alpha(0f).setDuration(FADE_MS).setInterpolator(ease)
        .withEndAction(() -> back.setImageDrawable(null)).start();
    front.animate().alpha(1f).setDuration(FADE_MS).setInterpolator(ease).start();
  }

  private void recycleShown(Bitmap keep) {
    if (shown != null && shown != keep) shown.recycle();
    shown = keep;
  }

  /** Gap between the two photos of a side-by-side pair, in pixels. */
  private static final int PAIR_GAP = InfoBar.MARGIN;

  /**
   * Draws two portrait photos side by side on a screen-sized black canvas, separated by
   * PAIR_GAP. Each zooms to fill its half, cropping at most MAX_CROP (like landscapes),
   * so usually the only black is the gap. Falls back to whichever decodes.
   */
  private static Bitmap composePair(File a, File b, int sw, int sh) {
    int halfW = (sw - PAIR_GAP) / 2;
    Bitmap left = decode(a, halfW, sh);
    Bitmap right = decode(b, halfW, sh);
    if (left == null || right == null) return left != null ? left : right;
    try {
      Bitmap out = Bitmap.createBitmap(sw, sh, Bitmap.Config.ARGB_8888);
      android.graphics.Canvas c = new android.graphics.Canvas(out);
      c.drawColor(Color.BLACK);
      android.graphics.Paint paint = new android.graphics.Paint(
          android.graphics.Paint.FILTER_BITMAP_FLAG | android.graphics.Paint.ANTI_ALIAS_FLAG);
      // Left photo flush with the left edge, right photo flush with the right edge;
      // any leftover space (if the crop cap was hit) ends up in the middle.
      c.save();
      c.clipRect(0, 0, halfW, sh);
      drawFit(c, left, 0, halfW, sh, paint, -1);
      c.restore();
      c.save();
      c.clipRect(sw - halfW, 0, sw, sh);
      drawFit(c, right, sw - halfW, halfW, sh, paint, 1);
      c.restore();
      return out;
    } catch (OutOfMemoryError e) {
      return left;
    } finally {
      if (right != null) right.recycle();
    }
  }

  /** align: -1 = flush left, 0 = centered, 1 = flush right (vertically always centered). */
  private static void drawFit(android.graphics.Canvas c, Bitmap bmp, int x, int w, int h,
      android.graphics.Paint paint, int align) {
    // Zoom toward filling the w x h box, cropping at most MAX_CROP of the photo.
    float fit = Math.min((float) w / bmp.getWidth(), (float) h / bmp.getHeight());
    float fill = Math.max((float) w / bmp.getWidth(), (float) h / bmp.getHeight());
    float s = Math.min(fill, fit / (1f - MAX_CROP));
    float dw = bmp.getWidth() * s, dh = bmp.getHeight() * s;
    float left = dw >= w ? x + (w - dw) / 2f // overflows: center, clip trims both sides
        : align < 0 ? x : align > 0 ? x + w - dw : x + (w - dw) / 2f;
    float top = (h - dh) / 2f;
    c.drawBitmap(bmp, null, new android.graphics.RectF(left, top, left + dw, top + dh), paint);
  }

  private static int exifDegrees(File file) {
    try {
      switch (new ExifInterface(file.getPath()).getAttributeInt(
          ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
        case ExifInterface.ORIENTATION_ROTATE_90: return 90;
        case ExifInterface.ORIENTATION_ROTATE_180: return 180;
        case ExifInterface.ORIENTATION_ROTATE_270: return 270;
        default: return 0;
      }
    } catch (Exception e) {
      return 0;
    }
  }

  /** Decodes at roughly screen size and applies EXIF rotation. Returns null on failure. */
  private static Bitmap decode(File file, int reqW, int reqH) {
    try {
      BitmapFactory.Options bounds = new BitmapFactory.Options();
      bounds.inJustDecodeBounds = true;
      BitmapFactory.decodeFile(file.getPath(), bounds);
      if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null;

      int sample = 1;
      while (bounds.outWidth / (sample * 2) >= reqW && bounds.outHeight / (sample * 2) >= reqH) {
        sample *= 2;
      }
      BitmapFactory.Options opts = new BitmapFactory.Options();
      opts.inSampleSize = sample;
      Bitmap bmp = BitmapFactory.decodeFile(file.getPath(), opts);
      if (bmp == null) return null;

      int degrees;
      switch (new ExifInterface(file.getPath()).getAttributeInt(
          ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
        case ExifInterface.ORIENTATION_ROTATE_90: degrees = 90; break;
        case ExifInterface.ORIENTATION_ROTATE_180: degrees = 180; break;
        case ExifInterface.ORIENTATION_ROTATE_270: degrees = 270; break;
        default: degrees = 0;
      }
      if (degrees == 0) return bmp;
      Matrix m = new Matrix();
      m.postRotate(degrees);
      Bitmap rotated = Bitmap.createBitmap(bmp, 0, 0, bmp.getWidth(), bmp.getHeight(), m, true);
      if (rotated != bmp) bmp.recycle();
      return rotated;
    } catch (Exception | OutOfMemoryError e) {
      return null;
    }
  }
}
