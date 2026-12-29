// The written summary of conditions, for the website. It reads the same v1/latest.json as the app,
// and follows the app's rules (ios/AquaticPark/Live/ConditionsSummary.swift). If you change the
// wording in one, change it in the other.
//
// Usage: <div data-conditions-summary></div> <script type="module" src="summary.js"></script>

const TZ = "America/Los_Angeles";
const SLACK = 0.05; // kt: below this (shown as 0.0 kt) the current counts as slack
const RAIN_CHANCE = 40; // %: at or above this counts as rain expected
const LOOK_AHEAD = 24 * 3600e3; // how far ahead the wind looks for a change
const WIND_CHANGE = 5; // kt
const KT_PER_MPH = 0.868976;
const HOUR = 3600e3;
const NBSP = "\u00A0"; // between a number and its unit, so they stay on one line

// --- Series helpers ---

const toPoints = (list) => (list || []).map((p) => ({ t: new Date(p.t), v: p.v })).sort((a, b) => a.t - b.t);

function interp(pts, t) {
  if (!pts.length) return 0;
  if (t <= pts[0].t) return pts[0].v;
  for (let i = 1; i < pts.length; i++) {
    if (t <= pts[i].t) {
      const a = pts[i - 1], b = pts[i];
      return a.v + ((b.v - a.v) * (t - a.t)) / (b.t - a.t);
    }
  }
  return pts[pts.length - 1].v;
}

/** The value at a time, only if the series covers it. */
function valueAt(pts, t) {
  if (!pts.length || t < pts[0].t || t > pts[pts.length - 1].t) return null;
  return interp(pts, t);
}

// --- Formatting, in San Francisco time ---

const clockFmt = new Intl.DateTimeFormat("en-US", { timeZone: TZ, hour: "numeric", minute: "2-digit", hour12: true });
const weekdayFmt = new Intl.DateTimeFormat("en-US", { timeZone: TZ, weekday: "long" });
const ymdFmt = new Intl.DateTimeFormat("en-CA", { timeZone: TZ, year: "numeric", month: "2-digit", day: "2-digit" });
const labelFmt = new Intl.DateTimeFormat("en-US", { timeZone: TZ, weekday: "short", hour: "numeric", minute: "2-digit" });

/** "12:35 pm" */
export const clock = (t) => clockFmt.format(t).replace(/\s?AM/, `${NBSP}am`).replace(/\s?PM/, `${NBSP}pm`);

/** Whole days between the San Francisco dates of two times. */
function dayDiff(from, t) {
  const day = (d) => Date.parse(ymdFmt.format(d) + "T00:00:00Z");
  return Math.round((day(t) - day(from)) / 86400e3);
}

/** "12:35 pm", "tomorrow at 2:00 am" or "Sunday at 2:00 am". */
export function when(t, from) {
  const d = dayDiff(from, t);
  if (d <= 0) return clock(t);
  if (d === 1) return `tomorrow at ${clock(t)}`;
  return `${weekdayFmt.format(t)} at ${clock(t)}`;
}

/** "today", "tomorrow" or "Monday". */
function day(t, from) {
  const d = dayDiff(from, t);
  return d <= 0 ? "today" : d === 1 ? "tomorrow" : weekdayFmt.format(t);
}

const kt = (v) => `${Math.abs(v).toFixed(1)}${NBSP}kt`;
const knots = (v) => `${Math.round(v)}${NBSP}kt`;

// --- The summary ---

/** Turns v1/latest.json into the series the summary reads. */
export function inputs(api) {
  const w = api.weather || {}, q = api.quality || {};
  return {
    current: toPoints(api.current?.curve),
    events: (api.current?.events || []).map((e) => ({ ...e, t: new Date(e.t) })).sort((a, b) => a.t - b.t),
    hours: (w.hourly || []).map((h) => ({ ...h, t: new Date(h.t) })).sort((a, b) => a.t - b.t),
    tempF: mergeTemps(toPoints(w.observedF), toPoints(w.temperatureF)),
    rainPct: toPoints(w.rainChance),
    skyCover: toPoints(w.skyCover),
    windMph: toPoints(w.windMph),
    airQuality: toPoints(w.airQuality),
    waterTemp: toPoints(api.waterTemp?.history),
    citySamples: q.citySamples || (q.citySample ? [q.citySample] : []),
    surfrider: q.surfrider || null,
    cityStatus: q.cityStatus || null,
    fahrenheit: usesFahrenheit(),
  };
}

