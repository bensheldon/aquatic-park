# Aquatic Park

Aquatic Park displays the open-water swimming conditions for Aquatic Park, San Francisco.

Aquatic Park pulls data from NOAA predictions and models, municipal, and nonprofit data feeds to display the most important information for open water swimming:

* Tidal currents, ebb, flood, and slack times for Aquatic Park, SF and the entire bay.
* Water temperature and bacteria levels
* Weather, wind and precipitation forecasts
* Live webcam from the South End Rowing Club.

| Folder | What |
| --- | --- |
| [`ios/`](ios/) | Native SwiftUI iPhone app, with an Apple Watch app and complications ([join the TestFlight beta](https://testflight.apple.com/join/CS7Xuk3d)) |
| [`meta-portal/`](meta-portal/) | Android photo frame for a Meta Portal, with the tide, current, weather, water quality and webcam around the photos |
| [`api/`](api/) | Rails + Parklife static JSON API on GitHub Pages; hourly data in the `data` branch |

The data feeds are all public (NOAA CO-OPS, National Weather Service, SFPUC via DataSF, Surfrider SF, SERC's YouTube stream). The iOS README lists them.

## License

The code is [MIT licensed](LICENSE). The MIT license doesn't cover the "Aquatic Park" app name, the app icon (`ios/AquaticPark/Resources/Assets.xcassets/AppIcon.appiconset/`) or other artwork, which are © Ben Sheldon, all rights reserved. If you publish your own build, give it a different name and icon. The data comes from its providers under their own terms.
