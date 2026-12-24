package home.portal.frame;

import static org.junit.Assert.*;

import org.junit.Test;

import java.util.List;

/** The same cases as the iPhone app's CurrentTiltTests, so both apps name and tip the current alike. */
public class CurrentCycleTest {
  private static final List<Conditions.Event> NONE = List.of();
  // Slack at 0 h, max flood at 2 h (an early peak), slack at 6 h.
  private static final List<Conditions.Event> EVENTS = List.of(event(0, "slack", 0), event(2, "flood", 2), event(6, "slack", 0));

  private static long at(double h) { return 1_800_000_000_000L + Math.round(h * 3_600_000); }
  private static Conditions.Event event(double h, String type, float v) { return new Conditions.Event(at(h), type, v); }
  private static String kind(double v, double h) { return CurrentCycle.kind((float) v, at(h), EVENTS); }

  @Test public void theArrowIsLevelAtSlackAndAtThePeak() {
    for (double h : new double[] {0.001, 1.999, 5.999}) assertEquals(0, CurrentCycle.degrees(at(h), EVENTS), 0.1);
    assertEquals(0, CurrentCycle.degrees(at(1), NONE), 0);
  }

  @Test public void theArrowTipsUpWhileBuildingAndDownWhileDying() {
    assertEquals(45, CurrentCycle.degrees(at(1), EVENTS), 0.1);
    assertEquals(-45, CurrentCycle.degrees(at(4), EVENTS), 0.1);
  }

  @Test public void theShaftIsFullAtThePeakAndShortNearSlack() {
    assertEquals(1, CurrentCycle.length(2, at(1.99), EVENTS), 0.001);
    assertEquals(0.65, CurrentCycle.length(1, at(4), EVENTS), 0.001);
    assertEquals(0.3, CurrentCycle.length(0, at(5.99), EVENTS), 0.001);
  }

  @Test public void theKindIsLowercaseAfterTheSpeed() {
    assertEquals("building flood", kind(1, 1));
    assertEquals("max flood", kind(1.95, 1.8));
    assertEquals("max flood", kind(1.92, 2.3));
    assertEquals("dying flood", kind(1.5, 3));
    assertEquals("ebb", CurrentCycle.kind(-1, at(1), NONE));
  }

  @Test public void theFirstAndLastStretchesHaveAKindToo() {
    assertEquals("dying ebb", kind(-0.5, -1));
    assertEquals("building flood", kind(0.5, 7));
    assertTrue(CurrentCycle.degrees(at(-1), EVENTS) < 0);
    assertTrue(CurrentCycle.degrees(at(7), EVENTS) > 0);
    assertEquals("dying ebb", kind(-0.5, -4));
    assertEquals("building flood", kind(0.5, 10));
  }

  @Test public void itIsSlackOnlyWhenItShowsAsZero() {
    assertEquals("Slack", kind(0.049, 0.1));
    assertEquals("Slack", kind(-0.049, 5.9));
    assertEquals("building flood", kind(0.05, 0.1));
  }

  @Test public void floodIsBlueEbbIsGreenAndSlackIsNeither() {
    assertEquals(Palette.FLOOD, Palette.current(1));
    assertEquals(Palette.EBB, Palette.current(-1));
    assertEquals(Palette.PRIMARY, Palette.current(0.04f));
  }

  @Test public void theNextTwoEventsNeverRepeatNow() {
    List<Conditions.Event> e = List.of(event(1, "slack", 0), event(3, "ebb", -2.7f), event(6, "slack", 0), event(9, "flood", 1.9f));
    assertEquals("building: the peak, then slack", List.of(e.get(1), e.get(2)), CurrentCycle.next(-1, at(2), e));
    assertEquals("at max: slack, then the next peak", List.of(e.get(2), e.get(3)), CurrentCycle.next(-2.7f, at(2.9), e));
    assertEquals("at slack: the peak, then slack", List.of(e.get(1), e.get(2)), CurrentCycle.next(0, at(0.95), e));
    assertEquals("the end of the data", List.of(), CurrentCycle.next(1, at(10), e));
  }

  @Test public void aPeakSaysItsSpeedInKnots() {
    long t = ConditionsTest.at("2026-12-24T22:49:00Z");
    assertEquals("Max ebb 2.7 kt · 2:49 pm", CurrentCycle.text(new Conditions.Event(t, "ebb", -2.73f)));
    assertEquals("Slack 2:49 pm", CurrentCycle.text(new Conditions.Event(t, "slack", 0.01f)));
  }
}
