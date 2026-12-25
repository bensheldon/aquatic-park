# App Store listing

A draft for the first release, version 1.0. Copy each block into App Store Connect. Apple's limits are from its [version](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/) and [app](https://developer.apple.com/help/app-store-connect/reference/app-information/app-information/) information pages, read December 24, 2026.

Never write "measured" about the readings, and never suggest that the app says it's safe to swim.

## Text

**Name** (30 characters)

```text
Aquatic Park
```

**Subtitle** (30 characters)

```text
San Francisco swim conditions
```

**Promotional text** (170 characters; it can change without a new version)

```text
Tides, currents, water temperature, water quality and weather for open-water swimmers at Aquatic Park in San Francisco. On iPhone and Apple Watch.
```

**Description** (4,000 characters)

```text
Aquatic Park brings together the conditions that open-water swimmers look at before getting in at Aquatic Park in San Francisco.

Current and tide
See the predicted speed and direction of the current southwest of Alcatraz, with the times of slack, max ebb and max flood, and the tide at Pier 41. Scroll ahead to plan a swim.

Weather and water
Water temperature, wind, air temperature, rain, clouds and air quality on one chart. The city's latest bacteria sample always shows its age, and a beach warning from the city shows what it's for.

Live
The South End Rowing Club's public YouTube stream, with a short written summary of the conditions now and what changes next.

Bay
A map of predicted currents across San Francisco Bay.

Schedule
Add the times you swim to see the forecast conditions for each one. A Live Activity can show them on your lock screen before you start.

Widgets and Apple Watch
Widgets for the home screen and lock screen, an Apple Watch app that works without your iPhone nearby, and three complications.

No account, no ads and no in-app purchases. The app is open source.

Before you swim
Everything here comes from other organizations: predictions, forecasts, lab results and beach warnings. It can be wrong, late or missing. The app can't tell you whether it's safe to swim, and it isn't for navigation. Look at the water, read the signs at the beach and decide for yourself.

Data comes from NOAA, the National Weather Service, San Francisco's open data, Surfrider San Francisco and Open-Meteo, and the webcam is the South End Rowing Club's. None of them makes or endorses this app.
```

**Keywords** (100 bytes)

```text
open water,swimming,tide,current,ebb,flood,slack,alcatraz,beach,quality,wind,webcam,aqi,forecast,bay
```

**What's New** (App Store Connect asks for it from the second version on)

```text
The first version of Aquatic Park.
```

**Review notes** (4,000 bytes)

```text
Aquatic Park shows swim conditions for one place: Aquatic Park, a cove on San Francisco Bay. It works from anywhere, and all times are San Francisco time. There is no account, sign-in, purchase or permission prompt.

What to look at
- Live: the South End Rowing Club's public YouTube stream, embedded with YouTube's player, and a written summary. The picture is dark at night in San Francisco, and the club's stream is sometimes down. The rest of the app doesn't depend on it.
- Current, Weather and water: scroll a chart to see another time. "Back to now" returns.
- Bay: tap an arrow for that station's prediction.
- Schedule: tap +, choose a time an hour or two ahead and save. To see a Live Activity right away, set the start a little over an hour ahead with a Live Activity 1 hour before, then lock the iPhone.
- Widgets, and the Apple Watch app with three complications. Open the iPhone app once first, so the widgets have data. The watch loads its own.

Safety
The data is for information only, and the app never says that it's safe to swim. The Live tab always shows "Predictions can be wrong or late. Check the beach first." Tap it for the full notice, every source with the time we last fetched it, the credits, the privacy policy and support. When the city has a beach warning, it comes first in the summary and replaces "good" water quality.

Data
The iPhone and watch read JSON files from our website, updated hourly from publicly available data: NOAA, the National Weather Service, San Francisco's open data, Open-Meteo, and the beach data at bwtf-sf.vercel.app. If they can't be reached, the app shows its last saved copy and says "Offline".

Background use
Background App Refresh only keeps scheduled Live Activities and their conditions up to date.
```

## Other fields

| Field | Answer |
| --- | --- |
| Primary category | Weather |
| Secondary category | Sports |
| Privacy policy URL | https://bensheldon.github.io/aquatic-park/privacy |
| Support URL | https://bensheldon.github.io/aquatic-park/support |
| Marketing URL | https://bensheldon.github.io/aquatic-park/ |
| Copyright | 2026 Ben Sheldon |
| Price | Free |
| Sign-in required | No |

## Privacy answers

From Apple's [app privacy details](https://developer.apple.com/app-store/app-privacy-details/). Do you or your partners collect data? **Yes**, one type:

| Data type | Used for | Linked to the user | Used for tracking |
| --- | --- | --- | --- |
| Usage data: product interaction | App functionality | No | No |

- **Why:** the Live tab plays the webcam in YouTube's player (`WebcamView.swift`), so YouTube learns that it's playing. Apple counts data collected through a web view. It's YouTube's privacy-enhanced player, and its cookies aren't kept after the app closes.
- **Nothing else:** the app has no account, analytics, ads or third-party code. It asks for no permissions: no `Info.plist` has a usage description. Schedules and settings stay in the App Group (`Schedule.swift`, `Feed.swift`). Requests for our data carry only a generic User-Agent.
- **IP addresses:** GitHub, which hosts our data, receives them as any web host does. We don't see or use them.
- **Privacy manifest:** `Shared/PrivacyInfo.xcprivacy` says the same, and gives the [reasons](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api) for using `UserDefaults` (CA92.1, 1C8F.1) and file dates (C617.1). The app, the watch app and both widget extensions each include it.

## Age rating

Answer No or None to [every question](https://developer.apple.com/help/app-store-connect/reference/age-ratings-values-and-definitions/). The result is 4+.

| Question | Why it's No |
| --- | --- |
| Unrestricted web access | The only web view plays one video, with no address bar. Other links open in Safari. |
| User-generated content, social media, messaging | None. A schedule's name stays on the device. |
| Advertising | The app has none. |
| Medical information, health or wellness topics | It shows lab results and warnings from the city, with no diagnosis, treatment or health advice. |
| Shared location | It never asks for the location. |
| Everything else | No such content. |

## Encryption

Uses non-exempt encryption: **No**. The app only makes HTTPS requests with `URLSession`, which Apple calls [exempt](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations), and names its saved files with a SHA-256 hash (`ResponseCache.swift`). `ITSAppUsesNonExemptEncryption` is already `false`, so App Store Connect doesn't ask.

## Accessibility

[Accessibility Nutrition Labels](https://developer.apple.com/help/app-store-connect/manage-app-accessibility/overview-of-accessibility-nutrition-labels/) are optional for now. Leave them empty until each feature has been tested for every common task.

## Screenshots

In [`screenshots`](screenshots), in order. `bin/ui-board --app-store` redraws them all, with made-up data. Sizes are from Apple's [specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/).

| Folder | Upload to | Size |
| --- | --- | --- |
| `iphone-medium` | iPhone with Dynamic Island (medium display), required | 1206 × 2622 |
| `iphone-large` | iPhone with Dynamic Island (large display) | 1320 × 2868 |
| `watch` | Apple Watch, required | 396 × 484 |

The webcam's picture and Apple's map have drawings in their place. The bay's shoreline is simplified from the US Census Bureau's county boundaries, which are in the public domain.
