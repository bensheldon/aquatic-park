package home.portal.frame;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.Shader;
import android.graphics.Typeface;
import android.os.Handler;
import android.os.Looper;
import android.view.View;

import java.io.File;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import java.util.TimeZone;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.function.Consumer;

/**
 * Persistent bottom bar for swimming at Aquatic Park, SF:
 * Layout: tide chart | water quality | weather. Currents are drawn by CurrentSidebar
 * from this view's data.
 *   tides     highs and lows at North Point, Pier 41; the curve is cosine-interpolated
 *             between them
 *   currents  southwest of Alcatraz
 *   weather   hourly forecast at Aquatic Park, with measured temperatures for the past
 *   water     the city's posted status and latest sample, the latest Surfrider sample, and
 *             the forecast water temperature at Pier 41
 * All of it comes from the Aquatic Park API (see {@link ApiFeed} and {@link Conditions}),
 * checked hourly on a background thread. The bar redraws every minute.
 */
final class InfoBar extends View {
  static final int HEIGHT = 150;
  /** Horizontal margin used throughout the bar and the current sidebar. */
  static final int MARGIN = 16;

  private static final TimeZone SF = TimeZone.getTimeZone("America/Los_Angeles");

  // ---- data (replaced wholesale on the UI thread) ----
  Conditions data = Conditions.EMPTY;
  /** Updated at: when the frame last refreshed its copy of the API's data, or 0. */
  private long updatedAt;
  /** The last check couldn't reach the API. */
  private boolean offline;
  private final ApiFeed feed;
  private Consumer<String> onStreamId;

  /** Called on the UI thread with the webcam's current YouTube ID, whenever the API gives one. */
  void setOnStreamId(Consumer<String> c) { onStreamId = c; }

  private final Handler handler = new Handler(Looper.getMainLooper());
  /** Views that draw from this bar's data (the current sidebar); redrawn with it. */
  private final List<View> dependents = new ArrayList<>();

  void addDependent(View v) { dependents.add(v); }

  @Override
  public void invalidate() {
    super.invalidate();
    if (dependents != null) for (View v : dependents) v.invalidate();
  }
  private final ExecutorService io = Executors.newSingleThreadExecutor();
  private final Runnable refresh = this::refresh;
  private final Runnable redraw = new Runnable() {
    @Override public void run() { invalidate(); handler.postDelayed(this, 60_000); }
  };

  private final Paint bg = new Paint();
  private final Paint label = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint big = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint small = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint line = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint fill = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint marker = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint divider = new Paint();
  private final Paint faint = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint gridFaint = new Paint();
  private final Paint currentPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint currentLabel = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint labelAmber = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint mediumBold = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint tideLabel = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint nowPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint headerSmall = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint tempPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint tempLabel = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint rainPaint = new Paint();
  private final Paint rainLabel = new Paint(Paint.ANTI_ALIAS_FLAG);

