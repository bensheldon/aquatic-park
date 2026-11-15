# Photo frame

## Adding photos from a phone (QR code)
The app runs a web server on port 8080. Tap the frame to show a QR code for 60 s. The code also stays up while the frame has no photos. Scanning it opens an upload page in Safari, where you can add photos (resized to JPEG ≤1920 px in the browser) or delete them. A new upload is shown right away. The URL carries a random token, kept in the app's prefs, and any request without it gets a 403. Phone uploads are saved as `phone-*.jpg`; the Mac sync leaves them alone.

AirDrop can't send to the Portal: it has no Google Play Services, so Quick Share's AirDrop support isn't available. Photos go through the Mac instead:

AirDrop → Mac (`~/PortalFrame`) → `portal-frame-sync` (launchd, adb over Wi-Fi) → Portal app `home.portal.frame`

## Pieces
- `photo-frame/`: a minimal Android app with no dependencies. It runs a full-screen, shuffled slideshow with a 30 s interval and crossfades, and keeps the screen on. It reads `/sdcard/Android/data/home.portal.frame/files/photos` and rescans the folder each cycle. No storage permission is needed.
- `bin/portal-frame-sync`: converts each photo (HEIC included) to JPEG at most 1920 px with `sips`, pushes new files, and deletes remote files whose local copy is gone. The cache lives in `~/Library/Caches/portal-frame`.
- `bin/install-portal-frame-agent <portal-ip>`: copies the sync script to `~/.local/bin` and installs the launchd agent `home.portal.frame.sync`. The agent runs whenever `~/PortalFrame` changes, and every 5 minutes. Log: `~/Library/Logs/portal-frame-sync.log`.

## Build / install the app
```
export JAVA_HOME=/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home
export ANDROID_HOME=/opt/homebrew/share/android-commandlinetools
cd photo-frame && ./gradlew assembleDebug
adb install -r app/build/outputs/apk/debug/app-debug.apk
adb shell am start -n home.portal.frame/.FrameActivity
```

## Removing photos
- Normal way: delete the photo from `~/PortalFrame`, and the next sync removes it from the Portal.
- Directly on the Portal: `adb shell rm /sdcard/Android/data/home.portal.frame/files/photos/<name>.jpg`. Remote filenames are hashes. If the source photo is still in `~/PortalFrame`, the next sync pushes it back.

## Undo
- App: `adb uninstall home.portal.frame`. This also deletes its photos.
- Agent: `launchctl bootout gui/$(id -u)/home.portal.frame.sync && rm ~/Library/LaunchAgents/home.portal.frame.sync.plist ~/.local/bin/portal-frame-sync`
- Toolchain: `brew uninstall openjdk@17 && brew uninstall --cask android-commandlinetools android-platform-tools`
