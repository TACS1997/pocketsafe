# PocketCofre handoff (updated 2026-12-20)

## 0. START HERE
- **State:** building 0.1 (plan `docs/superpowers/plans/2026-12-20-pocketcofre-0.1.md`; tick tasks there as they're done). Not released yet.
- **Start of every session:** read this section, `git pull`, `gh issue list -R TACS1997/pocketcofre --state open`.
- **Repos:** private `TACS1997/pocketcofre` (code, keystore, feedback issues); public `TACS1997/pocketcofre-releases` (APKs the in-app updater reads).
- **Build:** Linux: `export JAVA_HOME=~/.local/opt/android-studio/jbr; ./gradlew testDebugUnitTest assembleRelease` (new PC: create `local.properties` with `sdk.dir=...`; `chmod +x gradlew`). `keystore.properties` + `keystore/` are in the private repo on purpose (losing the key = no more updates).
- **Samples:** `samples/` (gitignored, this PC only): owner's Novo Banco statement PDF + a pharmacy receipt photo. Ask the owner for them again on another PC.
- **Waiting for the owner:** (1) create the feedback token (fine-grained, Issues read/write on TACS1997/pocketcofre only) and put it in keystore.properties `feedbackToken`; (2) a statement from the girlfriend's bank and from any other bank, to add more readers.
- **Publish (every version, without asking):** bump versionCode/Name in app/build.gradle.kts; release notes EN + PT; `./gradlew testDebugUnitTest assembleRelease`; `cp app/build/outputs/apk/release/app-arm64-v8a-release.apk PocketCofre-<ver>.apk; cp app/build/outputs/apk/release/app-armeabi-v7a-release.apk PocketCofre-armv7-<ver>.apk; cp PocketCofre-<ver>.apk PocketCofre.apk`; commit + tag `v<ver>` + push; `gh release create v<ver> PocketCofre-<ver>.apk PocketCofre-armv7-<ver>.apk PocketCofre.apk -R TACS1997/pocketcofre-releases -t "PocketCofre <ver>" -F notes.md` (notes: EN bullets, blank line, `**Português**`, PT bullets). Then update this section and push.

## Decisions
Brainstorm log: `docs/decisions-so-far.md`. Design: `docs/superpowers/specs/2026-12-20-pocketcofre-design.md`.
