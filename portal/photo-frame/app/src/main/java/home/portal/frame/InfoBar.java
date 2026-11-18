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

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import java.util.TimeZone;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Persistent bottom bar for swimming at Aquatic Park, SF:
 * Layout: tide chart | water quality | weather. Currents are drawn by CurrentSidebar
 * from this view's data.
 *   tides     NOAA CO-OPS station 9414305 (North Point, Pier 41, next to Pier 35). It's a
 *             subordinate station with only high/low times, so the curve is cosine-
 *             interpolated between them.
 *   currents  NOAA CO-OPS SFB1205 "North Point, Pier 35", bin 15 (12 ft)
 *   weather   NWS hourly forecast, gridpoint MTR/85,107 (Aquatic Park)
 *   water     city lab results: DataSF v3fv-x3ux (official), station BAY#211_SL;
 *             posting status + Surfrider sample: bwtf-sf.vercel.app (Surfrider SF's unofficial dashboard; undocumented):
 *             SFPUC posting status for Aquatic Park (station BAY#211_SL) and the latest
 *             Surfrider Blue Water Task Force enterococcus sample there
 * Fetches hourly on a background thread and redraws every minute.
 */
final class InfoBar extends View {
  static final int HEIGHT = 150;
  /** Horizontal margin used throughout the bar and the current sidebar. */
  static final int MARGIN = 16;
  /** Webcam video size at the right end of the bar (16:9, full bar height minus margins). */
  static final int WEBCAM_H = HEIGHT - 2 * MARGIN, WEBCAM_W = WEBCAM_H * 16 / 9;

  private static final String NOAA = "https://api.tidesandcurrents.noaa.gov/api/prod/datagetter";
  private static final String TIDE_STATION = "9414305"; // North Point, Pier 41 (highs/lows only)
  private static final String CURRENT_STATION = "SFB1205";
  private static final String CURRENT_BIN = "15";
  private static final String NWS_HOURLY = "https://api.weather.gov/gridpoints/MTR/85,107/forecast/hourly";
  /** Raw gridpoint series (temperature, chance of rain) for the 48h weather chart. */
  private static final String NWS_GRID = "https://api.weather.gov/gridpoints/MTR/85,107";
  /** Observed temperatures for the past hours (forecast series start mid-day). */
  private static final String NWS_OBS = "https://api.weather.gov/stations/SFOC1/observations?limit=100";
  private static final String BWTF = "https://bwtf-sf.vercel.app/api/today/";
  private static final String BEACH_STATION = "BAY#211_SL"; // Aquatic Park
  /** SFPUC beach sampling results, official DataSF (Socrata) dataset. */
  private static final String DATASF = "https://data.sf.gov/resource/v3fv-x3ux.json";
  private static final double ENTERO_LIMIT = 104;
  /**
   * Water temperature stations, closest first. Golden Gate (Fort Point) is the closest to
   * Aquatic Park but its sensor has been offline since at least Oct 2026; Alameda is the
   * nearest working NOAA sensor. The first with a reading in the last 3 h wins.
   */
  private static final String[][] WATER_TEMP_STATIONS = {
      {"9414290", "Golden Gate"}, {"9414750", "Alameda"}};
  private static final long REFRESH_MS = 60 * 60_000; // hourly; the chart itself redraws every minute
  private static final TimeZone SF = TimeZone.getTimeZone("America/Los_Angeles");

  // ---- data (replaced wholesale on the UI thread) ----
  static final class Point { long t; float v; Point(long t, float v) { this.t = t; this.v = v; } }
  static final class Event { long t; String type; float v; Event(long t, String type, float v) { this.t = t; this.type = type; this.v = v; } }
  private static final class Hour { long t; int temp; String wind; String sky; }

  private List<Point> tide = new ArrayList<>();      // today, 6-min, ft MLLW
  private List<Event> tideHiLo = new ArrayList<>();  // today + tomorrow
  List<Point> current = new ArrayList<>();   // today + tomorrow, 30-min, knots (+flood)
  List<Event> currentEvents = new ArrayList<>(); // flood/ebb max + slack
  private List<Hour> hours = new ArrayList<>();
  private List<Point> tempF = new ArrayList<>();     // observed (past) + forecast, hourly, °F
  private List<Point> rainPct = new ArrayList<>();   // forecast chance of rain, hourly, %
  /** SFPUC map status today: safe | posted | discharge | null (unknown). */
  private String cityStatus;
  private Float waterTempF; private String waterTempWhere;
  /** City's latest sample at Aquatic Park: enterococcus value and how long ago. */
  private String citySample, cityDate; private boolean cityOver;
  /** Latest Surfrider sample (enterococcus MPN/100 mL), its age text, and limits. */
  private Double sample; private String sampleDate; private boolean sampleOver, sampleCaution, sampleStale;
  private long fetchedAt;
  private String error;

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
    bg.setColor(Color.argb(235, 0x1A, 0x1A, 0x1A));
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

  private void refresh() {
    handler.removeCallbacks(refresh);
    io.execute(() -> {
      List<Point> t = null, cur = null; List<Event> hl = null, ce = null; List<Hour> h = null;
      StringBuilder err = new StringBuilder();
      // +2h so the chart (which slides with "now") stays covered until the next hourly fetch.
      String win = "&begin_date=" + windowStart() + "&range=" + (PAST_HOURS + FUTURE_HOURS + 2);
      // Highs/lows with a margin on both sides so the curve covers the whole window.
      String tideWin = "&begin_date=" + windowStart(PAST_HOURS + 12) + "&range=" + (PAST_HOURS + FUTURE_HOURS + 24);
      try {
        hl = events(noaa("station=" + TIDE_STATION + "&product=predictions&datum=MLLW&interval=hilo" + tideWin), "predictions", "t", "type", "v");
        t = curveFromHiLo(hl);
      } catch (Exception e) { err.append("tides "); }
      String cb = "station=" + CURRENT_STATION + "&bin=" + CURRENT_BIN + "&product=currents_predictions" + win;
      try { cur = points(noaa(cb + "&interval=30"), "current_predictions.cp", "Time", "Velocity_Major"); } catch (Exception e) { err.append("currents "); }
      try { ce = events(noaa(cb + "&interval=max_slack"), "current_predictions.cp", "Time", "Type", "Velocity_Major"); } catch (Exception e) { err.append("currents "); }
      try { h = weather(); } catch (Exception e) { err.append("weather "); }
      List<Point> temps = null, rain = null;
      try {
        JSONObject grid = new JSONObject(get(NWS_GRID)).getJSONObject("properties");
        temps = series(grid.getJSONObject("temperature").getJSONArray("values"), true);
        rain = series(grid.getJSONObject("probabilityOfPrecipitation").getJSONArray("values"), false);
        try {
          List<Point> obs = observations();
          long firstForecast = temps.isEmpty() ? Long.MAX_VALUE : temps.get(0).t;
          List<Point> merged = new ArrayList<>();
          for (Point o : obs) if (o.t < firstForecast) merged.add(o);
          merged.addAll(temps);
          temps = merged;
        } catch (Exception ignored) {
          // past temperatures are optional
        }
      } catch (Exception e) { err.append("weather "); }
      final List<Point> ftemps = temps, frain = rain;
      String city = null; JSONObject site = null; double limit = 104, caution = 36;
      try {
        JSONObject days = new JSONObject(get(BWTF + "replay")).getJSONObject("stations").getJSONObject(BEACH_STATION);
        List<String> dates = new ArrayList<>();
        for (java.util.Iterator<String> it = days.keys(); it.hasNext(); ) dates.add(it.next());
        java.util.Collections.sort(dates);
        if (!dates.isEmpty()) {
          city = days.optString(dates.get(dates.size() - 1), null);
        }
      } catch (Exception e) { err.append("water "); }
      // City's latest lab sample (weekly) from the official DataSF dataset.
      String cs = null, cdate = null; boolean cover = false;
      try {
        String key = java.net.URLEncoder.encode(BEACH_STATION, "UTF-8");
        JSONArray rows = new JSONArray(get(DATASF + "?source=" + key
            + "&analyte=ENTERO&$order=sample_date%20DESC&$limit=1"));
        if (rows.length() > 0) {
          JSONObject r = rows.getJSONObject(0);
          cs = r.optString("data", null);            // e.g. "31" or "<10"
          cdate = r.optString("sample_date", "").substring(0, 10);
          try { cover = Double.parseDouble(cs.replaceAll("[^0-9.]", "")) > ENTERO_LIMIT && !cs.startsWith("<"); }
          catch (NumberFormatException ignored) { }
        }
      } catch (Exception e) { android.util.Log.w("InfoBar", "DataSF fetch failed", e); err.append("water "); }
      try {
        JSONObject sr = new JSONObject(get(BWTF + "surfrider"));
        limit = sr.optDouble("limit", limit); caution = sr.optDouble("caution", caution);
        JSONArray sites = sr.getJSONArray("sites");
        for (int i = 0; i < sites.length(); i++) {
          JSONObject o = sites.getJSONObject(i);
          if (BEACH_STATION.equals(o.optString("key"))) { site = o; break; }
        }
      } catch (Exception e) { if (city != null) err.append("water "); }
      Float wt = null; String wtWhere = null;
      for (String[] st : WATER_TEMP_STATIONS) {
        try {
          JSONArray d = noaa("station=" + st[0] + "&product=water_temperature&date=latest").getJSONArray("data");
          JSONObject last = d.getJSONObject(d.length() - 1);
          if (System.currentTimeMillis() - noaaTime(last.getString("t")) < 3 * 3_600_000L && !last.getString("v").isEmpty()) {
            wt = (float) last.getDouble("v"); wtWhere = st[1];
            break;
          }
        } catch (Exception ignored) { /* try the next station */ }
      }
      final Float fwt = wt; final String fwtWhere = wtWhere;
      final String fcity = city, fcdate = cdate, fcs = cs; final boolean fcover = cover;
      final JSONObject fsite = site;
      final List<Point> ft = t, fcur = cur; final List<Event> fhl = hl, fce = ce; final List<Hour> fh = h;
      final String ferr = err.length() == 0 ? null : "No data: " + err.toString().trim();
      handler.post(() -> {
        if (ft != null) tide = ft;
        if (fhl != null) tideHiLo = fhl;
        if (fcur != null) current = fcur;
        if (fce != null) currentEvents = fce;
        if (fh != null) hours = fh;
        if (ftemps != null) tempF = ftemps;
        if (frain != null) rainPct = frain;
        cityStatus = fcity;
        waterTempF = fwt;
        waterTempWhere = fwtWhere;
        citySample = fcs;
        cityDate = fcdate;
        cityOver = fcover;

        if (fsite != null) {
          sample = fsite.has("value") && !fsite.isNull("value") ? fsite.optDouble("value") : null;
          sampleDate = fsite.optString("date", null);
          sampleOver = fsite.optBoolean("over");
          sampleCaution = fsite.optBoolean("caution");
          sampleStale = fsite.optBoolean("stale");
        }
        error = ferr;
        fetchedAt = System.currentTimeMillis();
        invalidate();
      });
    });
    handler.postDelayed(refresh, REFRESH_MS);
  }

  // ---------------------------------------------------------------- fetching

  /** Chart window: this many hours back from now and forward from now. */
  static final int PAST_HOURS = 12, FUTURE_HOURS = 36;
  /** Currents moved to {@link CurrentSidebar}; the bar chart now shows only the tide. */
  private static final boolean SHOW_CURRENT_IN_BAR = false;

  /** NOAA begin_date for PAST_HOURS ago, on the hour, URL-encoded ("yyyyMMdd HH:mm"). */
  private static String windowStart() {
    return windowStart(PAST_HOURS);
  }

  private static String windowStart(int hoursBack) {
    SimpleDateFormat f = new SimpleDateFormat("yyyyMMdd'%20'HH:00", Locale.US);
    f.setTimeZone(SF);
    return f.format(new Date(System.currentTimeMillis() - hoursBack * 3_600_000L));
  }

  /** Smooth tide curve (every 10 min) by cosine interpolation between highs and lows. */
  private static List<Point> curveFromHiLo(List<Event> hl) {
    List<Point> out = new ArrayList<>();
    for (int i = 1; i < hl.size(); i++) {
      Event a = hl.get(i - 1), b = hl.get(i);
      for (long t = a.t; t < b.t; t += 600_000L) {
        double f = (1 - Math.cos(Math.PI * (t - a.t) / (double) (b.t - a.t))) / 2;
        out.add(new Point(t, (float) (a.v + (b.v - a.v) * f)));
      }
    }
    if (!hl.isEmpty()) { Event last = hl.get(hl.size() - 1); out.add(new Point(last.t, last.v)); }
    return out;
  }

  private static JSONObject noaa(String query) throws Exception {
    return new JSONObject(get(NOAA + "?" + query + "&units=english&time_zone=lst_ldt&format=json&application=portal_photo_frame"));
  }

  private static JSONArray at(JSONObject o, String path) throws Exception {
    String[] parts = path.split("\\.");
    for (int i = 0; i < parts.length - 1; i++) o = o.getJSONObject(parts[i]);
    return o.getJSONArray(parts[parts.length - 1]);
  }

  private static long noaaTime(String s) throws Exception {
    SimpleDateFormat f = new SimpleDateFormat("yyyy-MM-dd HH:mm", Locale.US);
    f.setTimeZone(SF);
    return f.parse(s).getTime();
  }

  private static List<Point> points(JSONObject o, String path, String tk, String vk) throws Exception {
    JSONArray a = at(o, path);
    List<Point> out = new ArrayList<>();
    for (int i = 0; i < a.length(); i++) {
      JSONObject p = a.getJSONObject(i);
      out.add(new Point(noaaTime(p.getString(tk)), (float) p.getDouble(vk)));
    }
    return out;
  }

  private static List<Event> events(JSONObject o, String path, String tk, String typek, String vk) throws Exception {
    JSONArray a = at(o, path);
    List<Event> out = new ArrayList<>();
    for (int i = 0; i < a.length(); i++) {
      JSONObject p = a.getJSONObject(i);
      out.add(new Event(noaaTime(p.getString(tk)), p.getString(typek), (float) p.getDouble(vk)));
    }
    return out;
  }

  private static List<Hour> weather() throws Exception {
    JSONArray periods = new JSONObject(get(NWS_HOURLY)).getJSONObject("properties").getJSONArray("periods");
    SimpleDateFormat iso = new SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ssXXX", Locale.US);
    List<Hour> out = new ArrayList<>();
    for (int i = 0; i < Math.min(periods.length(), 24); i++) {
      JSONObject p = periods.getJSONObject(i);
      Hour h = new Hour();
      h.t = iso.parse(p.getString("startTime")).getTime();
      h.temp = p.getInt("temperature");
      h.wind = p.optString("windDirection") + " " + p.optString("windSpeed").replace(" mph", "");
      h.sky = p.optString("shortForecast");
      out.add(h);
    }
    return out;
  }

  /**
   * Expands NWS gridpoint values ("2026-11-15T16:00:00+00:00/PT2H") into hourly points.
   * Temperatures arrive in °C and are converted to °F.
   */
  private static List<Point> series(JSONArray values, boolean celsius) throws Exception {
    SimpleDateFormat iso = new SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ssXXX", Locale.US);
    List<Point> out = new ArrayList<>();
    for (int i = 0; i < values.length(); i++) {
      JSONObject o = values.getJSONObject(i);
      if (o.isNull("value")) continue;
      String[] vt = o.getString("validTime").split("/");
      long start = iso.parse(vt[0]).getTime();
      int hoursLong = durationHours(vt.length > 1 ? vt[1] : "PT1H");
      float v = (float) o.getDouble("value");
      if (celsius) v = v * 9f / 5f + 32f;
      for (int k = 0; k < hoursLong; k++) out.add(new Point(start + k * 3_600_000L, v));
    }
    return out;
  }

  /** ISO-8601 duration like P1DT6H or PT3H, in whole hours (min 1). */
  private static int durationHours(String d) {
    java.util.regex.Matcher m = java.util.regex.Pattern.compile("P(?:(\\d+)D)?(?:T(?:(\\d+)H)?)?").matcher(d);
    if (!m.find()) return 1;
    int days = m.group(1) == null ? 0 : Integer.parseInt(m.group(1));
    int hrs = m.group(2) == null ? 0 : Integer.parseInt(m.group(2));
    return Math.max(1, days * 24 + hrs);
  }

  private static List<Point> observations() throws Exception {
    JSONArray f = new JSONObject(get(NWS_OBS)).getJSONArray("features");
    SimpleDateFormat iso = new SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ssXXX", Locale.US);
    List<Point> out = new ArrayList<>();
    for (int i = f.length() - 1; i >= 0; i--) { // API returns newest first
      JSONObject p = f.getJSONObject(i).getJSONObject("properties");
      JSONObject t = p.optJSONObject("temperature");
      if (t == null || t.isNull("value")) continue;
      out.add(new Point(iso.parse(p.getString("timestamp")).getTime(), (float) (t.getDouble("value") * 9 / 5 + 32)));
    }
    return out;
  }

  private static String get(String url) throws Exception {
    HttpURLConnection c = (HttpURLConnection) new URL(url).openConnection();
    c.setConnectTimeout(15_000);
    c.setReadTimeout(20_000);
    c.setRequestProperty("User-Agent", "portal-photo-frame (personal use)"); // NWS requires one
    c.setRequestProperty("Accept", "application/geo+json, application/json");
    try (InputStream in = c.getInputStream()) {
      ByteArrayOutputStream b = new ByteArrayOutputStream();
      byte[] buf = new byte[16 * 1024];
      for (int n; (n = in.read(buf)) > 0; ) b.write(buf, 0, n);
      return b.toString("UTF-8");
    } finally {
      c.disconnect();
    }
  }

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

    // Column layout: tide chart | water | weather | webcam (a WebView placed over the
    // right end by FrameActivity; WEBCAM_W reserves its space).
    int cw = w - WEBCAM_W - MARGIN;
    int x0 = 0, x2 = (int) (cw * 0.37f), x3 = (int) (cw * 0.63f); // tide and weather equal width
    c.drawRect(x2, 20, x2 + 1, h - 20, divider);
    c.drawRect(x3, 20, x3 + 1, h - 20, divider);
    c.drawRect(cw, 20, cw + 1, h - 20, divider);

    // Same horizontal margin at the screen edges and on both sides of each divider.
    final int pad = MARGIN;
    drawChart(c, x0 + pad, x2 - pad, h, now);
    drawWater(c, x2 + pad, x3 - pad, h);
    drawWeather(c, x3 + pad, cw - pad, h, now);

    if (error != null) c.drawText(error, w - 16 - small.measureText(error), h - 8, label);
  }

  /**
   * One chart over the window (past 12h .. next 36h): the tide as a filled blue curve
   * (shape only, no heights) and the Pier 35 current as an amber line around a zero
   * axis (above = flood, below = ebb). Header text gives the current numbers.
   */
  private void drawChart(Canvas c, int left, int right, int h, long now) {
    long t0 = now - PAST_HOURS * 3_600_000L, t1 = now + FUTURE_HOURS * 3_600_000L;
    float top = 50, bottom = h - 30, mid = (top + bottom) / 2;

    // Header: next tide turns; location tag on the right.
    String where = "PIER 41";
    c.drawText(where, right - label.measureText(where), 34, label);
    c.drawText("TIDE", left, 34, label);
    StringBuilder sb = new StringBuilder();
    int n = 0;
    for (Event e : tideHiLo) {
      if (e.t <= now) continue;
      sb.append(sb.length() > 0 ? " · " : "").append(e.type.equals("H") ? "High " : "Low ").append(clock(e.t));
      if (++n == 2) break;
    }
    float hx = left + label.measureText("TIDE") + 14;
    c.drawText(ellipsize(sb.toString(), right - label.measureText(where) - 14 - hx, headerSmall), hx, 34, headerSmall);
    if (tide.size() < 2) return;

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
    if (tide.size() >= 2) {
      float lo = Float.MAX_VALUE, hi = -Float.MAX_VALUE;
      for (Point p : tide) { lo = Math.min(lo, p.v); hi = Math.max(hi, p.v); }
      float range = Math.max(hi - lo, 0.5f);
      Path path = new Path(), area = new Path();
      boolean started = false;
      float lastX = left;
      for (Point p : tide) {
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
      for (Event e : tideHiLo) {
        if (e.t < t0 || e.t > t1) continue;
        float px = left + (right - left) * (e.t - t0) / (float) (t1 - t0);
        float py = bottom - (bottom - top) * (e.v - lo) / range;
        String s = (e.type.equals("H") ? "H " : "L ") + clock(e.t);
        float tx = Math.max(left, Math.min(right - tideLabel.measureText(s), px - tideLabel.measureText(s) / 2));
        deferLabel(s, tx, e.type.equals("H") ? Math.max(py - 6, top + 2) : Math.min(py + 18, bottom - 2), tideLabel);
      }
    }

    // Current line around a zero axis; amplitude scaled to the window's max speed.
    if (SHOW_CURRENT_IN_BAR && current.size() >= 2) {
      float max = 0.5f;
      for (Point p : current) if (p.t >= t0 && p.t <= t1) max = Math.max(max, Math.abs(p.v));
      float amp = (bottom - top) / 2 - 4;
      c.drawLine(left, mid, right, mid, gridFaint);
      Path path = new Path();
      boolean started = false;
      for (Point p : current) {
        if (p.t < t0 || p.t > t1) continue;
        float px = left + (right - left) * (p.t - t0) / (float) (t1 - t0);
        float py = mid - amp * p.v / max;
        if (!started) { path.moveTo(px, py); started = true; } else path.lineTo(px, py);
      }
      currentPaint.setStyle(Paint.Style.STROKE);
      c.drawPath(path, currentPaint);
      // Peak flood/ebb speeds.
      for (Event e : currentEvents) {
        if (e.t < t0 || e.t > t1 || e.type.equals("slack")) continue;
        float px = left + (right - left) * (e.t - t0) / (float) (t1 - t0);
        float py = mid - amp * e.v / max;
        String s = fmt1(Math.abs(e.v));
        float tx = Math.max(left, Math.min(right - currentLabel.measureText(s), px - currentLabel.measureText(s) / 2));
        c.drawText(s, tx, e.v >= 0 ? py - 5 : py + 16, currentLabel);
      }
    }

    // Now marker.
    float nx = left + (right - left) * (now - t0) / (float) (t1 - t0);
    c.drawLine(nx, top - 4, nx, bottom, nowPaint);
    flushLabels(c);
    if (SHOW_CURRENT_IN_BAR && !current.isEmpty()) {
      float max = 0.5f;
      for (Point p : current) if (p.t >= t0 && p.t <= t1) max = Math.max(max, Math.abs(p.v));
      float amp = (bottom - top) / 2 - 4;
      currentPaint.setStyle(Paint.Style.FILL);
      c.drawCircle(nx, mid - amp * interp(current, now) / max, 5, currentPaint);
    }
  }

  /**
   * Weather over the same window as the tide chart: temperature line (°F) and
   * chance-of-rain bars. Header shows the current temperature and conditions.
   */
  private void drawWeather(Canvas c, int left, int right, int h, long now) {
    long t0 = now - PAST_HOURS * 3_600_000L, t1 = now + FUTURE_HOURS * 3_600_000L;
    float top = 50, bottom = h - 30;
    // Header.
    Hour cur = null;
    for (Hour hr : hours) if (hr.t <= now) cur = hr;
    if (cur == null && !hours.isEmpty()) cur = hours.get(0);
    String where = "AQUATIC PARK";
    float whereX = right - label.measureText(where);
    c.drawText(where, whereX, 34, label);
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
    for (Point p : rainPct) {
      if (p.t < t0 || p.t >= t1 || p.v <= 0) continue;
      float px = left + (right - left) * (p.t - t0) / (float) (t1 - t0);
      c.drawRect(px, bottom - (bottom - top) * p.v / 100f, px + barW, bottom, rainPaint);
    }
    // Peak rain chance label.
    Point peak = null;
    for (Point p : rainPct) if (p.t >= now && p.t < t1 && (peak == null || p.v > peak.v)) peak = p;
    if (peak != null && peak.v >= 20) {
      float px = left + (right - left) * (peak.t - t0) / (float) (t1 - t0);
      String s = Math.round(peak.v) + "%";
      deferLabel(s, Math.max(left, Math.min(right - rainLabel.measureText(s), px - rainLabel.measureText(s) / 2)),
          Math.max(top + 12, bottom - (bottom - top) * peak.v / 100f - 4), rainLabel);
    }

    // Temperature line, scaled to the window's range.
    List<Point> pts = new ArrayList<>();
    for (Point p : tempF) if (p.t >= t0 && p.t <= t1) pts.add(p);
    if (pts.size() >= 2) {
      float lo = Float.MAX_VALUE, hi = -Float.MAX_VALUE;
      for (Point p : pts) { lo = Math.min(lo, p.v); hi = Math.max(hi, p.v); }
      float pad = Math.max(2f, (hi - lo) * 0.15f);
      lo -= pad; hi += pad;
      Path path = new Path();
      Point hiP = pts.get(0), loP = pts.get(0);
      for (int i = 0; i < pts.size(); i++) {
        Point p = pts.get(i);
        float px = left + (right - left) * (p.t - t0) / (float) (t1 - t0);
        float py = bottom - (bottom - top) * (p.v - lo) / (hi - lo);
        if (i == 0) path.moveTo(px, py); else path.lineTo(px, py);
        if (p.t >= now && (p.v > hiP.v || hiP.t < now)) hiP = p;
        if (p.t >= now && (p.v < loP.v || loP.t < now)) loP = p;
      }
      c.drawPath(path, tempPaint);
      for (Point p : new Point[] {hiP, loP}) {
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
   * value) and how long ago it was sampled. The header shows when the frame last checked.
   */
  private void drawWater(Canvas c, int left, int right, int h) {
    // Header: "WATER  62°" (station is in the notes, not shown).
    c.drawText("WATER", left, 34, label);
    if (waterTempF != null) {
      c.drawText(Math.round(waterTempF) + "°", left + label.measureText("WATER") + 12, 36, mediumBold);
    }
    fill.setShader(null);
    int green = Color.rgb(0x46, 0xA7, 0x58), amber = Color.rgb(0xF5, 0xA6, 0x23), red = Color.rgb(0xE5, 0x48, 0x4D);

    // City (SFPUC): posting status + weekly lab sample.
    int cityColor; String cityLine = "SFPUC";
    if ("posted".equals(cityStatus)) { cityColor = amber; cityLine += " · Posted"; }
    else if ("discharge".equals(cityStatus)) { cityColor = red; cityLine += " · Discharge"; }
    else if ("safe".equals(cityStatus)) cityColor = cityOver ? red : green;
    else cityColor = Color.GRAY;
    if (citySample != null) cityLine += " · " + citySample;
    drawWaterEntry(c, left, right, 72, cityColor, cityLine, citySample != null ? UNIT : null, sampledAgo(cityDate));

    // Surfrider volunteer sample.
    int srColor = sample == null || sampleStale ? Color.GRAY : sampleOver ? red : sampleCaution ? amber : green;
    String srLine = "Surfrider" + (sample != null ? " · " + Math.round(sample) : "");
    drawWaterEntry(c, left, right, 116, srColor, srLine, sample != null ? UNIT : null, sampledAgo(sampleDate));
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
    if (line2 != null) c.drawText(ellipsize(line2, right - tx, label), tx, y + 17, label);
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

  private static String ellipsize(String s, float max, Paint p) {
    if (p.measureText(s) <= max) return s;
    while (s.length() > 1 && p.measureText(s + "…") > max) s = s.substring(0, s.length() - 1);
    return s + "…";
  }

  static String fmt1(float v) {
    return String.format(Locale.US, "%.1f", v);
  }

  static float interp(List<Point> pts, long t) {
    if (pts.isEmpty()) return 0;
    if (t <= pts.get(0).t) return pts.get(0).v;
    for (int i = 1; i < pts.size(); i++) {
      Point a = pts.get(i - 1), b = pts.get(i);
      if (t <= b.t) return a.v + (b.v - a.v) * (t - a.t) / (float) (b.t - a.t);
    }
    return pts.get(pts.size() - 1).v;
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
