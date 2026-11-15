# portal-home

Hacking my own Meta Portal (Android 10 smart display) into a photo frame.

**Photo Frame**: a full-screen slideshow app for the Portal. Add photos and videos from a phone by scanning a QR code on the frame. No cloud, and no Mac needed day to day.

## Docs
- [Setup from scratch](docs/setup.md): toolchain, adb over USB then Wi-Fi, install
- [Using the frame](docs/using.md): tap zones, uploading from a phone, removing photos
- [Development](docs/development.md): code layout, build loop, self-update without adb, HTTP API, Portal constraints
- [Gotchas](docs/gotchas.md): adb quirks after reboots, networking, AirDrop

## Notes (device findings)
- [Photo frame](notes/photo-frame.md): design decisions and history

## Quick reference
```sh
# after a Portal reboot: plug in USB, wait ~30 s, then
adb -d tcpip 5555 && adb connect <portal-ip>:5555
# build + install
cd photo-frame && ./gradlew assembleDebug && adb install -r app/build/outputs/apk/debug/app-debug.apk
# update over Wi-Fi without adb (app open on Portal, tap Install there)
PORTAL_FRAME_TOKEN=<token> bin/update-frame <portal-ip>
```
