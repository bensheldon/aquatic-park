// The website's summary (public/summary.js) gives the same text as the app's
// (ios/AquaticParkTests/ConditionsSummaryTests.swift). Run with: node --test spec/javascript
import { test } from "node:test";
import assert from "node:assert/strict";
import { summary, currentText, skyText, waterTempText, airTempText, qualityText, warningText, inputs as fromAPI, usesFahrenheit, toggledUnit } from "../../public/summary.js";

// A San Francisco time on 2026-12-xx (PST, UTC-8).
const at = (day, hour, minute = 0) => new Date(Date.UTC(2026, 11, day, hour + 8, minute));
const p = (t, v) => ({ t, v });
// The text with non-breaking spaces as plain spaces, so the expected text is easy to read.
const plain = (s) => s?.replaceAll("\u00A0", " ");

function inputs() {
  return {
    current: [p(at(19, 9), 0.5), p(at(19, 11), 2.5), p(at(19, 12, 35), 3.1), p(at(19, 15), 0)],
    events: [{ t: at(19, 12, 35), type: "flood", v: 3.1 }, { t: at(19, 15), type: "slack", v: 0 }, { t: at(19, 17, 55), type: "ebb", v: -3.0 }],
    hours: [{ t: at(19, 11), temp: 56, windDir: "W", sky: "Clear" }],
    rainPct: [p(at(19, 11), 0), p(at(20, 2), 60), p(at(20, 4), 10)],
    windMph: [p(at(19, 11), 2.3), p(at(19, 16), 12.7)],
    tempF: [p(at(19, 0), 56), p(at(20, 0), 56)],
    waterTemp: [p(at(19, 0), 58.5), p(at(19, 10), 58.5)],
    citySamples: [{ value: "10", date: "2026-12-14", over: false }],
    cityStatus: { status: "safe", date: "2026-12-19" },
    airQuality: [p(at(19, 0), 56), p(at(20, 0), 56)],
    fahrenheit: true,
  };
}

test("describes now and what changes next", () => {
  assert.deepEqual(summary(inputs(), at(19, 11)).map(plain), [
    "Current is flooding at 2.5 kt, building to max flood of 3.1 kt at 12:35 pm. Next slack is at 3:00 pm.",
    "Water temperature is 58.5°F. Air temperature is 56°F.",
    "Wind is 2 kt out of the W → until 4:00 pm, when it will build to 11 kt.",
    "Weather is clear, with rain expected tomorrow at 2:00 am through 4:00 am.",
    "Water quality is good at 10 MPN, tested 5 days ago by SFPUC. Air quality is moderate at AQI 56.",
  ]);
});

test("numbers stay with their units", () => {
  const text = summary(inputs(), at(19, 11)).join(" ");
  for (const unit of ["kt", "pm", "am", "MPN", "days"]) {
    assert.doesNotMatch(text, new RegExp(`[0-9] ${unit}\\b`), `a plain space before ${unit}`);
    assert.match(text, new RegExp(`[0-9]\u00A0${unit}\\b`), `a non-breaking space before ${unit}`);
  }
  assert.ok(text.includes("AQI\u00A056"), "AQI stays with its number");
});

test("after the peak the current dies to slack", () => {
  assert.equal(plain(currentText(inputs(), at(19, 13))), "Current is flooding at 2.6 kt, dying to slack at 3:00 pm. Next max ebb is 3.0 kt at 5:55 pm.");
});

test("temperatures in Celsius outside the countries that use Fahrenheit", () => {
  const d = { ...inputs(), fahrenheit: false };
  assert.equal(waterTempText(d, at(19, 9)), "Water temperature is 14.7°C.");
  assert.equal(airTempText(d, at(19, 11)), "Air temperature is 13°C.");
  assert.equal(usesFahrenheit("en-US"), true);
  assert.equal(usesFahrenheit("en"), true, "English with no region is taken as the US");
  assert.equal(usesFahrenheit("en-GB"), false);
  assert.equal(usesFahrenheit("fr-CA"), false);
});

test("the unit toggle saves only a choice that differs from the browser", () => {
  assert.equal(toggledUnit(null, true), false);
  assert.equal(toggledUnit(false, true), null);
  assert.equal(toggledUnit(null, false), true);
  assert.equal(toggledUnit(true, false), null);
});

