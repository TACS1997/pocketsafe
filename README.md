# PocketSafe

A free, open-source budget app for Android (English and Portuguese from Portugal).

**PocketSafe is a modified version of [Cashew](https://github.com/jameskokoska/Cashew) by James Kokoska**, used under the
GNU General Public License v3.0 (see [LICENSE](LICENSE)); PocketSafe is GPL-3.0 too. Cashew's original README is in
[README-Cashew.md](README-Cashew.md). "Cashew" and its logo belong to their owner and aren't used by PocketSafe.

## What PocketSafe changes (from 2026-12-20)
- **Purchase catching:** payment notifications (Google Wallet, MB WAY, Revolut, bank apps) are read on the phone with
  no templates and turned into an "Add it?" notification with Add / Edit / Ignore; works with the app closed; texts it
  can't read can be reported (Settings → Purchase catching). Native code in `budget/android/app/src/main/kotlin/`.
- In-app updates from [pocketsafe-releases](https://github.com/TACS1997/pocketsafe-releases); feedback goes to the developer as a private GitHub issue.
- Name, icon and default font (DM Sans; Cashew's commercial Avenir font removed); euro by default; Portuguese is always Portugal Portuguese.
- No Firebase, Google login, in-app purchases or "Pro": everything is free.
- Built with Flutter 3.50 (new Android Gradle setup, plugins upgraded).

## Install
Download `PocketSafe.apk` from the [latest release](https://github.com/TACS1997/pocketsafe-releases/releases/latest).

## Build
`cd budget && flutter build apk --release --split-per-abi --dart-define=FEEDBACK_TOKEN=...`
(the release key is not in this repo; without `android/key.properties` the build is signed with the debug key).
