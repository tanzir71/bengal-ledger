# Progress

Update after every milestone. States: todo, doing, done, skipped (say why).
"Tests" is the number `flutter test` reports as passed. The gate reads the
largest number in that column and fails if the count has fallen below it.

Next action: none for the agent. Every milestone is done. What is left is under
"Not done, needs a person" at the foot of this file.

## Part one, version 2.0.0

| Milestone | State | Commit | Tests | Checks run and result | Decisions and anything not done |
|---|---|---|---|---|---|
| Before M0 | done | 1f1bb2d | 1 | Committed `AGENTS.md` and `handover/` as `Add the handover` and pushed to `origin/main`. | Root `AGENTS.md` matches `handover/AGENTS.md`. |
| M0 Safety | done | 14802d2, 4600ccb | 5 | `APK permissions: android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` / `VERIFY PASS: analyze=ok; tests=5 (min=5); apk=ok; zipalign=ok; perms=[android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION]; fixtures=ok; afterPush=skipped (no -AfterPush)` | Build tools committed separately (`14802d2`: Gradle 9.3.1, AGP 9.1.1, minSdk 24, targetSdk 36, debug-key fallback). Bundled static Anek Bangla & Anek Latin (400/500/600) + `OFL.txt`, removed `google_fonts`, pinned `flutter_sms_inbox: 1.0.4`, disabled backup with `data_extraction_rules.xml`, stripped `INTERNET`/`ACCESS_NETWORK_STATE` in release manifest, added `USE_BIOMETRIC` per 03, deleted spare `com.example` `MainActivity.kt`, added `eol=lf` in `.gitattributes` for Flutter's generated desktop registrants so `-AfterPush` stays clean on Windows. |
| M1 Database | done | c482264 | 14 | `APK permissions: android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` / `VERIFY PASS: analyze=ok; tests=14 (min=14); apk=ok; zipalign=ok; perms=[android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION]; fixtures=ok; afterPush=skipped (no -AfterPush)` | Added `crypto` (`3.0.8`). Implemented Schema 5 (`lib/data/`: all Part 1 & Part 2 tables/columns/indexes, `PRAGMA foreign_keys = ON`), SHA-256 fingerprints, integer minor-unit `MoneyMinor`, entry splitting, soft-delete/restore/clear-deleted, v4->v5 backup (`bengal_ledger_v4_backup.db`) + atomic transactional migration, and pointed v1 `DatabaseHelper`, `CodEntryScreen`, and `SmsService` at Schema 5. Tests cover faults 1, 2, 3, 9, 10, splitting, seeded v4 migration, and rollback on failure. |
| M2 Reading messages | done | e0b9ffb | 26 | `APK permissions: android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` / `VERIFY PASS: analyze=ok; tests=26 (min=26); apk=ok; zipalign=ok; perms=[android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION]; fixtures=ok; afterPush=skipped (no -AfterPush)` | Added immutable `test/baseline/` (v1 reader copy, baseline tests, v1-vs-v2 comparison), pure-Dart `lib/parsing/` with `CountryPack` interface, full Bangladesh pack (all 8 providers & every sample in 04 passing, zero fallbacks), general reader, `InboxSource` (`lib/platform/inbox_source.dart`), `test/pack_boundary_test.dart`, pure-Dart `lib/ledger/` (pairing + totals), paged `InboxSyncService` with transfer joining/rules/counters, and `DemoMonthLoader` verified against `handover/data/demo-month.json` `expect` exactly. |
| M3 Design system and shell | done | 55b3b29 | 34 | `APK permissions: android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` / `VERIFY PASS: analyze=ok; tests=34 (min=34); apk=ok; zipalign=ok; perms=[android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION]; fixtures=ok; afterPush=skipped (no -AfterPush)` | Implemented tokens (`lib/app/tokens.dart`, verified 1:1 against `handover/data/tokens.json`), light/dark themes (`lib/app/theme.dart`), lakh/thousand + Bangla formatter (`lib/app/format.dart`), en/bn strings (`lib/app/strings.dart`), single `LedgerStore` (`lib/app/ledger_store.dart`) with `--dart-define=DEMO=true`, all 14 shared parts (`lib/widgets/parts.dart`), unified `LedgerChart` (`lib/widgets/ledger_chart.dart`), and 5-slot `LedgerShell` (`lib/app/shell.dart`). All parts & charts tested in light/dark at 100% and 200% text with zero overflows. |
| M4 Every day | done | 8c1ad22 | 41 | `APK permissions: android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` / `VERIFY PASS: analyze=ok; tests=41 (min=41); apk=ok; zipalign=ok; perms=[android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION]; fixtures=ok; afterPush=skipped (no -AfterPush)` | Built pure-Dart `lib/ledger/balance_history.dart` and screens 01 (`first_run_screen.dart`), 02 (`sms_blocked_screen.dart`), 03 (`what_it_found_screen.dart`), 04+22 (`home_screen.dart`), 05 (`review_screen.dart`), 06 (`ledger_screen.dart` lazy ListView + balance after each entry + 6s Undo delete), 07 (`entry_detail_screen.dart` preserving original SMS on edit), and 10 (`add_entry_screen.dart` with custom keypad and date on every kind). Removed legacy dashboard, monthly, list, and COD screens. Generated & visually inspected 412x892 goldens in `test/goldens/` and verified word/figure + interaction tests. |
| M5 Does it add up | done | f642425 | 50 | `APK permissions: android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` / `VERIFY PASS: analyze=ok; tests=50 (min=50); apk=ok; zipalign=ok; perms=[android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION]; fixtures=ok; afterPush=skipped (no -AfterPush)` | Built pure-Dart `lib/ledger/balance_check.dart` (same-minute reorder, fee-inside-amount, balance-step rounding, waiting-for-review detection), wired auto-recomputation + gap resolution (`leaveGapUnexplained`, `ingestPastedMessage`) into `LedgerStore`, added screens 08 (`account_screen.dart`) and 09 (`missing_money_screen.dart`), and inline gaps on Home/Ledger. Verified exact 32,000 paisa demo gap, all 4 resolutions, arrival gap, same-minute swap, fee-inside-amount, 3-week-old edit open/close, waiting-for-review, 500-seed property test, and 08/09 goldens. |
| M6 People and coming up | done | efbe8b3 | 55 | `APK permissions: android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` / `VERIFY PASS: analyze=ok; tests=55 (min=55); apk=ok; zipalign=ok; perms=[android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION]; fixtures=ok; afterPush=skipped (no -AfterPush)` | Built pure-Dart `lib/ledger/dues.dart` and `lib/ledger/recurring.dart`, screens 11 (`people_screen.dart`), 12 (`person_screen.dart`), and 13 (`coming_up_screen.dart`). Verified `duesNetMinor == 164000`, all 6 `expect.comingUp` rows and `leftAfterComingUpMinor == 5512180`, 2-part loan settlement, shop tab, 2-day drift, dropped late plan, parcel Paid conversion, and 11/12/13 goldens. |
| M7 Reports, search, statement | done | ded5bfa | 60 | `APK permissions: android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` / `VERIFY PASS: analyze=ok; tests=60 (min=55); apk=ok; zipalign=ok; perms=[android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION]; fixtures=ok; afterPush=skipped (no -AfterPush)` | Built pure-Dart `lib/ledger/reports.dart` and `lib/ledger/search.dart`, `lib/files/statement_export.dart` (CSV with UTF-8 BOM + formula-injection escape + Kotlin `PdfDocument`/`StaticLayout` Bangla PDF channel in `MainActivity.kt`), and screens 14/20/21/23 (`reports_screen.dart`), 15 (`search_screen.dart`), and 16 (`statement_screen.dart`). Verified both Cash flow columns close, bridge closes, groups equal Spent and match `expect`, `sameDaysLastMonth`, `months`, `averageLeftMinor`/`Percent`, empty month, 31st vs 30-day month, `searchPathaoOver300`, CSV `=1+1` escape, Bangla PDF text, and 6 goldens (`14`, `15`, `16`, `20`, `21`, `23`). |
| M8 Your data | done | 865d7cc | 64 | `APK permissions: android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` / `VERIFY PASS: analyze=ok; tests=64 (min=60); apk=ok; zipalign=ok; perms=[android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION]; fixtures=ok; afterPush=skipped (no -AfterPush)` | Added `cryptography` (`2.9.0`), `local_auth` (`3.0.4`), `file_picker` (`13.6.3`), `share_plus` (`13.3.1`); stripped deprecated `USE_FINGERPRINT` in `src/release/AndroidManifest.xml`; added `kotlin.incremental=false` in `android/gradle.properties` for Windows cross-drive pub cache compilation. Built `.bledger` Argon2id + AES-256-GCM + gzip backup/atomic restore (`lib/files/backup_service.dart`), `SecurityService` (`FLAG_SECURE` + `local_auth`), Screen 17 (`settings_screen.dart`) with Accounts, What it has learned, Deleted entries (restore + Clear deleted), Backup/Restore dialogs (with forgotten-passphrase warning), and `LockScreen`. Removed replaced v1 legacy files. Verified round-trip backup totals, wrong passphrase, truncated file, future format version refusal, deleted fingerprint retention, and Screen 17 golden. |
| M9 Bangla, dark, release | done | af2806e | 69 | `APK permissions: android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` / `VERIFY PASS: analyze=ok; tests=69 (min=64); apk=ok; zipalign=ok; perms=[android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION]; fixtures=ok; afterPush=skipped (no -AfterPush)` | Bumped `pubspec.yaml` to `2.0.0+4`, rewrote `README.md` for v2.0.0, added `test/m9_bangla_dark_release_test.dart` verifying 100% en/bn string parity + cash `"হাতে"` + no forbidden words, WCAG AA contrast across light & dark token pairs, 20,000 synthetic messages parsed in < 30s (< 1s actual), lazy `ListView.builder` scrolling on 1,000 entries, and all 23 Part One goldens (`01`–`23`, adding `18_home_bangla.png` and `19_home_dark.png`). Release signing & GitHub release `v2.0.0`: not run (`android/key.properties` absent; left under "Not done, needs a person", no debug build published). |
| M10 Landing page | done | bd973dc | 72 | `APK permissions: android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` / `VERIFY PASS: analyze=ok; tests=72 (min=69); apk=ok; zipalign=ok; perms=[android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION]; fixtures=ok; afterPush=skipped (no -AfterPush)` | Built static `docs/` (`index.html`, `bn.html`, `style.css`, `.nojekyll`, `build.py` with `RELEASED = False`, `PLAY_URL = ""`, subsetted WOFF2 Anek Bangla fonts + `OFL.txt`, WebP phone screens converted from M9 goldens, HTML check table + December debit breakdown bar). Verified with `test/site_test.dart` (zero external http/https resource loads, all local asset targets exist, no download button while `RELEASED` is false). All claims-table rows verified against tests/APK (`INTERNET` absent, `minSdk=24`, 8 BD senders tested, PDF+CSV, Bangla parity, v1 migration). Browser checks at 1440, 768 and 390: run in M18, after the page was rebuilt to the pictures. See "The landing page, rebuilt to its pictures" below. GitHub Pages was switched on by the owner on 23 December 2026. See "The live page: its folder, and a favicon" below. |

