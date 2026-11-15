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
