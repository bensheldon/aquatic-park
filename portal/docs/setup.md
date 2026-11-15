# Setup from scratch

How to get from a stock Portal and a fresh Mac to the Photo Frame running. Each step lists how to undo it.

## 1. Mac toolchain
```sh
brew install --cask android-platform-tools      # adb
brew install openjdk@17                          # the Android build needs JDK 17 (newer JDKs are too new)
brew install --cask android-commandlinetools     # sdkmanager
export JAVA_HOME=/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home
export ANDROID_HOME=/opt/homebrew/share/android-commandlinetools
yes | sdkmanager --licenses
sdkmanager "platforms;android-36" "build-tools;36.0.0" "platform-tools"
```
Your shell profile may set `ANDROID_HOME` to `~/Library/Android/sdk`, a folder that doesn't exist. Export the Homebrew path as above. `bin/update-frame` already falls back to it.

Undo: `brew uninstall openjdk@17 && brew uninstall --cask android-commandlinetools android-platform-tools`

## 2. Connect adb over USB
1. Plug the Portal into the Mac with a USB-C data cable.
2. **Wait about 30 s.** The Portal first shows up as a vendor USB device with no adb. The adb interface appears after that (see [gotchas](gotchas.md#adb)).
3. Run `adb devices -l`. It should list `model:Portal device:omni`.

USB debugging survives reboots, so there's nothing to turn on again on the device.

## 3. Switch adb to Wi-Fi (so you can unplug)
```sh
IP=$(adb -d shell ip -4 addr show wlan0 | awk '/inet /{sub(/\/.*/,"",$2);print $2}')
adb -d tcpip 5555
adb connect $IP:5555
```
This lasts **until the next reboot or power loss**. After that, repeat steps 2–3.
Undo: `adb usb`.

## 4. Build and install Photo Frame
```sh
cd photo-frame && ./gradlew assembleDebug
adb install -r app/build/outputs/apk/debug/app-debug.apk
adb shell am start -n home.portal.frame/.FrameActivity
```
It appears in the Portal's **Home → Apps** tab as "Photo Frame".
Undo: `adb uninstall home.portal.frame`. This also deletes the uploaded photos.

## 5. Allow self-updates (once)
```sh
adb shell appops set home.portal.frame REQUEST_INSTALL_PACKAGES allow
```
Future updates can then go over Wi-Fi without adb (see [development](development.md#updating-without-adb)).
Undo: `adb shell appops set home.portal.frame REQUEST_INSTALL_PACKAGES default`

## 6. Add photos
Tap the middle of the frame, scan the QR code with a phone, and upload. See [using the frame](using.md).