## Part two, version 2.1.0

| Milestone | State | Commit | Tests | Checks run and result | Decisions and anything not done |
|---|---|---|---|---|---|
| M11 Countries | done | bedd6bc | 78 | `APK permissions: android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` / `VERIFY PASS: analyze=ok; tests=78 (min=72); apk=ok; zipalign=ok; perms=[android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION]; fixtures=ok; afterPush=skipped (no -AfterPush)` | Built full pure-Dart country packs for India (`in_pack.dart` with TRAI DLT `-S`/`-T` accept & `-P`/`-G` ignore), Kenya (`ke_pack.dart`: M-PESA, Fuliza, M-Shwari, Pochi, Airtel Money, KCB, Equity, Co-op), Nigeria (`ng_pack.dart`: GTBank incl. NIP commission `charge`, Zenith, Moniepoint, OPay), and South Africa (`za_pack.dart`: FNB `balanceStepMinor=100`, Capitec, Absa), plus Pakistan & Philippines as `learning`. Built `lib/ledger/proving.dart` and Screen 24 (`where_you_bank_screen.dart` with `leftOut` panel and multi-country switches). `test/markets_test.dart` verifies every pack's metadata, every sample in `markets.json`, every `kenyaWeek` message, 4 proving steps, lakh/thousand grouping, and Screen 24 golden with zero fallbacks. Bangladesh M2 tests unchanged. |
| M12 Teach a message | done | 68bb348 | 82 | `APK permissions: android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` / `VERIFY PASS: analyze=ok; tests=82 (min=78); apk=ok; zipalign=ok; perms=[android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION]; fixtures=ok; afterPush=skipped (no -AfterPush)` | Built pure-Dart `lib/parsing/template_reader.dart` (template builder, safe-copy anonymizer, `.blpack` JSON export/import validator with format/amount/length/fixed-word checks, template matcher wired into `MessageReader`), Screen 25 (`teach_message_screen.dart` with accessible token buttons and 5 slot rows), and taught-layout management + "Bring in a layout" in `LearnedRulesScreen`. `test/m12_teach_message_test.dart` verifies exact `cases.json` `taught.template`, `taught.safeCopy` (only 0 digits), all 3 `taught.then` cases, invalid `.blpack` rejections leaving DB unchanged, imported layouts starting `proving`, and Screen 25 golden (`25_teach_a_message.png`). |
| M13 Not confirmed | done | 5e539e5 | 88 | `APK permissions: android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` / `VERIFY PASS: analyze=ok; tests=88 (min=82); apk=ok; zipalign=ok; perms=[android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION]; fixtures=ok; afterPush=skipped (no -AfterPush)` | Built pure-Dart `lib/ledger/not_confirmed.dart` (phone-sender & balance-does-not-follow evaluation + 4-row auto-settling table), wired into `InboxSyncService` alongside same-account+reference+layout deduplication (`sameMessageTwice`), fixed `TrxID` priority over `Ref N/A` in `bd_pack.dart` and no-balance-SMS inclusion in `balance_check.dart`, and built Screen 26 (`not_confirmed_screen.dart`). Verified all 3 `notConfirmed.cases` (held changes no total), both `settledLater` cases, custom row-3 settling test (counts message + opens 1 prior gap), `sameMessageTwice`, forbidden-word check (`fake`/`scam`/`fraud` absent), and Screen 26 golden (`26_not_confirmed.png`). |
| M14 Other ways in | done | a35ed15 | 93 | `APK permissions: android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` / `VERIFY PASS: analyze=ok; tests=93 (min=88); apk=ok; zipalign=ok; perms=[android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION]; fixtures=ok; afterPush=skipped (no -AfterPush)` | Added `ACTION_SEND` (`text/plain`) intent filter and static "Add an entry" shortcut (`res/xml/shortcuts.xml`, `res/values/strings.xml`) to `AndroidManifest.xml` with zero extra permissions; enhanced pasted-message timestamp extraction in `LedgerStore`; built `lib/files/statement_import.dart` (CSV header validation, column guessing & manual remap, reference/2-min/day+balance dedup, prefix stripping, `source='statement'` + printed balance) and Screen 27 (`statement_import_screen.dart`). `test/m14_other_ways_in_test.dart` verifies `cases.json` `pasted` & `statement` exact counts/gap-close/Spent/balance, duplicate import adds 0, reordered columns, headerless CSV refusal, SMS-never-granted flow reaching Home with hand/pasted/statement entries, and Screen 27 golden (`27_bring_in_a_statement.png`). Share-from-messages phone test remains under "Not done, needs a person". |
| M15 Savings, credit, work | done | 553e051 | 96 | `APK permissions: android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` / `VERIFY PASS: analyze=ok; tests=96 (min=93); apk=ok; zipalign=ok; perms=[android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION]; fixtures=ok; afterPush=skipped (no -AfterPush)` | Wired `savings` ("Put away") and `credit` ("You owe", including Fuliza shared-reference borrow + access fee + repayment) and `work`/`personal` purse accounts (`Pochi`) through `entryDeltaForAccount`, `InboxSyncService`, `LedgerStore` (`putAwayMinor`, `creditOwedMinor`), Home, Ledger, and Reports chips. `test/m15_savings_credit_work_test.dart` verifies every single key of `markets.json` `kenyaWeek.expect`, Fuliza 2 entries with shared reference `UL21GH78IJ`, purse chip identities (`All == no chips`, `Personal + Work == All`), and Screen 31 golden (`31_home_kenya.png`). |
| M16 Worth a look | done | adca30a | 100 | `APK permissions: android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` / `VERIFY PASS: analyze=ok; tests=100 (min=96); apk=ok; zipalign=ok; perms=[android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION]; fixtures=ok; afterPush=skipped (no -AfterPush)` | Built pure-Dart `lib/ledger/questions.dart` (`charge_higher` with all 4 conditions + usual fee formula, `paid_twice` within 10 min keeping both entries, `price_changed` after 3+ equal amounts, and provider message text builder containing only provider, refs, times, and amount), and Screen 30 (`question_screen.dart` covering Paid twice + Charge higher + Price changed siblings). `test/m16_worth_a_look_test.dart` verifies `cases.json` `chargeCheck`, `paidTwice`, `priceChange`, zero questions on demo month & Kenya week, tiered small-payment quiet rule, provider text isolation, and Screen 30 golden (`30_paid_twice.png`). |
| M17 The year, and days covered | done | eaf91bd | 104 | `APK permissions: android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` / `VERIFY PASS: analyze=ok; tests=104 (min=100); apk=ok; zipalign=ok; perms=[android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION]; fixtures=ok; afterPush=skipped (no -AfterPush)` | Built Screen 29 (`lib/screens/year_screen.dart` with fiscal year chips, single-column reconciled statement, "Balance on any date" screen `BalanceOnDateScreen`, tax disclaimer, Spreadsheet/PDF buttons), wired Year row from Trend and `daysCovered` onto Coming up (13) and Trend (21). `test/m17_year_days_covered_test.dart` verifies `demo-month.json` `expect.year` (rows add up to `closingMinor`), `expect.balanceOn` (`2026-09-30` & `2026-11-30`), `expect.daysCovered` (45 days), fiscal year starts for all 7 countries, 2-month vs 3-month days-covered threshold, and Screen 29 golden (`29_year.png`). |
| M18 What this app can do, and release | done | d9b916d, a73eac8, ed52d01, b5e5860, 522cfc9, fc2355b, dcba0ca | 228 | `APK permissions: android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` / `VERIFY PASS: analyze=ok; tests=228 (min=228); apk=ok; zipalign=ok; perms=[android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION]; fixtures=ok; afterPush=skipped (no -AfterPush)` / `flutter build appbundle --release`: `Built build\app\outputs\bundle\release\app-release.aab (136.1MB)` | Screen 28 (`what_app_can_do_screen.dart`) reads the permission list and the signature through `lib/platform/proof_source.dart` each time it opens. `test/m18_proof_release_test.dart` uses the fake source: the screen lists what the fake returns, shows an unknown permission by its own name, says the app can use the internet only when `INTERNET` is in the list, and its counts equal the counters in `settings`. Goldens 24 to 31 are in `test/goldens/`. Version `2.1.0+5`. README, `docs/` and `play/listing.md` written as `07` says, with `RELEASED = False` and `PLAY_URL = ""`. No release was published: `android/key.properties` is absent, so the APK and the bundle are signed with the debug key. M18 was done by a second executor, which also checked M0 to M17 against the handover and changed a good deal. See "M18: what was found and changed" below. |

