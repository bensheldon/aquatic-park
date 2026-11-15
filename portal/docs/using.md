# Using the Photo Frame

## On the Portal
| Tap | Does |
|---|---|
| Left third | Previous slide (remembers up to 100) |
| Middle third | Show or hide the QR code and the **Quit** button (upper-left) |
| Right third | Next slide |

- The controls start hidden. They hide again on their own after 30 s, and stay visible while the frame is empty.
- Photos show for 30 s. Videos play muted to the end, capped at 60 s. Every change is a 1 s crossfade.
- Landscape photos and videos zoom to fill the screen, cropping at most 20%. Portrait ones are never cropped. Portrait photos show two side by side.
- Launch it from **Home → Apps → Photo Frame**. **Quit** closes it and stops the upload server.

## From a phone
1. Tap the middle of the frame and scan the QR code with the phone's camera.
2. Safari opens the upload page. Tap **Add photos & videos** and pick items.
   - Photos are converted in the browser to JPEG of at most 1920 px. That covers HEIC and fixes rotation.
   - Videos upload unchanged, up to 1 GB, with a progress bar.
3. A new upload shows on the frame right away.
4. To remove something, tap **×** on its thumbnail.

The phone has to be on the same Wi-Fi as the Portal. The QR URL contains a secret token, and requests without it are rejected. Bookmark the page to skip scanning next time.

## Removing files with adb
```sh
adb shell ls /sdcard/Android/data/home.portal.frame/files/photos
adb shell rm /sdcard/Android/data/home.portal.frame/files/photos/<name>
```
