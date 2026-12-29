package home.portal.frame;

import static org.junit.Assert.*;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import org.junit.Test;

/** The words and colors in the water column and the weather header (as in ios/Shared/Models/BeachStatus.swift). */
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

  private static void check(String value, String detail, int iconColor, int color, Wording.Status s) {
    assertEquals(value, s.value);
    assertEquals(detail, s.detail);
    assertEquals(iconColor, s.iconColor);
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
    checkWarning("Unsafe", "as of today", "‘No Swimming’ signs posted", Palette.AMBER, Wording.warning(c, NOW));
    check("52 MPN", "3d ago · SFPUC", Palette.SECONDARY, Palette.PRIMARY, Wording.quality(c, NOW));
    check("AQI 40", "", Palette.GREEN, Palette.PRIMARY, Wording.airQuality(c, NOW));
    c = with("discharge", "<10", false, 60);
    checkWarning("Unsafe", "as of today", "Sewage discharge", Palette.RED, Wording.warning(c, NOW));
    assertEquals("<10 MPN", Wording.quality(c, NOW).value);
    assertEquals("Moderate", Wording.airQuality(c, NOW).detail);
    assertEquals("as of 1 day ago", Wording.warning(c, NOW + 24 * ConditionsTest.HOUR).age);
    assertEquals("as of 2 days ago", Wording.warning(c, NOW + 48 * ConditionsTest.HOUR).age);
  }

  @Test public void aClosedBeachAndAnUnknownStatusAreWarningsToo() throws Exception {
    Conditions closed = with("closed", "52", false, 40), other = with("something new", "52", false, 40);
    checkWarning("Closed", "as of today", "Beach warning", Palette.RED, Wording.warning(closed, NOW));
    checkWarning("Beach warning", "", "as of today", Palette.AMBER, Wording.warning(other, NOW)); // no made-up reason
    for (Conditions c : new Conditions[] {closed, other}) {
      check("52 MPN", "3d ago · SFPUC", Palette.SECONDARY, Palette.PRIMARY, Wording.quality(c, NOW));
      assertEquals("", Wording.airQuality(c, NOW).detail);
    }
  }

  @Test public void withoutAStatusTheSampleHasNoVerdict() throws Exception {
    for (String s : new String[] {"", "unknown", "Not sampled"}) {
      Conditions c = with(s, "52", false, 40);
      assertNull(Wording.warning(c, NOW));
      check("52 MPN", "3d ago · SFPUC", Palette.SECONDARY, Palette.PRIMARY, Wording.quality(c, NOW));
    }
  }

  @Test public void aWarningShowsWithoutASample() throws Exception {
    JSONObject o = new JSONObject(ConditionsTest.fixture()), q = o.getJSONObject("quality");
    q.put("citySample", JSONObject.NULL).put("surfrider", JSONObject.NULL);
    q.getJSONObject("cityStatus").put("status", "posted");
    Conditions c = Conditions.parse(o.toString());
    checkWarning("Unsafe", "as of today", "‘No Swimming’ signs posted", Palette.AMBER, Wording.warning(c, NOW));
    assertNull(Wording.quality(c, NOW));
    assertNull("the water isn't missing", c.missing(NOW));
  }

  private static void checkWarning(String value, String age, String detail, int color, Wording.Status s) {
    check(value, detail, color, color, s);
    assertEquals(age, s.age);
  }

  @Test public void waterAndAirQualityHaveTheirIconsAndOnlyUnsafeSharesTheWaters() throws Exception {
    for (String status : new String[] {"safe", "posted", "discharge", "closed", "something new", "unknown"}) {
      Conditions c = with(status, "52", false, 40);
      assertEquals(status, Wording.Icon.WATER, Wording.quality(c, NOW).icon);
      assertEquals(status, Wording.Icon.AIR, Wording.airQuality(c, NOW).icon);
    }
    assertEquals(Wording.Icon.WATER, Wording.warning(with("posted", "52", false, 40), NOW).icon);
    assertEquals(Wording.Icon.WATER, Wording.warning(with("discharge", "52", false, 40), NOW).icon);
    assertEquals(Wording.Icon.DOT, Wording.warning(with("closed", "52", false, 40), NOW).icon);
    assertEquals(Wording.Icon.DOT, Wording.warning(with("something new", "52", false, 40), NOW).icon);
  }

  @Test public void aPoorSampleStaysRedDuringABeachWarning() throws Exception {
    assertEquals(Palette.RED, Wording.quality(with("posted", "200", true, 40), NOW).color);
  }

  @Test public void aSampleIsNotGreenWhenTheCitysStatusIsUnknown() throws Exception {
    Conditions c = with("safe", "52", false, 40);
    Wording.Status s = Wording.quality(c, NOW + 3 * 24 * ConditionsTest.HOUR);
    check("52 MPN", "6d ago · SFPUC", Palette.SECONDARY, Palette.PRIMARY, s);
  }

  @Test public void surfridersSampleShowsWhenItIsNewer() throws Exception {
    JSONObject o = new JSONObject(ConditionsTest.fixture());
    o.getJSONObject("quality").getJSONObject("surfrider").put("date", "2026-12-23").put("stale", false).put("caution", true).put("value", 40);
    check("40 MPN", "1d ago · Surfrider", Palette.AMBER, Palette.AMBER, Wording.quality(Conditions.parse(o.toString()), NOW));
  }

  /** Samples with these values and dates; a null value is a missing sample. The city's status is safe. */
  private static Wording.Status quality(String city, String cityDate, Double surfrider, String surfriderDate, boolean stale) throws JSONException {
    JSONObject o = new JSONObject(ConditionsTest.fixture()), q = o.getJSONObject("quality");
    q.put("citySample", city == null ? JSONObject.NULL : new JSONObject().put("value", city).put("date", cityDate)
        .put("over", !city.startsWith("<") && Double.parseDouble(city.replace(">", "")) > 104));
    q.put("surfrider", surfrider == null ? JSONObject.NULL : new JSONObject().put("value", surfrider).put("date", surfriderDate)
        .put("over", surfrider > 104).put("caution", false).put("stale", stale));
    return Wording.quality(Conditions.parse(o.toString()), NOW);
  }

  private static Wording.Status sameDay(String city, double surfrider) throws JSONException {
    return quality(city, "2026-12-22", surfrider, "2026-12-22", false);
  }

  @Test public void onTheSameDayTheHigherResultShows() throws Exception {
    // The real results of December 26, 2026, on another day.
    check("384 MPN", "2d ago · Surfrider", Palette.RED, Palette.RED, sameDay("20", 384));
    check("200 MPN", "2d ago · SFPUC", Palette.RED, Palette.RED, sameDay("200", 20));
    check(">24196 MPN", "2d ago · SFPUC", Palette.RED, Palette.RED, sameDay(">24196", 384));
    check("100 MPN", "2d ago · Surfrider", Palette.GREEN, Palette.GREEN, sameDay("20.5", 100));
  }

  @Test public void onTheSameDayEqualResultsShowTheCitys() throws Exception {
    check("20 MPN", "2d ago · SFPUC", Palette.GREEN, Palette.GREEN, sameDay("20", 20));
    check("under 10 MPN", "2d ago · SFPUC", Palette.GREEN, Palette.GREEN, sameDay("<10", 10));
    check("11 MPN", "2d ago · Surfrider", Palette.GREEN, Palette.GREEN, sameDay("<10", 11));
  }

  @Test public void onDifferentDaysTheNewerSampleShowsWhateverItsResult() throws Exception {
    check("20 MPN", "1d ago · SFPUC", Palette.GREEN, Palette.GREEN, quality("20", "2026-12-23", 384.0, "2026-12-22", false));
    check("20 MPN", "1d ago · Surfrider", Palette.GREEN, Palette.GREEN, quality("200", "2026-12-22", 20.0, "2026-12-23", false));
  }

  @Test public void withOneSourceItsSampleShows() throws Exception {
    check("20 MPN", "2d ago · SFPUC", Palette.GREEN, Palette.GREEN, quality("20", "2026-12-22", null, null, false));
    check("384 MPN", "2d ago · Surfrider", Palette.RED, Palette.RED, quality(null, null, 384.0, "2026-12-22", false));
  }

  @Test public void aStaleSurfriderSampleShowsOnlyWhenItIsNewer() throws Exception {
    check("20 MPN", "2d ago · SFPUC", Palette.GREEN, Palette.GREEN, quality("20", "2026-12-22", 384.0, "2026-12-22", true));
    check("384 MPN", "1d ago · Surfrider", Palette.SECONDARY, Palette.SECONDARY, quality("20", "2026-12-22", 384.0, "2026-12-23", true));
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