## M18: what was found and changed
M18 was done by a second executor after the first ran out of usage. Before
building screen 28 it read every milestone again and compared each screen
with its drawing in `handover/screens/`. Much of M4 to M17 passed its tests
but did not do what `02`, `04` and `05` say. The list below is what was
changed. No file in `handover/data/` or `test/baseline/` was touched, and no
test was deleted, skipped or weakened. Where an old test checked the wrong
thing, the line was corrected to the fixture's value or the drawing's words,
and that is said below.

### Reading messages and the ledger
- Layouts outside Bangladesh are proving. A message from one waits in Review
  as "Is this right?" with every answer filled in, until three balances in a
  row agree. A layout's row is made the first time a message uses it. A
  changed amount sends the layout back to the start.
- An account's opening balance is not an "earlier printed balance" for the
  balance check. A Fuliza part-payment starts a proving count again. This is
  a known limit.
- A lone incoming `move` is booked on the receiving side. The two halves of a
  move between the user's own accounts join into one entry, with the party
  `Own <account>`. A payment told by two messages is counted once. Transfers
  that wait in Review are found again from the stored messages.
- A message held as not confirmed is answered in Review. "It never came" lets
  it go and counts nothing.
- A pasted or shared message takes the time it prints before any time the
  caller gives. The fixture's pasted case is booked at 14:10 on 20 December.
