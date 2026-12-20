# PocketCofre (Android, Kotlin + Compose)

Free, open-source budget app in the spirit of Cashew, but less cumbersome. Main reasons it exists: bank statement import
and catching phone purchases from notifications. Design: `docs/superpowers/specs/2026-12-20-pocketcofre-design.md`;
current plan: `docs/superpowers/plans/`.

- Start every session by reading `handoff.md` → "0. START HERE", `git pull`, and `gh issue list -R TACS1997/pocketcofre --state open` (tell the owner what is there).
- Owner rules (same as Imaganizer/CavyLife): ask ALL questions first with question boards, then build without stopping.
  App is for the owner and friends (no Play Store). Publish every change as a release (steps in handoff.md) without asking.
  EN + PT strings (values/ + values-pt/). Open-licence or free-to-use parts only, each credited in Settings → About → Licences.
  Test in Waydroid (or the phone) before publishing. Keep `handoff.md` "START HERE" current and everything pushed so work can continue from another PC.
- Never commit `samples/` (real statements/receipts: personal data). Tests use made-up fixtures in the same layout.
- Money is Long cents + currency code. Nothing from an import, notification or receipt is saved without the user confirming.
- Commits: author TACS1997 <TACS1997@users.noreply.github.com>, end messages with the Co-Authored-By line.
