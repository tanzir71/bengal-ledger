# 01. Current state

Read at commit `12e43c0` on 22 December 2026. With Flutter 3.50.1 on this
machine, `flutter analyze` gives 34 notices and no errors (it exits 0 only
with `--no-fatal-infos`), and the single smoke test passes.
`flutter build apk --release` fails as committed and passes after the two
edits in `03`. That was tried on a clean copy outside the repo, so the repo
still holds the old versions. The APK from that copy holds `READ_SMS` and no
network permission. The owner has tested this version on a phone and reports
that it works (22 December 2026). No check behind this handover used a phone.

About 2,100 lines: `lib/main.dart` (named routes), `lib/theme.dart`,
`lib/database_helper.dart` (sqflite, schema version 4),
`lib/services/sms_service.dart`, `lib/services/export_service.dart`, eight
screens in `lib/screens/`, one card widget. State is `setState`.

## What already works, and must keep working
- Reading the whole inbox after the SMS permission is given, from any sender.
- Finding the amount in taka messages, with either comma style.
- Income or expense for plain "received" and "credited" against "paid", "sent"
  and "debited".
- Custom senders: every message from them is recorded.
- Scanning again without adding the same message twice.
- Adding, editing, searching, deleting and restoring entries, monthly views, seven
  currencies, and CSV export.

The only automated test is one smoke test that opens the app. **No test covers
SMS reading**, so M2 starts by writing tests for what the current code does.

## Fixes on a working app

These were found by reading the code, not by seeing the app fail. Several need a
certain message or a certain order of steps to show up, so ordinary testing can
miss them. Fix each in the milestone shown and add a test that would have caught
it.

| # | What the code does | Where | Fix in |
|---|---|---|---|
| 1 | Editing an SMS entry erases its message and account. `_save` builds a new `AppTransaction` without `description` or `fromAccount`, then writes it over the row. | `cod_entry_screen.dart` | M1 |
| 2 | Deleted entries come back. The scan compares only with entries that are not deleted, so the next scan adds them again. | `sms_service.dart` | M1 |
| 3 | Real payments are dropped. Two payments of the same amount from the same sender on one day count as duplicates, for example two recharges of 50. | `sms_service.dart` | M1 |
| 4 | Offers and prices become expenses. The amount pattern accepts any number after words like "for", "with" or "by", so "Buy 5GB for Tk 99" is an expense of 99. | `sms_service.dart` | M2 |
| 5 | Direction is guessed from one word anywhere in the message. "Received recharge request" (money out) counts as income. | `sms_service.dart` | M2 |
| 6 | Moving your own money counts as spending or income. Bank to bKash counts twice. Cash out and ATM withdrawals count as spent. | whole model | M2 |
| 7 | "Current Balance" is income minus expense in the period, not a balance. | `dashboard_screen.dart` | M4 |
| 8 | The add form shows no date field, so nothing can be entered for another day. | `cod_entry_screen.dart` | M4 |
| 9 | Changing country relabels old totals. Sums ignore the currency stored on each row. | `database_helper.dart` | M1 |
| 10 | Money is a `double`. | everywhere | M1 |
| 11 | CSV goes to the app's own folder under `Android/data`, which recent Android versions hide from most file apps. | `export_service.dart` | M7 |
| 12 | Android's automatic backup is not turned off (`allowBackup` defaults to true), so the database, with its SMS text, can be copied to the user's Google account. That breaks the promise that data stays on the phone. | `AndroidManifest.xml` | M0 |
| 13 | `google_fonts` fetches Inter over the network. Release builds have no internet permission, so they never get it and fall back to the system font. | `theme.dart` | M0 |
| 14 | Every scan reads the whole inbox. | `sms_service.dart` | M2 |
| 15 | The app does not build with the Flutter on this machine: Gradle 9.1.0 and Android Gradle Plugin 9.0.1 are below Flutter 3.50's minimums. | `android/` | M0 |
| 16 | A release build needs `android/key.properties`. Without it there is no key to sign with, so no check build. | `android/app/build.gradle.kts` | M0 |
| 17 | `minSdk` and `targetSdk` follow Flutter's defaults (24 and 36 today), so a Flutter update can change them unseen. | `android/app/build.gradle.kts` | M0 |
| 18 | Provider names, sender ids and the taka signs are spread through the reader, so no other country can be added cleanly. | `sms_service.dart` | M2 |

Also remove the unused `com/example/bengal_ledger/MainActivity.kt`. Keep the
application id `bengalledger.offline.sms`, so the update installs over
version 1 and its data survives.

## Keep
The seven countries and currencies, custom senders (they become accounts),
soft delete and restore, CSV export, and entries for cash on delivery. The
seven countries are in `lib/models/country_currency.dart`: Bangladesh, India,
Pakistan, the Philippines, Nigeria, Kenya and South Africa. Part two gives
each of them a pack (`02`, feature 13).

iOS, web, Windows, macOS and Linux folders are the Flutter defaults. SMS works
on Android only. Leave those folders alone.
