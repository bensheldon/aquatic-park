# Aquatic Park

A native SwiftUI app with five tabs (Live, Current, Weather and water, Bay, Schedule) (iPhone in portrait, and iPad, iOS 26+) for swimming at Aquatic Park, San Francisco. It does the same job as the Aquatic Park dashboard in the Portal photo-frame app:

- **Live** (the first tab, where the app opens): the South End Rowing Club live stream, played inline in a `WKWebView` YouTube embed (`playsinline=1`, muted autoplay, with the app's own ID as the `Referer`). The `hqdefault_live.jpg` still sits underneath, refreshes every 60 s, and shows when the embed fails or you tap the photo button.
- **Tide** at North Point, Pier 41 (NOAA 9414305): a cosine curve between highs and lows, 12 h back to 36 h ahead, with a now line.
- **Current** southwest of Alcatraz Island (NOAA SFB1204, 2 ft deep, 1.1 km from the cove): drawn vertically like the photo frame's sidebar: time runs top to bottom, ebb extends left in green and flood right in blue, with peak speeds and slack times.
- **Water**: temperature (Fort Point, falling back to Alameda), the city's posting status and weekly enterococcus sample (SFPUC / DataSF), and the latest Surfrider Blue Water Task Force sample.
- **Weather** (NWS gridpoint MTR/85,107): temperature line, wind line with a band up to its gusts, and chance-of-rain bars over the same window, plus an hourly strip with wind and sky.

The feeds are the same ones the Portal photo frame uses ([`meta-portal/docs/data-feeds.md`](../meta-portal/docs/data-feeds.md) describes them). None needs a key. The app fetches everything on launch, every hour while it's open, when it comes back after more than an hour, and on pull-to-refresh. Charts redraw every minute. If a feed fails, the rest still show, and the footer lists what's missing. Requests send a generic `User-Agent` (`AquaticParkSwim/1.0 (iOS)`), which api.weather.gov asks for.

## Schedules

A schedule is a time you plan to swim: once on a date, or every week on the days you pick.

**Schedule tab.** You see each swim in the next 7 days, soonest first, with its forecast. One-time swims further ahead are listed too. Tap a swim to edit its schedule. Swipe to delete the schedule. A swim that has started stays at the top until its Live Activity's time is up.

**Wide windows.** On an iPad or an open iPhone Duo, the editor opens beside or below the list. You can open another swim or tab without saving: a pencil marks each swim with an unsaved edit, and its editor still has the edit when you open it again. The plus button brings back a new schedule that you didn't save. Unsaved edits last until you close the app.

**Lock screen.** You choose when Live Activities appear:

- **Hours before:** 1 to 24 hours before the start. Add as many as you like. The app sets up the next 4 across all your swims, and later ones when you open it. Each shows either the forecast for the start ("Scheduled") or the latest conditions ("Now").
- **At start:** the latest conditions, from the start of the swim.

Each lasts up to 8 hours. An "hours before" one goes away when the next one appears. iOS can't always do that while the app is closed, so the old one may stay until the app next runs.

**Clearing.** Swipe a Live Activity off the lock screen and it stays away. The swim's later ones still appear, and so do other swims'.

**Show on lock screen.** This button appears under a swim only when its Live Activity should be showing now and you cleared it. Tap it to bring the Live Activity back.

**Overlapping swims.** If one swim is still going when the next one's Live Activity appears, you see both. Each has its own button.

**iCloud.** Schedules sync between your devices through iCloud. If you change the same one on two devices, the latest edit wins, and a deletion always wins. The lock screen is separate on each device.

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
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro'
```

## Watch app

The watch app and its complications are embedded in the iPhone app, so TestFlight delivers both. They need watchOS 10. They read the published API themselves, so they work without the iPhone nearby, and keep the last response for when they're offline. App Groups don't sync between devices: the watch uses the same App Group name, but it only shares data between the watch app and its complications.

Building it, `bin/ci` included, needs Xcode's watchOS platform:

```sh
xcodebuild -downloadPlatform watchOS
```

To see the complications in a simulator, build the `AquaticParkWatch` scheme for a watch simulator, then add "Tide and current" to a face such as Modular.

Not built yet: schedules, Live Activities, and sharing the iPhone app's °F/°C choice (the watch follows its own region).

## Layout

| Path | What |
| --- | --- |
| `Shared/` | Code the app and the widgets both compile: the API parser, the saved responses, `Glance` (the conditions at a time) and the current's arrow |
| `Shared/API/Parsers.swift` | Pure parsers for every feed, plus time helpers (all SF time) |
| `AquaticParkWidgets/` | The home screen and lock screen widgets |
| `Shared/Models/TideCurrentWindow.swift`, `WatchMoment.swift` | What the watch's charts and timeline show, with no drawing, so the iPhone's unit tests cover it |
| `AquaticParkWatch/` | The watch app |
| `AquaticParkWatchWidgets/` | The watch's complications |
| `AquaticParkWatchShared/` | Views that the watch app and its complications both draw |
| `AquaticPark/App/` | The app and its tab bar |
| `AquaticPark/Live/`, `Current/`, `Conditions/`, `Bay/`, `Schedule/` | A folder for each tab. `Conditions/` is the water and weather tab |
| `AquaticPark/Models/` | Data that several tabs use. `DashboardStore.swift` loads it from the API |
| `AquaticPark/Components/` | Views and chart drawing that several tabs use. `ScreenLayout.swift` chooses the layout from the window's size, so an iPad's narrow window and a closed iPhone Duo look like an iPhone |
| `AquaticParkTests/` | Unit tests |

## UI board

Pictures of every iPhone, iPad and open iPhone Duo screen, widget, Live Activity, watch page and complication in its main variations, drawn from the app's real views with sample data and a fixed clock. They're in `UIBoard/pictures`, one file for each ID, such as W3. "≈" marks a picture where the board imitates something the system draws, such as a tint.

Redraw them in every change to how the app looks, and commit them with it:

```sh
brew install webp                   # once
bin/ui-board                        # redraw all, and replace only the pictures that look different
bin/ui-board --only W3,L            # redraw only W3 and the lock screen widgets
bin/ui-board --only S8 --try current=slack   # look at S8 in another state, and save nothing
bin/ui-board --sheet changed        # labeled PNGs of what this branch changed, before and after
bin/ui-board --sheet W3,W4          # labeled PNGs of these
```

It makes its own simulators, named "UI board …", the first time. It lists what it changed, added and removed: look at those pictures before you commit them. It also says how much of each picture changed, because a very small change is hard to see on a sheet. `bin/ci` fails when the pictures don't match the views.

- **To look at a state that isn't on the board:** use `--only` with one ID, and `--try` for each change. It puts the saved picture and the new one side by side in `.context/ui-board/try.png`, and changes nothing in `UIBoard/pictures`. You can change `current`, `water`, `beach`, `air`, `advisory`, `wind`, `data`, `scrub` (hours), and the sample schedule's `name` and `days` (1 is Sunday).
- **To add a view or variation:** add a line to `Picture.all` in `UIBoard/Shared/Pictures.swift` with the next unused number for its letter, then run `bin/ui-board --only` with its ID. A new kind of view also needs a case in `UIBoard/iPhone/BoardApp.swift` or `UIBoard/Watch/BoardApp.swift`. Sample data is in `UIBoard/Shared/Sample.swift`; keep it made up, since the pictures are public.
- **To remove one:** delete its line and run `bin/ui-board`. Never reuse its ID.
- **If two branches change the same picture,** Git reports a conflict in it. Merge main, take either version, and run `bin/ui-board` again: the redrawn pictures are right for the merged code.
- **The open iPhone Duo** is a window of its size (`devicectl device appResize`), because no command opens a simulated Duo. The board gives it a fold (`UIBoard/iPhone/BoardFold.swift`).
- **After an Xcode update,** many pictures can change slightly. Redraw them in a change of their own.
- **The website** shows the pictures on main at `/ui/`, with those from the latest change under "Changed". It updates when a change to them is merged; there's nothing to publish by hand.

The board is its own Xcode project, `UIBoard/project.yml`, so none of it ships with the app.

## Check on a real phone

Tests and the UI board can't check these. Try them after you change scrolling, tabs, widgets or Live Activities:

- Flick a chart and the Bay dial: they slow down on their own, without stopping short.
- On an open iPhone Duo, no text or button is on the fold, and closing and opening it keeps the tab and the selected time.
- On an iPad, rotate and resize the window during time travel: the time stays, and nothing moves when you tap Back to now.
- Leave the app on one tab for a few minutes, then switch tabs: the Back to now bar doesn't appear.
- Tap the selected tab again: its icon turns while it checks for new data.
- Scroll the Bay map's dial and open a station: the map doesn't jump.
- Look at the widgets, a Live Activity and the Dynamic Island on the phone, and the complications on a tinted watch face.
- Turn the iPhone off: the watch app still loads.

## App Store

[`AppStore/listing.md`](AppStore/listing.md) has the listing and the answers for App Store Connect's questions. The screenshots are in `AppStore/screenshots`, at the sizes Apple asks for. Redraw them all after the app's look changes, look at them, and commit them:

```sh
bin/ui-board --app-store
```

They're the board's drawing code with made-up data. The webcam shows a saved picture from it, and Apple's map has a drawing in its place (`UIBoard/iPhone/StoreArt.swift`). To change which screens are there, edit `Picture.store` in `UIBoard/Shared/Pictures.swift`. `bin/ci` doesn't check them.

Update the privacy policy and `Shared/PrivacyInfo.xcprivacy` when the app starts or stops sending data.

## TestFlight

Commit, push to main, then from the root of the repo:

```sh
bin/testflight
```

It archives the app, uploads it to App Store Connect, and tags the commit `build-N` with the build number App Store Connect gave it, then pushes the tag. App Store Connect numbers the builds (`manageAppVersionAndBuildNumber` in `ExportOptions.plist`), so the number in `project.yml` isn't used and there are no "Build N" commits. To find the code for a build, look up its tag: `git show build-23`.

- **Signing:** automatic. The team ID comes from the Apple Distribution certificate in the keychain (or `DEVELOPMENT_TEAM`), so it stays out of git.
- **Uploading:** the script signs in to App Store Connect with an API key, not Xcode's account. Set it up once:
  1. In App Store Connect, go to Users and Access → Integrations → App Store Connect API and create a team key with the App Manager role. Download the `.p8` (you can only download it once).
  2. Move it to `~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8` and run `chmod 600` on it.
  3. Create `~/.appstoreconnect/aquatic-park.env` with `chmod 600`:

     ```sh
     ASC_KEY_ID=<KEY_ID>
     ASC_ISSUER_ID=<the issuer ID shown above the list of keys>
     ```

  Environment variables of the same names win over the file, and `ASC_KEY_PATH` points to a key somewhere else. Never commit the key or the IDs. The script stops early if any of them is missing.
- **Locked Mac:** code signing still uses the Apple Distribution certificate in the login keychain, so signing can still fail while the Mac is locked. Unlock it and run again.
- **Build number:** the script reads it from Xcode's distribution log (`$TMPDIR/AquaticPark_*.xcdistributionlogs`).
- **Testers:** internal testers get each build once App Store Connect finishes processing it, usually 10 to 30 minutes.

## Data sources

The app reads all its data from the API (see `../api`): `v1/latest.json` for the Live, Current, Water and Weather tabs, and `v1/bay.json` for the Bay map. Every build uses the published API at `APIBaseURL` in `project.yml`. The API fetches each third-party feed, saves the raw response, parses it and serves the result, so every feed works the same way. To add a feed, add it to the API, then read the new field in `ParsedFeeds(api:)`.

To run the app against the local Rails app, launch with `-apiBaseURL`:

```sh
cd api && bin/data && bin/rails server
# then launch with: -apiBaseURL http://localhost:3000
```
