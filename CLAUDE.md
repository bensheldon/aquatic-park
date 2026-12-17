# Working on Aquatic Park

The repo has two parts. `ios/` is the SwiftUI iPhone app. `api/` is a Rails and Parklife app that publishes static JSON to GitHub Pages. See README.md.

## Before you change how the app behaves

Read `ios/BEHAVIOR.md`. It lists the rules for scrubbing, Back to now, the Bay map and data loading, with the test that checks each one. Don't break a rule without asking.

## When you fix a bug

1. Write a test that fails because of the bug. Prefer a unit test in `ios/AquaticParkTests`. Use a UI test in `ios/AquaticParkUITests` only when the bug shows up only in the running app.
2. Fix the bug and check that the test passes.
3. Add or update the rule in `ios/BEHAVIOR.md`, naming the test.

Put logic where a unit test can reach it. For example, the time rules are in `Scrub`, which takes a clock, so tests don't depend on the real time.

## Before you commit

Run both test suites:

```sh
cd api && bin/rspec
cd ios && xcodegen generate && xcodebuild test -project AquaticPark.xcodeproj -scheme AquaticPark -destination 'platform=iOS Simulator,name=iPhone 18 Pro'
```

The UI tests use the `-clockRate 60` launch argument, which makes a minute of app time pass every second.

## Changes go through pull requests

Work on a branch and open a pull request against `main`. CI must pass before merging. If a test fails only sometimes, fix the test or the bug. Don't add retries.

## The API contract

`api/docs/api/v1.openapi.yaml` describes the JSON that the app reads. The request specs check responses against it. Within v1, you can add fields but can't rename, remove or retype them.

## Rules

- The app gets Bay map data only from the API. Never fetch NOAA stations from the app.
- Don't commit the Apple team ID. Pass `DEVELOPMENT_TEAM` on the command line.
- Write comments and docs in plain language. Use the words defined in `ios/BEHAVIOR.md`.
- App text is in sentence case, never all capitals. Text uses two colors: `Palette.primary` for values and titles, `Palette.secondary` for labels, axis ticks and anything waiting or out of date. Data colors (ebb, flood, tide, temperature and so on) are the exception.
