# Development

Paths and commands here are relative to `meta-portal/`.

## Layout
| Path | What |
|---|---|
| `photo-frame/` | The Android app (Java, no AndroidX; one dependency, ZXing for the QR code) |
| `photo-frame/app/src/main/java/home/portal/frame/FrameActivity.java` | Slideshow, tap zones, framing/pairing, video playback, QR, self-update install |
| `photo-frame/app/src/main/java/home/portal/frame/UploadServer.java` | LAN HTTP server on port 8080 (upload/list/delete/update) |
| `photo-frame/app/src/main/java/home/portal/frame/ApiFeed.java` | Fetches the Aquatic Park API and saves the last good response |
| `photo-frame/app/src/main/java/home/portal/frame/Conditions.java` | Reads the API's JSON into what the frame draws |
| `photo-frame/app/src/main/java/home/portal/frame/InfoBar.java`, `CurrentSidebar.java` | Draw the tide, water, weather and current |
| `photo-frame/app/src/main/java/home/portal/frame/Wording.java`, `CurrentCycle.java`, `Palette.java` | The iPhone app's words, current rules and colors, without any drawing, so unit tests can check them. When those change in `ios/`, change them here too. |
| `photo-frame/app/src/main/java/home/portal/frame/WavyArrow.java` | Draws the current's arrow |
| `photo-frame/app/src/main/res/drawable/` | The water and air quality icons. The amoeba is the same art as in `ios/Shared/Symbols.xcassets`; change both together. The air quality icon is our own, because Apple's symbols may only be used on Apple platforms. |
| `photo-frame/app/src/main/java/home/portal/frame/WebcamView.java` | Live webcam video from YouTube |
| `photo-frame/app/src/test/` | Unit tests, with a trimmed API response |
| `photo-frame/app/src/main/assets/upload.html` | The phone upload page |
| `photo-frame/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png` | Launcher icon (the Portal needs a 512 px PNG here) |
| `bin/update-frame` | Build the app and push it over Wi-Fi via self-update |
| `notes/` | Findings about the device |

## Tunables (`FrameActivity.java`)
`INTERVAL_MS` (photo duration), `FADE_MS`, `QR_VISIBLE_MS`, `MAX_VIDEO_MS`, `MAX_CROP` (landscape zoom limit), `PAIR_GAP`.

## Edit, build, install loop (with adb)
```sh
export JAVA_HOME=/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home
export ANDROID_HOME=/opt/homebrew/share/android-commandlinetools
cd photo-frame && ./gradlew -q assembleDebug \
  && adb install -r app/build/outputs/apk/debug/app-debug.apk \
  && adb shell am start -n home.portal.frame/.FrameActivity
adb exec-out screencap -p > ../../.context/screen.png   # look at the screen
adb shell input tap 1100 400                         # simulate taps (screen is 1280x800)
adb logcat -d -t 300 | grep -E 'FATAL|home.portal'   # crashes
```

## Tests
```sh
cd photo-frame && ./gradlew testDebugUnitTest lintDebug   # same JAVA_HOME and ANDROID_HOME as above
```
They run on the Mac, without a Portal or the network.

## Updating without adb
After a reboot, adb over Wi-Fi is off. To skip plugging in:
```sh
PORTAL_FRAME_TOKEN=<t= value from the QR URL> bin/update-frame <portal-ip>
```
Photo Frame must be **open on the Portal**. The Portal then shows Android's "install an update" dialog, and someone has to tap **Install**. Android doesn't allow silent installs for a normal app. The silent option, device owner, isn't available on the Portal. Updates must be signed with the same key: the debug keystore at `~/.android/debug.keystore` on this Mac. Building on another machine means reinstalling over adb first.

## HTTP API (all require `?t=TOKEN`)
| Method | Path | |
|---|---|---|
| GET | `/` | Upload page |
| GET | `/api/list` | JSON array of file names, newest first |
| GET | `/photo/<name>` | File contents (supports `Range`) |
| POST | `/api/upload` | Raw body. `Content-Type: video/*` saves it as a video, anything else as `.jpg` |
| POST | `/api/delete?name=` | Delete a file |
| POST | `/api/update` | Raw APK body, installed via self-update |

The token is in the app's private prefs. It's only readable with adb (`adb shell run-as home.portal.frame cat shared_prefs/frame.xml`) or from the QR code.

## Portal platform constraints
- Android 10 (API 29), `user` build, locked bootloader, no root, **no Google Play Services**. Check that APIs exist on API 29; for example, `InputStream.readAllBytes()` doesn't.
- The launcher only lists sideloaded apps that have a PNG icon in `mipmap-xxxhdpi` (adaptive icons aren't supported) and both the `LAUNCHER` and `DEFAULT` categories.
- The system draws a white overlay over the top ~64 dp of the screen. Keep controls below it.
- Meta's official sample and docs: https://github.com/meta-quest/portal-samples (`AGENTS.md` has the Portal-specific rules).
