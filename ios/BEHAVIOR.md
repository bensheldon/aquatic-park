# How the app behaves

These are the rules for how the app should act. Each rule names the test that checks it, or says "manual" when only a person can check it. When you fix a bug, add a rule here and a test for it.

## Words used here

- **Now** is the current time.
- **Scrubbing** means scrolling a chart or the Bay time dial to look at another time.
- **Time travel** means the charts show a time more than 2 minutes from now. The time marker turns amber and dashed.
- **The Back to now bar** is the button that takes the place of the tab bar during time travel.
- **Updated at** is when the app last refreshed its copy of data from its API.
- **Fetched at** is when our API last refreshed its copy of third-party provider data.
- **A beach warning** is the city's status for the beach when it's "Posted" or "Sewage discharge" ("Discharge" where there's little room). It's in effect from the status's day in San Francisco until a newer status replaces it.
- **Forecast** is only for times still ahead. For now and earlier, the app shows just the value and its time, with no claim about where it came from. It never says "measured" or "observed". A time within 2 minutes of now counts as now. Air and water temperatures ahead say it: "Forecast 54°F" on the Weather and water tab, "Forecast water temperature is 58.6°F." in the Live tab's summary, and "Forecast water 58°F" in the Schedule tab's list. The tab bar and the home screen widgets show the temperature at now, so they never need it. Live Activities leave it out.
  Tests: `ScrubTests.testOnlyATimeStillAheadIsAhead`, `ScrubTests.testATemperatureSaysForecastOnlyAhead`, `ConditionsSummaryTests.testTemperaturesSayForecastOnlyForTimesAhead`, `ConditionsSummaryTests.testForecastTemperaturesKeepTheirColors`, `GlanceTests.testTheScheduleListSaysForecastAndTheBeachWarning`.

## Tabs

1. The tabs are Live, Current, Weather and water, Bay, and Schedule. The Current tab shows the current chart with the tide under it. The weather and water tab shows the values at the selected time, one per line (weather first, then water temperature, any beach warning and the latest water quality sample), then one chart with the air and water temperature on one scale, wind, rain and cloud cover. Its tab bar label is always the wind and the water temperature ("4 kt · 59°F"). Its icon is a circle split by a wave: the top half in the air quality's color, the bottom half in the water quality's.
   The temperatures are left out where their data doesn't reach (the water's last value counts for 3 hours more, as in the summary). They used to repeat the last value however far ahead the time was.
   Tests: `ConditionsSummaryTests.testTheTabBarLabelsUseTheUnitTheyAreGiven`, `ScrubTests.testNoTemperatureWhereTheDataDoesNotReach`. Manual: the layout.
2. The Current tab's arrow tips to show where the current is in its cycle. It follows the change in speed: level at slack and at the peak, up to 45° halfway from slack to the peak, and down to 45° halfway from the peak to the next slack. It uses the real slack and peak times. The shaft's length follows the speed as a share of this cycle's peak: full at the peak, down to 30% near slack, so "just turned" and "at the peak" look different although both are level.
   Tests: `CurrentTiltTests`.
   The Current tab's header shows the speed over its kind: "Building flood" from slack to the peak, "Max flood" while the speed is within 5% of this cycle's peak, then "Dying flood" (ebb likewise), and "Slack" at 0.0 kt.
   Tests: `CurrentTiltTests.testBuildingBeforeThePeakDyingAfter`, `CurrentTiltTests.testMaxWithinFivePercentOfThePeak`, `CurrentTiltTests.testTheFirstAndLastStretchesHaveAKindToo` (the first and last stretches of data had only one event beside them, so they showed no "Building" or "Dying" and a level arrow; now, before the first event, a slack next means dying and a max next means building, and after the last event, a slack before means building and a max before means dying).
3. The current counts as slack only below 0.05 kt, which shows as 0.0 kt. Any current above that shows its direction, its name (flood or ebb) and its color, in the tab bar (where the selected tab is white, see rule 4), the Current tab and the summary.
   Test: manual.

4. Switches, buttons, menus and the selected weekdays are always the same blue (`Palette.control`). The selected tab's icon and label are white, with iOS's highlight behind them, whatever the current is doing. The Current tab's arrow is white while its tab is selected, and in the ebb or flood color otherwise. The weather and water tab's icon always keeps its air and water quality colors. Green and the ebb and flood colors are only for data.
   Test: manual.