  InfoBar(Context c) {
    super(c);
    feed = new ApiFeed(ApiFeed.URL, new File(c.getFilesDir(), "api"));
    bg.setColor(Color.BLACK);
    label.setColor(Color.rgb(0x9A, 0x9A, 0x9A));
    label.setTextSize(17);
    label.setLetterSpacing(0.08f);
    big.setColor(Color.rgb(0xF0, 0xF0, 0xF0));
    big.setTextSize(30);
    big.setTypeface(Typeface.create(Typeface.DEFAULT, Typeface.BOLD));
    small.setColor(Color.rgb(0xDA, 0xDA, 0xDA));
    small.setTextSize(19);
    line.setColor(Color.rgb(0x3A, 0x6F, 0xF0)); // tide: deep blue (flood current is a lighter sky blue)
    line.setStrokeWidth(3);
    line.setStyle(Paint.Style.STROKE);
    marker.setColor(Color.rgb(0xFF, 0xC8, 0x3C));
    marker.setStrokeWidth(2);
    divider.setColor(Color.argb(60, 255, 255, 255));
    faint.setColor(Color.rgb(0x6A, 0x6A, 0x6A));
    faint.setTextSize(13);
    gridFaint.setColor(Color.argb(28, 255, 255, 255));
    int amber = Color.rgb(0xFF, 0xB0, 0x3B);
    currentPaint.setColor(amber);
    currentPaint.setStrokeWidth(3);
    currentLabel.setColor(amber);
    currentLabel.setTextSize(15);
    labelAmber.setColor(amber);
    labelAmber.setTextSize(17);
    labelAmber.setLetterSpacing(0.08f);
    mediumBold.setColor(Color.rgb(0xF0, 0xF0, 0xF0));
    mediumBold.setTextSize(24);
    mediumBold.setTypeface(Typeface.create(Typeface.DEFAULT, Typeface.BOLD));
    tideLabel.setColor(Color.rgb(0x9C, 0xB8, 0xFF));
    tideLabel.setTextSize(14);
    nowPaint.setColor(Color.WHITE);
    nowPaint.setStrokeWidth(2);
    headerSmall.setColor(Color.rgb(0xDA, 0xDA, 0xDA));
    headerSmall.setTextSize(17);
    tempPaint.setColor(Color.rgb(0xFF, 0x7A, 0x6B));
    tempPaint.setStrokeWidth(3);
    tempPaint.setStyle(Paint.Style.STROKE);
    tempLabel.setColor(Color.rgb(0xFF, 0x9A, 0x8C));
    tempLabel.setTextSize(15);
    rainPaint.setColor(Color.argb(150, 0x5A, 0xB8, 0xFF));
    rainLabel.setColor(Color.rgb(0x8C, 0xC8, 0xFF));
    rainLabel.setTextSize(14);
  }

  @Override
  protected void onAttachedToWindow() {
    super.onAttachedToWindow();
    handler.post(refresh);
    handler.post(redraw);
  }

  @Override
  protected void onDetachedFromWindow() {
    super.onDetachedFromWindow();
    handler.removeCallbacksAndMessages(null);
    io.shutdownNow();
  }

  /** Checks the API for new data now, then again in an hour, or in a minute if it failed. */
  void refresh() {
    handler.removeCallbacks(refresh);
    if (io.isShutdown()) return;
    boolean first = data == Conditions.EMPTY;
    io.execute(() -> {
      if (first) {
        // The saved copy shows right away, and stays if the API can't be reached.
        Conditions saved = feed.saved();
        long savedAt = feed.updatedAt();
        if (saved != null) handler.post(() -> show(saved, savedAt, false));
      }
      ApiFeed.Result r = feed.check();
      long at = feed.updatedAt();
      handler.post(() -> {
        show(r.data, at, !r.ok);
        handler.removeCallbacks(refresh);
        handler.postDelayed(refresh, r.nextCheckMs());
      });
    });
  }

  /** Shows new data, or keeps what's there if there's none. */
  private void show(Conditions fresh, long at, boolean isOffline) {
    if (fresh != null) data = fresh.orElse(data);
    updatedAt = at;
    offline = isOffline;
    if (data.youtubeId != null && onStreamId != null) onStreamId.accept(data.youtubeId);
    invalidate();
  }

  /** Chart window: this many hours back from now and forward from now. */
  static final int PAST_HOURS = 12, FUTURE_HOURS = 36;

  // ---------------------------------------------------------------- drawing

  static String clock(long t) {
    SimpleDateFormat f = new SimpleDateFormat("h:mma", Locale.US);
    f.setTimeZone(SF);
    return f.format(new Date(t)).toLowerCase(Locale.US).replace("m", "");
  }

  private static String hourLabel(long t) {
    SimpleDateFormat f = new SimpleDateFormat("ha", Locale.US);
    f.setTimeZone(SF);
    return f.format(new Date(t)).toLowerCase(Locale.US).replace("m", "");
  }

