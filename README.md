# Bengal Ledger

An offline Flutter app that reads transaction SMS messages on your phone and turns them into a clean, searchable ledger. Data stays in a local SQLite database; the app has no backend and no network code. Defaults to Bangladesh (BDT), with six other currencies available.

## Features

- Scans the SMS inbox (Android `READ_SMS` permission, requested at runtime) and parses amounts from messages such as bank, mobile-wallet and cash-on-delivery notices.
- Classifies each message as income or expense from keywords such as "received", "cash in" and "credited".
- Skips duplicates on re-scan using date, amount and sender.
- Lets you add custom senders that are always treated as transactions.
- Manual entry and editing of transactions, including cash on delivery.
- Monthly views, search, and soft delete with a Deleted Transactions screen to restore items.
- CSV export, optionally filtered by date range.
- Country and currency setting: Bangladesh (BDT), India (INR), Pakistan (PKR), Philippines (PHP), Nigeria (NGN), Kenya (KES) and South Africa (ZAR).

## Tech stack

Flutter (Dart SDK 3.x) with `sqflite` for storage, `flutter_sms_inbox` and `permission_handler` for SMS access, `csv` for export, `intl` and `google_fonts`. SMS reading works on Android only. The repository also contains the default Flutter platform folders for iOS, web, Windows, macOS and Linux.

## Getting started

Prerequisites: the Flutter SDK and an Android device or emulator with SMS messages.

```bash
flutter pub get
flutter run
```

Run the tests with `flutter test`. The suite is currently a single widget smoke test.

## Usage

1. Open Settings and choose your country and currency.
2. Optionally add custom SMS senders to always treat as transactions.
3. Grant the SMS permission when asked and scan from the dashboard. New transactions are added and duplicates are skipped.
4. Review, search, edit or delete entries, and export them to CSV from Settings.

## Release builds

`android/app/build.gradle.kts` reads release signing details from `android/key.properties` if that file exists. Keep that file and your keystore out of version control.