## Time and Back to now

1. All tabs share the selected time. If you scrub on one tab and switch to another, the other tab shows the same time.
   Test: manual. The tab bar is hidden during time travel, so a UI test can't switch tabs then.
2. If you leave the app at now, it stays at now. This holds when you switch tabs and when the app returns from the background, however much time has passed. The Back to now bar doesn't appear.
   Tests: `ScrubTests.testAtNowFollowsTheClock`, `TimeTravelUITests.testSwitchingTabsLaterStaysAtNow`, `TimeTravelUITests.testComingBackFromTheBackgroundStaysAtNow`.
   When a tab's charts appear or change size, they move back into line with `resync()`. While the app follows now, that uses the current time, not the time the tab last stored. On a phone, a hidden tab's clock stops, so its stored time can be minutes old. Using it made the Back to now bar appear after switching tabs. The simulator keeps hidden tabs' clocks running, so the UI test can't reproduce this.
3. If you scrub to another time, the app stays at that time until you go back to now.
   Test: `ScrubTests.testScrubbedAwayStaysPut`.
4. Time travel starts at more than 2 minutes from now.
   Test: `ScrubTests.testTravelThresholdIsTwoMinutes`.
5. During time travel, the tab bar hides and the Back to now bar shows. Tapping it returns to now and brings the tab bar back.
   Test: `TimeTravelUITests.testScrubbedTimeShowsBackToNowUntilTapped`.
6. Double-tapping a chart jumps to now. Double-tapping again, without scrolling in between, goes back to the time you were at.
   Test: manual.
7. Tapping the tab that's already selected checks for new data, with a light haptic tap, and goes back to now. While it checks, that tab's icon in the tab bar becomes a gray, turning refresh arrow, and its label says "Loading" in gray, for at least 0.8 seconds. On the Bay tab, it also moves the map back to the whole bay with north up.
   Test: manual. XCUITest waits for animations to finish before it returns from a tap, so a UI test can't see the turning arrow.
9. If that check can't reach the API, the tab shows a gray crossed-out wifi symbol and "Offline" for 3 seconds, then its usual icon and label. The app keeps showing its saved data.
   Test: `TimeTravelUITests.testRefreshingWhileOfflineSaysOffline`.
8. While the app is at now, the charts move forward with the clock once a minute.
   Test: manual.

11. The charts scroll ahead past `v1/latest.json`, a day at a time. Once the selected time is within 12 hours of where the data ends, the app fetches the next day's file and adds its current, tide and weather after the end, up to the 90 days the API publishes. New data fetches those days again.
   Tests: `DayFeedTests.testDayFilesExtendTheDataAfterItEnds`, `DayFeedTests.testTheNextDayLoadsNearTheEndAndOnlyWhilePublished`. Manual: scrolling.

10. A fling on any chart, or on the Bay time dial, keeps its momentum until it slows down on its own. Nothing moves the scroll view while the user is scrolling. The chart sizes are rounded to whole points, because SwiftUI can report sizes that differ by rounding errors between layouts, and a size change moves the scroll view.
   Test: manual. Logging every scroll reset during a swipe test showed none while scrolling.

## Bay map

1. The map doesn't jump when the tab bar hides or a station card appears. The map, card and time dial are in a plain vertical stack, not in a safe-area inset. With an inset, MapKit moves the map whenever the inset changes.
   Test: manual.
2. The app gets all bay data from the API's `v1/bay.json` and never fetches NOAA stations itself. NOAA blocked a client that fetched about 130 stations at once.
   Test: manual.
4. The bay data refreshes with the rest of the data: every hour, on returning to the app after an hour, and when a tab is tapped again. The API fetches new bay predictions every hour.
   Test: manual.
3. The bay data finishes loading even if SwiftUI rebuilds the view. The load starts in `onAppear`, not `.task`, because SwiftUI cancels a `.task` when the view is rebuilt. That used to leave stations with no predictions.
   Test: manual.

## Data

1. The app doesn't download data that hasn't changed. It saves each response with the ETag and Last-Modified that the server sent. When it asks again, it sends both, as If-None-Match and If-Modified-Since. If the data hasn't changed, the server answers 304 Not Modified with no body, and the app uses the saved copy. This applies to every request: `v1/latest.json` and the Bay map's `v1/bay.json`.
   Tests: `ResponseCacheTests`.
