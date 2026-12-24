package home.portal.frame;

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;
import java.util.TimeZone;

/** The info bar's note when something is missing or out of date. */
final class StatusText {
  private static final TimeZone SF = TimeZone.getTimeZone("America/Los_Angeles");
  /** The API fetches its sources hourly, so data older than this means it has stopped. */
  private static final long OLD_MS = 3 * 3_600_000L;

  /**
   * The note, or null when everything is there and up to date. Only the first that applies shows,
   * so it fits under the weather chart:
   * "Offline · updated 9:05 AM" when the last check couldn't reach the API,
   * "Data from 9:05 AM" when the API itself has stopped refreshing, and
   * "No data: tides weather" for what doesn't cover now.
   */
  static String of(Conditions data, long now, long updatedAt, boolean offline) {
    if (data == Conditions.EMPTY) return offline ? "Offline" : null; // still loading
    if (offline) return "Offline · updated " + time(updatedAt, now);
    if (data.fetchedAt > 0 && now - data.fetchedAt > OLD_MS) return "Data from " + time(data.fetchedAt, now);
    String missing = data.missing(now);
    return missing == null ? null : "No data: " + missing;
  }

  /** "9:05 AM", with the date if it isn't today in San Francisco: "Dec 23, 9:05 AM". */
  private static String time(long t, long now) {
    boolean today = format("yyyy-MM-dd", t).equals(format("yyyy-MM-dd", now));
    return format(today ? "h:mm a" : "MMM d, h:mm a", t);
  }

  private static String format(String pattern, long t) {
    SimpleDateFormat f = new SimpleDateFormat(pattern, Locale.US);
    f.setTimeZone(SF);
    return f.format(new Date(t));
  }
}
