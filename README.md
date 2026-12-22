# Bengal Ledger

An offline Android ledger app built in Flutter that reads payment SMS messages on your phone and turns them into a reconciled financial record. Nothing leaves the phone: the release APK has no `INTERNET` permission.

## What it does (v2.0.0)

- **Offline by proof**: strips `INTERNET` and `ACCESS_NETWORK_STATE` in the release manifest, disables Android cloud backup and device transfer (`allowBackup="false"`), and keeps only `READ_SMS`, `USE_BIOMETRIC`, and the app's own dynamic receiver permission.
- **Reads payment SMS accurately**: parses amounts in integer minor units (paisa, no floating point), fees, references, and printed balances across 8 Bangladesh providers (bKash, Nagad, Pathao Pay, DBBL, BRAC Bank, City Bank, Islami Bank, EBL) plus a general fallback reader. Skips OTPs, offers, and personal messages without storing them.
- **Printed balances are truth**: checks every account's printed balances against entries, joins transfers between your own accounts so moving money never counts as spending, and flags any unexplained gap with guided resolution (spent, moved, pasted missing SMS, or left as not explained).
- **Review queue**: asks plain questions when a message is ambiguous, with "Remember for next time" rules that can be inspected or deleted later.
- **People and coming up**: tracks open dues (owed to you / you owe, including shop tabs), upcoming repeating bills and savings, and expected cash-on-delivery parcels.
- **Reports, search, and statements**: reconciled Cash flow (with bridge chart and same-days-last-month comparison), Spending by group, multi-month Trend, plain-phrase Search (`pathao over 300`, `in november`, `cash`, `moved`), UTF-8 BOM CSV with formula-injection protection, and A4 Bangla PDF statements drawn natively through Android's `PdfDocument` + `StaticLayout`.
- **Your data**: encrypted `.bledger` backups (Argon2id + AES-256-GCM + gzip) with atomic restore, biometric/device app lock, `FLAG_SECURE` when locked or hiding amounts, soft delete with Undo and Clear deleted (keeping message fingerprints so deleted SMS never return).
- **English and Bangla, light and dark**: full Bangla localization with bundled static Anek Bangla and Anek Latin fonts (zero network font downloads).

## Tech stack

- Flutter 3.50.1 (Dart 3.14.0), single `ChangeNotifier` store (`LedgerStore`), pure-Dart parsing (`lib/parsing/`) and ledger (`lib/ledger/`) layers.
- SQLite Schema 5 via `sqflite` (`sqflite_common_ffi` in tests), `flutter_sms_inbox: 1.0.4` behind one `InboxSource` interface, `cryptography` (Argon2id + AES-256-GCM), `local_auth`, `file_picker`, `share_plus`, `csv`, `intl`, `crypto`.
- Native Kotlin channels in `MainActivity.kt` for Bangla PDF generation, `FLAG_SECURE`, proof inspection, and share intents.

## Getting started

```bash
flutter pub get
flutter run --dart-define=DEMO=true
```

Run the full verification gate (analyze, all unit/widget/golden tests, release APK build, `aapt dump permissions`, `zipalign -c -P 16 4`, fixture checks):

```powershell
pwsh tool/verify.ps1
```

## Release builds

`android/app/build.gradle.kts` reads release signing credentials from `android/key.properties` when present, falling back to the debug key for local verification builds only. Keep `android/key.properties` and any release keystore out of version control.
