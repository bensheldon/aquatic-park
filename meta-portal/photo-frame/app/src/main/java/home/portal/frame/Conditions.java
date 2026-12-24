package home.portal.frame;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Locale;

/**
 * What the frame shows, read from the Aquatic Park API's v1/latest.json. The API's contract is
 * api/docs/api/v1.openapi.yaml. A section that's missing or can't be read is left
 * empty, so the others still show.
 */
final class Conditions {
  static final class Point { final long t; final float v; Point(long t, float v) { this.t = t; this.v = v; } }
  static final class Event {
    final long t; final String type; final float v;
    Event(long t, String type, float v) { this.t = t; this.type = type; this.v = v; }
  }
  static final class Hour {
    final long t; final int temp; final String windFrom, sky;
    Hour(long t, int temp, String windFrom, String sky) { this.t = t; this.temp = temp; this.windFrom = windFrom; this.sky = sky; }
  }

  static final Conditions EMPTY = new Conditions();
  private static final ZoneId SF = ZoneId.of("America/Los_Angeles");
  private static final long HOUR_MS = 3_600_000L;

  /** Fetched at: when the API last refreshed its copy of the sources, or 0 if it didn't say. */
  long fetchedAt;

  List<Event> tideHiLo = Collections.emptyList();       // "H" and "L", ft MLLW
  List<Point> tide = Collections.emptyList();           // every 10 min, drawn between the highs and lows
  List<Point> current = Collections.emptyList();        // every 30 min, knots (+ flood, - ebb)
  List<Event> currentEvents = Collections.emptyList();  // "flood", "ebb" and "slack"
  /** Where the current is predicted, e.g. "Alcatraz SW". */
  String currentPlace;

  List<Hour> hours = Collections.emptyList();
  List<Point> tempF = Collections.emptyList();          // station readings for the past, then the forecast
  List<Point> rainPct = Collections.emptyList();
  List<Point> windMph = Collections.emptyList();
  /** Hourly US Air Quality Index, modeled. Optional in the API. */
  List<Point> airQuality = Collections.emptyList();

  /** NOAA's Bay model at Pier 41, hourly, °F. */
  List<Point> waterTempF = Collections.emptyList();

  /**
   * The city's status for the beach, in lowercase (safe, posted, discharge, closed, or one this app
   * doesn't know), and its date. Null when the city hasn't said. See cityStatusAt and warningAt.
   */
  private String cityStatus;
  String cityStatusDate;
  /** The city's latest enterococcus sample, e.g. "31" or "<10", and its date (yyyy-MM-dd). */
  String citySample, cityDate;
  boolean cityOver;
  /** Surfrider's latest enterococcus sample and its date. */
  Double surfrider;
  String surfriderDate;
  boolean surfriderOver, surfriderCaution, surfriderStale;

  /** The YouTube ID of SERC's current webcam stream, or null. */
  String youtubeId;

  /** Reads v1/latest.json. Throws if it isn't one at all; a bad section is only left empty. */
  static Conditions parse(String json) throws JSONException {
    JSONObject o = new JSONObject(json);
    if (o.getInt("version") != 1) throw new JSONException("not version 1");
    Conditions c = new Conditions();
    String fetched = string(o, "fetchedAt");
    try { if (fetched != null) c.fetchedAt = time(fetched); } catch (RuntimeException ignored) { }
    section(() -> c.readTide(o.getJSONObject("tide")));
    section(() -> c.readCurrent(o.getJSONObject("current")));
    section(() -> c.readWeather(o.getJSONObject("weather")));
    section(() -> c.waterTempF = points(o.getJSONObject("waterTemp").getJSONArray("history")));
    section(() -> c.readQuality(o.getJSONObject("quality")));
    section(() -> {
      String id = string(o.getJSONObject("webcam"), "youtubeId");
      if (id != null && id.matches("[A-Za-z0-9_-]{11}")) c.youtubeId = id;
    });
    return c;
  }