- An account marked "not mine" on screen 03 keeps its moves, as income or
  spending under the account's plain name.
- Questions (`charge_higher`, `paid_twice`, `price_changed`) are asked only
  for messages at most 30 days old. `price_changed` looks at the party's last
  three payments.
- Writes go in groups of 200 per transaction. Two indexes are added on every
  open. Balance checks are written only when they change.
- A real ledger's clock follows the phone. `demo_now_ms` fixes it for the
  demo and the tests.
- First read of a long inbox: the three question checks now pass once over
  the earlier entries and set nothing aside. The result of each check is the
  same. `test/ingest_speed_test.dart` times the whole path, reader to
  database, for 20,000 made-up messages: 10.8 seconds alone and 15.6 seconds
  inside the gate, against the limit of 30.
- Rules from answers, the last part of `04` that was not built, came in
  `ed52d01`. After an answer that makes a rule, Review offers
  once: "Also use this for 6 earlier entries?" It is not drawn, so it is a
  sheet with the question, "Not now" and "Yes, use it". The earlier entries
  are the ones the new rule would have read another way: the one entry of
  each counted message from the rule's sender that the reader would give to
  the rule, with money going the same way. "Yes" gives them the rule's kind,
  person and name. Amounts, accounts and days stay, and a move is left alone.
  The offer is gone with the next answer.
