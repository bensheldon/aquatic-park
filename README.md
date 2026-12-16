# Aquatic Park

Swim conditions for Aquatic Park in San Francisco: the current southwest of Alcatraz, the tide at Pier 41, water temperature and quality, the weather, and the South End Rowing Club webcam.

| Folder | What |
| --- | --- |
| [`ios/`](ios/) | Native SwiftUI iPhone app ([join the TestFlight beta](https://testflight.apple.com/join/CS7Xuk3d)) |
| [`api/`](api/) | Rails + Parklife static JSON API on GitHub Pages; hourly data in the `data` branch |

The data feeds are all public (NOAA CO-OPS, National Weather Service, SFPUC via DataSF, Surfrider SF, SERC's YouTube stream). The iOS README lists them.

## License

The code is [MIT licensed](LICENSE). The MIT license doesn't cover the "Aquatic Park" app name, the app icon (`ios/AquaticPark/Resources/Assets.xcassets/AppIcon.appiconset/`) or other artwork, which are © Ben Sheldon, all rights reserved. If you publish your own build, give it a different name and icon. The data comes from its providers under their own terms.
