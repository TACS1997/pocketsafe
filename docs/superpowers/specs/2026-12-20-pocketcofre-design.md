# PocketCofre — design (2026-12-20)

Approved by the owner in conversation ("option A … you can start"). Decisions log: `docs/decisions-so-far.md`.

## Intent
A free, open-source budget app for Android in the spirit of Cashew, **less cumbersome**. Two things make it worth
building: (1) load a bank statement and the transactions are added for you, (2) purchases made on the phone are
caught from payment notifications and only need a tap to confirm. For the owner and friends (each their own data),
plus a couple budget shared between the owner and his girlfriend.

## Goals / non-goals / anti-goals
- Goals: everything in "Features" below; EN + PT; updates from GitHub; every asset/library credited in the app.
- Non-goals: Play Store, open banking (no free provider: GoCardless closed to signups), paid AI, iOS/web.
- Anti-goals (a failure even if it works): needing many taps to log spending; duplicates after import + notification;
  silently adding money the owner didn't confirm; any of the owner's statements or tokens ending up in git.

## Constraints
- Same framework as Imaganizer/CavyLife: Kotlin, Jetpack Compose, Material 3, minSdk 30, targetSdk 36, compileSdk 37,
  AGP 9.5.2, Kotlin compose plugin 2.4.21, Gradle 9.9.2; release key in the private repo; split APKs arm64/armv7/x86_64.
- Private repo `TACS1997/pocketcofre` (code, keystore, feedback issues); public `TACS1997/pocketcofre-releases`
  (APKs, read by the updater; notes EN, blank line, `**Português**`, PT).
- Open licences only, all credited in Settings → About → Licences. Cashew (GPL-3) is used for ideas only.
- `samples/` (real statements/receipts) is gitignored; tests use made-up fixtures in the same layout.

## Approaches (owner picked A)
- **A. New Kotlin app like Imaganizer with a Room (SQLite) database.** Same release/update/feedback plumbing; fast search,
  filters and charts over years of data. Picked.
- B. Fork Cashew (Flutter, GPL-3): many features at once, but a different stack from the owner's apps, licence tie, and
  "less cumbersome" would mean removing code. Rejected.
- C. Like A with one JSON file: less setup, slow with thousands of transactions, harder safe sync. Rejected.

## Features (owner's choices)
**Transactions**: expense/income; categories + subcategories (icon, colour); notes; receipt photo; tags; title remembers
category (merchant → category memory, also used by import and notifications); paid/planned status; exclude from totals;
pinned quick transactions (one tap re-adds); calculator in the amount field; quick-add from text
("jantar 25 ontem" → Restaurants, €25, yesterday; offline rules EN/PT, no AI service); multi-select edit/delete.

**Accounts**: several, each with its own currency; transfers (not spending); balance correction; net worth in €;
credit cards with statement day, payment reminder, owed this cycle; long-term loans (balance going down as paid);
lent/borrowed one-off debts; split with friends (your share = spending, rest = owed to you).

**Currencies**: € main; others converted with free daily rates (cached; the original amount is kept and shown).

**Budgets**: overall monthly; per category; custom periods (weekly, from a payday); trip/event budgets (only the
transactions added to them); leftover rolls over to the next period (switch per budget). Past periods viewable.

**Recurring**: subscriptions/repeating bills — **never auto-added**: on the due day a notification and an Upcoming card
ask "Paid Netflix €13.99?" (Confirm / Edit / Skip). Upcoming list + bill alert the day before. Daily "log your spending"
evening reminder when nothing was added today (time set in settings, can be off).