test("water temperature is not forecast", () => {
  assert.equal(waterTempText(inputs(), at(19, 18)), null);
});

test("rain looks through the whole forecast", () => {
  const d = inputs();
  d.rainPct = [p(at(19, 11), 0), p(at(21, 14), 70), p(at(21, 18), 10)];
  assert.equal(plain(skyText(d, at(19, 11))), "Weather is clear, with rain expected Monday at 2:00 pm through 6:00 pm.");
  d.rainPct = [p(at(19, 11), 0), p(at(20, 14), 70), p(at(21, 10), 10)];
  assert.equal(plain(skyText(d, at(19, 11))), "Weather is clear, with rain expected tomorrow at 2:00 pm through Monday at 10:00 am.");
  d.rainPct = [p(at(19, 11), 0), p(at(22, 18), 10)];
  assert.equal(plain(skyText(d, at(19, 11))), "Weather is clear, with no rain expected through Tuesday.");
});

test("a below-limit sample says under", () => {
  const d = inputs();
  d.citySamples = [{ value: "<10", date: "2026-12-14", over: false }];
  assert.equal(plain(qualityText(d, at(19, 11))), "Water quality is good at under 10 MPN, tested 5 days ago by SFPUC.");
});

test("the weather says the cloud cover", () => {
  const d = { ...inputs(), skyCover: [p(at(19, 0), 55), p(at(20, 0), 55)] };
  assert.equal(plain(summary(d, at(19, 11))[3]), "Weather is clear, with rain expected tomorrow at 2:00 am through 4:00 am. Cloud cover is 55%.");
});

test("leaves out what the data does not cover", () => {
  const empty = { current: [], events: [], hours: [], rainPct: [], windMph: [], tempF: [], waterTemp: [], citySamples: [], airQuality: [] };
  assert.deepEqual(summary(empty, at(19, 11)), []);
});

const WORDS = {
  posted: "Beach warning: Unsafe, \u2018No Swimming\u2019 signs posted", discharge: "Beach warning: Unsafe, sewage discharge",
  closed: "Beach warning: Closed", "something new": "Beach warning", // no made-up reason
};

test("a beach warning comes first and the summary never says good", () => {
  for (const [status, words] of Object.entries(WORDS)) {
    const d = { ...inputs(), cityStatus: { status, date: "2026-12-19" }, airQuality: [p(at(19, 0), 40), p(at(20, 23), 40)] };
    const s = summary(d, at(19, 11)).map(plain);
    assert.equal(s[0], `${words}, as of today.`);
    assert.equal(s.at(-1), "Water quality is 10 MPN, tested 5 days ago by SFPUC. Air quality is AQI 40.");
    assert.doesNotMatch(s.join(" "), /good/i);
    assert.equal(plain(warningText(d, at(20, 11))), `${words}, as of 1 day ago.`);
    assert.equal(plain(warningText(d, at(20, 11), at(19, 11))), `${words}, as of today.`, "for a time ahead, the age is the information's now");
    assert.equal(warningText(d, at(18, 23)), null, "before the warning's day");
  }
});

test("a beach warning shows without a sample", () => {
  for (const [status, words] of Object.entries(WORDS)) {
    const d = { ...fromAPI({ quality: { cityStatus: { status, date: "2026-12-17" }, citySample: null, citySamples: [], surfrider: null } }) };
    assert.deepEqual(summary(d, at(19, 11)).map(plain), [`${words}, as of 2 days ago.`]);
  }
});

test("a poor sample stays poor during a beach warning", () => {
  const d = { ...inputs(), cityStatus: { status: "posted", date: "2026-12-19" }, citySamples: [{ value: "200", date: "2026-12-18", over: true }] };
  assert.equal(plain(qualityText(d, at(19, 11))), "Water quality is poor at 200 MPN, tested 1 day ago by SFPUC.");
});

