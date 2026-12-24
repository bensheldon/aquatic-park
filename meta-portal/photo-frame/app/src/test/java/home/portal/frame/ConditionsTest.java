package home.portal.frame;

import static org.junit.Assert.*;

import org.json.JSONException;
import org.json.JSONObject;
import org.junit.Test;

import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.List;

/** Reads latest.json, a trimmed copy of the API's response from 2026-12-24 at 9:56 AM in San Francisco. */
public class ConditionsTest {
  static final long NOW = at("2026-12-24T18:00:00Z");
  static final long HOUR = 3_600_000L;

  static long at(String iso) { return Instant.parse(iso).toEpochMilli(); }

  static String fixture() {
    try (InputStream in = ConditionsTest.class.getResourceAsStream("/latest.json")) {
      return new String(in.readAllBytes(), StandardCharsets.UTF_8);
    } catch (Exception e) {
      throw new AssertionError(e);
    }
  }

  private static JSONObject json() throws JSONException { return new JSONObject(fixture()); }

  @Test public void readsEverySection() throws Exception {
    JSONObject o = json();
    Conditions c = Conditions.parse(o.toString());
    assertNull(c.missing(NOW));
    assertEquals(o.getJSONObject("tide").getJSONArray("hilo").length(), c.tideHiLo.size());
    assertEquals("Alcatraz SW", c.currentPlace);
    assertEquals(o.getJSONObject("current").getJSONArray("curve").getJSONObject(0).getDouble("v"), c.current.get(0).v, 0.001);
    for (Conditions.Event e : c.currentEvents) assertTrue(e.type, e.type.matches("flood|ebb|slack"));
    assertNotNull(c.hourAt(NOW));
    assertEquals("safe", c.cityStatusAt(NOW));
    assertEquals("52", c.citySample);
    assertEquals("2026-12-21", c.cityDate);
    assertFalse(c.cityOver);
    assertEquals(20, c.surfrider, 0);
    assertTrue(c.surfriderStale);
    assertEquals("pIcWHvl_1SE", c.youtubeId);
    assertEquals(at("2026-12-24T17:56:06Z"), c.fetchedAt);
  }

  @Test public void theWaterTemperatureIsForNowAndStopsWhereItEnds() throws Exception {
    Conditions c = Conditions.parse(fixture());
    // 58.4 at 17:00 is "latest"; at 18:00 the value for 18:00 shows instead.
    assertNotNull(Conditions.valueAt(c.waterTempF, NOW));
    long end = c.waterTempF.get(c.waterTempF.size() - 1).t;
    assertNotNull(Conditions.valueAt(c.waterTempF, end));
    assertNull(Conditions.valueAt(c.waterTempF, end + 1));
  }

  @Test public void aMissingOrBrokenSectionLeavesTheOthers() throws Exception {
    JSONObject o = json();
    o.remove("tide");
    o.getJSONObject("weather").put("hourly", "broken");
    Conditions c = Conditions.parse(o.toString());
    assertEquals("tides weather", c.missing(NOW));
    assertFalse(c.current.isEmpty());
    assertTrue("half a section isn't used", c.tempF.isEmpty());
  }

  @Test public void missingPredictionsKeepTheOlderOnesButWaterQualityDoesNot() throws Exception {
    JSONObject o = json();
    for (String s : new String[] {"tide", "current", "weather", "waterTemp", "quality", "webcam"}) o.remove(s);
    Conditions c = Conditions.parse(o.toString()).orElse(Conditions.parse(fixture()));
    assertEquals("water", c.missing(NOW));
    assertNull(c.cityStatusAt(NOW));
    assertNull(c.citySample);
    assertEquals("pIcWHvl_1SE", c.youtubeId);
  }

  @Test public void nullQualityPartsAreUnknown() throws Exception {
    JSONObject o = json();
    o.getJSONObject("quality").put("cityStatus", JSONObject.NULL).put("citySample", JSONObject.NULL).put("surfrider", JSONObject.NULL);
    Conditions c = Conditions.parse(o.toString());
    assertNull(c.cityStatusAt(NOW));
    assertNull(c.citySample);
    assertNull(c.surfrider);
  }