/** Observed temperatures up to the forecast's start, then the forecast. */
function mergeTemps(observed, forecast) {
  if (!forecast.length) return observed;
  return [...observed.filter((p) => p.t < forecast[0].t), ...forecast];
}

export function currentText(d, time) {
  if (valueAt(d.current, time) === null) return null;
  const v = interp(d.current, time);
  const next = d.events.filter((e) => e.t > time);
  if (Math.abs(v) < SLACK) {
    const e = next.find((e) => e.type !== "slack");
    if (!e) return "Current is slack.";
    return `Current is slack, turning to ${e.type} with a peak of ${kt(e.v)} at ${when(e.t, time)}.`;
  }
  const dir = v >= 0 ? "flood" : "ebb";
  let s = `Current is ${v >= 0 ? "flooding" : "ebbing"} at ${kt(v)}`;
  // The next event, then the one after it: a peak then a slack, or a slack then a peak.
  const [e, f] = next;
  if (!e) return s + ".";
  s += e.type === "slack" ? `, dying to slack at ${when(e.t, time)}.` : `, building to max ${e.type} of ${kt(e.v)} at ${when(e.t, time)}.`;
  if (f) s += f.type === "slack" ? ` Next slack is at ${when(f.t, time)}.` : ` Next max ${f.type} is ${kt(f.v)} at ${when(f.t, time)}.`;
  return s;
}

const isRain = (sky) => ["rain", "shower", "drizzle", "thunder"].some((w) => sky.includes(w));

export function skyText(d, time) {
  const hour = [...d.hours].reverse().find((h) => h.t <= time);
  if (!hour || time - hour.t > HOUR) return null;
  const base = hour.sky.toLowerCase(), sky = base;
  const raining = isRain(base) || (valueAt(d.rainPct, time) ?? 0) >= RAIN_CHANCE;
  // The whole forecast, not just the next day: rain is worth knowing about days ahead.
  const future = d.rainPct.filter((p) => p.t > time);
  if (raining) {
    const stop = future.find((p) => p.v < RAIN_CHANCE);
    return stop ? `Weather is ${sky}, with rain until ${when(stop.t, time)}.` : `Weather is ${sky}.`;
  }
  const start = future.findIndex((p) => p.v >= RAIN_CHANCE);
  if (start < 0) {
    const last = future[future.length - 1];
    return last ? `Weather is ${sky}, with no rain expected through ${day(last.t, time)}.` : `Weather is ${sky}.`;
  }
  const from = when(future[start].t, time);
  const end = future.slice(start).find((p) => p.v < RAIN_CHANCE);
  if (!end) return `Weather is ${sky}, with rain expected from ${from}.`;
  const through = day(end.t, future[start].t) === "today" ? clock(end.t) : when(end.t, time);
  return `Weather is ${sky}, with rain expected ${from} through ${through}.`;
}

/** "Cloud cover is 55%." */
export function cloudText(d, time) {
  const cover = valueAt(d.skyCover ?? [], time);
  return cover === null ? null : `Cloud cover is ${Math.round(cover)}%.`;
}

export function windText(d, time) {
  const mph = valueAt(d.windMph, time);
  if (mph === null) return null;
  const now = mph * KT_PER_MPH;
  const change = d.windMph.find((p) => p.t > time && p.t - time <= LOOK_AHEAD && Math.abs(p.v * KT_PER_MPH - now) >= WIND_CHANGE);
  // "out of the NNW ↘": where it comes from (NWS's direction), and an arrow for where it blows.
  const from = [...d.hours].reverse().find((h) => h.t <= time)?.windDir;
  const deg = from ? COMPASS.indexOf(from.toUpperCase()) * 22.5 : -1;
  const out = deg >= 0 ? ` out of the ${from}${NBSP}${arrow(deg + 180)}` : "";
  if (!change) return `Wind is ${knots(now)}${out} for the next day.`;
  const then = change.v * KT_PER_MPH;
  return `Wind is ${knots(now)}${out} until ${when(change.t, time)}, when it will ${then > now ? "build" : "ease"} to ${knots(then)}.`;
}

const COMPASS = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"];

/** The nearest of eight arrows for a direction in degrees (0 is north, up). */
function arrow(degrees) {
  const d = ((degrees % 360) + 360) % 360;
  return ["↑", "↗", "→", "↘", "↓", "↙", "←", "↖"][Math.floor((d + 22.5) / 45) % 8];
}

export function waterTempText(d, time) {
  // Measured, not forecast: only up to 3 hours after the last reading.
  const h = d.waterTemp;
  if (!h.length || time < h[0].t || time - h[h.length - 1].t > 3 * HOUR) return null;
  return `Water temperature is ${temperature(interp(h, time), d, 1)}.`;
}

