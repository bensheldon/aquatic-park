# Aquatic Park API

A static JSON API on GitHub Pages. A GitHub Actions workflow (`.github/workflows/api.yml`) runs hourly at :55, fetches every third-party feed, and commits the result to the `gh-pages` branch, which Pages serves. The app makes one request instead of eleven, and the branch keeps history.

## Endpoints

| Path | What |
| --- | --- |
| `v1/latest.json` | Everything the app shows: current (Pier 35 curve and max/slack events, 24 h back to 60 h ahead), tide highs/lows (Pier 41), water temperature (latest plus 48 h of readings), water quality (SFPUC posting status, recent city samples, Surfrider), weather (72 hourly periods, temperature/rain/wind/cloud-cover series, observed air temps), and the webcam's YouTube ID. |
| `v1/history/YYYY/MM/DD.json` | One file per San Francisco day. Observations (water and air temperature) accumulate across runs; predictions (current, tide) keep the newest run's values; water quality and webcam keep one entry per distinct value. |
| `v1/history/index.json` | The list of days that have history. |

All times are ISO-8601 UTC. If a feed fails, `latest.json` keeps its previous value and lists it under `failed`.

## Sources

NOAA CO-OPS (stations 9414305, SFB1205, 9414290/9414750), National Weather Service (gridpoint MTR/85,107 and station SFOC1), SFPUC beach sampling on DataSF (BAY#211_SL), Surfrider SF's dashboard backend (unofficial), and SERC's webcam embed. None needs a key.

## Run locally

```sh
ruby api/build.rb /tmp/site      # Ruby stdlib only, no gems
ruby api/test/feeds_test.rb
```

## Set up on GitHub

1. Push the repo to GitHub.
2. Run the "Build API" workflow once from the Actions tab (it creates the `gh-pages` branch).
3. Settings → Pages → Source: "Deploy from a branch", branch `gh-pages`, folder `/ (root)`.
4. The API is then at `https://<user>.github.io/<repo>/v1/latest.json`.