  @Test public void anOldPostedStatusIsUnknown() throws Exception {
    Conditions c = Conditions.parse(fixture()); // the status is for December 24
    assertEquals("safe", c.cityStatusAt(at("2026-12-26T07:59:00Z"))); // still the 25th in San Francisco
    assertNull(c.cityStatusAt(at("2026-12-26T08:01:00Z")));
  }

  @Test public void aBeachWarningLastsUntilTheCityChangesIt() throws Exception {
    JSONObject o = json();
    assertNull(Conditions.parse(o.toString()).warningAt(NOW));
    o.getJSONObject("quality").getJSONObject("cityStatus").put("status", "posted");
    Conditions c = Conditions.parse(o.toString());
    assertEquals("posted", c.warningAt(NOW));
    long later = NOW + 5 * 24 * HOUR;
    assertEquals("posted", c.warningAt(later));
    assertEquals("a warning isn't missing data", "tides currents weather", c.missing(later));
    assertNull("not before its day", c.warningAt(NOW - 24 * HOUR));
  }

  @Test public void weatherWithoutWindOrAirQualityStillShows() throws Exception {
    JSONObject o = json();
    o.getJSONObject("weather").remove("windMph");
    o.getJSONObject("weather").remove("airQuality");
    Conditions c = Conditions.parse(o.toString());
    assertNotNull(c.hourAt(NOW));
    assertFalse(c.tempF.isEmpty());
    assertTrue(c.windMph.isEmpty());
    assertTrue(c.airQuality.isEmpty());
  }

  @Test public void savedDataRunsOutInsteadOfRepeatingItsLastValue() throws Exception {
    Conditions c = Conditions.parse(fixture());
    long later = NOW + 5 * 24 * HOUR;
    assertNull(Conditions.valueAt(c.current, later));
    assertNull(c.hourAt(later));
    assertEquals("tides currents weather water", c.missing(later));
  }

  @Test public void whatIsNotLatestJsonThrows() throws Exception {
    assertThrows(JSONException.class, () -> Conditions.parse("<html>Not found</html>"));
    assertThrows(JSONException.class, () -> Conditions.parse("{}"));
    assertThrows(JSONException.class, () -> Conditions.parse("{\"version\":2}"));
  }

  @Test public void theStationsTemperaturesReplaceTheForecastForThePast() throws Exception {
    List<Conditions.Point> forecast = List.of(p(0, 50), p(1, 51), p(2, 52), p(3, 53));
    List<Conditions.Point> out = Conditions.observedThenForecast(List.of(p(1, 41), p(2, 42)), forecast);
    assertEquals(4, out.size());
    assertEquals(50, out.get(0).v, 0);
    assertEquals(41, out.get(1).v, 0);
    assertEquals(42, out.get(2).v, 0);
    assertEquals(53, out.get(3).v, 0);
    assertSame(forecast, Conditions.observedThenForecast(List.of(), forecast));
  }

  @Test public void theTideCurveGoesThroughTheHighsAndLows() throws Exception {
    Conditions c = Conditions.parse(fixture());
    for (Conditions.Event e : c.tideHiLo) assertEquals(e.v, Conditions.valueAt(c.tide, e.t), 0.02);
  }

  private static Conditions.Point p(int hour, float v) { return new Conditions.Point(hour * HOUR, v); }

  @Test public void theStatusTextSaysWhatIsWrong() throws Exception {
    Conditions c = Conditions.parse(fixture());
    long updated = at("2026-12-24T17:05:00Z");
    assertNull(StatusText.of(c, NOW, updated, false));
    assertNull("still loading", StatusText.of(Conditions.EMPTY, NOW, 0, false));
    assertEquals("Offline", StatusText.of(Conditions.EMPTY, NOW, 0, true));
    assertEquals("Offline · updated 9:05 AM", StatusText.of(c, NOW, updated, true));
    assertEquals("Offline · updated Dec 24, 9:05 AM", StatusText.of(c, NOW + 20 * HOUR, updated, true));
    // The API answers, but its own data is old.
    assertNull(StatusText.of(c, NOW + 2 * HOUR, NOW + 2 * HOUR, false));
    assertEquals("Data from 9:56 AM", StatusText.of(c, NOW + 4 * HOUR, NOW + 4 * HOUR, false));
    // The API is up to date, but one of its sections is missing.
    JSONObject o = json();
    o.remove("tide");
    assertEquals("No data: tides", StatusText.of(Conditions.parse(o.toString()), NOW, updated, false));
  }
}
