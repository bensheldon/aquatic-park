# Aquatic Park API

A static JSON API for the iOS app. A small Rails app (no database) makes the pages, and [Parklife](https://github.com/benpickles/parklife) saves them as static files for GitHub Pages. Same pattern as [open311status](https://github.com/bensheldon/open311status).

## How it works

The repository has three branches:

| Branch | Contents | History |
| --- | --- | --- |
| `main` | The code (`api/`, `ios/`). | Normal. |
| `data` | Raw responses from every third-party feed. | One commit each hour, kept. |
| `gh-pages` | The built API. GitHub Pages serves this branch. | Only the latest build; each publish replaces it. |

The `data` branch:

```
raw/YYYY/MM/DD/HHMMZ/<source>.json.gz   one snapshot per fetch, gzipped, kept forever
raw/YYYY/MM/DD/HHMMZ/manifest.json      when it ran, which sources failed
latest/<source>.json                    the newest good response for each source
latest/manifest.json
```

Data is stored raw (not in the API's format), so the API can change and be rebuilt from it. The large NWS responses are trimmed to the fields we use; a snapshot is about 11 KB gzipped, roughly 100 MB a year. The workflow checks out only `latest/` (sparse and blobless), never the archive.

The [Fetch and Publish workflow](../.github/workflows/fetch_and_publish.yml) runs each hour at :55:

1. It checks out `latest/` of the `data` branch into `api/data`.
2. It fetches every feed (`bin/rails data:fetch`), writes a snapshot, and updates `latest/`. A failed source keeps its previous `latest/` file.
3. It commits and pushes the `data` branch.
4. It builds the site into `api/build` (`bin/parklife build`).
5. It publishes `api/build` to `gh-pages`.

A push to `main` that changes `api/` does only steps 1, 4 and 5. You can also start it by hand, with or without fetching.

## Endpoints

`v1/latest.json` has everything the app shows: current (southwest of Alcatraz: curve and max/slack events, 24 h back to 60 h ahead), tide highs/lows (Pier 41), water temperature (the NOAA SFBOFS model at Pier 41: now plus a 48-hour forecast), water quality (SFPUC posting status, recent city samples, Surfrider), weather (72 hourly periods; temperature, rain, wind and cloud-cover series; observed air temperatures) and the webcam's YouTube ID. Times are ISO-8601 UTC. Sections that couldn't be built are left out and listed under `failed`; the app keeps its previous data for those.

## Code

- `app/models/feeds.rb`: each source: fetching (`Feeds.fetch_raw`) and turning raw responses into API sections (`Feeds.normalize`).
- `app/models/data_store.rb`: reads and writes the data directory.
- `app/models/latest_payload.rb`: builds `v1/latest.json`.
- `app/controllers/api/v1/latest_controller.rb`, `config/routes.rb`, `Parkfile`.

Sources: NOAA CO-OPS (9414305, SFB1204; SFBOFS model at Pier 41), National Weather Service (gridpoint MTR/85,107, station SFOC1), SFPUC beach sampling on DataSF (BAY#211_SL), Surfrider SF's dashboard backend (unofficial) and SERC's webcam embed. None needs a key.

## Development

```sh
cd api
bundle install
bin/data                 # mount latest/ of the data branch at ./data (or: bin/rails data:fetch)
bin/rails server         # http://localhost:3000/v1/latest.json
bin/rspec
bin/parklife build       # static site into ./build
```

To build offline from the captured responses in `spec/fixtures`: `DATA_PATH=tmp/fake-data bin/rails data:fake && DATA_PATH=tmp/fake-data bin/parklife build`.

The iOS app's Debug builds can read `http://localhost:3000` with `-dataSource api -apiBaseURL http://localhost:3000`.
