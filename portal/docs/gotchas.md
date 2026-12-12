# Gotchas

## adb
- **`adb devices` is empty right after plugging in.** Wait about 30 s. The Portal first shows only a vendor interface (USB class 255/255/0). The adb interface (255/66/1) appears afterwards. Check with:
  `ioreg -r -c IOUSBHostInterface -l | grep -E '"USB Product Name"|bInterface(Class|SubClass|Protocol)"' | grep -A3 '"Portal"'`
- **Wi-Fi adb stops working after the Portal is unplugged or reboots.** That's expected: `adb tcpip` doesn't persist. Plug in USB and redo the [Wi-Fi steps](setup.md#3-switch-adb-to-wi-fi-so-you-can-unplug), or use [self-update](development.md#updating-without-adb).
- **USB connections drop now and then** (the transport ID changes), especially through a hub. `adb kill-server && adb start-server` fixes it.
- **"more than one device"** when both USB and Wi-Fi are connected: pass `-d` (USB) or `-s <ip>:5555`.

## Network
- The upload page and QR code use whatever IP the Portal has right now. A router reservation only takes effect when the Portal renews its address, and has to be in the same range the Portal is already on.

## App behaviour
- After `am force-stop`, the Portal home screen sometimes comes back to the front. Launch the app again.
- `adb shell input tap` while the app is in the background reaches the Portal launcher instead.
- Self-update only shows the install dialog while Photo Frame is in the foreground. Android 10 blocks background activity starts.

## AirDrop
AirDrop or Quick Share to the Portal isn't possible: it needs Google Play Services, which the Portal doesn't have. That's why the QR upload page exists.

## HTTPS on Android 10
- data.sf.gov chains to **GlobalSign Root R46**, which Android 10 doesn't trust, so requests fail with "Trust anchor for certification path not found". The app bundles that root (`res/raw/globalsign_root_r46.pem`, copied from the macOS system keychain) and trusts it only for data.sf.gov via `res/xml/network_security_config.xml`. Any new data source with a recent root CA may need the same treatment. Check the chain with `openssl s_client -connect host:443 -showcerts`.

## macOS Local Network permission
- On recent macOS, apps need **Local Network** permission to reach devices on your LAN. Without it, `adb connect <ip>:5555` (and any Homebrew tool) fails with **"No route to host"**, even though Apple's own `/usr/bin/nc -z <ip> 5555` succeeds and the Portal's port is open.
- Fix: System Settings → Privacy & Security → **Local Network** → turn on the app that runs adb (Terminal, Conductor, etc.). Then `adb kill-server` and run `bin/portal-wifi-adb` again.
- Quick check: `/usr/bin/nc -z -G 3 <ip> 5555` works but `adb connect` says "No route to host" → it's this permission.

## Webcam video
- The SERC webcam is a YouTube live stream. Embedding it in the Portal's WebView with the default user agent fails: YouTube redirects to m.youtube.com, which refuses to be framed. Loading `youtube.com/embed/<id>` top-level with a **desktop Chrome user agent** and `Referer: https://serc.com/` plays fine.
- The Portal's WebView decodes the video (its `currentTime` advances) but **never puts new frames on screen**: you see the first frame, or black. Workaround: every second, JS draws the `<video>` into a canvas and returns a JPEG data URL, which the app shows in an ImageView above the WebView. The video is an MSE `blob:` URL from the page's own origin, so the canvas isn't tainted. Rates: 1 fps small, 15 fps big, at 640 px (about 83% + 53% of one CPU core while big). At 960 px the WebView's JS thread stalled.
- SERC sometimes starts a new YouTube stream, and the old ID then says "This live stream recording is not available" (`watchdog t=0.0` in `adb logcat -s Webcam`, reloading every 3 min). The app reads the current ID from SERC's embed page (`serc-live-webcam.ps-07f.workers.dev/embed`) before each load.
- The watchdog schedules its next check before calling into JS, so a hung WebView JS thread still gets reloaded. Grabs that are still in flight are skipped (frames dropped, not queued).
- Don't tear down the WebView in `onDetachedFromWindow`: tapping to resize the webcam moves it between parents, which detaches it briefly.
- YouTube's live thumbnail (`i.ytimg.com/vi/<id>/hqdefault_live.jpg`) only refreshes every few hours, so it's only a fallback under the video.
- Native playback doesn't work either. The embed's `movie_player.getPlayerResponse().streamingData.hlsManifestUrl` gives a valid HLS manifest, and the manifests load, but the video segments return **403** to MediaPlayer and ExoPlayer, even with YouTube Origin/Referer headers. They need the in-page PO token. Android's MediaPlayer rendered a few frames before failing.