  private interface Reader { void read() throws JSONException; }

  private static void section(Reader r) {
    try { r.read(); } catch (JSONException | RuntimeException ignored) { /* left empty */ }
  }

  private void readTide(JSONObject o) throws JSONException {
    List<Event> hiLo = events(o.getJSONArray("hilo"));
    tide = curveFromHiLo(hiLo);
    tideHiLo = hiLo;
  }

  private void readCurrent(JSONObject o) throws JSONException {
    List<Point> curve = points(o.getJSONArray("curve"));
    currentEvents = events(o.getJSONArray("events"));
    current = curve;
    // The same short name the iPhone app uses. Any other station shows the API's own name.
    currentPlace = "SFB1204".equals(string(o, "station")) ? "Alcatraz SW" : string(o, "name");
  }

  private void readWeather(JSONObject o) throws JSONException {
    JSONArray a = o.getJSONArray("hourly");
    List<Hour> hs = new ArrayList<>();
    for (int i = 0; i < a.length(); i++) {
      JSONObject p = a.getJSONObject(i);
      hs.add(new Hour(time(p.getString("t")), (int) Math.round(p.getDouble("temp")), p.optString("windDir"), p.optString("sky")));
    }
    List<Point> temps = observedThenForecast(points(o.getJSONArray("observedF")), points(o.getJSONArray("temperatureF")));
    rainPct = points(o.getJSONArray("rainChance"));
    windMph = optionalPoints(o, "windMph");
    airQuality = optionalPoints(o, "airQuality");
    tempF = temps;
    hours = hs;
  }

  private void readQuality(JSONObject o) throws JSONException {
    JSONObject status = o.optJSONObject("cityStatus");
    if (status != null) {
      cityStatus = known(string(status, "status"));
      cityStatusDate = string(status, "date");
    }
    JSONObject city = o.optJSONObject("citySample");
    if (city != null) {
      citySample = string(city, "value");
      cityDate = string(city, "date");
      cityOver = city.optBoolean("over");
    }
    JSONObject sr = o.optJSONObject("surfrider");
    if (sr != null) {
      surfrider = sr.isNull("value") ? null : (Double) sr.getDouble("value");
      surfriderDate = string(sr, "date");
      surfriderOver = sr.optBoolean("over");
      surfriderCaution = sr.optBoolean("caution");
      surfriderStale = sr.optBoolean("stale");
    }
  }

  /**
   * These conditions, with the predictions of `older` in place of any that are missing. The water
   * quality isn't carried over: an old "safe" must not hide that the status is unknown.
   */
  Conditions orElse(Conditions older) {
    if (tide.isEmpty()) { tide = older.tide; tideHiLo = older.tideHiLo; }
    if (current.isEmpty()) { current = older.current; currentEvents = older.currentEvents; currentPlace = older.currentPlace; }
    if (hours.isEmpty()) { hours = older.hours; tempF = older.tempF; rainPct = older.rainPct; windMph = older.windMph; }
    if (airQuality.isEmpty()) airQuality = older.airQuality;
    if (waterTempF.isEmpty()) waterTempF = older.waterTempF;
    if (youtubeId == null) youtubeId = older.youtubeId;
    return this;
  }

  /** A status in lowercase, or null where the city hasn't said: "", "unknown" or "not sampled". */
  private static String known(String status) {
    String s = status == null ? "" : status.trim().toLowerCase(Locale.US);
    return s.isEmpty() || s.equals("unknown") || s.equals("not sampled") ? null : s;
  }

  /** The hour `now` is in, or null when the forecast doesn't cover it. */
  Hour hourAt(long now) {
    for (Hour h : hours) if (h.t <= now && now < h.t + HOUR_MS) return h;
    return null;
  }

