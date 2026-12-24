# Portal

Personal project for exploring and modifying the owner's own Meta Portal (Android-based smart display).

- Record findings in `notes/`.
- Never commit secrets, device serials or account tokens.
- Prefer reversible changes on the device; note how to undo anything you change.

## Orientation
- Paths here and in the docs are relative to `meta-portal/`.
- Start with `README.md` and `docs/` (setup, using, development, gotchas). Keep them current when behaviour changes.
- Build env: `JAVA_HOME=/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home`, `ANDROID_HOME=/opt/homebrew/share/android-commandlinetools` (the shell's default `ANDROID_HOME` is wrong).
- The Portal is API 29: avoid newer APIs. Don't commit the Portal's IP, serial, or upload token.
