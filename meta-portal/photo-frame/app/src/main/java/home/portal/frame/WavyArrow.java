package home.portal.frame;

import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;

/** The iPhone app's wavy current arrow (ios/Shared/Views/WavyArrow.swift). It's drawn on a 25 by 25 grid. */
final class WavyArrow {
  private static final float GRID = 25, INSET = 2, HEAD_LENGTH = 6.5f, HEAD_HALF = 4.5f;
  /** The wave in the iPhone app's icons: its crest height and the length of one wave. */
  private static final float CREST = 0.66f, WAVE = 5.91f;

  private WavyArrow() { }

  /** `direction`: 1 floods (right), -1 ebbs (left), 0 slack (no head). See CurrentCycle for the tilt and length. */
  static void draw(Canvas c, float x, float y, float size, int direction, int color, double tilt, double length) {
    Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
    p.setColor(color);
    p.setStrokeJoin(Paint.Join.ROUND);
    p.setStrokeCap(Paint.Cap.ROUND);
    p.setStyle(Paint.Style.STROKE);
    p.setStrokeWidth(1.8f);
    c.save();
    c.translate(x + size / 2, y + size / 2);
    c.scale(size / GRID, size / GRID);
    if (direction != 0) c.rotate((float) (-direction * tilt));
    if (direction < 0) c.scale(-1, 1); // drawn pointing right, then mirrored
    float head = direction == 0 ? 0 : HEAD_LENGTH;
    // A shorter shaft is cut from the tail end, and the arrow shifts to stay centered.
    float cut = direction == 0 ? 0 : (GRID - 2 * INSET - head) * (1 - (float) length);
    c.translate(-cut / 2, 0);
    float tail = -GRID / 2 + INSET + cut, base = GRID / 2 - INSET - head;
    Path shaft = new Path();
    shaft.moveTo(tail, CREST);
    for (float q = tail; q <= base; q += 0.25f) shaft.lineTo(q, CREST * (float) Math.cos((q - tail) / WAVE * 2 * Math.PI));
    c.drawPath(shaft, p);
    if (direction != 0) {
      Path h = new Path();
      h.moveTo(GRID / 2 - INSET, 0);
      h.lineTo(base, -HEAD_HALF);
      h.lineTo(base, HEAD_HALF);
      h.close();
      p.setStyle(Paint.Style.FILL_AND_STROKE);
      p.setStrokeWidth(1);
      c.drawPath(h, p);
    }
    c.restore();
  }
}
