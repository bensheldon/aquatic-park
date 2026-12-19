# Aquatic Park

A native SwiftUI app with four tabs (Current, Water, Weather, Camera) (iPhone, portrait, iOS 18+) for swimming at Aquatic Park, San Francisco. It does the same job as the Aquatic Park dashboard in the Portal photo-frame app:

- **Live** (the first tab, where the app opens): the South End Rowing Club live stream, played inline in a `WKWebView` YouTube embed (`playsinline=1`, muted autoplay, `Referer: https://serc.com/`). The `hqdefault_live.jpg` still sits underneath, refreshes every 60 s, and shows when the embed fails or you tap the photo button.
- **Tide** at North Point, Pier 41 (NOAA 9414305): a cosine curve between highs and lows, 12 h back to 36 h ahead, with a now line.
- **Current** southwest of Alcatraz Island (NOAA SFB1204, 2 ft deep, 1.1 km from the cove): drawn vertically like the photo frame's sidebar: time runs top to bottom, ebb extends left in green and flood right in blue, with peak speeds and slack times.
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

`ExportOptions.plist` uses `method = app-store-connect` and `destination = upload`, so the export step uploads the build. App Store Connect numbers the builds (`manageAppVersionAndBuildNumber`), so the build number in `project.yml` and `Info.plist` isn't used. After each upload, tag the commit with the number App Store Connect gave it, so you can find the code for any build:

```sh
git tag -a build-21 <commit> -m "TestFlight build 21" && git push origin build-21
```

Upload with the Mac awake and unlocked. Xcode keeps its App Store Connect sign-in in the login keychain, and while the keychain is locked the upload fails with "missing Xcode-Token". Keep `.p8` keys out of the repo (`.gitignore` blocks `*.p8` and `AuthKey_*`).

## Data sources

The app reads all its data from the API (see `../api`): `v1/latest.json` for the Live, Current, Water and Weather tabs, and `v1/bay.json` for the Bay map. Every build uses the published API at `APIBaseURL` in `project.yml`. The API fetches each third-party feed, saves the raw response, parses it and serves the result, so every feed works the same way. To add a feed, add it to the API, then read the new field in `ParsedFeeds(api:)`.

To run the app against the local Rails app, launch with `-apiBaseURL`:

```sh
cd api && bin/data && bin/rails server
# then launch with: -apiBaseURL http://localhost:3000
```