  /**
   * The beach's posted status, or null when it's unknown. It's published daily, so one from before
   * yesterday counts as unknown: an old "safe" must not look like today's.
   */
  String cityStatusAt(long now) {
    try {
      LocalDate today = Instant.ofEpochMilli(now).atZone(SF).toLocalDate();
      return LocalDate.parse(cityStatusDate).isBefore(today.minusDays(1)) ? null : cityStatus;
    } catch (RuntimeException e) {
      return null;
    }
  }

  /**
   * The beach warning in effect, or null: any status that isn't safe, also one this app doesn't know.
   * Unlike "safe", a warning lasts from its day in San Francisco until the city changes it, however
   * old it is.
   */
  String warningAt(long now) {
    if (cityStatus == null || cityStatus.equals("safe")) return null;
    // Dates are yyyy-MM-dd, so they compare as text.
    String today = Instant.ofEpochMilli(now).atZone(SF).toLocalDate().toString();
    return cityStatusDate != null && cityStatusDate.compareTo(today) > 0 ? null : cityStatus;
  }

  /** What has no data for `now`, e.g. "tides weather", or null when everything has. */
  String missing(long now) {
    List<String> names = new ArrayList<>();
    if (valueAt(tide, now) == null) names.add("tides");
    if (valueAt(current, now) == null) names.add("currents");
    if (hourAt(now) == null) names.add("weather");
    if (cityStatusAt(now) == null && warningAt(now) == null) names.add("water");
    return names.isEmpty() ? null : String.join(" ", names);
  }

  /** The value at a time, between the points on either side, or null outside them. */
  static Float valueAt(List<Point> pts, long t) {
    for (int i = 0; i < pts.size(); i++) {
      Point b = pts.get(i);
      if (t > b.t) continue;
      if (t == b.t) return b.v;
      if (i == 0) return null;
      Point a = pts.get(i - 1);
      return a.v + (b.v - a.v) * (t - a.t) / (float) (b.t - a.t);
    }
    return null;
  }

  /** Smooth tide curve (every 10 min) by cosine interpolation between highs and lows. */
  static List<Point> curveFromHiLo(List<Event> hl) {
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

  /** The station's temperatures, with the forecast before the first and after the last of them. */
  static List<Point> observedThenForecast(List<Point> observed, List<Point> forecast) {
    if (observed.isEmpty()) return forecast;
    long first = observed.get(0).t, last = observed.get(observed.size() - 1).t;
    List<Point> out = new ArrayList<>();
    for (Point p : forecast) if (p.t < first) out.add(p);
    out.addAll(observed);
    for (Point p : forecast) if (p.t > last) out.add(p);
    return out;
  }

  private static List<Point> points(JSONArray a) throws JSONException {
    List<Point> out = new ArrayList<>();
    for (int i = 0; i < a.length(); i++) {
      JSONObject p = a.getJSONObject(i);
      if (!p.isNull("v")) out.add(new Point(time(p.getString("t")), (float) p.getDouble("v")));
    }
    return out;
  }

  /** Points that may be missing without emptying the rest of their section. */
  private static List<Point> optionalPoints(JSONObject o, String key) {
    try { return points(o.getJSONArray(key)); } catch (JSONException | RuntimeException e) { return Collections.emptyList(); }
  }

  private static List<Event> events(JSONArray a) throws JSONException {
    List<Event> out = new ArrayList<>();
    for (int i = 0; i < a.length(); i++) {
      JSONObject p = a.getJSONObject(i);
      // Slack has no speed worth reading; the API may send null.
      out.add(new Event(time(p.getString("t")), p.getString("type"), p.isNull("v") ? 0 : (float) p.getDouble("v")));
    }
    return out;
  }

  private static long time(String iso) { return Instant.parse(iso).toEpochMilli(); }

  /** A string, or null if it's missing or JSON null (Android's optString turns that into "null"). */
  private static String string(JSONObject o, String key) { return o.isNull(key) ? null : o.optString(key); }
}
