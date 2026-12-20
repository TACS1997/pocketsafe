# PocketCofre 0.1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** First installable PocketCofre: accounts, categories, transactions, bank statement import (Novo Banco PDF + "teach it once" CSV/XLSX + Revolut), purchase catching from notifications with confirm, and the Imaganizer-style plumbing (updates, feedback, licences, EN/PT).

**Architecture:** One Android app module `com.pocketcofre`. Pure Kotlin logic (money, parsers, categoriser, dedupe) in plain files with JUnit tests; Room for storage; Compose screens on top. Release/update/feedback code is ported from `~/Desktop/imaganizer` (Updates.kt, Feedback.kt, Licences.kt, Crash.kt) with names changed.

**Tech Stack:** Kotlin, Compose BOM 2026.09.00, Material 3, Room (KSP), PdfBox-Android (Apache-2.0) for PDF text, JUnit 4.

**Spec:** `docs/superpowers/specs/2026-12-20-pocketcofre-design.md`

## Release roadmap (one plan each, written when reached)
- 0.1 (this plan): foundation, import, catching, plumbing.
- 0.2: budgets (overall, category, custom periods, trip, rollover), recurring with confirm-on-due-day, upcoming + alerts, daily reminder.
- 0.3: goals + "how to get there", charts + history, monthly report, search + filters, customisable home.
- 0.4: receipts (fiscal QR + OCR, always opened in the edit screen, tick the items you paid), quick-add from text, calculator, pinned, tags, splits, debts/loans, credit cards, multi-currency rates.
- 0.5: couple budget over GitHub, backups (Drive, dated files, CSV), widgets, lock, hide amounts, Material You/accent.

## Global Constraints
- minSdk 30, targetSdk 36, compileSdk 37; AGP 9.5.2; Kotlin compose plugin 2.4.21; Gradle 9.9.2; JDK `~/.local/opt/android-studio/jbr`.
- Every user-facing string in `values/strings.xml` and `values-pt/strings.xml`.
- Money is `Long` cents + ISO currency code; never Double.
- Nothing from a notification or import is saved without the user confirming (preview / Add button).
- `samples/`, `keystore.properties` secrets never in a public place; `samples/` gitignored. Commits by `TACS1997 <TACS1997@users.noreply.github.com>`, ending with the Co-Authored-By line.
- Every library/asset credited in the Licences page.

## Review Focus
- Statement lines whose description wraps onto 1–2 extra lines, and page breaks with footer text in the middle of the list → parser joins continuation lines and ignores footers (test with a page-break fixture).
- Same purchase from a notification and later from the statement (value date 2 days earlier, merchant written differently) → one transaction (dedupe test).
- Amounts written "1.234,56", "1,234.56", "-12,40 €", "€12.40" → correct cents (money test).
- Importing the same statement twice → zero new rows (dedupe test on importKey).
- A notification that is not a payment (promo, "card blocked", login code) → no catch (catcher test).

---

### Task 1: Project scaffold, repos, docs

**Files:** Create `settings.gradle.kts`, `build.gradle.kts`, `gradle.properties`, `gradle/` + `gradlew*` (copied from Imaganizer), `app/build.gradle.kts`, `app/proguard-rules.pro`, `app/src/main/AndroidManifest.xml`, `app/src/main/java/com/pocketcofre/MainActivity.kt`, `values/strings.xml`, `values-pt/strings.xml`, `.gitignore` (build/, local.properties, samples/, *.apk except none tracked), `CLAUDE.md`, `handoff.md`, `.github/workflows/tests.yml`, `keystore/pocketcofre-release.jks`, `keystore.properties`.

- [ ] Step 1: Copy the Gradle setup from Imaganizer; rootProject "PocketCofre"; app id `com.pocketcofre`, versionCode 1, versionName "0.1"; splits arm64-v8a/armeabi-v7a/x86_64; `FEEDBACK_TOKEN` buildConfigField; no ONNX/camera deps.
- [ ] Step 2: Generate the release key with `keytool -genkeypair -keystore keystore/pocketcofre-release.jks -alias pocketcofre -keyalg RSA -keysize 4096 -validity 36500`; passwords in keystore.properties.
- [ ] Step 3: Run `./gradlew testDebugUnitTest assembleDebug` → BUILD SUCCESSFUL.
- [ ] Step 4: `gh repo create TACS1997/pocketcofre --private`, `gh repo create TACS1997/pocketcofre-releases --public`; commit + push.

