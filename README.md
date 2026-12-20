# Momentum (macOS)

The Mac companion for Momentum, the work tracker. SwiftUI, macOS 13+.

This repository holds the macOS app source and the GitHub Actions workflow that
builds it. It is public so the build can run on free macOS runner minutes.

## Build

Push to `main`, or run **build-swift-macos** from the Actions tab. Each run
builds a universal (arm64 + x86_64) app, ad-hoc signs it, and publishes
`Momentum-native.dmg` as a release asset under the tag `build-<run number>`.

Locally:

    cd swift && swift build -c release

## Signing

The app is ad-hoc signed (`codesign --sign -`), not signed with an Apple
Developer certificate. The first launch needs right-click > Open > Open, or
`xattr -dr com.apple.quarantine /Applications/Momentum.app`. See
`HOW-TO-OPEN.txt`.

Because there is no stable signing identity in this repository, macOS treats
each build as a new app: Screen Recording and Notification permissions have to
be granted again after an update.

## What the app does

- Signs in to the same account as the web app.
- Shows the running session and starts and finishes work.
- While a session runs, takes a screenshot every 30 minutes into a folder in
  the Mac's temporary directory. Nothing is uploaded; earlier days are deleted.
- Focus alerts when the frontmost app is off-task.
- Block reminders through Notification Centre, with an optional 5-minute
  warning.