  @Override
  protected void onDraw(Canvas c) {
    int w = getWidth(), h = getHeight();
    c.drawRect(0, 0, w, h, bg);
    long now = System.currentTimeMillis();

    // Column layout: tide chart | water | weather (the webcam sits above the current sidebar).
    int cw = w;
    int x0 = 0, x2 = (int) (cw * 0.37f), x3 = (int) (cw * 0.63f); // tide and weather equal width
    c.drawRect(0, 20, 1, h - 20, divider); // between the current sidebar and the tide chart
    c.drawRect(x2, 20, x2 + 1, h - 20, divider);
    c.drawRect(x3, 20, x3 + 1, h - 20, divider);

    // Same horizontal margin at the screen edges and on both sides of each divider.
    final int pad = MARGIN;
    // Tide starts one margin right of the divider at the bar's left edge.
    drawChart(c, x0 + pad, x2 - pad, h, now);
    drawWater(c, x2 + pad, x3 - pad, now);
    drawWeather(c, x3 + pad, cw - pad, h, now);

    String status = StatusText.of(data, now, updatedAt, offline);
    if (status != null) {
      // Over the chart's hour labels, on the bar's own background.
      float sw = label.measureText(status);
      c.drawRect(w - pad - sw - 16, h - 24, w, h, bg);
      c.drawText(status, w - pad - sw, h - 8, label);
    }
  }

  /**
   * One chart over the window (past 12h .. next 36h): the tide as a filled blue curve
   * (shape only, no heights). The header gives the next high and low.
   */
  private void drawChart(Canvas c, int left, int right, int h, long now) {
    long t0 = now - PAST_HOURS * 3_600_000L, t1 = now + FUTURE_HOURS * 3_600_000L;
    float top = 50, bottom = h - 30;

    // Header: next tide turns; location tag on the right.
    String where = "PIER 41";
    c.drawText(where, right - label.measureText(where), 34, label);
    c.drawText("TIDE", left, 34, label);
    StringBuilder sb = new StringBuilder();
    int n = 0;
    for (Conditions.Event e : data.tideHiLo) {
      if (e.t <= now) continue;
      sb.append(sb.length() > 0 ? " · " : "").append(e.type.equals("H") ? "High " : "Low ").append(clock(e.t));
      if (++n == 2) break;
    }
    float hx = left + label.measureText("TIDE") + 14;
    c.drawText(ellipsize(sb.toString(), right - label.measureText(where) - 14 - hx, headerSmall), hx, 34, headerSmall);
    if (data.tide.size() < 2) return;

    // Midnight bands + hour labels.
    Calendar cal = Calendar.getInstance(SF);
    cal.setTimeInMillis(t0);
    cal.set(Calendar.MINUTE, 0); cal.set(Calendar.SECOND, 0); cal.set(Calendar.MILLISECOND, 0);
    for (long t = cal.getTimeInMillis(); t <= t1; t += 3_600_000L) {
      cal.setTimeInMillis(t);
      int hr = cal.get(Calendar.HOUR_OF_DAY);
      if (hr % 6 != 0 || t < t0) continue;
      float gx = left + (right - left) * (t - t0) / (float) (t1 - t0);
      c.drawLine(gx, top, gx, bottom, hr == 0 ? divider : gridFaint);
      String s = hr == 0 ? new SimpleDateFormat("EEE", Locale.US).format(new Date(t)) : hr == 12 ? "12p" : hr < 12 ? hr + "a" : (hr - 12) + "p";
      c.drawText(s, gx - label.measureText(s) / 2, h - 8, label);
    }

    // Tide curve (scaled to the window's own min/max).
    if (data.tide.size() >= 2) {
      float lo = Float.MAX_VALUE, hi = -Float.MAX_VALUE;
      for (Conditions.Point p : data.tide) {
        // With a margin, so the scale includes the highs and lows on either side of the window.
        if (p.t < t0 - 12 * 3_600_000L || p.t > t1 + 12 * 3_600_000L) continue;
        lo = Math.min(lo, p.v); hi = Math.max(hi, p.v);
      }
      float range = Math.max(hi - lo, 0.5f);
      Path path = new Path(), area = new Path();
      boolean started = false;
      float lastX = left;
      for (Conditions.Point p : data.tide) {
        if (p.t < t0 || p.t > t1) continue;
        float px = left + (right - left) * (p.t - t0) / (float) (t1 - t0);
        float py = bottom - (bottom - top) * (p.v - lo) / range;
        if (!started) { path.moveTo(px, py); area.moveTo(px, bottom); started = true; }
        path.lineTo(px, py); area.lineTo(px, py); lastX = px;
      }
      area.lineTo(lastX, bottom);
      area.close();
      fill.setShader(new LinearGradient(0, top, 0, bottom, Color.argb(110, 0x3A, 0x6F, 0xF0), Color.argb(10, 0x3A, 0x6F, 0xF0), Shader.TileMode.CLAMP));
      c.drawPath(area, fill);
      fill.setShader(null);
      c.drawPath(path, line);
      // High/low times on the curve.
      for (Conditions.Event e : data.tideHiLo) {
        if (e.t < t0 || e.t > t1) continue;
        float px = left + (right - left) * (e.t - t0) / (float) (t1 - t0);
        float py = bottom - (bottom - top) * (e.v - lo) / range;
        String s = (e.type.equals("H") ? "H " : "L ") + clock(e.t);
        float tx = Math.max(left, Math.min(right - tideLabel.measureText(s), px - tideLabel.measureText(s) / 2));
        deferLabel(s, tx, e.type.equals("H") ? Math.max(py - 6, top + 2) : Math.min(py + 18, bottom - 2), tideLabel);
      }
    }

    // Now marker.
    float nx = left + (right - left) * (now - t0) / (float) (t1 - t0);
    c.drawLine(nx, top - 4, nx, bottom, nowPaint);
    flushLabels(c);
  }