- Two answers that disagree remove the rule, and the next message like it is
  asked about. The second answer is a changed kind on a counted entry (the
  Ledger's hold menu), or another answer in Review for the same sender,
  layout, name and way with another kind or person. A changed category does
  not count: Review never asks for one, so a rule's category is the app's own
  guess. An answer that agrees with a rule already kept makes no second rule.
- "Change kind" in the Ledger's hold menu is a sheet now. Before, it turned
  spending into a move and anything else into spending, so money that came in
  could be made into money that went out. The sheet is not drawn, so it is
  built from Review's parts: a chip for each kind Review offers for money
  going the same way, the other account when it is a move, and Save. The
  amount, the day and the account the message speaks of stay. A kind with a
  person finds or makes the person from the entry's name. A move that was
  read from the receiving account's message is still money that came in.
- Home said "about every 31 days" for a payment Coming up called "Every 30
  days or so". Both now round the days the same way.
- Screen 27 said "That file could not be read as a statement" for every file
  it refused. A file with no header row now gets its own line: "This file has
  no header row. Its first row must name the columns". An empty file gets
  "This file has no rows to read".
- The store waits for a reload that is on its way before it closes the
  database, and that reload ends on the repositories it began with. Before,
  closing the store in the middle of one threw `database_closed`.
- No provider name, sender id or currency sign is left outside
  `lib/parsing/packs/`. Each pack carries its money word, wallet names and
  the country's name in Bangla. `test/pack_boundary_test.dart` checks it.
- The v1 files nothing used were removed (`lib/database_helper.dart`,
  `lib/models/`, `lib/services/sms_service.dart`).

### Screens rebuilt from their drawings
- 01 to 03: the first-run flow, with the "Sends" fact that opens 28.
- 04, 22 and 31 Home: rows 58 high. The chart can name a gap band and both
  of its lines.
- 05 Review: the order and layout of the items as drawn.
- 06 Ledger: one filter sheet, a gap listed after its middle day, a hold menu
  (Change kind, Split, Delete), rows 54 high, a search icon that opens 15.
- 07 Entry and 10 Add: as drawn for every kind. A parcel arrives in two days.
- 08 Account: one checks row for each booked message that prints a balance,
  the first checked against the opening balance. Tabs for entries and
  charges.
- 09 Missing money: the wording and the paste sheet as drawn.
- 11 People, 12 Person, 13 Coming up: the Landlord row comes from the dues
  engine. A top-up to a bare number is not a person. A reminder opens the
  messages app through `smsto:` with the text filled in, and sends nothing.
  A parcel gets "Paid" when its day comes. The old test pressed "Paid" on 22
  December, two days before the parcel's day. It now checks 24 December, and
  the hold menu on the 22nd. Both still check that "Paid" makes an entry.
- 14 Cash flow, 20 Spending, 21 Trend, 23: a month chooser, tappable lines 48
  high, the grid as drawn on 20, charts left out when amounts are hidden.
- 15 Search: dark chips that can be removed, "Any time", one bar a month up
  to six. Bangla digits are read.
- 16 Statement: page one is described once and shown by the preview, the PDF
  and the spreadsheet. "Save to phone" uses the system's save dialog and
  "Share" the share sheet. The PDF is handed back as bytes, so nothing is
  written to a private folder. An "Other dates" chip, not drawn, gives the
  product's "any range". "Include the original messages" masks numbers like
  the rest of the page.
- 17 Settings: as drawn, with "Other ways in". Backup goes through the
  system's save dialog as `bengal-ledger-YYYY-MM-DD.bledger`. The offline
  line opens 28.
- 24 to 27, 29 and 30: compared with their drawings. 27 and 29 were rebuilt
  as drawn. On 29 the bar, the download icon and both foot buttons open the
  statement, and the chips are named from the dates.
- 28 What this app can do: the back bar and the row heights as drawn.

### Shared parts
- The tabs strip is as drawn: 13 px labels flush with the side padding, a
  line under the chosen label, inside touch boxes 48 high.
- Chips are 30 high and buttons 44, inside touch boxes of 48.
- Charts: a value that never goes below zero gets no grid line below zero. A
  step of 2.5 is allowed. Report bars moved into the one chart part
  (`LedgerChart.bars`), and the old bridge and paired-bar modes were removed.
  The part's own test draws the new bars.
- English that was written into the screens was moved to
  `lib/app/strings.dart`, with Bangla for each key. Bangla calls cash "হাতে"
  and an entry "লেখা". The ledger's own party names are translated when
  shown.

### Tests that waited on the clock
The first run of the gate after the push failed once in
`test/m8_your_data_test.dart`, and two more runs failed in M8 and M4. Each
test tapped a button, waited a fixed 150 to 300 ms of real time for the
database, and then checked the screen. With every test file running at once
that is sometimes too short. The taps that write now wait for the store's
own reload to end (`test/support/settle.dart`, with `reloadsDone` and
`reloading` on the store), and fail if it never comes. No assertion was
changed. After the change every test passed in six runs in a row. The waits
of 20 ms after a switch in Settings, and the helpers that poll a condition
in M5, M7, the first run and Review, were left as they were.

### Analyzer
`flutter analyze --no-fatal-infos` prints `46 issues found.` All 46 are the
same notice, `deprecated_member_use`, one for each file that imports
`package:flutter/material.dart`. 43 files imported it at M17. The three new
ones are `lib/screens/what_app_can_do_screen.dart` (`03` asks for one file
per screen)
and two widget test files, `test/m18_proof_release_test.dart` and
`test/review_flow_test.dart`. No error and no warning. All other new code
went into files that already existed.

### Differences from the drawings that are left
- Test pictures have no status bar and no tab bar.
- 08: unselected range chips are a shade darker than drawn. Everything under
  the chart sits about 7 px lower. All eleven December messages are listed,
  where the drawing shows six.
- 09, 11, 12, 13: the nearest Material icons, heavier than drawn. 11 has a
  "Coming up" row that is not drawn. 13's chart is 120 high.
- 14, 20, 21: tappable lines are 48 high, taller than drawn, so Charges and
  Cashback fall below the fold on 20. 21 keeps the days-covered line and the
  Year row, which `02` asks for and the drawing does not show.
- 15: the field's border is lighter when it is not in use.
- 31: the grid is 10,000, 5,000, 0 and the line follows the fixture. The
  drawing shows 12,000, 8,000, 4,000 for a line the fixture does not give.

### Tests made to check what their milestone asks
The tests of M5, M14, M15 and M16 were read against `06-milestones.md`, one
clause at a time. Where a test checked less than its clause, it was made to
check all of it. No expected value was taken from the app's own output.
- M5, the property test: each of the 500 months now loses every message in
  turn except the last, not one message picked at random. `06` says "any one
  message (except an account's last)". Under `02` and `04` the check lives
  between two messages that print a balance, so the first printed balance is
  where the account starts. Removing it leaves no pair with the missing entry
  between them, and no gap. The test says so and checks it. Every other
  message gives exactly one gap of its size.
- M5, the edit three weeks back: the test now checks the size of the gap it
  opens (410.00), its account, and that the payment lies between its two
  balances. It only counted gaps before.
- M14, pasted: the entry is on the one account of that provider, at the time
  the message gives, the account stands at the printed balance at that time,
  and nothing new waits in Review.
- M14, statement: the booked entry's time, kind, amount, name and account
  are checked, not only the row that was read.
- M14, columns: a test maps four columns through the picker on screen 27,
  adds the entry and checks it. A second test reads the line the screen shows
  for a file with no header row.
- M14, the three ways in: one test goes through the app with SMS blocked for
  good. It reaches Home with "Start with cash only", adds an entry on screen
  10, pastes the fixture's message from Settings, and adds a statement row on
  screen 27. The phone's own file picker is not part of it: screen 27 is
  opened with the file's text, as it is once a file is chosen.
- M15: the opening total comes from the store. With no chips, every figure
  equals `kenyaWeek.expect`. With one message for work added, Personal
  equals `kenyaWeek.expect` in every figure, Work is that message alone, All
  is the two together, and Personal plus Work equals All for all eleven
  figures. It compared four before, and never with the fixture.
- M16: a test taps "Yes, by mistake" on screen 30 and reads what reaches the
  share sheet: both references, both times and the amount are there, and with
  those taken out no digit is left. The older test read a builder in
  `lib/ledger/questions.dart` that no screen calls. That builder and its test
  are still there.

### Version 1 data, read again
The first time round, version 1 rows moved across as they were, with `BDT`.
`03` "Moving version 1 data" is now built step by step in
`lib/data/migration.dart`. `test/support/version1_ledger.dart` builds a
version 1 file for the tests: five in `test/database_test.dart` and five in
`test/first_run_flow_test.dart`.
- A row is read with the pack of its own currency. Version 1 kept the country
  as "Kenya (KES)". A ledger that never chose one was Bangladesh's.
- The reader runs inside the one upgrade transaction. A row it understands
  becomes a message and an entry. A row it keeps nothing of stays as version 1
  had it, with source `old`.
- Version 1 kept a message's time to the second, so the fingerprint `03` gives
  cannot be worked out. The message carries a fingerprint that starts `v1:`
  until the inbox shows the message again. Then the inbox message attaches to
  the old row and makes no new one (step 6).
- Step 7. A different amount: the old amount stays and the message goes to
  Review, drawn with the parts of "Is this right?". A deleted row whose amount
  differs is not asked about. A different kind or direction: changed and
  counted, only where a tested layout read the row and the kind is a line of
  the table in `04`. A proving layout changes nothing.
- Two rows that are the two sides of one move become one entry that holds
  both messages.
- A row the user edited keeps the user's words (step 4). It moves from cash to
  its account only when the message's amount and direction agree with the row.
- The line shown once stands on Home, built from the Review strip's parts. It
  is marked seen once it has been on screen and goes when its link is
  followed. The link opens the Ledger with only those entries, under a chip
  "Changed by the update". A third phrase, "as money going the other way",
  was added for a changed direction, which the example in `03` does not cover.
- If a step throws, the upgrade rolls back, the version 4 file is untouched,
  and a screen says "Your old ledger is safe. This update could not read it."
  with a button that exports the file as `bengal-ledger-old.db`. The screen is
  not drawn. It uses the existing parts.

### Search in Bangla
`lib/ledger/search.dart` reads Bangla and English words at once, whatever
the app's language: the Bangla for over, under, a month, cash and moved,
Bangla month names with their endings, and Bangla digits. The chips on the
search screen are in the app's language. A month's name alone is still a
word to look for. Two tests in `test/m7_reports_search_statement_test.dart`.

### The landing page, rebuilt to its pictures
The first `docs/` passed `test/site_test.dart` but did not look like
`handover/landing/desktop-1440.png` or `mobile-390.png`. `docs/build.py` and
`docs/style.css` were written again from the two pictures and from `07`,
tests first. One template makes both pages from a table of words per
language.
- `test/site_test.dart` has seven more tests. One `h1`, and the seven `h2` of
  the pictures in order. The table is a real table: its four rows are bKash
  messages of `demo-month.json` on their days, "Should be" follows from the
  balance printed before plus the change, and exactly one row is off, by
  `expect.gap`. The bar equals `expect.debitMessages`. `bn.html` has the same
  parts in the same order as `index.html`. Each phone picture has its width,
  height and alt text, and is a WebP of 824 by 1784 with a golden of the same
  name. Every country and provider of `markets.json` is named, and "tested"
  stands only beside Bangladesh. No script, no italics, no "open source", no
  word about Play while `PLAY_URL` is empty, and the line "The first public
  build is not out yet." while `RELEASED` is false.
- The phone pictures are the app's own screens at two pixels to one. A sixth
  test in `test/m9_bangla_dark_release_test.dart` draws Home, Cash flow in
  light and dark, Spending and Trend at 824 by 1784, checks their words and
  the fixture's figures, and keeps them in `test/goldens/landing/`.
  `build.py` saves those five as lossless WebP, 22 to 27 KB each. Lossless is
  the smaller here because the screens are flat. They have no status bar and
  no bottom bar, which the mock-ups in the pictures have: `07` says to use
  the goldens and not to redraw the screens.

Decisions, where `07` and the pictures leave room:
- Hero: the paragraph says who the app is for and names the seven countries
  once, with "Tested in Bangladesh". It says "any money that no message
  explains" where the picture says taka.
- `RELEASED` is false, so every Download button is left out. "The first
  public build is not out yet." stands in the hero under the one quiet
  button, and beside the Install heading.
- `PLAY_URL` is empty, so the install note leaves out "not the Play Store".
- Also inside: "Without SMS access", "New messages" and "What it can do" were
  added to the two ruled columns.
- Privacy: one sentence added, that the app shows the same list itself in
  Settings under "What this app can do".
- Messages it reads: "Bangladesh, tested" with the eight senders, then
  "Reads, and asks first" with a row for each country and its providers, then
  "Learning" with Pakistan and the Philippines.
- One HTML table serves both widths. Under 900 px each row is a block as in
  the mobile picture: the 18 December row and the tick column are hidden, and
  the three figures stand in equal thirds under their labels.
- Between the two pictures: the hero is side by side from 1280 px and stacks
  below. The bar of debit messages is one bar from 1100 px and rows below.
  From 900 to 1219 px the three report phones scroll sideways in their own
  row. Under 900 px there is one column with 20 px at the sides. Under 700 px
  the hero shows the Home phone alone. A phone picture is never drawn wider
  than 412 px.
- Links have a thin underline in the `lineStrong` colour, which the pictures
  do not show, so that a link can be told from text without colour.
- The message sentences in the table do not use tabular figures, so each
  fits one line at 1200 px.
- Bangla headings have no negative letter spacing and taller lines.
- `bn.html` uses the app's own Bangla words for its tabs, kinds, categories,
  providers and countries, and Bangla digits for figures. The sample messages
  stay in English, as bKash writes them. Providers of other countries stay in
  Latin letters.

Checked in the desktop app's built-in browser, from the files in `docs/`:
- `index.html` and `bn.html` at 1440, 768 and 390 wide. Both fonts and all
  five pictures loaded, the body does not scroll sideways, nothing runs off
  the side, and no target is under 44 px. At 1440 the content is 1200 wide,
  the hero panel is 760 by 620 and every message in the table is on one line.
  The 1440 and 390 pages were compared by eye with the two pictures in
  `handover/landing/`: same order and same parts, with the differences listed
  above. The built page is taller than the desktop picture, 5830 against
  5198, because of the part-two content.
- `index.html` also at 1280, 1279, 1200, 1190, 1100, 1024, 900, 899, 700, 699
  and 320. The body never scrolls sideways and each change of layout happens
  at its width. `bn.html` also at 1200.
- Keyboard: on `bn.html`, Tab put a 2 px ring, 2 px off, around the hero's
  button.
- Colours: the three sets in `style.css` equal `tokens.json`. Contrast worked
  out from the stylesheet is at least 4.62 to 1 in the light set and 6.25 to
  1 in the dark set and the privacy band.

### The live page: its folder, and a favicon
On 23 December 2026 the owner made the repo public and switched on GitHub
Pages, then said the page looked wrong there, and that it had no favicon.
- The folder. Pages was publishing `main` from `/`, not from `/docs`. The
  address `https://tanzir71.github.io/bengal-ledger/` showed `README.md` in
  GitHub's default theme, and the landing page was one level down, at
  `/docs/`, where it drew as built. Nothing in `docs/` was at fault. With the
  owner's OK, given when asked, the Pages source was set to `main`, `/docs`
  through the GitHub CLI and a build was asked for. The address then answered
  with the page's own title, and `style.css` beside it answered 200.
- The favicon. `07` and its two pictures draw none, so it is the app's mark,
  the block with three bars that stands in the page's top bar. `build.py`
  makes three files from the mark's own bars and from the ink and canvas of
  `tokens.json`: `favicon.svg`, which turns the other way round when the
  browser is dark, as the mark on the page does. `favicon.png`, 48 by 48, for
  browsers that take no SVG. `apple-touch-icon.png`, 180 by 180, with the
  canvas behind it. Both pages link the three with no leading slash, because
  the page is served under the repo's name. One more test in
  `test/site_test.dart`, 11 now: the three links are in both heads, the two
  PNG files have their sizes, and the SVG has the mark's bars, the tokens'
  colours, no script and nothing fetched.

Checked on the live site in the desktop app's built-in browser, which
follows the app's dark setting for pages it loads from the web. The first
two were done at `/docs/`, before the folder was changed, and the third at
the address itself, after it:
- `index.html` at 1440 wide in the dark set, top to foot: both fonts and all
  five pictures came from the site, the body did not scroll sideways, no
  target was under 44 px, and the lowest contrast of any text against what
  is behind it, worked out from the page as drawn, was 6.25 to 1.
- `bn.html` at 390 wide in the dark set: the same four checks, with the same
  results.
- `index.html` at 1440 wide in the light set: the same checks. The lowest
  contrast was 4.62 to 1. Only the top of the page was looked at by eye.
- After the push of `dcba0ca`, Pages built that commit. The address,
  `bn.html` and the three icon files each answered 200. On `bn.html` the
  three links in the head resolved under the repo's name and each file
  loaded as a picture: 48 by 48, the SVG, and 180 by 180. The icon in a
  browser's own tab strip was not looked at: the built-in browser shows
  none.

### Two tests brought on screen
- M5: "I spent it" and "I moved it" on screen 09 were tested by writing the
  entry to the database. Two tests in `test/m5_balance_check_test.dart` now
  tap the answer and then Save on screen 10. They check that the entry is on
  the gap's account, of the fixture's `gap.amountMinor`, between the two
  times of `expect.gap`, and that no gap is left open.
- M15: a test in `test/m15_savings_credit_work_test.dart` taps All, Personal
  and Work on Home, on the Ledger and on Reports. Before anything is for
  work, no chips are shown. On Home the total follows the chip: the week's
  `totalBalanceMinor`, the till's printed balance, and their sum. On the
  Ledger the rows follow it. The screens are held under a builder that
  listens to the store, as the app's shell holds its tabs.

### Not built, or weaker than the handover asks
Nothing is listed here now. The four items that stood here are done: search
in Bangla, version 1 data read again, the purse chips tapped on screen, and
the two gap answers saved on screen 10. Each has its section above.

### Checks not run
- The landing page was not opened in a second browser, on a phone or with
  a screen reader. The dark setting, which stood here, was checked on the
  live site: see "The live page: its folder, and a favicon".
- A phone. Nothing here was run on a device or an emulator. The Kotlin
  channels (the PDF, the proof source, the messages app) compile in the
  release build and are tested through fakes only.
- `pwsh tool/verify.ps1 -AfterPush` on `d9b916d` failed at step 2 with the M8
  timing failure above. `git status --porcelain` and
  `git rev-list origin/main..HEAD` both printed nothing after that push. With
  the waits fixed, the gate passed on the tree of the next commit, before it
  was made: `VERIFY PASS: analyze=ok; tests=192 (min=192); apk=ok;
  zipalign=ok; perms=[android.permission.READ_SMS,
  android.permission.USE_BIOMETRIC,
  bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION];
  fixtures=ok; afterPush=skipped (no -AfterPush)`. After the push of
  `a73eac8`, `pwsh tool/verify.ps1 -AfterPush` passed: `VERIFY PASS:
  analyze=ok; tests=192 (min=192); apk=ok; zipalign=ok;
  perms=[android.permission.READ_SMS, android.permission.USE_BIOMETRIC,
  bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION];
  fixtures=ok; afterPush=ok`.
- The gate passed on the tree of `ed52d01` before it was committed, with 195
  tests. `-AfterPush` was not run on that commit.
- After the push of `b5e5860`, `pwsh tool/verify.ps1 -AfterPush` passed:
  `VERIFY PASS: analyze=ok; tests=204 (min=204); apk=ok; zipalign=ok;
  perms=[android.permission.READ_SMS, android.permission.USE_BIOMETRIC,
  bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION];
  fixtures=ok; afterPush=ok`. The commit after it changes this file only,
  to record that line and the commit's id. The gate was not run again on it.
- The gate passed on the tree of the commit that closed the four items and
  rebuilt the landing page, before it was made: `VERIFY PASS: analyze=ok;
  tests=227 (min=227); apk=ok; zipalign=ok;
  perms=[android.permission.READ_SMS, android.permission.USE_BIOMETRIC,
  bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION];
  fixtures=ok; afterPush=skipped (no -AfterPush)`. That commit is `fc2355b`.
  After its push, `pwsh tool/verify.ps1 -AfterPush` passed: `VERIFY PASS:
  analyze=ok; tests=227 (min=227); apk=ok; zipalign=ok;
  perms=[android.permission.READ_SMS, android.permission.USE_BIOMETRIC,
  bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION];
  fixtures=ok; afterPush=ok`. The commit after it changes this file only, to
  record that line and the commit's id.
- The gate on the tree with the favicon failed once at step 2. One test
  failed: `test/ingest_speed_test.dart` took 44929 ms against its limit of
  30000. Another program, a video render that this work did not start, held
  the processor at 100 per cent. Run alone under that load the test took
  17021 ms. Nothing was changed for it. Once the render had ended the gate
  passed, with that test at 20010 ms: `VERIFY PASS: analyze=ok; tests=228
  (min=228); apk=ok; zipalign=ok; perms=[android.permission.READ_SMS,
  android.permission.USE_BIOMETRIC,
  bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION];
  fixtures=ok; afterPush=skipped (no -AfterPush)`. That commit is `dcba0ca`.
  After its push, `pwsh tool/verify.ps1 -AfterPush` failed once more at the
  same test, at 31549 ms, and passed on the next run, with the test at
  18860 ms: `VERIFY PASS: analyze=ok; tests=228 (min=228); apk=ok;
  zipalign=ok; perms=[android.permission.READ_SMS,
  android.permission.USE_BIOMETRIC,
  bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION];
  fixtures=ok; afterPush=ok`. In the gate runs before that day the test took
  about 12000 ms. Nothing under `lib/` or `android/` differs between those
  runs and these, so the time follows what else the machine is doing. The
  commit after `dcba0ca` changes this file only.
- The statement screen's file picker, the share sheet and the inbox are the
  phone's own. Tests reach them through fakes or stop at their edge.

## Layouts and countries left out
- No built-in layout fails a sample. `test/markets_test.dart` checks every
  sample in `handover/data/markets.json` against its `expect`, and
  `test/reader_test.dart` checks the Bangladesh layouts in `04`.
- Pakistan and the Philippines ship as learning. The fixture gives them no
  providers, so they have no built-in layouts. Their messages go through the
  general reader and "Teach a message".
- India, Kenya, Nigeria and South Africa ship as proving: read, and asked
  about until three balances in a row agree.

## Not done, needs a person
- Release signing: `android/key.properties` and a keystore, which only the owner has.
  The APK and the bundle built in M18 are signed with the debug key. Neither
  may be published or uploaded. Build both again once the key is in place.
- The build warns that Flutter will soon stop supporting Kotlin 2.4.10 and
  asks for 2.4.20 or newer. It is a warning, not an error, so the version was
  left alone.
- A release with the signed `bengal-ledger.apk`, then `RELEASED` in `docs/build.py`.
- `bn.html`: a read by a Bangla speaker. All of its wording was written new
  in M18. The same reader should see the Bangla strings added in M18: the
  search words, the line about what the update changed, and the screen that
  says the old ledger is safe.
- A decision, before the first public release, on the app id and the signing
  key. Google is tying each app id to its developer and key, so both are hard
  to change later. Version 1 on the owner's phone can only be updated by a
  build signed with the same key.
- Google's developer verification for that app id and key. The research
  behind this handover says it is required in the first countries from
  September 2026 and everywhere during 2027. Check the dates.
- Google Play: an account, the listing from `play/listing.md`, the permissions
  form for `READ_SMS`, and the upload of the bundle. Then `PLAY_URL` in
  `docs/build.py`.
- A test on a real phone in each country, on Android 15 or newer, of both
  installs: from Play, and from the APK. The APK path is where Android may
  refuse SMS access or Play Protect may refuse the install. Samsung, Xiaomi
  and Tecno or Infinix phones are the common ones in these countries.
- Real messages. Every sample outside Bangladesh is made up from public
  examples. Twenty real messages per provider, with names and numbers
  removed, would confirm each layout. Pakistan and the Philippines have none.
- Real statement files, from bKash, one bank and M-PESA, to confirm how the
  columns are guessed.
- The share-from-messages path, tried once on a phone.