export function airTempText(d, time) {
  const t = valueAt(d.tempF, time);
  return t === null ? null : `Air temperature is ${temperature(t, d, 0)}.`;
}

/** "59.5°F", or "15.3°C" outside the countries that use Fahrenheit. The data is in °F. */
function temperature(f, d, digits) {
  return d.fahrenheit ? `${f.toFixed(digits)}°F` : `${(((f - 32) * 5) / 9).toFixed(digits)}°C`;
}

/** The saved unit after tapping the °F/°C toggle: the other unit, or null (follow the browser)
    when the other unit is the browser's own. */
export function toggledUnit(saved, system) {
  const shown = saved ?? system;
  return !shown === system ? null : !shown;
}

/** Whether the browser's region uses Fahrenheit: the US and its territories, Liberia, Myanmar and a few others. */
export function usesFahrenheit(language = globalThis.navigator?.language ?? "en-US") {
  let region;
  try { region = new Intl.Locale(language).maximize().region; } catch { region = "US"; }
  return ["US", "PR", "GU", "VI", "AS", "MP", "UM", "LR", "MM", "BS", "BZ", "KY", "PW", "FM", "MH"].includes(region);
}

// The city's statuses that warn swimmers, in the app's words.
const WARNINGS = { posted: "Unsafe, \u2018No Swimming\u2019 signs posted", discharge: "Unsafe, sewage discharge", closed: "Closed" };
// Statuses that say nothing either way.
const NO_STATUS = ["", "unknown", "not sampled"];

const statusWord = (d) => String(d.cityStatus?.status ?? "").trim().toLowerCase();

/** The beach warning in effect: "posted", "discharge", "closed", or "other" for a status we don't know. It lasts
    from its status's day until a newer status replaces it. */
export function warning(d, time) {
  const status = statusWord(d), date = d.cityStatus?.date;
  if (status === "safe" || NO_STATUS.includes(status)) return null;
  if (date && date.slice(0, 10) > ymdFmt.format(time)) return null;
  return Object.hasOwn(WARNINGS, status) ? status : "other";
}

/** "Beach warning: Unsafe, sewage discharge, as of today." An unknown status gives no reason: "Beach warning, as of today." */
export function warningText(d, time, now = time) {
  const w = warning(d, time);
  if (!w) return null;
  const date = d.cityStatus.date;
  return `Beach warning${w === "other" ? "" : `: ${WARNINGS[w]}`}${date ? `, as of ${ago(date, earlier(time, now))}` : ""}.`;
}

/** The status's age counts from now for a time ahead, because it can't be newer than that. */
const earlier = (time, now) => (time < now ? time : now);

/** The city says there's no warning, and said so today or yesterday. Only then can a sample that passed be "good". */
export function isSafe(d, time, now = time) {
  const date = d.cityStatus?.date;
  if (statusWord(d) !== "safe" || !date) return false;
  return dayDiff(noon(date), earlier(time, now)) <= 1;
}

const noon = (date) => new Date(date.slice(0, 10) + "T12:00:00Z");

/** "today", "1 day ago" or "5 days ago", for a yyyy-MM-dd date. */
function ago(date, time) {
  const days = dayDiff(noon(date), time);
  return days <= 0 ? "today" : `${days}${NBSP}day${days === 1 ? "" : "s"} ago`;
}

/** The water quality sample to show: the newer of the city's and Surfrider's or, from the same day, the one with the
    higher result, so a failing result is never hidden. The city's shows when they're equal, or when Surfrider's is
    stale. The same rule as QualityBand.shown in the iPhone app. */
function shownSample(d, time) {
  // Only samples whose day has started in San Francisco.
  const today = ymdFmt.format(time), day = (s) => s.date.slice(0, 10), started = (s) => day(s) <= today;
  const city = d.citySamples.filter(started).sort((a, b) => (a.date < b.date ? 1 : -1))[0];
  const sr = d.surfrider?.date && typeof d.surfrider.value === "number" && started(d.surfrider) ? d.surfrider : null;
  const surfrider = sr && { ...sr, value: String(Math.round(sr.value)), source: "Surfrider" };
  if (!city) return surfrider;
  const higher = sr && day(sr) === day(city) && !sr.stale && sr.value > count(city.value);
  return sr && (day(sr) > day(city) || higher) ? surfrider : { ...city, source: "SFPUC" };
}

/** The number in the city's text: 10 for "<10", 24196 for ">24196". */
const count = (value) => Number(value.replace(/[^0-9.]/g, "")) || 0;

