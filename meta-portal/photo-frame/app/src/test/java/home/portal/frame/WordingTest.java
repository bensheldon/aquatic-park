package home.portal.frame;

import static org.junit.Assert.*;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import org.junit.Test;

/** The words and colors in the water column and the weather header (the rules in ios/BEHAVIOR.md). */
public class WordingTest {
  private static final long NOW = ConditionsTest.NOW;

  /** The test data with another city status, city sample and AQI. */
  private static Conditions with(String status, String sample, boolean over, int aqi) throws JSONException {
    JSONObject o = new JSONObject(ConditionsTest.fixture()), q = o.getJSONObject("quality");
    q.getJSONObject("cityStatus").put("status", status);
    q.getJSONObject("citySample").put("value", sample).put("over", over);
    JSONArray air = o.getJSONObject("weather").getJSONArray("airQuality");
    for (int i = 0; i < air.length(); i++) air.getJSONObject(i).put("v", aqi);
    return Conditions.parse(o.toString());
  }

  private static void check(String value, String detail, int dot, int color, Wording.Status s) {
    assertEquals(value, s.value);
    assertEquals(detail, s.detail);
    assertEquals(dot, s.dot);
    assertEquals(color, s.color);
  }

  @Test public void aSampleThatPassedIsGreenAndSaysItsAgeAndSource() throws Exception {
    Conditions c = with("safe", "52", false, 40);
    assertNull(Wording.warning(c, NOW));
    check("52 MPN", "3d ago · SFPUC", Palette.GREEN, Palette.GREEN, Wording.quality(c, NOW));
    check("AQI 40", "Good", Palette.GREEN, Palette.GREEN, Wording.airQuality(c, NOW));
    assertEquals("under 10 MPN", Wording.quality(with("safe", "<10", false, 40), NOW).value);
    check("200 MPN", "3d ago · SFPUC", Palette.RED, Palette.RED, Wording.quality(with("safe", "200", true, 40), NOW));
  }

  @Test public void aBeachWarningIsWrittenOutAndNothingSaysGood() throws Exception {
    Conditions c = with("posted", "52", false, 40);
    check("Posted", "Beach warning, as of today", Palette.AMBER, Palette.AMBER, Wording.warning(c, NOW));
    check("52 MPN", "3d ago · SFPUC", Palette.SECONDARY, Palette.PRIMARY, Wording.quality(c, NOW));
    check("AQI 40", "", Palette.GREEN, Palette.PRIMARY, Wording.airQuality(c, NOW));
    c = with("discharge", "<10", false, 60);
    check("Sewage discharge", "Beach warning, as of today", Palette.RED, Palette.RED, Wording.warning(c, NOW));
    assertEquals("<10 MPN", Wording.quality(c, NOW).value);
    assertEquals("Moderate", Wording.airQuality(c, NOW).detail);
    assertEquals("Beach warning, as of 2d ago", Wording.warning(c, NOW + 48 * ConditionsTest.HOUR).detail);
  }

  @Test public void aPoorSampleStaysRedDuringABeachWarning() throws Exception {
    assertEquals(Palette.RED, Wording.quality(with("posted", "200", true, 40), NOW).color);
  }

  @Test public void aSampleIsNotGreenWhenTheCitysStatusIsUnknown() throws Exception {
    Conditions c = with("safe", "52", false, 40);
    Wording.Status s = Wording.quality(c, NOW + 3 * 24 * ConditionsTest.HOUR);
    check("52 MPN", "6d ago · SFPUC", Palette.SECONDARY, Palette.PRIMARY, s);
  }

  @Test public void surfridersSampleShowsOnlyWhenItIsNewer() throws Exception {
    JSONObject o = new JSONObject(ConditionsTest.fixture());
    o.getJSONObject("quality").getJSONObject("surfrider").put("date", "2026-12-23").put("stale", false).put("caution", true).put("value", 40);
    check("40 MPN", "1d ago · Surfrider", Palette.AMBER, Palette.AMBER, Wording.quality(Conditions.parse(o.toString()), NOW));
  }

  @Test public void airQualityHasTheEpasCategoriesAndStopsWhereItsDataDoes() throws Exception {
    int[] aqi = {50, 51, 101, 151, 201, 301};
    String[] names = {"Good", "Moderate", "Unhealthy for sensitive groups", "Unhealthy", "Very unhealthy", "Hazardous"};
    for (int i = 0; i < aqi.length; i++) assertEquals(names[i], Wording.airQuality(with("safe", "52", false, aqi[i]), NOW).detail);
    assertNull(Wording.airQuality(Conditions.parse(ConditionsTest.fixture()), NOW + 9 * 24 * ConditionsTest.HOUR));
  }

  @Test public void valuesShowTheirUnitsAndNeverSayForecastForNow() {
    assertEquals("56°F", Wording.air(56.4f));
    assertEquals("58.6°F", Wording.water(58.6f));
    assertEquals("12 kt S", Wording.wind(14, "S"));
    assertEquals("0 kt", Wording.wind(0, ""));
    assertEquals("2.7 kt", Wording.knots(-2.73f));
    assertEquals(22.5f, Wording.compassDegrees("NNE"), 0);
    assertNull(Wording.compassDegrees("calm"));
  }

  @Test public void timesAreInSanFrancisco() {
    assertEquals("10:00 am", Wording.time(NOW));
    assertEquals("today", Wording.ago("2026-12-24", ConditionsTest.at("2026-12-25T07:59:00Z")));
    assertEquals("1d ago", Wording.ago("2026-12-24", ConditionsTest.at("2026-12-25T08:01:00Z")));
    assertNull(Wording.ago(null, NOW));
  }
}
