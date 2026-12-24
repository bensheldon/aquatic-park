# Data feeds

Every external feed the photo frame uses. None of them needs a key or an account. All times are SF local (`America/Los_Angeles`). Sources: `InfoBar.java` (tides, currents, weather, water) and `WebcamView.java` (webcam).

The info bar fetches everything **hourly** and redraws every minute. The chart window runs from 12 h in the past to 36 h ahead. If a feed fails, the others still show, and the bar shows "No data: tides weather …".

## Tides: NOAA CO-OPS
- `GET https://api.tidesandcurrents.noaa.gov/api/prod/datagetter`
- Station **9414305**, North Point, Pier 41. This is a subordinate station, so it gives only highs and lows.
- Query: `station=9414305&product=predictions&datum=MLLW&interval=hilo&begin_date=YYYYMMDD HH:mm&range=<hours>&units=english&time_zone=lst_ldt&format=json&application=portal_photo_frame`
- Response: `predictions[] { t: "2026-12-12 04:31", type: "H"|"L", v: "5.12" }` (ft MLLW).
- The app draws a cosine curve between the highs and lows. The query window gets an extra 12 h of margin on each side so the curve covers the whole chart.

## Currents: NOAA CO-OPS
- Same endpoint. Station **SFB1205** "North Point, Pier 35", `bin=15` (12 ft deep).
- Curve: `product=currents_predictions&interval=30` → `current_predictions.cp[] { Time, Velocity_Major }` (knots, + is flood, − is ebb).
- Events: the same query with `interval=max_slack` → `cp[] { Time, Type: "flood"|"ebb"|"slack", Velocity_Major }`.

## Water temperature: NOAA CO-OPS
- `product=water_temperature&date=latest` → `data[] { t, v }` (°F).
- The app tries these stations in order and uses the first reading from the last 3 h:
  1. **9414290** Golden Gate (Fort Point). This sensor has been offline since about Oct 2026.
  2. **9414750** Alameda.

## Weather: National Weather Service (api.weather.gov)
The NWS asks clients to send a `User-Agent`. Responses are GeoJSON.
- **Hourly forecast**: `https://api.weather.gov/gridpoints/MTR/85,107/forecast/hourly` → `properties.periods[] { startTime, temperature, windDirection, windSpeed: "10 mph", shortForecast }`.
- **Raw grid series** for the 48 h chart: `https://api.weather.gov/gridpoints/MTR/85,107` → `properties.temperature.values[]` (°C) and `properties.probabilityOfPrecipitation.values[]` (%). Each item is `{ validTime: "2026-12-12T08:00:00+00:00/PT3H", value }`. The ISO-8601 duration says how many hours the value holds for, so expand it hourly.
- **Observed (past) temperatures**: `https://api.weather.gov/stations/SFOC1/observations?limit=100` → `features[].properties { timestamp, temperature.value (°C, may be null) }`, newest first. The app uses these for the hours before the first forecast value.

## Water quality: official city results (DataSF)
- `GET https://data.sf.gov/resource/v3fv-x3ux.json?source=BAY%23211_SL&analyte=ENTERO&$order=sample_date%20DESC&$limit=1` (Socrata SFPUC beach sampling dataset)
- Station **BAY#211_SL** is Aquatic Park. The city samples weekly.
- Response: `[{ source, sample_date: "2026-12-07T00:00:00.000", analyte: "ENTERO", data: "<10" | "31", data_as_of }]`.
- Enterococcus is over the limit when it's above **104 MPN/100 mL** and the value isn't a `<` result.

## Water quality: posting status + Surfrider (unofficial)
`https://bwtf-sf.vercel.app/api/today/…` is Surfrider SF's dashboard backend. It is **undocumented** and may change without notice.
- `replay` → `{ days[], stations: { "BAY#211_SL": { "2026-12-12": "safe"|"posted"|"discharge" } } }`. The app shows the SFPUC map status for the latest date.
- `surfrider` → `{ limit: 104, caution: 36, sites[]: { key: "BAY#211_SL", value, raw, date, age_text, stale, over, caution, report_url } }`. This is the latest Surfrider Blue Water Task Force sample.

## Webcam: South End Rowing Club (serc.com/webcam)
- **Stream ID lookup**: `GET https://serc-live-webcam.ps-07f.workers.dev/embed` returns HTML. The app takes the ID with the regex `youtube\.com/embed/([A-Za-z0-9_-]{11})`. SERC starts a new stream now and then. The fallback ID is `pIcWHvl_1SE`.
- **Still frame**: `https://i.ytimg.com/vi/<id>/hqdefault_live.jpg`, fetched every 60 s. YouTube refreshes it every few minutes.
- **Live video**: `https://www.youtube.com/embed/<id>` in a WebView, sent with `Referer: https://serc.com/` and a desktop User-Agent (so YouTube doesn't redirect to m.youtube.com). The app grabs frames at 15 fps when the webcam is big and 1 fps when it's small. A watchdog reloads the video if frames stop, and the app forces a reload every 3 h.
- On iOS, `WKWebView` with `playsinline=1` or the YouTube iframe API should play the embed directly.