export function qualityText(d, time, now = time) {
  const s = shownSample(d, time);
  if (!s) return null;
  // "<10" is below what the test can measure: "under 10".
  const value = s.value.startsWith("<") ? `under ${s.value.slice(1).trim()}` : s.value;
  // A sample that passed is only called good when the city says there's no warning. One at Surfrider's caution
  // level isn't, and a stale one gets no verdict.
  const quality = s.stale ? "" : s.over ? "poor at " : !s.caution && isSafe(d, time, now) ? "good at " : "";
  return `Water quality is ${quality}${value}${NBSP}MPN, tested ${ago(s.date, time)} by ${s.source}.`;
}

const AQI_NAMES = [[51, "good"], [101, "moderate"], [151, "unhealthy for sensitive groups"], [201, "unhealthy"], [301, "very unhealthy"], [Infinity, "hazardous"]];

export function aqiText(d, time) {
  const aqi = valueAt(d.airQuality, time);
  if (aqi === null) return null;
  const name = AQI_NAMES.find(([max]) => aqi < max)[1];
  // The summary never says "good" during a beach warning, so it can't be misread as the water.
  const category = name === "good" && warning(d, time) ? "" : `${name} at `;
  return `Air quality is ${category}AQI${NBSP}${Math.round(aqi)}.`;
}

/** One paragraph per topic: a beach warning, current, sky and wind, temperatures, quality. Empty topics are left out. */
export function summary(d, time, now = time) {
  const join = (...parts) => parts.filter(Boolean).join(" ");
  return [
    warningText(d, time, now),
    currentText(d, time),
    join(waterTempText(d, time), airTempText(d, time)),
    windText(d, time),
    join(skyText(d, time), cloudText(d, time)),
    join(qualityText(d, time, now), aqiText(d, time)),
  ].filter(Boolean);
}

// --- The component ---

/** Fills `el` with the summary and a slider from 12 hours back to 36 hours ahead, in quarter hours. */
export async function mount(el, url = "v1/latest.json") {
  const d = inputs(await (await fetch(url)).json());
  el.innerHTML = `
    <div class="cs-text"></div>
    <div class="cs-time"><span class="cs-label"></span><span><button type="button" class="cs-now" hidden>Back to now</button>
      <button type="button" class="cs-unit" aria-label="Temperature unit"><span data-unit="F">°F</span> <span data-unit="C">°C</span></button></span></div>
    <input type="range" class="cs-slider" min="-48" max="144" step="1" value="0" aria-label="Summary time">`;
  const text = el.querySelector(".cs-text"), label = el.querySelector(".cs-label");
  const slider = el.querySelector(".cs-slider"), nowButton = el.querySelector(".cs-now"), unitButton = el.querySelector(".cs-unit");
  // The °F/°C toggle's saved choice: "F", "C", or none to follow the browser's region.
  const system = d.fahrenheit;
  const saved = () => ({ F: true, C: false })[localStorage.getItem("temperatureUnit")] ?? null;
  const render = () => {
    const now = new Date(), offset = Number(slider.value) * HOUR / 4, time = new Date(+now + offset);
    const traveling = Math.abs(offset) > 2 * 60e3;
    d.fahrenheit = saved() ?? system;
    unitButton.querySelectorAll("[data-unit]").forEach((u) => u.classList.toggle("cs-on", (u.dataset.unit === "F") === d.fahrenheit));
    const paragraphs = summary(d, time, now);
    text.replaceChildren(...(paragraphs.length ? paragraphs : ["Waiting for data"]).map((p) => Object.assign(document.createElement("p"), { textContent: p })));
    const w = warning(d, time); // always the first paragraph, in bold and the warning's color
    if (w) text.firstChild.className = `cs-warning cs-${w}`;
    label.textContent = labelFmt.format(time);
    el.classList.toggle("cs-traveling", traveling);
    nowButton.hidden = !traveling;
    unitButton.hidden = traveling; // Back to now takes its place during time travel
  };
  slider.addEventListener("input", render);
  unitButton.addEventListener("click", () => {
    const next = toggledUnit(saved(), system);
    if (next === null) localStorage.removeItem("temperatureUnit"); else localStorage.setItem("temperatureUnit", next ? "F" : "C");
    render();
  });
  nowButton.addEventListener("click", () => { slider.value = 0; render(); });
  setInterval(render, 60e3); // keep following the clock
  render();
}

if (typeof document !== "undefined") {
  document.querySelectorAll("[data-conditions-summary]").forEach((el) => mount(el));
}