  /**
   * Weather over the same window as the tide chart: temperature line (°F) and
   * chance-of-rain bars. Header shows the current temperature and conditions.
   */
  private void drawWeather(Canvas c, int left, int right, int h, long now) {
    long t0 = now - PAST_HOURS * 3_600_000L, t1 = now + FUTURE_HOURS * 3_600_000L;
    float top = 50, bottom = h - 30;
    // Header.
    Conditions.Hour cur = data.hourAt(now);
    float whereX = right;
    if (cur != null) {
      // "AIR  60°  Light Rain…" to match the water column's "WATER  62°".
      c.drawText("AIR", left, 34, label);
      float ax = left + label.measureText("AIR") + 12;
      String t = cur.temp + "°";
      c.drawText(t, ax, 36, mediumBold);
      float tx = ax + mediumBold.measureText(t) + 10;
      c.drawText(ellipsize(cur.sky, whereX - 12 - tx, small), tx, 34, small);
    } else {
      c.drawText("WEATHER", left, 34, label);
    }

    // Day lines + labels (same positions as the tide chart).
    Calendar cal = Calendar.getInstance(SF);
    cal.setTimeInMillis(t0);
    cal.set(Calendar.MINUTE, 0); cal.set(Calendar.SECOND, 0); cal.set(Calendar.MILLISECOND, 0);
    for (long t = cal.getTimeInMillis(); t <= t1; t += 3_600_000L) {
      cal.setTimeInMillis(t);
      int hr = cal.get(Calendar.HOUR_OF_DAY);
      if ((hr != 0 && hr != 12) || t < t0) continue;
      float gx = left + (right - left) * (t - t0) / (float) (t1 - t0);
      c.drawLine(gx, top, gx, bottom, hr == 0 ? divider : gridFaint);
      String s = hr == 0 ? new SimpleDateFormat("EEE", Locale.US).format(new Date(t)) : "12p";
      c.drawText(s, gx - label.measureText(s) / 2, h - 8, label);
    }

    // Rain chance bars (0..100% of chart height).
    float barW = Math.max(1f, (right - left) / (float) (PAST_HOURS + FUTURE_HOURS) - 1f);
    for (Conditions.Point p : data.rainPct) {
      if (p.t < t0 || p.t >= t1 || p.v <= 0) continue;
      float px = left + (right - left) * (p.t - t0) / (float) (t1 - t0);
      c.drawRect(px, bottom - (bottom - top) * p.v / 100f, px + barW, bottom, rainPaint);
    }
    // Peak rain chance label.
    Conditions.Point peak = null;
    for (Conditions.Point p : data.rainPct) if (p.t >= now && p.t < t1 && (peak == null || p.v > peak.v)) peak = p;
    if (peak != null && peak.v >= 20) {
      float px = left + (right - left) * (peak.t - t0) / (float) (t1 - t0);
      String s = Math.round(peak.v) + "%";
      deferLabel(s, Math.max(left, Math.min(right - rainLabel.measureText(s), px - rainLabel.measureText(s) / 2)),
          Math.max(top + 12, bottom - (bottom - top) * peak.v / 100f - 4), rainLabel);
    }

    // Temperature line, scaled to the window's range.
    List<Conditions.Point> pts = new ArrayList<>();
    for (Conditions.Point p : data.tempF) if (p.t >= t0 && p.t <= t1) pts.add(p);
    if (pts.size() >= 2) {
      float lo = Float.MAX_VALUE, hi = -Float.MAX_VALUE;
      for (Conditions.Point p : pts) { lo = Math.min(lo, p.v); hi = Math.max(hi, p.v); }
      float pad = Math.max(2f, (hi - lo) * 0.15f);
      lo -= pad; hi += pad;
      Path path = new Path();
      Conditions.Point hiP = pts.get(0), loP = pts.get(0);
      for (int i = 0; i < pts.size(); i++) {
        Conditions.Point p = pts.get(i);
        float px = left + (right - left) * (p.t - t0) / (float) (t1 - t0);
        float py = bottom - (bottom - top) * (p.v - lo) / (hi - lo);
        if (i == 0) path.moveTo(px, py); else path.lineTo(px, py);
        if (p.t >= now && (p.v > hiP.v || hiP.t < now)) hiP = p;
        if (p.t >= now && (p.v < loP.v || loP.t < now)) loP = p;
      }
      c.drawPath(path, tempPaint);
      for (Conditions.Point p : new Conditions.Point[] {hiP, loP}) {
        if (p.t < now) continue;
        float px = left + (right - left) * (p.t - t0) / (float) (t1 - t0);
        float py = bottom - (bottom - top) * (p.v - lo) / (hi - lo);
        String s = Math.round(p.v) + "°";
        float tx = Math.max(left, Math.min(right - tempLabel.measureText(s), px - tempLabel.measureText(s) / 2));
        deferLabel(s, tx, p == hiP ? Math.max(py - 5, top + 10) : Math.min(py + 16, bottom - 2), tempLabel);
      }
    }
    float nx = left + (right - left) * (now - t0) / (float) (t1 - t0);
    c.drawLine(nx, top - 4, nx, bottom, nowPaint);
    flushLabels(c);
  }