2. The app keeps the last good response on disk. If the API is down or sends something that doesn't parse, the app shows the last good data.
   Test: manual.
7. If a check can't reach the API, the app tries again a minute later, and again as soon as it becomes active. A check that worked waits an hour. Before, a failed check counted as a check, so "No data: api" could stay up for an hour, often after the app came back from the background before the network was ready.
   Tests: `RefreshTests`.
3. The water temperature chart shows each city water quality sample as a colored strip along its bottom: green if it passed, red if it was over the limit, from the start of its sample day in San Francisco until the next sample. It's at full color on the sample day and fades over 7 days to 25%, so an old result still shows. The row under the chart follows the scrubbed time too: it shows the city sample in effect at that time, and "ago" counts from that time.
   Tests: `QualityBandTests`.
4. The Live tab's footer says the updated at: "Updated 9:05 AM", or "Offline · updated 9:05 AM" when the last check couldn't reach the API. Offline, the time is when the saved copy was saved, not when the app last tried. Tapping it lists every third-party source our API fetches, with its usage and its fetched at. The app doesn't show which sources failed, or a warning about old data: an old fetched at shows that.
   Tests: `RefreshTests.testTheFooterSaysWhenTheAppLastUpdated`, `APIParserTests.testReadsTheSources`, `api/spec/requests/latest_spec.rb`.
5. The API's JSON follows `api/docs/api/v1.openapi.yaml`. Fields can be added within v1, but they can't be renamed, removed or given a new type.
   Tests: `api/spec/requests/latest_spec.rb`, and in CI, `APIParserTests` against a freshly built `latest.json`.
6. The Weather tab shows the US Air Quality Index at the scrubbed time next to its label, colored by EPA category (good, moderate, unhealthy for sensitive groups and so on). It comes from Open-Meteo, and only shows where the forecast covers the time.
   Tests: `AirQualityTests`

## Temperature unit

1. Every temperature shows its unit, as in "54°F". Temperatures show in °F when the phone's measurement system is US, and in °C otherwise. The °F/°C toggle under the Live tab's summary switches the whole app: tab labels, charts, readouts and the summary. The choice is saved. Switching back to the phone's own unit follows the phone again. The website does the same with the browser's region and its own toggle.
   Tests: `ConditionsSummaryTests.testTheUnitToggleSavesOnlyAChoiceThatDiffersFromThePhone`, `ConditionsSummaryTests.testTemperaturesInCelsiusWhenThePhoneIsMetric`, `api/spec/javascript/summary.test.mjs`. `ConditionsSummaryTests.testTheTabBarLabelsUseTheUnitTheyAreGiven` (the tab bar labels didn't change when it was toggled, because they read the setting where SwiftUI couldn't see it; now the unit is passed in). Manual: that every screen redraws when it's toggled.

## Wind

1. Wind shows in knots everywhere (the tab bar, the Weather tab and the summary), the unit used on the water, whatever the °F/°C toggle says. The API sends mph; the app converts.
   Tests: `ParserTests.testWindIsInKnots`, `ConditionsSummaryTests.testTheTabBarLabelsUseTheUnitTheyAreGiven`.

## Live tab

1. Under the webcam, a written summary describes the conditions and what changes next: the current, its next peak or slack and the event after that, the sky and the next rain anywhere in the forecast (a chance of 40% or more), the wind and its next change of 5 kt or more within a day, the water and air temperatures (in °F or °C, see below), the latest city water quality sample, and the AQI. Each part shows only where the data covers the time. The water temperature shows only up to 3 hours after its data ends.
   Tests: `ConditionsSummaryTests`, `ConditionsSummaryTests.testTemperaturesMakeNoClaimAboutTheirSource`.
