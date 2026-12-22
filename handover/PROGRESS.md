# Progress

Update after every milestone. States: todo, doing, done, skipped (say why).
"Tests" is the number `flutter test` reports as passed. The gate reads the
largest number in that column and fails if the count has fallen below it.

Next action: start M10 (Landing page).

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
| M9 Bangla, dark, release | done | | 69 | `APK permissions: android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` / `VERIFY PASS: analyze=ok; tests=69 (min=64); apk=ok; zipalign=ok; perms=[android.permission.READ_SMS, android.permission.USE_BIOMETRIC, bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION]; fixtures=ok; afterPush=skipped (no -AfterPush)` | Bumped `pubspec.yaml` to `2.0.0+4`, rewrote `README.md` for v2.0.0, added `test/m9_bangla_dark_release_test.dart` verifying 100% en/bn string parity + cash `"হাতে"` + no forbidden words, WCAG AA contrast across light & dark token pairs, 20,000 synthetic messages parsed in < 30s (< 1s actual), lazy `ListView.builder` scrolling on 1,000 entries, and all 23 Part One goldens (`01`–`23`, adding `18_home_bangla.png` and `19_home_dark.png`). Release signing & GitHub release `v2.0.0`: not run (`android/key.properties` absent; left under "Not done, needs a person", no debug build published). Add M9 commit id in M10. |
| M10 Landing page | todo | | | | |

## Part two, version 2.1.0

| Milestone | State | Commit | Tests | Checks run and result | Decisions and anything not done |
|---|---|---|---|---|---|
| M11 Countries | todo | | | | |
| M12 Teach a message | todo | | | | |
| M13 Not confirmed | todo | | | | |
| M14 Other ways in | todo | | | | |
| M15 Savings, credit, work | todo | | | | |
| M16 Worth a look | todo | | | | |
| M17 The year, and days covered | todo | | | | |
| M18 What this app can do, and release | todo | | | | |

## Layouts and countries left out
List every layout that fell back to Review, and every country shipped as
learning, with the sample that would not pass.

## Not done, needs a person
- Release signing: `android/key.properties` and a keystore, which only the owner has.
- Making the repo public, then switching on GitHub Pages from `main`, `/docs`.
- A release with the signed `bengal-ledger.apk`, then `RELEASED` in `docs/build.py`.
- `bn.html`: a read by a Bangla speaker.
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
