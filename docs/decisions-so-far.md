# PocketSafe — decisions so far (brainstorm, 2026-12-20)

Status: still asking questions. NOTHING built yet (no repo, no code). Next: finish the open questions below,
lay out approaches, write the design doc, get owner approval, then the plan.

## Why
A free, open-source Cashew-style budget app for Android that is **less cumbersome than Cashew**.
Most important: (1) import a bank statement and have transactions added automatically, (2) catch purchases
made on the phone (payment notifications) and confirm them.

## Same framework as CavyLife / Imaganizer (~/Desktop/imaganizer is the template)
Kotlin + Jetpack Compose + Material 3, minSdk 30, release key in private repo, split APKs (arm64 + armv7),
private repo for code/keystore/feedback issues + public `-releases` repo read by the in-app updater
(notes EN then `**Português**`), Settings → About → Licences page (every asset/library credited, open licences only),
feedback dialog → GitHub issues, EN + PT strings, CLAUDE.md + handoff.md "0. START HERE", publish every version
without asking, push everything so work continues from any PC. Ask ALL questions first with question boards.
For owner + friends (each their own data), no Play Store.
Cashew is GPL-3: ideas only, our own Kotlin code.

## Chosen
- Name: **PocketSafe** (first PocketCofre; renamed by the owner 2026-12-20 before the first release). Currencies: € + others (free daily exchange rates).
- Backups: Google Drive auto-save, dated backup files on the phone, CSV export.
- Transactions: categories + subcategories (icon/colour), notes + receipt photo, title remembers category, paid/planned status, tags,
  exclude from totals, pinned quick transactions, calculator in amount field, quick-add from text ("jantar 25 ontem", offline rules, no paid AI).
- Accounts: several (each own currency), transfers, balance correction, net worth, credit card cycles, long-term loans.
- Budgets: overall monthly, per category, custom periods (weekly / payday), trip/event budgets (only added transactions), leftover rolls over.
- Recurring: subscriptions/repeating bills — **user confirms each on its due day** (not auto-added); upcoming list + bill alerts;
  daily "log your spending" reminder; lent/borrowed money; split with friends.
- Auto: read payment notifications (Google Wallet, bank apps, MB WAY, Revolut) → **ask to confirm each**.
  (Sideloaded on Android 13+: App info → ⋮ → Allow restricted settings before notification access.)
  Open banking dropped: GoCardless/Nordigen closed to new signups; others paid.
- Bank statement import (CSV/Excel), duplicates skipped: **all banks used in Portugal** + Revolut + Trade Republic
  (CGD, Millennium BCP/ActivoBank, Santander, Novo Banco, BPI, Crédito Agrícola, Montepio, Moey, Bankinter, UCI..., Revolut, Trade Republic, ...).
- Receipt scanning (on-device, free). Monthly report on the 1st.
- Screens: charts + history, customisable home page, search + filters, home screen widgets.
- Look: Material You / accent colour, light/dark/system, fingerprint lock, hide amounts.
- **Goals ("I want a TV €600")**: pick the account/savings it comes from, add money to it, progress bar; a
  "how to get there" page shows where most money goes and where to save to reach the goal sooner.
- **Couple budget** (owner + girlfriend only): synced through a **private GitHub repo**; each phone uploads its own changes,
  downloads the other's; each enters a fine-grained GitHub token once (that repo only, never in the code).
  Only transactions/budgets **marked "shared"** sync, showing who paid. NOT about owing by default, but an option per item
  to "add as owed to the other" with a custom split.

- Couple repo access: **owner's key on both phones** (one fine-grained token, that repo only, typed on both phones; girlfriend needs no GitHub account).
- Shared items: **either can edit/delete, newest change wins**, item shows who changed it, and **one step back** (undo the last save) is possible.
- Look: **close to Cashew** (rounded colourful cards), our own design.
- claude-mem: plugin uninstalled, ~/.claude-mem deleted, CLAUDE.md row removed (2026-12-20).

## Still to ask
- Default categories list (EN/PT), app icon/look direction, first-run flow.
- Confirm receipt scanning reads Portuguese receipts well (check before locking the plan).
- Then: approaches message, design doc (docs/superpowers/specs/), approval, plan.