3. A beach warning comes first in the summary, in words: "Beach warning: Posted, as of today." in amber, or "Beach warning: Sewage discharge, as of today." in red. The Weather and water tab has a "Beach warning" line above the water quality. While a warning is in effect, the summary never says "good": a sample that passed shows as "Water quality is 52 MPN" and good air as "Air quality is AQI 40", and a passed sample isn't green on the Weather and water tab. A sample over the limit is still "poor". In the Schedule tab's list, the warning takes the place of "Good" or "Poor". (The warning used to show only as the tab icon's color, while the summary could say "good".)
   Tests: `ConditionsSummaryTests.testABeachWarningComesFirstAndTheSummaryNeverSaysGood`, `ConditionsSummaryTests.testAPoorSampleStaysPoorDuringABeachWarning`, `ConditionsSummaryTests.testNoBeachWarningWhenTheStatusIsSafe`, `GlanceTests.testABeachWarningIsInEffectFromItsDayUntilANewerStatus`, `GlanceTests.testABeachWarningReachesSwimsInDayFiles`, `APIParserTests.testReadsTheBeachStatusAndItsDay`. `GlanceTests.testTheScheduleListSaysForecastAndTheBeachWarning`. Manual: the Weather and water tab.
2. A small time dial under the summary, like the Bay tab's, moves it from 12 hours back to 36 hours ahead. It's the Live tab's own, so it doesn't change the charts' selected time. During time travel, the time shows in amber, and the same Back to now bar as the other tabs takes the place of the tab bar. Double-tapping the dial goes back to now. While at now, the dial follows the clock.
   Test: manual.

## Widgets

1. The Aquatic Park widget comes in small and medium sizes for the home screen, and circular, rectangular and inline sizes for the lock screen. Every size shows the current: its speed (on the home screen, large and in the ebb or flood color), its kind ("Building flood", "Max ebb", "Slack") and the Current tab's arrow. The rectangular, inline and home screen sizes also show the next slack or peak. The next event never repeats the kind: at slack they show the next peak, and at "Max flood" (or ebb) the next slack.
   Tests: `GlanceTests.testAtSlackTheNextEventIsThePeakNotTheSameSlack`, `GlanceTests.testAtMaxTheNextEventIsTheSlackNotTheSamePeak`. The small size adds the water temperature with the city's latest water quality count ("<10 MPN"), and the wind with the AQI. The medium size lists the water temperature, the water quality ("31 MPN · 3d"), the wind and the AQI. The water quality and the AQI show their values in the value color, after a colored circle for their status: green or red for the water quality (passed or over the limit), and the EPA's color for the AQI. The wind shows an arrow for where it blows, as in the app ("21 kt NW ↘"). During a beach warning, "Posted" (after an amber circle) or "Discharge" (red) takes the place of the water quality on both home screen sizes. The lock screen sizes and Live Activities don't show the water quality or a beach warning. Both home screen sizes end with a small tide chart: from 3 hours ago to 9 hours ahead on the small size, and twice that, 6 hours ago to 18 hours ahead, on the medium size, with a line at now. On the lock screen the system tints the widget, so the ebb and flood colors only show on the home screen.
   Tests: `GlanceTests`. Manual: the layout.
2. A widget shows the data at a time every 15 minutes for the next 12 hours, stopping where the data ends. The current and tide are predictions, so it stays right without asking the API again. It asks the API again after an hour, or a minute after a check that couldn't reach it. The water temperature shows only up to 3 hours after its data ends, as in the summary.
   Tests: `GlanceTests.testTheTimelineIsEveryQuarterHourForTwelveHoursWhileThereIsData`, `GlanceTests.testTheWaterTemperatureStopsThreeHoursAfterTheDataEnds`.
3. The app and the widgets share the saved API response through an App Group, so a widget has data as soon as the app has loaded once. When the app gets new data, it reloads the widgets. The °F/°C choice is copied to the App Group, so the widgets use the same unit as the app.
   Test: manual.
4. Tapping a widget opens the app on the Current tab (`aquaticpark://current`).
   Test: manual.

## Watch

1. The watch app and its complications ask the API themselves, so they work without the iPhone nearby. They keep the last good response on the watch and show it offline. The iPhone's App Group doesn't reach the watch: there, it only shares data between the watch app and its complications. Temperatures follow the watch's own region, not the iPhone app's °F/°C toggle.
   Tests: `ResponseCacheTests` (the same code). Manual: on a watch with the iPhone off.
2. The wide complication shows the current now, its speed and kind ("2.0 kt Building ebb"), with the water temperature. Along the bottom are the next slack and the next max with its speed, in the order they come. While it's slack or max now, they skip that one. Between them, the tide's curve has a bristle for each half hour's current, from 3 hours ago to 12 hours ahead: longer where the current is faster, with a marker at now. The tide has no words or numbers on the watch, because its height doesn't matter for swimming.
   Tests: `TideCurrentWindowTests.testTheNextSlackAndMaxComeInOrderAndNeverRepeatNow`, `TideCurrentWindowTests.testBristlesAreOnTheClocksHalfHours`, `TideCurrentWindowTests.testEveryBristleStaysInsideTheChart`, `TideCurrentWindowTests.testNothingIsDrawnWhereThereIsNoData`. Manual: the layout.
3. The tide and the current are drawn at the times NOAA predicts for each. Slack isn't at high or low tide, and the chart never moves one to meet the other.
   Test: `TideCurrentWindowTests.testTheCurrentTurnsAtItsOwnTimeNotAtHighOrLowTide`.
4. On a color face, the current is blue for flood and green for ebb, as in the app, and the tide's curve is white. But direction never depends on color, because many faces tint everything one color. A bristle goes up from the curve for flood and down for ebb. The small complication's ring fills to the right for flood and to the left for ebb. Elsewhere, the current is named in words or marked with an arrow, which points the same ways.
   Test: manual.
5. Complication text is at least 12 points, Apple's minimum for the watch, and is never cut off. Every speed has "kt", at every size. A line that doesn't fit gets smaller, then leaves things out. The wide complication's first line leaves out the water temperature. Its last line leaves out "ebb" or "flood" after "Max", then the max's speed, then "a" or "p" after the times. In a short chart, the bristles get shorter so the tide's rise and fall still shows.
   Test: manual.
6. The small round complication shows the current's speed in a ring, which fills to the left for ebb and to the right for flood. The fill has a shortest length, so a weak current still shows its side. Under the speed is whichever comes first, the next max or the next slack, with its time: "Max" means the current is building, and "Slack" means it's dying. At max it says "Slack". At slack it says "Max" and the ring is empty. Watches under 45 mm leave out the time. The corner and inline ones show the current, in the same words as the iPhone's inline widget.
   Test: `TideCurrentWindowTests.testTheNextSlackAndMaxComeInOrderAndNeverRepeatNow`. Manual: the layout.
7. The complications have an entry every 15 minutes for the next 12 hours, stopping where the data ends, like the iPhone's widgets, and ask the API again after an hour. After the last entry they say they have no data, because an old current could point the wrong way.
   Test: `TideCurrentWindowTests.testTheTimelineFollowsThePredictionsThenSaysNoData`.
8. In the watch app, the Digital Crown moves through time in quarter hours, from 12 hours back to 48 ahead or where the data ends. Away from now, the time shows in amber and stays put. Tapping it goes back to now. At now, the app follows the clock.
   Tests: `TideCurrentWindowTests.testTheCrownFollowsNowAtZeroAndOtherwiseStaysPut`, `TideCurrentWindowTests.testTheCrownStopsWhereTheDataEnds`.
9. The watch app's first page shows the current now with the wide complication's drawing, then the next slack and the next max with its speed. The second page lists the water temperature, the water quality, the air temperature and the wind at the time shown. Temperatures still ahead say "Forecast". A beach warning takes the place of the water quality, "Posted" with an amber circle or "Discharge" with a red one, because a sample taken before it may have passed.
   Test: manual.

## Schedule

1. A schedule happens once, on a date, or every week on the weekdays the user picks, at a time in San Francisco. The time stays the same across daylight saving. A swim is only a start time, with no duration: it counts as upcoming until it starts. Sessions are saved as JSON in the App Group.
   Tests: `ScheduleTests.testAWeeklySwimHappensOnItsWeekdaysAtItsTime`, `ScheduleTests.testAOneTimeSwimHappensOnce`, `ScheduleTests.testASwimIsUpcomingUntilItStarts`, `ScheduleTests.testTheTimeStaysPutAcrossDaylightSaving`, `ScheduleTests.testSessionsAreSavedAsJSON`.
2. The Schedule tab is one list of upcoming starts: every swim in the next 7 days, and the next swim of any session that has none in that time, each with its schedule ("Daily, Every day") and the conditions at its start: the current, its next slack or peak, and the water, water quality, wind and AQI where the data covers the time. Where the current doesn't reach the swim but the weather does, it shows the weather. Where neither does, it says "Conditions come closer to the time" in gray. Tapping a swim edits its session; swiping deletes the session. One-time swims are dropped a day after they start. The repeat text reads like the Clock app's: "Mon Tue Wed Thu", "Weekdays", "Weekends" or "Every day". The editor is a sheet. Its first section has these rows, in this order: Label, Time, Repeats (a switch), then the weekdays when Repeats is on or Date when it's off. The keyboard stays closed until the user taps Label. The weekdays are one row of circles, M T W T F S S, filled when selected; tapping one selects or clears it, but the last selected day can't be cleared. Turning Repeats on selects the days the user chose before, or the date's weekday if they chose none. Turning it off sets the date to the next upcoming swim's. The time and the date each show in a small pill on the right, which opens a picker when tapped. The Live Activity section is below (see rule 3). With no schedules, it says "Add the times you swim to see the forecasted conditions and an optional Live Activity on your lock screen."
   Tests: `ScheduleTests.testTheRepeatTextReadsLikeTheClockApp`, `ScheduleTests.testTheListShowsAWeekOfSwimsAndTheNextOfEachSessionBeyond`, `ScheduleTests.testTurningRepeatsOnPreselectsTheDatesWeekday`, `ScheduleTests.testTurningRepeatsOffTakesTheNextUpcomingDate`, `ScheduleTests.testTurningRepeatsOffAndOnKeepsTheChosenDays`, `ScheduleTests.testTheLastSelectedDayCantBeTurnedOff`, `ScheduleEditorUITests.testRepeatsSwitchesBetweenTheDateAndTheWeekdays`. Manual: the rest of the layout.
3. Each session lists how many hours before the swim a Live Activity appears, from 1 to 24, under "Live Activity" in its editor. New sessions start with 2 hours before. The user can add and remove entries; they're sorted, with no duplicates. Each entry shows its hours as a menu and the time they come to beside it ("10 hours before" and "6:00 AM"), naming the day if it isn't the swim's ("8:30 PM the day before"). The menu's choices show their times too. The times update as soon as the hours or the swim's time change. For example:
   - A 4 pm swim with 2 and 10 hours before: one at 6 am and one at 2 pm, the same day.
   - A 6:30 am swim with 2 and 10 hours before: one at 8:30 pm the night before, to decide whether to swim, and one at 4:30 am, on waking, in case the predictions changed.
   Above the entries, "At start · 4:00 PM" switches on a Live Activity at the start itself, independent of the entries. It shows the current conditions, with their time on the right, for 8 hours, takes over from any earlier entry, and can be dismissed and brought back on its own. With it off, nothing new appears at the start, and an earlier entry ends there when the app next runs. The entries may be empty, so a schedule can have only the start, only entries, or no Live Activity at all. It's on for new schedules and for ones saved earlier, whose Live Activity already carried on past the start. It counts toward the limit of 4.
   Only one Live Activity per schedule shows at a time: each entry ends when the next appears, at the start at the latest, or after 8 hours, iOS's limit, if that comes first, which can leave a gap. iOS can't schedule an end, so the app ends the earlier one when it next runs. Each is scheduled with iOS 26's start date, so it appears with the app closed; one whose time has passed but isn't over starts now. iOS limits how many Live Activities an app can have without saying how many, so the app schedules at most 4 at a time, nearest first, and stops asking when iOS says it's at its limit. Only swims in the next 3 days get them. Live Activities for deleted or changed swims, or removed entries, end at once. The app plans them on launch, when sessions change, after each refresh, and in background refreshes (asked for hourly; iOS decides when they run). Sessions saved by builds 32 and 33 keep their times: "Appears" becomes an entry, and an enabled preparation becomes the nearest whole number of hours before the swim.
   Tests: `ScheduleTests.testA4pmSwimWith2And10HoursBefore`, `ScheduleTests.testAnEarlySwimsEntryCanFallOnThePreviousDay`, `ScheduleTests.testEachEntryHandsOverToTheNext`, `ScheduleTests.testASwimCloserThanAnEntryStartsItNow`, `ScheduleTests.testEntriesAreSortedWithoutDuplicatesWithinADay`, `ScheduleTests.testOnlyAFewNearestLiveActivitiesAreScheduled`, `ScheduleTests.testAlreadyRequestedOnesAreLeftAlone`, `ScheduleTests.testDeletedAndChangedSwimsAreEnded`, `ScheduleTests.testSessionsSavedByBuilds32And33KeepTheirTimes`, `ScheduleTests.testTheFooterSaysOneAtATime`, `ScheduleTests.testTheStartAndTheEntriesInEachCombination`, `ScheduleEditorUITests.testChangingTheTimeUpdatesTheLiveActivityTimes`.
4. A swim's Live Activity shows the swim's time (no countdown; one that appears the day before adds the day, "Tue 6:30 am") and the conditions: before the swim, those predicted for its start; after it starts, the latest, with "Conditions at 4:20 pm" so old ones read as old. They are the current with the Current tab's arrow, its next slack or peak, the water temperature and the wind. There's no push server, so the app updates them only when it runs: each refresh, and background refreshes when iOS allows. Tapping it opens the Schedule tab (`aquaticpark://schedule`).
   Tests: `ScheduleTests.testTheActivityCarriesTheConditionsWhereTheDataReaches`, `ScheduleTests.testAfterTheStartTheActivityShowsTheLatestConditions`. Manual: the lock screen and Dynamic Island layouts.
5. `v1/latest.json` keeps the current and tide to 3 days ahead. For a swim further out, the app fetches only that swim's day, `v1/days/YYYY-MM-DD.json` (published for today in San Francisco and the next 89 days), with the saved ETag, so an unchanged day costs a 304. The current and tide reach all 90 days (past about 9 days, the current's curve is drawn from its slack and peak times), the weather about 7 days, the AQI about 5 and the water temperature 2.
   Tests: `DayFeedTests`, `api/spec/requests/latest_spec.rb`.
