package home.portal.frame;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.LinearGradient;
import android.graphics.Shader;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.Typeface;
import android.view.View;

import java.text.SimpleDateFormat;
import java.util.Calendar;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import java.util.TimeZone;

/**
 * Vertical current chart for southwest of Alcatraz (data from {@link InfoBar}). Time runs top to
 * bottom over the same window as the tide chart (past 12h .. next 36h). The center
 * line is slack; ebb extends left (green), flood right (blue). Vertical grid lines
 * mark every knot.
 */
final class CurrentSidebar extends View {
  private static final TimeZone SF = TimeZone.getTimeZone("America/Los_Angeles");
  private static final int EBB = Palette.EBB, FLOOD = Palette.FLOOD;

  private final InfoBar bar;
  private final Paint bg = new Paint();
  private final Paint label = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint tick = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint peakText = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint big = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint small = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint grid = new Paint();
  private final Paint axis = new Paint();
  private final Paint dayLine = new Paint();
  private final Paint ebbFill = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint floodFill = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint ebbLine = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint floodLine = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint ebbText = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint floodText = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint now = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint timeText = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint slackText = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Paint halo = new Paint(Paint.ANTI_ALIAS_FLAG);
  /** Space reserved outside the chart on each side for peak speed/time labels. */
  private static final float LABEL_ROOM = 42;
  /** Outer margin, shared with the info bar (InfoBar.MARGIN). */
  private static final int M = InfoBar.MARGIN;
  /** Width of the time-label column on the left. */
  private static final int GUTTER = M + 32;

  CurrentSidebar(Context c, InfoBar bar) {
    super(c);
    this.bar = bar;
    bg.setColor(Color.BLACK);
    label.setColor(Palette.SECONDARY);
    label.setTextSize(16);
    tick.setColor(Palette.SECONDARY);
    tick.setTextSize(15);
    big.setTextSize(28);
    big.setTypeface(Typeface.create(Typeface.DEFAULT, Typeface.BOLD));
    small.setTextSize(16);
    grid.setColor(Color.argb(40, 255, 255, 255));
    axis.setColor(Color.argb(110, 255, 255, 255));
    axis.setStrokeWidth(2);
    dayLine.setColor(Color.argb(60, 255, 255, 255));
    // Fills use gradient shaders (set in onDraw); keep paint alpha opaque so it doesn't dim them.
    ebbFill.setColor(Color.WHITE);
    floodFill.setColor(Color.WHITE);
    for (Paint p : new Paint[] {ebbLine, floodLine}) { p.setStrokeWidth(3); p.setStyle(Paint.Style.STROKE); }
    ebbLine.setColor(EBB);
    floodLine.setColor(FLOOD);
    ebbText.setColor(EBB);
    ebbText.setTextSize(13);
    floodText.setColor(FLOOD);
    floodText.setTextSize(13);
    peakText.setTextSize(13);
    peakText.setTypeface(Typeface.create(Typeface.DEFAULT, Typeface.BOLD));
    timeText.setColor(Palette.SECONDARY);
    timeText.setTextSize(12);
    slackText.setColor(Color.WHITE);
    slackText.setTextSize(12);
    // Soft dark shadow on label text (instead of boxes) so it reads over lines and fills.
    for (Paint p : new Paint[] {ebbText, floodText, peakText, timeText, slackText}) {
      p.setShadowLayer(6f, 0f, 0f, Color.BLACK);
    }
    halo.setStyle(Paint.Style.STROKE);
    halo.setStrokeWidth(5);
    halo.setStrokeJoin(Paint.Join.ROUND);
    halo.setColor(Color.argb(170, 0, 0, 0));
    now.setColor(Color.WHITE);
    now.setStrokeWidth(2);
    bar.addDependent(this);
  }

