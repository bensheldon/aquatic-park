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
Time runs top to bottom, from 12 h ago to 36 h ahead. The white line is now. The center line is slack: **ebb** extends left in green, **flood** extends right in blue. The vertical grid lines mark every knot. Each peak is labeled outside the curve with its speed (kt) and time, with an arrow for its direction, and each slack time sits on the center line.

The header shows the current now, as in the iPhone app: its speed over its kind ("2.3 kt", "building ebb"), blue for flood and green for ebb. It's "building" from slack to the peak, "max" within 5% of the peak's speed, then "dying". Below 0.05 kt it says "Slack". The wavy arrow points right for flood and left for ebb. It tips up while the current builds and down while it dies, and is longer the closer the speed is to the peak's. Under it are the next two events, in the order they come.

### Info bar
From left to right:
- **Tide (Pier 41):** the same 48 h window as a curve, with high and low times only, no heights.
- **Water:** the header shows the water temperature now ("58.6°F"). It has no "Forecast" label, because the frame, like the iPhone app, says that only of times still ahead. Below it:
  - **Water quality:** the latest sample of enterococcus bacteria (MPN per 100 mL), how long ago it was taken and by whom. It's the city's weekly lab sample (**SFPUC**, the SF Public Utilities Commission), or the volunteer **Surfrider** sample when that's newer, or from the same day with a higher result. Green means it passed and the city says the beach is safe, and red means it's over 104. A Surfrider sample over 36 is amber. The amoeba beside it is the iPhone app's water quality icon, in the same color, or gray during a beach warning or when the city's status is unknown and the sample passed.
  - **Air quality:** the US Air Quality Index and its category, in the EPA's color, after a cluster of small dots in that color.
  - **Beach warning:** while the city has one, it comes first, in words: "Unsafe as of today" over "‘No Swimming’ signs posted" in amber or "Sewage discharge" in red, "Closed" in red, or "Beach warning" in amber for a status the app doesn't know. "As of" is the day of the city's status, not how long the beach has been unsafe. Closures by the National Park Service may not appear. "Unsafe" has the amoeba too, in amber or red; the others have a plain dot. The two lines under it get smaller. Nothing says "Good" then, and a sample that passed isn't green. A warning stays until the city changes it.
- **Weather:** the same 48 h window. The red line is the air temperature and the blue line the water's, on one scale. The dashed line is the wind, with its strongest hour still ahead labeled in knots. Blue bars are the chance of rain. The header shows the air temperature, the wind ("12 kt S", where it comes from, and an arrow for where it blows) and the sky now.

- **Webcam (top-left, "SERC webcam"):** tap it to show it over the whole photo area, tap again to shrink it back. Live, muted video from the South End Rowing Club rooftop camera at Aquatic Park (Hyde St Pier, Alcatraz behind). A still frame shows underneath while the video loads.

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
