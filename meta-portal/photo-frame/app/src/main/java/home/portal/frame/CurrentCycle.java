package home.portal.frame;

import java.util.ArrayList;
import java.util.List;

/**
 * Where the current is between slack and its peak: its name ("building ebb") and how its arrow is
 * drawn. The same rules as the iPhone app's ios/Shared/Models/CurrentTilt.swift.
 */
final class CurrentCycle {
  /** Toward a peak (building) or toward slack, how far through that stretch (0 to 1), and its peak if known. */
  private static final class Stretch {
    final boolean building; final double fraction; final Conditions.Event peak;
    Stretch(boolean building, double fraction, Conditions.Event peak) {
      this.building = building; this.fraction = fraction; this.peak = peak;
    }
  }

  private CurrentCycle() { }

  /** Slack is only what shows as 0.0 kt. */
  static boolean isSlack(float knots) { return Math.abs(knots) < 0.05f; }

  /** `e` is in time order. Null without events. */
  private static Stretch stretch(long t, List<Conditions.Event> e) {
    if (e.isEmpty()) return null;
    Conditions.Event first = e.get(0), last = e.get(e.size() - 1);
    // Where only one event is known, how far through is measured with the typical gap between events.
    double gap = e.size() > 1 ? (last.t - first.t) / (double) (e.size() - 1) : 3 * 3_600_000.0;
    int i = 0;
    while (i < e.size() && e.get(i).t <= t) i++;
    if (i == e.size()) {
      boolean building = last.type.equals("slack");
      return new Stretch(building, share((t - last.t) / gap), building ? null : last);
    }
    Conditions.Event next = e.get(i), prev = i > 0 ? e.get(i - 1) : null;
    boolean building = !next.type.equals("slack");
    double fraction = prev == null ? 1 - share((next.t - t) / gap) : (t - prev.t) / (double) (next.t - prev.t);
    return new Stretch(building, fraction, building ? next : prev);
  }

  private static double share(double x) { return Math.max(0, Math.min(1, x)); }

  /**
   * "building flood", "max flood" (within 5% of this cycle's peak) or "dying flood", ebb likewise.
   * Lowercase, because it follows the speed. "Slack" shows instead of a speed.
   */
  static String kind(float v, long t, List<Conditions.Event> events) {
    if (isSlack(v)) return "Slack";
    String dir = v > 0 ? "flood" : "ebb";
    Stretch s = stretch(t, events);
    if (s == null) return dir;
    if (s.peak != null && Math.abs(s.peak.v) > 0 && Math.abs(v) >= Math.abs(s.peak.v) * 0.95) return "max " + dir;
    return (s.building ? "building " : "dying ") + dir;
  }

  /** The arrow's tilt: level at slack and at the peak, up to 45 while building, down to -45 while dying. */
  static double degrees(long t, List<Conditions.Event> events) {
    Stretch s = stretch(t, events);
    return s == null ? 0 : (s.building ? 1 : -1) * 45 * Math.sin(Math.PI * s.fraction);
  }

  /** The arrow shaft's share of its full length: 0.3 near slack, 1 at this cycle's peak. */
  static double length(float v, long t, List<Conditions.Event> events) {
    Stretch s = stretch(t, events);
    if (s == null || s.peak == null || s.peak.v == 0) return 1;
    return 0.3 + 0.7 * Math.min(1, Math.abs(v) / Math.abs(s.peak.v));
  }

  /**
   * The next two events, in the order they come. Never the one it's already at: at slack the first
   * is the next peak, and at max it's the next slack.
   */
  static List<Conditions.Event> next(float v, long t, List<Conditions.Event> events) {
    String kind = kind(v, t, events);
    List<Conditions.Event> out = new ArrayList<>();
    for (Conditions.Event e : events) {
      if (e.t <= t || (out.isEmpty() && name(e).equalsIgnoreCase(kind))) continue;
      out.add(e);
      if (out.size() == 2) break;
    }
    return out;
  }

  /** "Slack" or "Max flood". */
  private static String name(Conditions.Event e) { return e.type.equals("slack") ? "Slack" : "Max " + e.type; }

  /** "Slack 7:30 pm" or "Max ebb 2.7 kt · 2:49 pm". */
  static String text(Conditions.Event e) {
    return name(e) + (e.type.equals("slack") ? " " : " " + Wording.knots(e.v) + " · ") + Wording.time(e.t);
  }
}
