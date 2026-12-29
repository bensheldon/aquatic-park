# Data feeds

Everything the photo frame downloads. No feed needs a key or an account. Times show in San Francisco time (`America/Los_Angeles`).

## The Aquatic Park API

`GET https://bensheldon.github.io/aquatic-park/v1/latest.json`, described by [`v1.openapi.yaml`](../../api/docs/api/v1.openapi.yaml). `ApiFeed.java` fetches it and `Conditions.java` reads it.

| Shown on the frame | From | Behind it |
|---|---|---|
| Tide | `tide.hilo` | NOAA predictions, station 9414305 (North Point, Pier 41). Highs and lows only, so the app draws a cosine curve between them. |
| Current | `current.curve`, `current.events` | NOAA predictions, station SFB1204 (southwest of Alcatraz), 2 ft deep. Knots, + is flood, − is ebb. |
| Water temperature | `waterTemp.history`, at the current time | NOAA's San Francisco Bay model (SFBOFS) at Pier 41, not a sensor. The frame shows it for now, so it doesn't say "Forecast". |
| Sky and wind direction now | `weather.hourly` | National Weather Service hourly forecast |
| Air temperature, now and on the chart | `weather.observedF`, then `weather.temperatureF` | Station SFOC1 (downtown) for the past, NWS forecast after that |
| Wind | `weather.windMph`, shown in knots | NWS forecast |
| Air quality | `weather.airQuality` | Open-Meteo's hourly US AQI model. Optional: the line is left out without it. |
| Chance of rain | `weather.rainChance` | NWS forecast |
| Beach warning, SFPUC | `quality.cityStatus`, `quality.citySample` | The beach's posted status (Surfrider SF's dashboard) and the city's weekly lab sample (DataSF) |
| Surfrider | `quality.surfrider` | Blue Water Task Force sample. Shows only when it's newer than the city's, or from the same day with a higher result. |
| Webcam stream | `webcam.youtubeId` | SERC's webcam page |

How it's fetched, as in the iPhone app's [`ResponseCache.swift`](../../ios/Shared/API/ResponseCache.swift):

- The app checks hourly; the API publishes hourly. If a check fails, it tries again a minute later.
- It sends the saved ETag and Last-Modified, so unchanged data costs a `304` with no body.
- The last good response is saved on disk. It shows right after a restart and while the API can't be reached. A response that can't be read never replaces it.
- The API holds about 3 days of predictions, so the charts keep working offline until those run out. A value with no data for the current time disappears rather than repeating the last one.
- A "safe" status from before yesterday counts as unknown (gray icon). Any other status is a beach warning, also one the app doesn't know, except "unknown" and "not sampled", which count as no status. A beach warning stays in effect until the city changes it, as in the iPhone app.

The bottom-right corner of the info bar says when something is wrong. It shows the first of these that applies:

| Text | Means |
|---|---|
| "Offline · updated 9:05 AM" | The last check couldn't reach the API. The time is when the saved copy was last refreshed. |
| "Data from 9:05 AM" | The API answers, but it hasn't refreshed its own data for over 3 hours. |
| "No data: tides weather" | These have nothing for the current time. |

## Webcam: straight from YouTube

The API gives only the stream's ID. If the video stalls, the app also asks the API again, in case SERC has started a new stream. If the API has never been reached, the app uses the ID `pIcWHvl_1SE`.

- **Still frame**: `https://i.ytimg.com/vi/<id>/hqdefault_live.jpg`, fetched every 60 s. YouTube refreshes it every few minutes.
- **Live video**: `https://www.youtube.com/embed/<id>` in a WebView, sent with `Referer: https://serc.com/` and a desktop User-Agent (so YouTube doesn't redirect to m.youtube.com). The app grabs frames at 15 fps when the webcam is big and 1 fps when it's small. A watchdog reloads the video if frames stop, and the app forces a reload every 3 h.

## Photos and videos

Uploaded from a phone over the local network and kept on the Portal. See [using the frame](using.md).
