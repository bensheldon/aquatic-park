# Aquatic Park

A native SwiftUI app with four tabs (Current, Water, Weather, Camera) (iPhone, portrait, iOS 18+) for swimming at Aquatic Park, San Francisco. It does the same job as the Aquatic Park dashboard in the Portal photo-frame app:

- **Webcam**: the South End Rowing Club live stream, played inline in a `WKWebView` YouTube embed (`playsinline=1`, muted autoplay, `Referer: https://serc.com/`). The `hqdefault_live.jpg` still sits underneath, refreshes every 60 s, and shows when the embed fails or you tap the photo button.
- **Tide** at North Point, Pier 41 (NOAA 9414305): a cosine curve between highs and lows, 12 h back to 36 h ahead, with a now line.
- **Current** at North Point, Pier 35 (NOAA SFB1205, 12 ft): drawn vertically like the photo frame's sidebar: time runs top to bottom, ebb extends left in green and flood right in blue, with peak speeds and slack times.
- **Water**: temperature (Fort Point, falling back to Alameda), the city's posting status and weekly enterococcus sample (SFPUC / DataSF), and the latest Surfrider Blue Water Task Force sample.
- **Weather** (NWS gridpoint MTR/85,107): temperature line and chance-of-rain bars over the same window, plus an hourly strip with wind and sky.

The feeds are the same ones the Portal photo frame uses (its `docs/data-feeds.md` describes them). None needs a key. The app fetches everything on launch, every hour while it's open, when it comes back after more than an hour, and on pull-to-refresh. Charts redraw every minute. If a feed fails, the rest still show, and the footer lists what's missing. Requests send a generic `User-Agent` (`AquaticParkSwim/1.0 (iOS)`), which api.weather.gov asks for.

## Build

The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen) and isn't checked in.

```sh
brew install xcodegen
cd ios
xcodegen generate
open AquaticPark.xcodeproj
```

Run the parser tests:

```sh
xcodebuild test -project AquaticPark.xcodeproj -scheme AquaticPark \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

## Layout

| Path | What |
| --- | --- |
| `AquaticPark/Sources/Parsers.swift` | Pure parsers for every feed, plus time helpers (all SF time) |
| `AquaticPark/Sources/DashboardStore.swift` | Fetches the feeds in parallel |
| `AquaticPark/Sources/Charts.swift` | Tide, current, and weather charts (SwiftUI `Canvas`) |
| `AquaticPark/Sources/WaterCard.swift` | Water temperature and quality |
| `AquaticPark/Sources/WebcamView.swift` | Live embed and still fallback |
| `AquaticParkTests/` | Parser unit tests |

## TestFlight

The bundle ID is `com.bensheldon.aquaticpark` (change it in `project.yml` if you register a different one). Signing is automatic; pass your team on the command line so it stays out of git:

```sh
xcodebuild archive -project AquaticPark.xcodeproj -scheme AquaticPark \
  -destination 'generic/platform=iOS' -archivePath build/AquaticPark.xcarchive \
  -allowProvisioningUpdates DEVELOPMENT_TEAM=<TEAM_ID>

xcodebuild -exportArchive -archivePath build/AquaticPark.xcarchive \
  -exportOptionsPlist ExportOptions.plist -exportPath build/export \
  -allowProvisioningUpdates \
  -authenticationKeyPath <path/to/AuthKey_KEYID.p8> \
  -authenticationKeyID <KEY_ID> -authenticationKeyIssuerID <ISSUER_ID>
```

`ExportOptions.plist` uses `method = app-store-connect` and `destination = upload`, so the export step uploads the build. Keep `.p8` keys out of the repo (`.gitignore` blocks `*.p8` and `AuthKey_*`).

## Data sources

The app has two interchangeable data sources that fill the same model:

- **Direct**: fetches every third-party feed itself. Debug builds use this, so a new feed can be prototyped in the app without touching the API.
- **API**: one request to the published `v1/latest.json` (see `../api`). Release (TestFlight) builds use this once `APIBaseURL` is set in `project.yml`; while it's empty they fall back to Direct.

Override at launch with `-dataSource direct|api` and `-apiBaseURL <url>`. To try API mode against a local build:

```sh
ruby api/fetch.rb .context/data && ruby api/build.rb .context/data .context/site && ruby -run -e httpd .context/site -p 8000
# then launch with: -dataSource api -apiBaseURL http://localhost:8000
```
