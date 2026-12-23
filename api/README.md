# Aquatic Park API

A static JSON API for the iOS app. A small Rails app (no database) makes the pages, and [Parklife](https://github.com/benpickles/parklife) saves them as static files for GitHub Pages. Same pattern as [open311status](https://github.com/bensheldon/open311status).

## How it works

The repository has three branches:

| Branch | Contents | History |
| --- | --- | --- |
| `main` | The code (`api/`, `ios/`). | Normal. |
| `data` | Each source's stored points (`sources/`). | One commit each hour, kept. |
| `gh-pages` | The built API. GitHub Pages serves this branch. | Only the latest build; each publish replaces it. |

The `data` branch:

```
sources/<source>/YYYY-MM.jsonl          that month's points for the source, one per line, kept forever
sources/<source>/status.json            when the source last succeeded, and its last error
raw/YYYY/MM/DD/HHMMZ/                   hourly snapshots of every response, until December 2026
```

`sources/` is the only copy of the data: one set of points per source, including the webcam's stream ID and the Bay map's predictions. Responses aren't archived; the old snapshots in `raw/` stay, and `bin/rails data:backfill` can rebuild `sources/` from them (it needs a full checkout). A response that doesn't parse counts as a failed fetch.

`sources/` holds each source's points: measurements, forecasts, predictions and model output, each marked with its kind. A measurement is never replaced by a forecast, and a newer forecast replaces older ones over the span it covers (see `app/models/sources.rb`). Each source has its own folder, so sources are updated in parallel, and a fetch only rewrites the current months. The API is built from these points, 48 hours back to the end of the forecasts.

The workflow checks out only `sources/` (sparse and blobless), never `raw/`.

The [Fetch and Publish workflow](../.github/workflows/fetch_and_publish.yml) runs each hour at :55:

1. It checks out `sources/` of the `data` branch into `api/data`.
2. It fetches every source (`bin/rails data:fetch`), and merges each source's points into `sources/`. A failed source keeps its previous files and records the error in its `status.json`.
3. It commits and pushes the `data` branch.
4. It builds the site into `api/build` (`bin/parklife build`).
5. It publishes `api/build` to `gh-pages`.

A push to `main` that changes `api/` does only steps 1, 4 and 5. You can also start it by hand, with or without fetching.

## Endpoints

`v1/latest.json` has everything the app shows: current (southwest of Alcatraz: curve and max/slack events, 24 h back to 60 h ahead), tide highs/lows (Pier 41), water temperature (the NOAA SFBOFS model at Pier 41: now plus a 48-hour forecast), water quality (SFPUC posting status, recent city samples, Surfrider), weather (72 hourly periods; temperature, rain, wind and cloud-cover series; observed air temperatures) and the webcam's YouTube ID. Times are ISO-8601 UTC. Sections that couldn't be built are left out and listed under `failed`; the app keeps its previous data for those.

`v1/spotter.json` has the latest readings and last 48 hours from [SPOT-33648C](https://spotter.sofarocean.com/public/SPOT-33648C), Sofar Ocean's Spotter buoy just outside Aquatic Park Cove: waves (m, s), wind (m/s), pressure (hPa), water temperature (°C) and current (cm/s). Wave and wind directions are where they come from, and current directions are where it's going (wind and current inferred by comparing them with NOAA's wind stations and current predictions). The app doesn't use it yet.

## Code

- `app/models/sources/fetch.rb`: fetches each source (`Sources::Fetch.fetch_raw`).
- `app/models/sources/parse.rb`: turns each source's raw response into points.
- `app/models/sources.rb`: stores each source's points in `sources/` and merges new ones in.
- `app/models/sources/spotter.rb` and `app/models/spotter_payload.rb`: fetch and parse the Spotter buoy, and build `v1/spotter.json`.
- `app/models/latest_payload.rb` and `bay_payload.rb`: build `v1/latest.json` and `v1/bay.json` from the stored points. Decisions about what the app shows live here.
- `app/controllers/api/v1/latest_controller.rb`, `config/routes.rb`, `Parkfile`.

Sources: NOAA CO-OPS (9414305, SFB1204; SFBOFS model at Pier 41), National Weather Service (gridpoint MTR/85,107, station SFOC1), SFPUC beach sampling on DataSF (BAY#211_SL), Surfrider SF's dashboard backend (unofficial) and SERC's webcam embed and Open-Meteo's air quality forecast. None needs a key. Also Sofar Ocean's Spotter buoy SPOT-33648C, from its public page.

## Development

```sh
cd api
bundle install
bin/data                 # mount sources/ of the data branch at ./data (or: bin/rails data:fetch)
bin/rails server         # http://localhost:3000/v1/latest.json
bin/rspec
bin/parklife build       # static site into ./build
```

To build offline from the captured responses in `spec/fixtures`: `DATA_PATH=tmp/fake-data bin/rails data:fake && DATA_PATH=tmp/fake-data bin/parklife build`.

The iOS app can read `http://localhost:3000` with `-apiBaseURL http://localhost:3000`.
