# Working on Aquatic Park

The repo has three parts. `ios/` is the SwiftUI iPhone app. `meta-portal/` is an Android app, a photo frame for a Meta Portal; read `meta-portal/CLAUDE.md` before you change it. `api/` is a Rails and Parklife app that publishes static JSON to GitHub Pages. See README.md.

## Before you change how the app behaves

Read `ios/BEHAVIOR.md`. It lists the rules for scrubbing, Back to now, the Bay map and data loading, with the test that checks each one. Don't break a rule without asking.

## When you fix a bug

1. Write a test that fails because of the bug. Prefer a unit test in `ios/AquaticParkTests`. Use a UI test in `ios/AquaticParkUITests` only when the bug shows up only in the running app.
2. Fix the bug and check that the test passes.
3. Add or update the rule in `ios/BEHAVIOR.md`, naming the test.

Put logic where a unit test can reach it. For example, the time rules are in `Scrub`, which takes a clock, so tests don't depend on the real time.

## Before you push

Run local CI from the root of the repo:

```sh
bin/ci
```

It runs the API specs, builds the site from the test data, and runs the iOS unit and UI tests on this Mac's simulator (see `bin/ci`). When everything passes, it signs off the commit on GitHub with `gh signoff`, so the pull request shows a green "signoff" status. Commit and push first: `gh signoff` won't sign off uncommitted or unpushed changes. GitHub Actions only runs the API specs.

The UI tests use the `-clockRate 60` launch argument, which makes a minute of app time pass every second.

## Publishing

- **Website and API:** push to main. GitHub Actions publishes the site.
- **App to TestFlight:** run `bin/testflight` from the root of the repo. It uploads to TestFlight, then tags the commit `build-N` with the number App Store Connect gave it. Don't ask the user for the build number or team ID; the script finds both. It signs in to App Store Connect with an API key set up in `~/.appstoreconnect/` (see `ios/README.md`); if the key is missing, it says so and stops. If signing fails, the Mac may be locked: ask the user to unlock it and run it again.

## The API contract

`api/docs/api/v1.openapi.yaml` describes the JSON that the app reads. The request specs check responses against it. Within v1, you can add fields but can't rename, remove or retype them.

## Rules

- The app gets Bay map data only from the API. Never fetch NOAA stations from the app.
- Don't commit the Apple team ID. Pass `DEVELOPMENT_TEAM` on the command line.
- Write comments and docs in plain language. Use the words defined in `ios/BEHAVIOR.md`.
- App text is in sentence case, never all capitals. Text uses two colors: `Palette.primary` for values and titles, `Palette.secondary` for labels, axis ticks and anything waiting or out of date. Data colors (ebb, flood, tide, temperature and so on) are the exception.
