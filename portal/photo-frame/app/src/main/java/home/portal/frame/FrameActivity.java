package home.portal.frame;

import android.app.Activity;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Color;
import android.graphics.Matrix;
import android.media.ExifInterface;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.TextView;

import java.io.File;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Full-screen slideshow of the images in this app's external files dir
 * (/sdcard/Android/data/home.portal.frame/files/photos). Photos are pushed
 * there over adb by the Mac sync script; the folder is rescanned each cycle.
 */
public class FrameActivity extends Activity {
  private static final long INTERVAL_MS = 30_000;
  private static final long FADE_MS = 1_000;

  private final Handler handler = new Handler(Looper.getMainLooper());
  private final ExecutorService decoder = Executors.newSingleThreadExecutor();
  private final List<File> queue = new ArrayList<>();
  private ImageView front;
  private ImageView back;
  private TextView empty;
  private File photosDir;
  private Bitmap shown;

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
    empty.setText("No photos yet.\n\nPush images to:\n" + photosDir.getAbsolutePath());
    root.addView(back);
    root.addView(front);
    root.addView(empty);
    setContentView(root);
  }

  private ImageView newImageView() {
    ImageView v = new ImageView(this);
    v.setScaleType(ImageView.ScaleType.FIT_CENTER);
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
  }

  @Override
  protected void onDestroy() {
    super.onDestroy();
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

  /** Picks the next file (reshuffling when the queue runs out) and decodes it off the UI thread. */
  private void showNext() {
    File next = nextFile();
    if (next == null) {
      empty.setVisibility(View.VISIBLE);
      front.setImageDrawable(null);
      back.setImageDrawable(null);
      recycleShown(null);
      handler.postDelayed(tick, 5_000);
      return;
    }
    int w = Math.max(front.getWidth(), 1280);
    int h = Math.max(front.getHeight(), 1280);
    decoder.execute(() -> {
      Bitmap bmp = decode(next, w, h);
      runOnUiThread(() -> {
        if (isDestroyed()) return;
        if (bmp != null) crossfade(bmp);
        handler.postDelayed(tick, bmp != null ? INTERVAL_MS : 0);
      });
    });
  }

  private File nextFile() {
    // Drop entries deleted since the last scan.
    queue.removeIf(f -> !f.exists());
    if (queue.isEmpty()) {
      File[] files = photosDir.listFiles(f -> f.isFile() && isImage(f.getName()));
      if (files == null || files.length == 0) return null;
      queue.addAll(Arrays.asList(files));
      Collections.shuffle(queue);
    }
    return queue.remove(0);
  }

  private static boolean isImage(String name) {
    String n = name.toLowerCase();
    return n.endsWith(".jpg") || n.endsWith(".jpeg") || n.endsWith(".png")
        || n.endsWith(".webp") || n.endsWith(".heic") || n.endsWith(".heif");
  }

  private void crossfade(Bitmap bmp) {
    empty.setVisibility(View.GONE);
    back.setImageBitmap(shown);
    back.setAlpha(1f);
    front.setAlpha(0f);
    front.setImageBitmap(bmp);
    Bitmap old = shown;
    shown = bmp;
    front.animate().alpha(1f).setDuration(FADE_MS).withEndAction(() -> {
      back.setImageDrawable(null);
      if (old != null && old != shown) old.recycle();
    }).start();
  }

  private void recycleShown(Bitmap keep) {
    if (shown != null && shown != keep) shown.recycle();
    shown = keep;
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