**Goals** ("TV €600"): target, optional date, linked account/savings pot; add money → progress bar. **"How to get there"**:
top spending categories vs your own 3-month average, the ones that went up, and what cutting each to its average (or by
a chosen amount) means for the goal date ("Restaurants €180/month, €60 above your average: cut to €120 and the TV comes
2 months sooner").

**Bank statement import** (CSV, Excel .xlsx, PDF): readers per bank; first: **Novo Banco PDF "Extrato Integrado"**
(verified on a real file: date, value date, description over 1–2 lines, debit/credit decided by the running balance,
checked against the statement's TOTAL line). Generic **"teach it once"** mapper for CSV/XLSX of any other bank (pick date,
description, amount or debit/credit columns, date format; saved per bank). Pre-made mappings where formats are publicly
documented (Revolut CSV, Trade Republic, CGD, Millennium/ActivoBank, Santander, BPI, Crédito Agrícola, Montepio, Moey,
Bankinter, …) are added as samples arrive; banks list shown in the import screen with "teach it" for the rest.
Each row → category from merchant memory + keyword rules; **duplicates skipped** (same account, amount, date ±3 days by
value date, similar description, or already caught from a notification). Bank fee lines (Comissão…, Imp Selo…) go to
"Bank fees". Preview screen before saving (uncheck rows, fix categories).

**Purchase catching**: NotificationListenerService reading Google Wallet, MB WAY, Revolut and Portuguese bank apps
(per-app parsers EN/PT: amount, merchant). Each catch → a notification "Spent €12.40 at Continente — add?" with Add /
Edit / Ignore, and a "Caught" inbox in the app. Nothing is saved without confirming. First-run tip for sideloaded apps:
App info → ⋮ → Allow restricted settings.

**Receipt scanning**: camera/photo → Portuguese fiscal **QR code first** (ML Kit barcode: total, date, shop NIF), else
ML Kit text recognition: date, total (the "Total"/"Total EUR"/"Total a pagar" line, ignoring "Total Desconto", IVA table
and "Utente" lines; cross-check with the IVA table total), shop = first lines. Photo attached to the transaction.
**Never saved straight from the scan** (owner, 2026-12-20): the result opens in the edit screen, where amount, date,
shop and category can be changed. When item lines are readable they are listed with their prices; ticking only the
items you paid for sets the amount to their sum (e.g. one of two medicines on a shared pharmacy receipt).

**Couple budget**: private GitHub repo (owner's fine-grained token, Contents read/write on that repo only, typed on both
phones, never in code). Only items/budgets **marked shared** sync, showing who paid. Each phone appends its own change
files (no write conflicts); either can edit/delete, **newest change wins**, item shows who changed it, and **one step back**
(restore the previous version of an item). Optional per item: "owed to the other" with a custom split (default 50/50).
Sync on app open, after a change (debounced) and every few hours in the background; works offline and catches up.

**Screens**: customisable home page (reorder/hide cards: balance, budgets, upcoming, goals, caught purchases, recent);
transactions list with search + filters (text, date, category, account, amount, tag); charts + history (spending over
time, pie by category, income vs spending per month, vs past months); monthly report notification on the 1st;
home screen widgets (left in budget, quick add).

**Look**: close to Cashew — rounded colourful cards — but our own design; Material You colours from wallpaper or a
chosen accent; light/dark/system; fingerprint/PIN lock; hide amounts (eye button shows ••••).

**Backups**: Google Drive auto-save (hidden app folder, like Imaganizer; needs a Google Cloud project set up by the owner);
dated JSON backups in Documents/PocketCofre (last 5); CSV export.

**Plumbing**: in-app updates from pocketcofre-releases; feedback → issues on the private repo (token in keystore.properties
`feedbackToken`, created by the owner); crash log; Licences page; EN + PT everywhere; in-app language choice.

## First run (builder's call, kept short)
Language → main currency (€) → "Add your first account" (name, balance; or import a statement now) → optional:
turn on purchase catching (explains the restricted-settings step) → home. Default categories (EN/PT): Groceries,
Restaurants & cafés, Transport (Fuel, Public transport, Parking), Home (Rent, Utilities, Insurance), Health, Shopping
(Online, Clothes, Electronics), Subscriptions, Entertainment, Pets, Gifts, Education, Travel, Bank fees, Other;
income: Salary, Transfers in, Refunds, Other income.

## Left to the builder
Screen layouts, icon set (Material Symbols, Apache-2.0), font (Material default or one open font), exchange-rate source
(a free no-key API such as the ECB reference rates), parser details per app, sync file format.