### Task 2: Money

**Files:** Create `app/src/main/java/com/pocketcofre/Money.kt`; Test `app/src/test/java/com/pocketcofre/MoneyTest.kt`.

**Produces:** `fun parseAmount(text: String): Long?` (cents, sign kept), `fun formatMoney(cents: Long, currency: String, locale: Locale): String`.

- [ ] Test: `parseAmount("1.234,56")==123456`, `("1,234.56")==123456`, `("-12,40 €")==-1240`, `("€12.40")==1240`, `("24,51")==2451`, `("0,01")==1`, `("abc")==null`; `formatMoney(-1240,"EUR",pt)` contains "12,40".
- [ ] Implement: last `,` or `.` followed by exactly 2 digits is the decimal mark; other separators dropped.
- [ ] Run tests → PASS; commit.

### Task 3: Data model (Room)

**Files:** Create `Db.kt` (entities, DAOs, database), `Defaults.kt` (default categories EN/PT as string resources).

**Produces:** entities `Account(id, name, currency, startCents)`, `Category(id, nameRes|name, parentId, icon, color, income: Boolean)`, `Txn(id, accountId, cents, currency, date: Long epochDay, valueDate: Long?, title, note, categoryId, status: "paid"|"planned", excluded, source: "manual"|"import"|"notif", importKey: String?)`, `Merchant(name PK normalised, categoryId)`, `Caught(id, pkg, text, cents, merchant, time, state: "new"|"added"|"ignored")`, `BankMapping(bank PK, json)`. `AppDb.get(ctx)`.

- [ ] Implement with Room + KSP; first-run inserts default categories from the spec list.
- [ ] Build passes; commit.

### Task 4: Merchant names + categoriser

**Files:** Create `Categorize.kt`; Test `CategorizeTest.kt`.

**Produces:** `fun merchantOf(description: String): String`, `fun guessCategory(merchant: String, description: String, memory: Map<String, Long>, keywordCats: Map<String, Long>): Long?`, `fun keywordKey(description): String?` (returns a default-category key such as "bank_fees", "fuel", "online").

- [ ] Test: `merchantOf("Compra Mbway Cartão **** 977* Mil Sabores Aveiro")=="Mil Sabores Aveiro"`; `("Www.Amazon Md6og2355 18,26 Eur Cartão ****977*")=="Amazon"`; `("Google Youtubepremium 10,99 Eur Cartão ****977*")=="Google Youtubepremium"`; `("Trf Imediata Sepa+ De Ana Costa Pereira")=="Ana Costa Pereira"`; `keywordKey("Comissão Proc. Transação Internacional Cartão")=="bank_fees"`, `("Imp Selo S/ ...")=="bank_fees"`, `("Compra Mb Cartão **** 977* Barreirinho Combustiviseu")=="fuel"`; memory beats keywords.
- [ ] Implement; PASS; commit.

### Task 5: Novo Banco PDF reader

**Files:** Create `imports/Statement.kt` (`data class Row(date: Long, valueDate: Long?, description: String, cents: Long)`, `data class Statement(bank: String, rows: List<Row>, checked: Boolean)`), `imports/NovoBanco.kt`, `imports/Pdf.kt` (`fun pdfLines(ctx, uri): List<String>` with PdfBox-Android, sortByPosition); Test `NovoBancoTest.kt` with a made-up fixture in `app/src/test/resources/novobanco.txt` (fake names, same layout incl. a page break footer and wrapped lines) and an optional real-sample test skipped when `samples/` is absent.

