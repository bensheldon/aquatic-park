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

## Info bar (bottom of the screen)
Always visible. From left to right:
- **Tide & current (Pier 35):** past 12 h and next 36 h. The blue curve is the tide (shape only, with high and low times). The amber line is the current at Pier 35: above the middle line is flood, below is ebb, with peak speeds in knots. The header shows the current right now, plus the next max and slack. The white line marks now.
- **Water quality at Aquatic Park:** two rows, each showing the latest enterococcus result and how long ago it was sampled. **City** is the SFPUC weekly lab sample; its dot is green unless the beach is posted, there's a discharge, or the sample is over the limit. If the beach is posted, the row starts with "Posted". **Surfrider** is the volunteer Blue Water Task Force sample (red = over 104, amber = over 36).
- **Weather (Aquatic Park):** same 48 h window. Red line is temperature, blue bars are chance of rain. The header shows the temperature and conditions right now.

Data refreshes every 15 minutes.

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
