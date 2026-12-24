# Photo frame

`photo-frame/` is a minimal Android app (package `home.portal.frame`). It runs a full-screen, shuffled slideshow of photos and videos, and keeps the screen on. Photos stay up for 30 s with crossfades between items. Videos play muted to the end, or for at most 60 s, then the slideshow moves on. Everything is stored in `/sdcard/Android/data/home.portal.frame/files/photos`, and the app rescans that folder each cycle.

AirDrop can't send to the Portal: it has no Google Play Services, so Quick Share's AirDrop support isn't available. Photos come from a phone instead, through the QR code.

## Launching
Open it from the Portal's Home → Apps tab ("Photo Frame"). The QR panel has a Quit button that closes the app and stops the upload server. The Portal launcher only lists sideloaded apps that have a PNG icon in `mipmap-xxxhdpi` (adaptive icons aren't supported) and both the LAUNCHER and DEFAULT categories.

## Framing
Landscape photos and videos zoom in to fill the screen, but never lose more than 20% of the image (`MAX_CROP` in `FrameActivity.java`). Portrait ones are never cropped; they show in full with black bars on the sides. Portrait photos are shown two at a time, side by side, separated by a 16 px gap. Each zooms to fill its half, cropping at most 20% like landscapes; the left one is flush with the left edge, the right one with the right edge. A leftover single portrait shows alone. Portrait videos are never paired. Back/forward steps through a pair as one slide.

## Touch controls
The screen is split into thirds: tapping the left third goes back (through up to 100 photos already shown), the middle third shows or hides the QR code, and the right third advances. Any navigation restarts the 30 s timer. Transitions are a 1 s crossfade: the old photo fades out as the new one fades in.

## Adding photos and videos from a phone (QR code)
The app runs a web server on port 8080. Tap the middle of the frame to show a QR code for 30 s. The code also stays up while the frame has no photos. Scanning it opens an upload page in Safari (`assets/upload.html`). There you can add photos, which the browser resizes to JPEG ≤1920 px, and videos, which are uploaded unchanged with a progress bar and a 1 GB limit. You can also delete items there. A new upload is shown right away. Video files are served with HTTP Range support, which Safari needs to show video thumbnails. The URL carries a random token, kept in the app's prefs, and any request without it gets a 403. Uploads are saved as `phone-*.jpg`, or as `.mov`/`.mp4` based on the upload's Content-Type.

## Removing photos and videos
- Use the × on the upload page.
- Or via adb: `adb shell rm /sdcard/Android/data/home.portal.frame/files/photos/<name>.jpg`

## Build / install the app
```
export JAVA_HOME=/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home
export ANDROID_HOME=/opt/homebrew/share/android-commandlinetools
cd photo-frame && ./gradlew assembleDebug
adb install -r app/build/outputs/apk/debug/app-debug.apk
adb shell am start -n home.portal.frame/.FrameActivity
```

## Undo
- App: `adb uninstall home.portal.frame`. This also deletes its photos.
- Toolchain: `brew uninstall openjdk@17 && brew uninstall --cask android-commandlinetools android-platform-tools`

## History
- An earlier Mac folder sync (a launchd agent that ran `adb push` from `~/PortalFrame`) was replaced by the QR upload. It was fully removed: the agent, its script, cache, and log.

## Video notes
- Tested on the device: an HEVC `.mov` like the iPhone default, and the same clip with 90° rotation metadata (how iPhone portrait videos are stored). The rotated one plays upright. H.264 `.mp4` has not been tested yet.
- Videos use a TextureView, unlike a SurfaceView, so they can crossfade with photos.

## Self-update (no adb needed)
- `bin/update-frame <portal-ip>` builds the APK and POSTs it to `/api/update`. Photo Frame must be in the foreground. The Portal then shows Android's "install an update" dialog, which someone has to confirm on the device.
- This needs the "install unknown apps" app-op, granted once over adb: `adb shell appops set home.portal.frame REQUEST_INSTALL_PACKAGES allow` (undo: `... default`).
- The script reads the token over adb when a device is connected; otherwise set `PORTAL_FRAME_TOKEN` to the `t=` value from the QR URL.
- Silent install (device owner) isn't possible.

## adb after reboots
- USB debugging comes back on its own after a power cycle, but only over USB. After plugging in, the adb interface takes about 30 s to appear (it starts as a vendor 255/255 interface and switches to 255/66). Wi-Fi adb (`adb tcpip 5555`) has to be re-enabled after every reboot.

## Info bar data sources
- Tides: NOAA CO-OPS station 9414305 (North Point, Pier 41), about 200 m from Pier 35 and the closest tide station to Aquatic Park. It's a subordinate station that only publishes highs and lows, so the curve is cosine-interpolated between them. 9414290 (Golden Gate) has full 6-min data but is about 3.8 km away.
- Currents: NOAA CO-OPS SFB1205 "North Point, Pier 35", bin 15 (12 ft, the default and shallowest), 30-min and max/slack. There is no NOAA current station at Aquatic Park itself. The nearest are Alcatraz SW (SFB1204, about 1.1 km) and Pier 35 (about 1.5 km); Pier 35 was chosen. Shown in the left sidebar.
- Weather: NWS gridpoint MTR/85,107 (raw temperature and probabilityOfPrecipitation series, plus the hourly forecast for conditions). Past temperatures come from station SFOC1 (SF Downtown) observations, because the forecast series starts partway through the day.
- City lab results: official DataSF dataset `v3fv-x3ux` (Beach Water Quality Monitoring, https://data.sf.gov/resource/v3fv-x3ux.json), `source=BAY#211_SL`, `analyte=ENTERO`. The value can be a string like `<10`. Aquatic Park is sampled weekly, usually on Mondays.
- Posting status and Surfrider samples: https://bwtf-sf.vercel.app, an unofficial Surfrider SF dashboard with an **undocumented** API. `/api/today/replay` gives SFPUC map status per station per day (Aquatic Park = `BAY#211_SL`). `/api/today/surfrider` gives the latest Blue Water Task Force enterococcus sample (`limit` 104, `caution` 36). `/api/sample-dates?station=BAY%23211_SL` → `latest` date, and `/api/sample-day?station=…&date=…` → the city's lab results for that day (`cells.ENTERO`, `over`). It could change or disappear; the bar then shows "No data: water".
- Water temperature: NOAA `water_temperature`, trying stations closest first. 9414290 (Golden Gate / Fort Point, NDBC FTPC1) is closest but has reported nothing since at least 2026-10-01. Fallback is 9414750 (Alameda), the nearest working sensor, which runs warmer than the Golden Gate. The station name shows next to the reading. Other options checked: Richmond 9414863 (working); SF Bar buoy NDBC 46237 (offshore, working).

- Webcam: SERC rooftop cam, YouTube live `SRke6xyWHwU` (from https://serc.com/webcam → serc-live-webcam.ps-07f.workers.dev/embed). See gotchas for how it's made to play.
