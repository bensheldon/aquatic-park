# Aquatic Park API

Two branches, two workflows:

| Branch | Holds | Written by |
| --- | --- | --- |
| `data` | Raw responses from every third-party feed, one gzipped snapshot per hour, kept forever (`raw/YYYY/MM/DD/HHMMZ/`), plus `latest/` with the newest good response per source. | **Fetch data** (`.github/workflows/fetch-data.yml`), hourly at :55 |
| `gh-pages` | Only the website: `v1/latest.json` and `index.html`. One orphan commit, replaced on each publish. | **Publish API** (`.github/workflows/publish-api.yml`), after each fetch, on changes to `api/`, or by hand |

So data keeps accumulating even if publishing breaks, and the API format can change and be rebuilt without refetching. The large NWS responses are trimmed to the fields we use before storing; a snapshot is about 11 KB gzipped (about 100 MB a year). The workflows use sparse, blobless clones, so they never download the archive.

## `v1/latest.json`

Everything the app shows: current (Pier 35 curve and max/slack events, 24 h back to 60 h ahead), tide highs/lows (Pier 41), water temperature (latest plus 48 h of readings), water quality (SFPUC posting status, recent city samples, Surfrider), weather (72 hourly periods; temperature, rain, wind and cloud-cover series; observed air temperatures) and the webcam's YouTube ID. Times are ISO-8601 UTC. Sections that couldn't be built are listed under `failed` and left out; the app keeps its previous data for those.

## Sources

NOAA CO-OPS (9414305, SFB1205, 9414290/9414750), National Weather Service (gridpoint MTR/85,107, station SFOC1), SFPUC beach sampling on DataSF (BAY#211_SL), Surfrider SF's dashboard backend (unofficial), SERC's webcam embed. None needs a key.

## Run locally

```sh
ruby api/fetch.rb /tmp/data            # Ruby stdlib only
ruby api/build.rb /tmp/data /tmp/site
for f in api/test/*_test.rb; do ruby "$f"; done   # also runs in CI (test.yml)
```
