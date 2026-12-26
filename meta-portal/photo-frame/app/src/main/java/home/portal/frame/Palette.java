package home.portal.frame;

/** The iPhone app's colors (ios/Shared/Views/Palette.swift), as plain numbers so unit tests can read them. */
final class Palette {
  /** Text comes in two colors only: primary for values and titles, secondary for labels, axis
   * ticks and anything that's waiting or out of date. */
  static final int PRIMARY = 0xFFF0F0F0, SECONDARY = 0xFF9A9A9A;
  static final int TIDE = 0xFF3A6FF0, TIDE_LABEL = 0xFF9CB8FF;
  static final int EBB = 0xFF5CD69A, FLOOD = 0xFF5AB8FF;
  static final int TEMP = 0xFFFF7A6B, TEMP_LABEL = 0xFFFF9A8C, WATER_TEMP = 0xFF3D6BFF;
  static final int RAIN = 0x965AB8FF, RAIN_LABEL = 0xFF8CC8FF, WIND = 0xFF86A8FF;
  static final int GREEN = 0xFF46A758, AMBER = 0xFFF5A623, RED = 0xFFE5484D;
  static final int DIVIDER = 0x3CFFFFFF, GRID = 0x1CFFFFFF;

  private Palette() { }

  /** Blue for flood, green for ebb. Slack is neither. */
  static int current(float knots) {
    return CurrentCycle.isSlack(knots) ? PRIMARY : knots > 0 ? FLOOD : EBB;
  }

  /** The EPA's color for each air quality category, softened for a dark background. */
  static int aqi(int aqi) {
    return aqi < 51 ? GREEN : aqi < 101 ? 0xFFF2D33B : aqi < 151 ? AMBER : aqi < 201 ? RED : aqi < 301 ? 0xFFB06BD9 : 0xFFA03A4E;
  }
}
