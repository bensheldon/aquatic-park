package home.portal.frame;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.DashPathEffect;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.Shader;
import android.graphics.Typeface;
import android.graphics.drawable.Drawable;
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
 *   weather   hourly forecast at Aquatic Park, with the station's temperatures for the
 *             past, and the wind
 *   water     the water temperature at Pier 41, any beach warning, the latest water quality
 *             sample, and the air quality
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
  private final Paint label = text(Palette.SECONDARY, 17, false);
  private final Paint header = text(Palette.PRIMARY, 17, false);
  private final Paint sky = text(Palette.PRIMARY, 18, false);
  private final Paint detail = text(Palette.SECONDARY, 14, false);
  /** Header readouts and the water column's values; the color and size are set as they're drawn. */
  private final Paint value = text(Palette.PRIMARY, 24, true);
  private final Paint line = stroke(Palette.TIDE);  // tide: deep blue (flood current is a lighter sky blue)
  private final Paint tempPaint = stroke(Palette.TEMP);
  private final Paint waterPaint = stroke(Palette.WATER_TEMP);
  private final Paint windPaint = stroke(Palette.WIND);
  private final Paint windArrow = stroke(Palette.WIND);
  private final Paint fill = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Drawable waterIcon, airIcon;
  private final Paint divider = new Paint();
  private final Paint gridFaint = new Paint();
  private final Paint nowPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint rainPaint = new Paint();
  private final Paint tideLabel = text(Palette.TIDE_LABEL, 14, false);
  private final Paint tempLabel = text(Palette.TEMP_LABEL, 14, false);
  private final Paint rainLabel = text(Palette.RAIN_LABEL, 14, false);
  private final Paint windLabel = text(Palette.WIND, 14, false);

  private static Paint text(int color, float size, boolean bold) {
    Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
    p.setColor(color);
    p.setTextSize(size);
    if (bold) p.setTypeface(Typeface.create(Typeface.DEFAULT, Typeface.BOLD));
    return p;
  }

  private static Paint stroke(int color) {
    Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
    p.setColor(color);
    p.setStrokeWidth(3);
    p.setStyle(Paint.Style.STROKE);
    return p;
  }

  InfoBar(Context c) {
    super(c);
    feed = new ApiFeed(ApiFeed.URL, new File(c.getFilesDir(), "api"));
    bg.setColor(Color.BLACK);
    waterIcon = c.getDrawable(R.drawable.water_quality).mutate();
    airIcon = c.getDrawable(R.drawable.air_quality).mutate();
    divider.setColor(Palette.DIVIDER);
    gridFaint.setColor(Palette.GRID);
    nowPaint.setColor(Color.WHITE);
    nowPaint.setStrokeWidth(2);
    rainPaint.setColor(Palette.RAIN);
    windPaint.setStrokeWidth(2.5f);
    windPaint.setPathEffect(new DashPathEffect(new float[] {6, 4}, 0));
    windArrow.setStrokeCap(Paint.Cap.ROUND);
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
    String where = "Pier 41";
    c.drawText(where, right - label.measureText(where), 34, label);
    c.drawText("Tide", left, 34, label);
    StringBuilder sb = new StringBuilder();
    int n = 0;
    for (Conditions.Event e : data.tideHiLo) {
      if (e.t <= now) continue;
      sb.append(sb.length() > 0 ? " · " : "").append(e.type.equals("H") ? "High " : "Low ").append(Wording.time(e.t));
      if (++n == 2) break;
    }
    float hx = left + label.measureText("Tide") + 12;
    c.drawText(ellipsize(sb.toString(), right - label.measureText(where) - 14 - hx, header), hx, 34, header);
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
      String s = dayOrHour(t, hr);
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
   * Weather over the same window as the tide chart: air and water temperature lines
   * (°F, one scale), dashed wind and chance-of-rain bars.
   */
  private void drawWeather(Canvas c, int left, int right, int h, long now) {
    long t0 = now - PAST_HOURS * 3_600_000L, t1 = now + FUTURE_HOURS * 3_600_000L;
    float top = 50, bottom = h - 30;
    // Header: "56°F  12 kt S ↑", with the sky on the right.
    Conditions.Hour cur = data.hourAt(now);
    if (cur == null) c.drawText("Weather", left, 34, label);
    else {
      Float temp = Conditions.valueAt(data.tempF, now), wind = Conditions.valueAt(data.windMph, now);
      float x = drawValue(c, Wording.air(temp == null ? cur.temp : temp), left, 24, Palette.TEMP_LABEL) + 14;
      if (wind != null) {
        x = drawValue(c, Wording.wind(wind, cur.windFrom), x, 22, Palette.WIND) + 4;
        Float from = Wording.compassDegrees(cur.windFrom);
        if (from != null) { drawWindArrow(c, x, 36, 21, from + 180); x += 21; }
        x += 14;
      }
      String s = ellipsize(cur.sky, right - x, sky);
      c.drawText(s, right - sky.measureText(s), 34, sky);
    }

    // Day lines + labels (same positions as the tide chart).
    Calendar cal = Calendar.getInstance(SF);
    cal.setTimeInMillis(t0);
    cal.set(Calendar.MINUTE, 0); cal.set(Calendar.SECOND, 0); cal.set(Calendar.MILLISECOND, 0);
    for (long t = cal.getTimeInMillis(); t <= t1; t += 3_600_000L) {
      cal.setTimeInMillis(t);
      int hr = cal.get(Calendar.HOUR_OF_DAY);
      if (hr % 6 != 0 || t < t0) continue;
      float gx = left + (right - left) * (t - t0) / (float) (t1 - t0);
      c.drawLine(gx, top, gx, bottom, hr == 0 ? divider : gridFaint);
      String s = dayOrHour(t, hr);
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

    // Wind, dashed, on its own scale, with the strongest still ahead labeled.
    float maxMph = 15;
    for (Conditions.Point p : data.windMph) maxMph = Math.max(maxMph, p.v * 1.15f);
    Path windPath = new Path();
    Conditions.Point windiest = null;
    for (Conditions.Point p : data.windMph) {
      if (p.t < t0 || p.t > t1) continue;
      float px = left + (right - left) * (p.t - t0) / (float) (t1 - t0);
      float py = bottom - (bottom - top) * 0.85f * p.v / maxMph;
      if (windPath.isEmpty()) windPath.moveTo(px, py); else windPath.lineTo(px, py);
      if (p.t >= now && (windiest == null || p.v > windiest.v)) windiest = p;
    }

    // Temperature line, scaled to the window's range. The water temperature shares its scale.
    List<Conditions.Point> pts = new ArrayList<>();
    for (Conditions.Point p : data.tempF) if (p.t >= t0 && p.t <= t1) pts.add(p);
    List<Conditions.Point> water = new ArrayList<>();
    for (Conditions.Point p : data.waterTempF) if (p.t >= t0 && p.t <= t1) water.add(p);
    if (pts.size() >= 2) {
      float lo = Float.MAX_VALUE, hi = -Float.MAX_VALUE;
      for (Conditions.Point p : pts) { lo = Math.min(lo, p.v); hi = Math.max(hi, p.v); }
      for (Conditions.Point p : water) { lo = Math.min(lo, p.v); hi = Math.max(hi, p.v); }
      float pad = Math.max(2f, (hi - lo) * 0.15f);
      lo -= pad; hi += pad;
      Path waterPath = new Path();
      for (Conditions.Point p : water) {
        float px = left + (right - left) * (p.t - t0) / (float) (t1 - t0);
        float py = bottom - (bottom - top) * (p.v - lo) / (hi - lo);
        if (waterPath.isEmpty()) waterPath.moveTo(px, py); else waterPath.lineTo(px, py);
      }
      c.drawPath(waterPath, waterPaint);
      c.drawPath(windPath, windPaint);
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
        String s = Wording.air(p.v);
        float tx = Math.max(left, Math.min(right - tempLabel.measureText(s), px - tempLabel.measureText(s) / 2));
        deferLabel(s, tx, p == hiP ? Math.max(py - 5, top + 10) : Math.min(py + 16, bottom - 2), tempLabel);
      }
    } else {
      c.drawPath(windPath, windPaint);
    }
    if (windiest != null) {
      String s = Wording.windKnots(windiest.v) + " kt";
      float px = left + (right - left) * (windiest.t - t0) / (float) (t1 - t0), sw = windLabel.measureText(s);
      deferLabel(s, Math.max(left, Math.min(right - sw, px - sw / 2)), bottom - 8, windLabel);
    }
    float nx = left + (right - left) * (now - t0) / (float) (t1 - t0);
    c.drawLine(nx, top - 4, nx, bottom, nowPaint);
    flushLabels(c);
  }

  /** The header shows the water temperature. Below: the water quality and the air quality. */
  private void drawWater(Canvas c, int left, int right, long now) {
    c.drawText("Water", left, 34, label);
    Float waterTemp = Conditions.valueAt(data.waterTempF, now);
    if (waterTemp != null) drawValue(c, Wording.water(waterTemp), left + label.measureText("Water") + 10, 24, Palette.WATER_TEMP);
    fill.setShader(null);
    Wording.Status warning = Wording.warning(data, now), quality = Wording.quality(data, now), air = Wording.airQuality(data, now);
    if (quality == null) quality = new Wording.Status(Wording.Icon.WATER, "—", "Water quality", Palette.SECONDARY, Palette.SECONDARY);
    if (warning == null) {
      drawStatus(c, left, right, 75, quality);
      if (air != null) drawStatus(c, left, right, 119, air);
    } else {
      // The warning comes first. The others move down and take one line each.
      drawStatus(c, left, right, 69, warning);
      drawStatusLine(c, left, right, 112, quality);
      if (air != null) drawStatusLine(c, left, right, 136, air);
    }
  }

  /** An icon and a value, with any age after it and its detail on the line below. `y` is the value's baseline. */
  private void drawStatus(Canvas c, int left, int right, float y, Wording.Status s) {
    drawIcon(c, s, left, y - 7, 24, 8);
    float x = left + 28;
    float end = drawValue(c, s.value, x, y, 20, s.color) + 8;
    if (!s.age.isEmpty()) c.drawText(ellipsize(s.age, right - end, detail), end, y, detail);
    c.drawText(ellipsize(s.detail, right - x, detail), x, y + 17, detail);
  }

  /** The same on one line. */
  private void drawStatusLine(Canvas c, int left, int right, float y, Wording.Status s) {
    drawIcon(c, s, left, y - 6, 20, 6);
    float x = drawValue(c, s.value, left + 28, y, 17, s.color) + 8;
    if (!s.detail.isEmpty()) c.drawText(ellipsize(s.detail, right - x, detail), x, y, detail);
  }

  /** A status's icon, `size` wide, or its dot, centered on `cy`, the middle of the value's capitals. */
  private void drawIcon(Canvas c, Wording.Status s, int left, float cy, int size, float dotRadius) {
    if (s.icon == Wording.Icon.DOT) {
      fill.setColor(s.iconColor);
      c.drawCircle(left + 9, cy, dotRadius, fill);
      return;
    }
    Drawable d = s.icon == Wording.Icon.WATER ? waterIcon : airIcon;
    int x = left + 11 - size / 2, y = Math.round(cy) - size / 2;
    d.setTint(s.iconColor);
    d.setBounds(x, y, x + size, y + size);
    d.draw(c);
  }

  /** Draws a bold value on the header's baseline and returns where it ends. */
  private float drawValue(Canvas c, String s, float x, float size, int color) { return drawValue(c, s, x, 36, size, color); }

  private float drawValue(Canvas c, String s, float x, float y, float size, int color) {
    value.setTextSize(size);
    value.setColor(color);
    c.drawText(s, x, y, value);
    return x + value.measureText(s);
  }

  /** An arrow pointing where the wind blows to, `z` wide, standing on the baseline `y`. */
  private void drawWindArrow(Canvas c, float x, float y, float z, float degrees) {
    float h = z * 0.38f;
    windArrow.setStrokeWidth(z * 0.12f);
    c.save();
    c.translate(x + z / 2, y - z * 0.36f);
    c.rotate(degrees);
    c.drawLine(0, h, 0, -h, windArrow);
    c.drawLine(0, -h, -h * 0.7f, -h * 0.3f, windArrow);
    c.drawLine(0, -h, h * 0.7f, -h * 0.3f, windArrow);
    c.restore();
  }

  /** A chart's hour label: "6a", "12p", or the day at midnight. */
  private static String dayOrHour(long t, int hr) {
    if (hr != 0) return hr == 12 ? "12p" : hr < 12 ? hr + "a" : (hr - 12) + "p";
    SimpleDateFormat f = new SimpleDateFormat("EEE", Locale.US);
    f.setTimeZone(SF);
    return f.format(new Date(t));
  }

  static String ellipsize(String s, float max, Paint p) {
    if (p.measureText(s) <= max) return s;
    while (s.length() > 1 && p.measureText(s + "…") > max) s = s.substring(0, s.length() - 1);
    return s + "…";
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
