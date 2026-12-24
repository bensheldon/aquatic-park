# Using the Photo Frame

## On the Portal
| Tap | Does |
|---|---|
| Left third of the photo (or the sidebar) | Previous slide (remembers up to 100) |
| Middle third | Show or hide the QR code and the **Quit** button (upper-left of the photo) |
| Right third of the photo | Next slide |

- The controls start hidden. They hide again on their own after 30 s, and stay visible while the frame is empty.
- Photos show for 30 s. Videos play muted to the end, capped at 60 s. Every change is a 1 s crossfade.
- Landscape photos and videos zoom to fill the screen, cropping at most 20%. Portrait ones are never cropped. Portrait photos show two side by side.
- Launch it from **Home → Apps → Photo Frame**. **Quit** closes it and stops the upload server.

## Layout
Photos keep the display's 16:10 shape, just smaller, in the top-right. The left column, full height, has the **webcam** on top and the **current chart** below it. The **info bar** runs along the bottom, right of that column.

### Current sidebar (southwest of Alcatraz)
Time runs top to bottom, from 12 h ago to 36 h ahead. The white line is now. The center line is slack: **ebb** extends left in green, **flood** extends right in blue. The vertical grid lines mark every knot. Each peak is labeled outside the curve with its speed (kt) and time, and each slack time sits in a small pill on the center line. The header shows the current right now, the next slack, and the next peak.

### Info bar
From left to right:
- **Tide (Pier 41):** the same 48 h window as a curve, with high and low times only, no heights.
- **Water quality:** the header shows the water temperature now ("WATER QUALITY 58°"), marked "Forecast" because it comes from NOAA's model of the bay at Pier 41, not from a sensor. Below it, water quality at Aquatic Park: two entries, each a status dot, the source and its bacteria count ("/100mL" = enterococcus bacteria per 100 mL, lab unit MPN/100mL), and how long ago it was sampled. **SFPUC** (SF Public Utilities Commission) is the city's weekly lab sample; its dot is green unless the beach is posted (amber, "Posted"), there's a sewage discharge (red), or the sample is over 104 (red). **Surfrider** is the volunteer Blue Water Task Force sample (red = over 104, amber = over 36).
- **Weather:** same 48 h window. Red line is temperature, blue bars are chance of rain. The header shows the air temperature ("AIR 60°") and conditions right now.

- **Webcam (top-left, "SERC WEBCAM"):** tap it to show it over the whole photo area, tap again to shrink it back. Live, muted video from the South End Rowing Club rooftop camera at Aquatic Park (Hyde St Pier, Alcatraz behind). A still frame shows underneath while the video loads.

Tide and weather are the same width. Data refreshes hourly; the charts redraw every minute. If something is missing or out of date, the bottom-right corner says so ([what it means](data-feeds.md#the-aquatic-park-api)).

## From a phone
1. Tap the middle of the frame and scan the QR code with the phone's camera.
2. Safari opens the upload page. Tap **Add photos & videos** and pick items.
   - Photos are converted in the browser to JPEG of at most 1920 px. That covers HEIC and fixes rotation.
   - Videos upload unchanged, up to 1 GB, with a progress bar.
3. A new upload shows on the frame right away.
4. Thumbnails show the whole photo or video, letterboxed rather than cropped, so you can see its shape. To remove something, tap **×** on its thumbnail.

The phone has to be on the same Wi-Fi as the Portal. The QR URL contains a secret token, and requests without it are rejected. Bookmark the page to skip scanning next time.

## Removing files with adb
```sh
adb shell ls /sdcard/Android/data/home.portal.frame/files/photos
adb shell rm /sdcard/Android/data/home.portal.frame/files/photos/<name>
```