  @Override
  protected void onDraw(Canvas c) {
    int w = getWidth(), h = getHeight();
    c.drawRect(0, 0, w, h, bg);
    long nowT = System.currentTimeMillis();
    Conditions data = bar.data;
    List<Conditions.Point> pts = data.current;

    // Header: the arrow, the speed over its kind, then the next two events.
    c.drawText(data.currentPlace == null ? "Current" : InfoBar.ellipsize("Current · " + data.currentPlace, w - 2 * M, label), M, 24, label);
    Float at = Conditions.valueAt(pts, nowT);
    // No predictions for now: none at all, or a saved copy that has run out.
    if (at == null) { small.setColor(Palette.SECONDARY); c.drawText("—", M, 58, small); return; }
    float v = at;
    boolean slack = CurrentCycle.isSlack(v);
    int color = Palette.current(v);
    String kind = CurrentCycle.kind(v, nowT, data.currentEvents);
    WavyArrow.draw(c, M - 2, 32, 46, slack ? 0 : v > 0 ? 1 : -1, color,
        CurrentCycle.degrees(nowT, data.currentEvents), CurrentCycle.length(v, nowT, data.currentEvents));
    big.setColor(color);
    if (slack) {
      c.drawText(kind, 70, 65, big);
    } else {
      c.drawText(Wording.knots(v), 70, 56, big);
      small.setColor(color);
      small.setTextSize(17);
      c.drawText(kind, 70, 76, small);
    }
    small.setColor(Palette.PRIMARY);
    float ey = 100;
    for (Conditions.Event e : CurrentCycle.next(v, nowT, data.currentEvents)) {
      String s = CurrentCycle.text(e);
      small.setTextSize(16);
      // The longest, "Max flood 2.7 kt · 10:49 pm", gets a little smaller rather than cut off.
      small.setTextSize(Math.min(16, 16 * (w - 2 * M) / small.measureText(s)));
      c.drawText(s, M, ey, small);
      ey += 21;
    }

    // Chart area.
    // Time labels in a left gutter; LABEL_ROOM on each side of the curve for peak labels.
    float top = 168, bottom = h, left = GUTTER + LABEL_ROOM, right = w - M - LABEL_ROOM + 8;
    float mid = (left + right) / 2;
    long t0 = nowT - InfoBar.PAST_HOURS * 3_600_000L, t1 = nowT + InfoBar.FUTURE_HOURS * 3_600_000L;

    // Knot scale: whole knots, at least 1, covering the window's peak.
    float peak = 0;
    for (Conditions.Point p : pts) if (p.t >= t0 && p.t <= t1) peak = Math.max(peak, Math.abs(p.v));
    int maxKt = Math.max(1, (int) Math.ceil(peak));
    float half = (right - left) / 2;
    for (int k = 1; k <= maxKt; k++) {
      float dx = half * k / maxKt;
      c.drawLine(mid - dx, top, mid - dx, bottom, grid);
      c.drawLine(mid + dx, top, mid + dx, bottom, grid);
      String s = k + "";
      c.drawText(s, mid - dx - ebbText.measureText(s) / 2, top - 6, ebbText);
      c.drawText(s, mid + dx - floodText.measureText(s) / 2, top - 6, floodText);
    }
    c.drawText("← Ebb", GUTTER, top - 26, ebbText);
    c.drawText("Flood →", w - M - floodText.measureText("Flood →"), top - 26, floodText);

    // Time labels (every 6h) and day lines on the left edge.
    Calendar cal = Calendar.getInstance(SF);
    cal.setTimeInMillis(t0);
    cal.set(Calendar.MINUTE, 0); cal.set(Calendar.SECOND, 0); cal.set(Calendar.MILLISECOND, 0);
    for (long t = cal.getTimeInMillis(); t <= t1; t += 3_600_000L) {
      if (t < t0) continue;
      cal.setTimeInMillis(t);
      int hr = cal.get(Calendar.HOUR_OF_DAY);
      if (hr % 6 != 0) continue;
      float y = top + (bottom - top) * (t - t0) / (float) (t1 - t0);
      if (hr == 0) c.drawLine(GUTTER, y, w - M, y, dayLine);
      SimpleDateFormat f = new SimpleDateFormat("EEE", Locale.US);
      f.setTimeZone(SF);
      String s = hr == 0 ? f.format(new Date(t)) : hr == 12 ? "12p" : hr < 12 ? hr + "a" : (hr - 12) + "p";
      c.drawText(s, M, y + 5, tick);
    }

    // Filled current curve, split into ebb (left) and flood (right) by sign.
    Path ebb = new Path(), flood = new Path(), lineE = new Path(), lineF = new Path();
    ebb.moveTo(mid, top); flood.moveTo(mid, top);
    boolean startedE = false, startedF = false;
    for (Conditions.Point p : pts) {
      if (p.t < t0 || p.t > t1) continue;
      float y = top + (bottom - top) * (p.t - t0) / (float) (t1 - t0);
      float x = mid + half * Math.max(-maxKt, Math.min(maxKt, p.v)) / maxKt;
      float xe = Math.min(x, mid), xf = Math.max(x, mid);
      ebb.lineTo(xe, y);
      flood.lineTo(xf, y);
      if (p.v < 0) { if (!startedE) { lineE.moveTo(xe, y); startedE = true; } else lineE.lineTo(xe, y); }
      else startedE = false;
      if (p.v >= 0) { if (!startedF) { lineF.moveTo(xf, y); startedF = true; } else lineF.lineTo(xf, y); }
      else startedF = false;
    }
    ebb.lineTo(mid, bottom); ebb.close();
    flood.lineTo(mid, bottom); flood.close();
    // Subtle gradients like the tide chart: strongest at the peaks, fading to the slack line.
    ebbFill.setShader(new LinearGradient(left, 0, mid, 0,
        Color.argb(110, Color.red(EBB), Color.green(EBB), Color.blue(EBB)),
        Color.argb(8, Color.red(EBB), Color.green(EBB), Color.blue(EBB)), Shader.TileMode.CLAMP));
    floodFill.setShader(new LinearGradient(right, 0, mid, 0,
        Color.argb(110, Color.red(FLOOD), Color.green(FLOOD), Color.blue(FLOOD)),
        Color.argb(8, Color.red(FLOOD), Color.green(FLOOD), Color.blue(FLOOD)), Shader.TileMode.CLAMP));
    c.drawPath(ebb, ebbFill);
    c.drawPath(flood, floodFill);
    c.drawPath(lineE, ebbLine);
    c.drawPath(lineF, floodLine);
    c.drawLine(mid, top, mid, bottom, axis);

    // Now marker, drawn before the labels so they sit on top of it.
    float ny = top + (bottom - top) * (nowT - t0) / (float) (t1 - t0);
    c.drawLine(GUTTER, ny, w - M, ny, now);
    float nx = mid + half * Math.max(-maxKt, Math.min(maxKt, v)) / maxKt;
    Paint dot = new Paint(Paint.ANTI_ALIAS_FLAG);
    dot.setColor(Color.WHITE);
    c.drawCircle(nx, ny, 5, dot);

    // Peak speed labels.
    for (Conditions.Event e : data.currentEvents) {
      if (e.t < t0 || e.t > t1 || e.type.equals("slack")) continue;
      float y = top + (bottom - top) * (e.t - t0) / (float) (t1 - t0);
      float x = mid + half * Math.max(-maxKt, Math.min(maxKt, e.v)) / maxKt;
      String s = e.v < 0 ? "← " + Wording.knots(e.v) : Wording.knots(e.v) + " →", t = InfoBar.clock(e.t);
      Paint p = peakText;
      p.setColor(e.v < 0 ? EBB : FLOOD);
      // Outside the curve: left of an ebb peak, right of a flood peak, kept on screen.
      float tw = Math.max(p.measureText(s), timeText.measureText(t));
      float tx = e.v < 0 ? Math.max(M, x - tw - 5) : Math.min(getWidth() - M - tw, x + 5);
      haloText(c, s, tx, y - 1, p);
      haloText(c, t, tx, y + 13, timeText);
    }
    // Slack times, centered on the slack line.
    for (Conditions.Event e : data.currentEvents) {
      if (e.t < t0 || e.t > t1 || !e.type.equals("slack")) continue;
      float y = top + (bottom - top) * (e.t - t0) / (float) (t1 - t0);
      String t = InfoBar.clock(e.t);
      float tw = timeText.measureText(t);
      haloText(c, t, mid - tw / 2, y + 4, slackText);
    }

  }

  /** Label text with a translucent dark halo plus soft shadow, so it reads over lines. */
  private void haloText(Canvas c, String s, float x, float y, Paint fillPaint) {
    halo.setTextSize(fillPaint.getTextSize());
    halo.setTypeface(fillPaint.getTypeface());
    c.drawText(s, x, y, halo);
    c.drawText(s, x, y, fillPaint);
  }
}
