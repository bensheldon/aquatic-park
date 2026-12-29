package home.portal.frame;

import java.text.SimpleDateFormat;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.temporal.ChronoUnit;
import java.util.Date;
import java.util.Locale;
import java.util.TimeZone;

/**
 * What the info bar and the current sidebar say, in the iPhone app's words
 * (ios/Shared/Models/BeachStatus.swift and CurrentTilt.swift). Kept apart from the drawing so unit tests
 * can check it.
 */
final class Wording {
  private static final TimeZone SF = TimeZone.getTimeZone("America/Los_Angeles");
  private static final ZoneId SF_ZONE = ZoneId.of("America/Los_Angeles");

  /** What stands before a status: the iPhone app's icons for water and air quality, or a plain dot. */
  enum Icon { WATER, AIR, DOT }

  /**
   * A status in the water column: a value, a gray detail on the line below, its icon, and the colors of
   * its icon and value. A beach warning also has its age, in gray after the value.
   */
  static final class Status {
    final Icon icon; final String value, age, detail; final int iconColor, color;
    Status(Icon icon, String value, String detail, int iconColor, int color) { this(icon, value, "", detail, iconColor, color); }
    Status(Icon icon, String value, String age, String detail, int iconColor, int color) {
      this.icon = icon; this.value = value; this.age = age; this.detail = detail; this.iconColor = iconColor; this.color = color;
    }
  }

  private Wording() { }

  /** "2.7 kt", whichever way it flows. */
  static String knots(float v) { return String.format(Locale.US, "%.1f kt", Math.abs(v)); }

  /** "2:49 pm", in San Francisco. */
  static String time(long t) {
    SimpleDateFormat f = new SimpleDateFormat("h:mm a", Locale.US);
    f.setTimeZone(SF);
    return f.format(new Date(t)).toLowerCase(Locale.US);
  }

  /** "56°F". The unit always shows. */
  static String air(float f) { return Math.round(f) + "°F"; }

  /** "58.6°F". No "Forecast": that's only for times still ahead, and this is for now. */
  static String water(float f) { return String.format(Locale.US, "%.1f°F", f); }

  /** Wind shows in knots, the unit used on the water. The API sends mph. */
  static int windKnots(float mph) { return Math.round(mph * 0.868976f); }

  /** "12 kt S": the speed and where the wind comes from. */
  static String wind(float mph, String from) {
    return windKnots(mph) + " kt" + (compassDegrees(from) == null ? "" : " " + from);
  }

  /** Degrees clockwise from north for a compass point ("NNE" is 22.5), or null if it isn't one. */
  static Float compassDegrees(String point) {
    String[] points = {"N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"};
    for (int i = 0; i < points.length; i++) if (points[i].equals(point)) return i * 22.5f;
    return null;
  }

  /**
   * The beach warning in effect, in words, or null without one: "Unsafe", "as of today" after it, and
   * the reason below. A status this app doesn't know has no reason. Only "Unsafe" has the
   * water quality icon: the others don't say it's about the water.
   */
  static Status warning(Conditions c, long now) {
    String w = c.warningAt(now);
    if (w == null) return null;
    String age = asOf(c.cityStatusDate, now);
    switch (w) {
      case "posted": return new Status(Icon.WATER, "Unsafe", age, "‘No Swimming’ signs posted", Palette.AMBER, Palette.AMBER);
      case "discharge": return new Status(Icon.WATER, "Unsafe", age, "Sewage discharge", Palette.RED, Palette.RED);
      case "closed": return new Status(Icon.DOT, "Closed", age, "Beach warning", Palette.RED, Palette.RED);
      default: return new Status(Icon.DOT, "Beach warning", "", age, Palette.AMBER, Palette.AMBER);
    }
  }