6. A Live Activity the user dismisses stays dismissed: the app remembers each one it asked for, and one that's gone before its time is up isn't asked for again. Dismissing one entry doesn't cancel the swim's later ones. That swim's row in the Schedule tab shows "Show on lock screen", which starts the dismissed one again at once.
   Tests: `ScheduleTests.testDismissingOneEntryKeepsTheOthersAndShowOnLockScreenBringsItBack`. Manual: dismissing one on the lock screen.
7. Each "hours before" entry chooses what its Live Activity shows before the start, with "Conditions: Now / Scheduled" under its hours and time in the editor (side by side, or stacked with large text). For example, 10 hours before can show scheduled while 2 hours before shows now. "Scheduled" (the default, and what earlier builds did; schedules from builds 32 to 34 get it for every entry) shows the forecast for the start; "Now" shows the conditions at the time it was last updated. After the start, all show the latest. The time on the right always matches the numbers shown: for "Scheduled" before the start, it's the start time with "Scheduled" above it, in the same place and style as "Now". Otherwise it's the time the numbers are for, with "Now" above it, or "As of" once iOS marks them stale, and the start moves under the name: "Starts 11:00 pm", or "Started 11:00 pm". The Dynamic Island follows the same rule. A Live Activity's content only changes when the app runs (opened, a data refresh, or a background refresh) or a push arrives, and there's no push server, so it never shows a ticking clock beside old numbers. One scheduled ahead on "Now" carries the forecast for the time it appears, and is brought up to date each time the app runs. An hour after the time of its numbers, iOS marks it stale, and "Now" becomes "As of". Changing an entry's choice reschedules that entry's Live Activity if it's still waiting.
   Tests: `ScheduleTests.testAtSwimShowsTheForecastForTheSwimsStart`, `ScheduleTests.testNowShowsTheConditionsWhenItLastUpdatedWithTheirTime`, `ScheduleTests.testAfterTheSwimStartsBothShowTheLatest`, `ScheduleTests.testEachEntryChoosesItsConditions`.
8. Background refreshes: while a Live Activity showing current conditions ("Now", or any after the start) is on screen or appears within the hour, the app asks for the next one in 15 minutes; otherwise in an hour, so iOS doesn't cut its refreshes for ones that change nothing. That's only the earliest time: iOS decides when a refresh really runs, based on how the phone is used, and may run it much later or not at all (for example in Low Power Mode, or if the app is rarely opened). Each refresh brings the Live Activities up to that moment from the saved data, since the current and tide are predictions; it asks the API again only when the saved copy is over 50 minutes old (the API publishes hourly), and uses the saved copy if that fails. Nothing else can update a Live Activity without a push server: a widget timeline reload doesn't run the app or touch Live Activities.
   Tests: `ScheduleTests.testRefreshesEvery15MinutesOnlyWhileCurrentConditionsShow`.
9. Schedules are read one by one, so one that can't be read doesn't empty the list. Before saving over data that had a schedule the app couldn't read, the app keeps a copy of it. Uninstalling the app deletes its schedules (iOS removes the App Group with the last app in it).
   Tests: `ScheduleTests.testAScheduleThatCantBeReadNeverLosesTheOthersOrTheSavedData`.