  /**
   * Two entries, each a status dot plus two lines: the source (with its enterococcus
   * value) and how long ago it was sampled. The header shows the water temperature, marked as
   * a forecast because it comes from NOAA's model of the bay, not from a sensor.
   */
  private void drawWater(Canvas c, int left, int right, long now) {
    c.drawText("WATER QUALITY", left, 34, label);
    Float waterTemp = Conditions.valueAt(data.waterTempF, now);
    if (waterTemp != null) {
      String t = Math.round(waterTemp) + "°";
      float tx = left + label.measureText("WATER QUALITY") + 12;
      c.drawText(t, tx, 36, mediumBold);
      c.drawText("Forecast", tx, 51, faint);
    }
    fill.setShader(null);
    int green = Color.rgb(0x46, 0xA7, 0x58), amber = Color.rgb(0xF5, 0xA6, 0x23), red = Color.rgb(0xE5, 0x48, 0x4D);

    // City (SFPUC): posting status + weekly lab sample.
    int cityColor; String cityLine = "SFPUC";
    String cityStatus = data.cityStatusAt(now);
    if ("posted".equals(cityStatus)) { cityColor = amber; cityLine += " · Posted"; }
    else if ("discharge".equals(cityStatus)) { cityColor = red; cityLine += " · Discharge"; }
    else if ("safe".equals(cityStatus)) cityColor = data.cityOver ? red : green;
    else cityColor = Color.GRAY;
    if (data.citySample != null) cityLine += " · " + data.citySample;
    drawWaterEntry(c, left, right, 72, cityColor, cityLine, data.citySample != null ? UNIT : null, sampledAgo(data.cityDate));

    // Surfrider volunteer sample.
    int srColor = data.surfrider == null || data.surfriderStale ? Color.GRAY : data.surfriderOver ? red : data.surfriderCaution ? amber : green;
    String srLine = "Surfrider" + (data.surfrider != null ? " · " + Math.round(data.surfrider) : "");
    drawWaterEntry(c, left, right, 116, srColor, srLine, data.surfrider != null ? UNIT : null, sampledAgo(data.surfriderDate));
  }