  /**
   * The water quality sample to show, the city's or Surfrider's, or null without one. It's only green
   * when the city says the beach is safe: not during a beach warning, or when its status is unknown.
   */
  static Status quality(Conditions c, long now) {
    boolean warned = c.warningAt(now) != null, safe = "safe".equals(c.cityStatusAt(now));
    if (showsSurfrider(c)) {
      int color = c.surfriderStale ? Palette.SECONDARY : c.surfriderOver ? Palette.RED : c.surfriderCaution ? Palette.AMBER : 0;
      return sample(String.valueOf(Math.round(c.surfrider)), c.surfriderDate, "Surfrider", color, safe, warned, now);
    }
    if (c.citySample == null) return null;
    return sample(c.citySample, c.cityDate, "SFPUC", c.cityOver ? Palette.RED : 0, safe, warned, now);
  }

  /**
   * Whether to show Surfrider's sample rather than the city's: the newer one or, from the same day, the
   * one with the higher result, so a failing result is never hidden. The city's shows when they're equal,
   * or when Surfrider's is stale. The same rule as QualityBand.shown in the iPhone app.
   */
  private static boolean showsSurfrider(Conditions c) {
    if (c.surfrider == null || c.surfriderDate == null) return false;
    if (c.citySample == null || c.cityDate == null) return true;
    // Dates are yyyy-MM-dd, so they compare as text.
    int newer = c.surfriderDate.compareTo(c.cityDate);
    return newer > 0 || (newer == 0 && !c.surfriderStale && c.surfrider > count(c.citySample));
  }

  /** The number in the city's text: 10 for "<10", 24196 for ">24196". */
  private static double count(String value) {
    try {
      return Double.parseDouble(value.replaceAll("[^0-9.]", ""));
    } catch (NumberFormatException e) {
      return 0;
    }
  }

  /** `color`: 0 for a sample that passed. */
  private static Status sample(String value, String date, String source, int color, boolean safe, boolean warned, long now) {
    // "<10" is below what the test can measure. With a warning above it there's no room for "under".
    String shown = value.startsWith("<") && !warned ? "under " + value.substring(1).trim() : value;
    String ago = ago(date, now);
    int iconColor = color != 0 ? color : safe ? Palette.GREEN : Palette.SECONDARY;
    return new Status(Icon.WATER, shown + " MPN", (ago == null ? "" : ago + " · ") + source, iconColor,
        color != 0 ? color : safe ? Palette.GREEN : Palette.PRIMARY);
  }

  /**
   * The US Air Quality Index now and its EPA category, or null where the data doesn't reach. During a
   * beach warning, good air shows only its number, so "good" can't be misread as the water.
   */
  static Status airQuality(Conditions c, long now) {
    Float v = Conditions.valueAt(c.airQuality, now);
    if (v == null) return null;
    int aqi = Math.round(v), color = Palette.aqi(aqi);
    if (aqi < 51 && c.warningAt(now) != null) return new Status(Icon.AIR, "AQI " + aqi, "", color, Palette.PRIMARY);
    return new Status(Icon.AIR, "AQI " + aqi, category(aqi), color, color);
  }

  private static String category(int aqi) {
    return aqi < 51 ? "Good" : aqi < 101 ? "Moderate" : aqi < 151 ? "Unhealthy for sensitive groups"
        : aqi < 201 ? "Unhealthy" : aqi < 301 ? "Very unhealthy" : "Hazardous";
  }

  /** "as of today" or "as of 2 days ago": how fresh the city's status is. "" without a date. */
  private static String asOf(String ymd, long now) {
    String ago = ago(ymd, now);
    if (ago == null) return "";
    return "as of " + (ago.equals("1d ago") ? "1 day ago" : ago.replace("d ago", " days ago"));
  }

  /** "today" or "3d ago" for a yyyy-MM-dd date, counted in San Francisco's days. */
  static String ago(String ymd, long now) {
    try {
      long days = ChronoUnit.DAYS.between(LocalDate.parse(ymd), Instant.ofEpochMilli(now).atZone(SF_ZONE).toLocalDate());
      return days <= 0 ? "today" : days + "d ago";
    } catch (RuntimeException e) {
      return null;
    }
  }
}