test("a sample is good only when the city says safe, today or yesterday", () => {
  const verdict = (cityStatus, time = at(19, 11), now = time) => {
    const d = { ...inputs(), cityStatus };
    assert.equal(warningText(d, time), null);
    return plain(qualityText(d, time, now));
  };
  const good = "Water quality is good at 10 MPN, tested 5 days ago by SFPUC.", none = "Water quality is 10 MPN, tested 5 days ago by SFPUC.";
  assert.equal(verdict({ status: "safe", date: "2026-12-19" }), good);
  assert.equal(verdict({ status: "Safe", date: "2026-12-18" }), good);
  for (const old of [{ status: "safe", date: "2026-12-17" }, { status: "safe" }, { status: "unknown", date: "2026-12-19" }, { status: "", date: "2026-12-19" }, null, undefined]) {
    assert.equal(verdict(old), none);
  }
  // A time ahead goes by how old the status is now.
  assert.match(verdict({ status: "safe", date: "2026-12-19" }, at(21, 11), at(19, 11)), /good at/);
});

test("reads the beach status from the API", () => {
  const cityStatus = { status: "posted", date: "2026-12-19" };
  assert.deepEqual(fromAPI({ quality: { cityStatus } }).cityStatus, cityStatus);
  assert.equal(warningText({ ...inputs(), cityStatus: { status: "posted" } }, at(19, 11)), "Beach warning: Unsafe, \u2018No Swimming\u2019 signs posted.", "a warning without a date still shows");
});

// The city's 20 MPN of December 26, 2026, with a Surfrider sample, read from the API's JSON.
const surfrider = (value, { status = "safe", date = "2026-12-26", stale = false, city = "20", time = at(29, 10) } = {}) => {
  const citySample = city && { value: city, date: "2026-12-26", over: parseFloat(city) > 104 };
  const d = fromAPI({ quality: {
    cityStatus: status && { status, date: "2026-12-29" }, citySample, citySamples: citySample ? [citySample] : [],
    surfrider: value === null ? null : { value, date, over: value > 104, caution: value >= 36 && value <= 104, stale },
  } });
  return summary(d, time).map(plain).join(" ");
};

test("a failing Surfrider sample from the same day as the city's shows", () => {
  const poor = "Water quality is poor at 384 MPN, tested 3 days ago by Surfrider.";
  assert.equal(surfrider(384), poor);
  assert.equal(surfrider(384, { status: null }), poor);
  assert.equal(surfrider(384, { status: "posted" }), `Beach warning: Unsafe, \u2018No Swimming\u2019 signs posted, as of today. ${poor}`);
});

test("on the same day the higher result shows, or the city's when they're equal", () => {
  assert.equal(surfrider(20, { city: "200" }), "Water quality is poor at 200 MPN, tested 3 days ago by SFPUC.");
  assert.match(surfrider(20), /by SFPUC/);
  assert.match(surfrider(10, { city: "<10" }), /under 10.*by SFPUC/);
  assert.match(surfrider(11, { city: "<10" }), /11.*by Surfrider/);
});

test("on different days the newer sample shows, once its day has started", () => {
  assert.match(surfrider(384, { date: "2026-12-25" }), /good at 20.*by SFPUC/);
  assert.match(surfrider(20, { date: "2026-12-27", city: "200" }), /good at 20.*by Surfrider/);
  assert.match(surfrider(384, { date: "2026-12-27", time: at(26, 10) }), /20 MPN, tested today by SFPUC/);
});

test("with one source its sample shows", () => {
  assert.match(surfrider(null), /good at 20.*by SFPUC/);
  assert.match(surfrider(384, { city: null }), /poor at 384.*by Surfrider/);
});

test("a Surfrider sample at the caution level is never good", () => {
  for (const status of ["safe", null]) assert.equal(surfrider(40, { status }), "Water quality is 40 MPN, tested 3 days ago by Surfrider.");
});

test("a passing Surfrider sample is good only when the city says safe", () => {
  assert.equal(surfrider(30), "Water quality is good at 30 MPN, tested 3 days ago by Surfrider.");
  assert.equal(surfrider(30, { status: null }), "Water quality is 30 MPN, tested 3 days ago by Surfrider.");
});

test("a stale Surfrider sample is never good, and shows only when it's newer", () => {
  assert.equal(surfrider(30, { date: "2026-12-27", stale: true }), "Water quality is 30 MPN, tested 2 days ago by Surfrider.");
  assert.match(surfrider(384, { stale: true }), /20 MPN.*by SFPUC/);
});
