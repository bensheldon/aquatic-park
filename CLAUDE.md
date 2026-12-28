# Working on Aquatic Park

Organize each app the way a conventional app of its kind is organized, so that anyone who knows the platform finds things where they expect. Put a file where such an app would have it, before you follow what's already here.

- `ios/` is a SwiftUI app: a folder for each tab, one main type per file, named after the type. Code that more than one target uses goes in `Shared/`.
- `api/` is a Rails app that Parklife saves as a static website and JSON.
- `meta-portal/` is an Android app. Read `meta-portal/CLAUDE.md` first.

Use the platform's own tools and patterns. Don't add layers, packages or scripts that an app this size doesn't need.

How the app behaves is written in its code and tests, not in a separate document. The exception is Schedules, described in `ios/README.md`: keep that section true. Name each test after the behavior it checks. If the reason for something isn't obvious, say why in a comment beside it. Fix a bug by first writing a test that fails. Ask before you change behavior that a test checks.

## Check your work

- Commit and push, then run `bin/ci` from the root. It runs every check and signs off the commit on GitHub. GitHub Actions only tests `api/`.
- All workspaces on this Mac share the "iPhone 18 Pro" simulator, and `bin/ci` doesn't wait for its turn. Before you run it, check that no other tests are running: `pgrep -fl "xcodebuild test"`.
- If you change how anything looks, run `bin/ui-board`, then `bin/ui-board --sheet changed`. Look at every picture, commit `ios/UIBoard/pictures`, and show the sheets in your report. Add new views to the board. See "UI board" in `ios/README.md`.

## Publish

- **Website and API:** they publish when `main` is pushed.
- **TestFlight:** run `bin/testflight` from the root. It finds the team ID and build number itself. If signing fails, ask the user to unlock the Mac.

## Rules

- Never commit the Apple team ID.
- In the API's `v1`, you can add fields, but don't rename, remove or retype them: installed apps read them.
- Write app text in sentence case, and comments and docs in plain language.