  /** Enterococcus per 100 mL; drawn smaller and grayer after the value. */
  private static final String UNIT = "/100mL";

  private void drawWaterEntry(Canvas c, int left, int right, float y, int color, String line1,
      String unit, String line2) {
    fill.setColor(color);
    c.drawCircle(left + 9, y - 6, 9, fill);
    float tx = left + 28;
    String main = ellipsize(line1, right - tx, small);
    c.drawText(main, tx, y, small);
    if (unit != null) {
      float ux = tx + small.measureText(main) + 4;
      if (ux + faint.measureText(unit) <= right) c.drawText(unit, ux, y, faint);
    }
    if (line2 != null) c.drawText(ellipsize(line2, right - tx, faint), tx, y + 16, faint); // same size as the unit
  }

  /** "sampled today" / "sampled 1d ago" / "sampled 6d ago" for a yyyy-MM-dd date. */
  private static String sampledAgo(String ymd) {
    if (ymd == null) return null;
    try {
      SimpleDateFormat f = new SimpleDateFormat("yyyy-MM-dd", Locale.US);
      f.setTimeZone(SF);
      long days = (f.parse(f.format(new Date())).getTime() - f.parse(ymd).getTime()) / 86_400_000L;
      return days <= 0 ? "Sampled today" : "Sampled " + days + "d ago";
    } catch (Exception e) {
      return null;
    }
  }

  /** Sample date "yyyy-MM-dd" as "Mon 11/9". */
  private static String shortDate(String ymd) {
    try {
      SimpleDateFormat in = new SimpleDateFormat("yyyy-MM-dd", Locale.US);
      in.setTimeZone(SF);
      SimpleDateFormat out = new SimpleDateFormat("EEE M/d", Locale.US);
      out.setTimeZone(SF);
      return out.format(in.parse(ymd));
    } catch (Exception e) {
      return ymd;
    }
  }

  static String ellipsize(String s, float max, Paint p) {
    if (p.measureText(s) <= max) return s;
    while (s.length() > 1 && p.measureText(s + "…") > max) s = s.substring(0, s.length() - 1);
    return s + "…";
  }

  static String fmt1(float v) {
    return String.format(Locale.US, "%.1f", v);
  }

  // ---- chart labels: drawn last (over the now line) with a translucent dark halo ----
  private final List<Object[]> pendingLabels = new ArrayList<>();
  private final Paint halo = new Paint(Paint.ANTI_ALIAS_FLAG);
  {
    halo.setStyle(Paint.Style.STROKE);
    halo.setStrokeWidth(5);
    halo.setStrokeJoin(Paint.Join.ROUND);
    halo.setColor(Color.argb(170, 0, 0, 0));
  }

  private void deferLabel(String s, float x, float y, Paint p) {
    pendingLabels.add(new Object[] {s, x, y, p});
  }

  private void flushLabels(Canvas c) {
    for (Object[] l : pendingLabels) {
      Paint p = (Paint) l[3];
      p.setShadowLayer(6f, 0f, 0f, Color.BLACK);
      halo.setTextSize(p.getTextSize());
      c.drawText((String) l[0], (float) l[1], (float) l[2], halo);
      c.drawText((String) l[0], (float) l[1], (float) l[2], p);
    }
    pendingLabels.clear();
  }
}