**Produces:** `fun parseNovoBanco(lines: List<String>): Statement?` (null when the text isn't an "Extrato Integrado").

- [ ] Test: fixture → row count, first row (07.11.26, "Compra Mbway Cartão **** 977* Temu Irlanda", -2451), a credit row +2800 decided by balance going up, `checked==true` when debit/credit sums equal the TOTAL line; zero-movement sub-account ignored.
- [ ] Implement: row regex `dd.mm.yy dd.mm.yy desc amount balance`; sign = balance − previous balance; lines without a leading date and not footer text are appended to the previous description; SALDO lines set the running balance.
- [ ] PASS; commit.

### Task 6: CSV/XLSX + "teach it once" + Revolut

**Files:** Create `imports/Csv.kt` (`fun readCsv(text): List<List<String>>`, delimiter auto `;` `,` tab, quotes), `imports/Xlsx.kt` (`fun readXlsx(bytes): List<List<String>>`, first sheet, sharedStrings, via ZipInputStream + XmlPullParser), `imports/Mapping.kt` (`data class Mapping(dateCol, descCol, amountCol?, debitCol?, creditCol?, dateFormat, skipRows)`, `fun applyMapping(table, m): List<Row>`, `fun guessMapping(table): Mapping?`, `val REVOLUT: Mapping`); Tests.

- [ ] Test: Revolut header `Type,Product,Started Date,Completed Date,Description,Amount,Fee,Currency,State,Balance` → rows with Fee subtracted and only `COMPLETED`; `;`-separated PT CSV with "Débito/Crédito" columns maps by guessMapping; xlsx built in the test from a minimal zip → same table.
- [ ] Implement; PASS; commit.

### Task 7: Dedupe

**Files:** Create `imports/Dedupe.kt`; Test.

**Produces:** `fun importKey(accountId: Long, r: Row): String` (date|cents|normalised desc), `fun isDuplicate(r: Row, existing: List<Txn>): Boolean` (same importKey, or same cents and |date − existing.date| ≤ 3 days and merchant names share a word ≥4 letters or existing.source=="notif").

- [ ] Tests: same statement twice → all duplicates; notif "Mil Sabores" €1.10 on 12.11 vs row value date 12.11 → duplicate; two real €1.10 purchases same day from the same statement → both kept (importKey includes an occurrence index).
- [ ] Implement; PASS; commit.

### Task 8: Purchase catching

**Files:** Create `catcher/Catcher.kt` (`fun catchPayment(pkg: String, title: String, text: String): Catch?`, `data class Catch(cents, merchant)`), `catcher/Listener.kt` (NotificationListenerService → Caught row + confirm notification with Add/Ignore actions), `catcher/Actions.kt` (BroadcastReceiver for actions); Test `CatcherTest.kt`.

- [ ] Tests: Wallet "Continente · €12,40" → 1240/"Continente"; EN "€12.40 at Tesco" and PT "Compra de 12,40 EUR em CONTINENTE"; Revolut "Paid €3.50 at Starbucks"; MB WAY "Pagamento de 5,00 € a Loja X"; promo "Ganhe 10€ de desconto" → null; "Código de verificação 123456" → null.
- [ ] Implement generic amount + merchant rules with per-package allow-list (Wallet `com.google.android.apps.walletnfcrel`, MB WAY `pt.sibs.android.mbway`, Revolut `com.revolut.revolut`, Portuguese bank apps by package, confirmed on device); unknown texts from these apps kept in a local "unrecognised" list for later tuning.
- [ ] PASS; commit.

### Task 9: Screens

**Files:** Create `ui/Theme.kt` (rounded colourful cards, dynamic colour, light/dark), `ui/Home.kt` (balance per account + recent + caught inbox card), `ui/Txns.kt` (list grouped by day), `ui/EditTxn.kt` (add/edit; amount, title with merchant memory, category picker, account, date, note, planned, excluded), `ui/Accounts.kt`, `ui/Categories.kt`, `ui/Import.kt` (pick file → detect Novo Banco PDF / Revolut / saved mapping / teach screen → preview with checkboxes, duplicates unticked → save), `ui/Caught.kt`, `ui/Settings.kt` (language, catching setup with restricted-settings tip, about, licences, updates, feedback), `ui/FirstRun.kt`.

- [ ] Implement; saving an edited category updates `Merchant` memory.
- [ ] Waydroid: add account, add txn, import the fixture PDF, confirm a fake notification (`adb shell cmd notification post`) → appears once.
- [ ] Commit.

### Task 10: Plumbing + release 0.1

**Files:** Port `Updates.kt`, `Feedback.kt`, `Licences.kt`, `Crash.kt` from Imaganizer (repo names `pocketcofre-releases` / `pocketcofre`).

- [ ] `./gradlew testDebugUnitTest assembleRelease` → PASS.
- [ ] Release per handoff "Publish" steps; update handoff "0. START HERE"; push.
