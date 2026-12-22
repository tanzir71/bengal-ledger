# Bengal Ledger

An Android app that turns the payment SMS already on a phone into a ledger.
It is for people in countries where the SMS is the payment record. Nothing
leaves the phone: the release build has no internet permission.

Version 2.1.0. Flutter, Android 7 or newer, `bengalledger.offline.sms`.

## What it reads

| Country | State | Senders |
|---|---|---|
| Bangladesh | Tested | bKash, Nagad, Pathao Pay, DBBL, EBL, City Bank and AMEX, Al-Arafah, Midland |
| India | Reads, and asks first | HDFC Bank, State Bank of India, Axis Bank |
| Kenya | Reads, and asks first | M-PESA, Airtel Money, KCB, Equity Bank, Co-operative Bank |
| Nigeria | Reads, and asks first | GTBank, Zenith Bank, Moniepoint, OPay |
| South Africa | Reads, and asks first | FNB, Absa, Capitec |
| Pakistan, the Philippines | Learning | none yet. You teach it a message |

"Reads, and asks first" means the app asks "Is this right?" before it counts
an entry, until three printed balances in a row agree with its own sum. A
message it does not know can be taught once, by tapping the amount, the
balance, the name and the reference.

Verification codes, offers and personal messages are never saved.

## What it does

- **Checks every printed balance.** The balance a message prints is the truth
  for its account. When the sum does not follow, the app shows the gap and
  asks what happened. It never smooths it over.
- **Knows your own money.** A move between your own accounts is not spending.
  Both messages of a transfer become one entry.
- **Holds what is not confirmed.** A message from a phone number, or one whose
  balance does not follow, waits in Review and changes no total.
- **Points out what is worth a look.** A charge higher than usual, the same
  payment twice within ten minutes, a bill whose price changed. It drafts a
  short note to the provider with the references and times.
- **Works without SMS access.** Add an entry by hand, share a message from the
  messages app, paste one, or bring in a CSV statement.
- **Savings, credit and work.** Savings and money you owe are kept apart from
  what you have. Entries can be marked personal or work.
- **Reports.** Cash flow, spending, trend, the year, the balance on any date,
  people and dues, what is coming up, search in plain words.
- **Statements.** A PDF or a spreadsheet, made on the phone.
- **Your data.** An encrypted backup file, a lock with the phone's own
  fingerprint or PIN, hidden amounts, undo for every delete. English and
  Bangla, light and dark.

## Check it yourself

Open Settings, then "What this app can do". The screen asks Android for the
app's permissions and its signing certificate each time it opens, and shows
them as Android reports them. The release build holds `READ_SMS`,
`USE_BIOMETRIC` and the app's own receiver permission, and no others.
Cloud backup and device transfer are switched off.

## Build

```text
flutter pub get
flutter run --dart-define=DEMO=true    the made-up demo month
flutter test                           all tests
pwsh tool/verify.ps1                   the gate: analyze, tests, release build, permissions
```

The gate fails if the release APK holds any permission outside the three
above. `flutter build appbundle --release` makes the bundle for Google Play.

## Release

The release build signs with `android/key.properties` when that file exists.
Without it the build is signed with the debug key and is for checks only. It
is never published. The file and the keystore stay out of git.

- `play/listing.md` holds the Play Store text and the answer for the
  permissions form.
- `docs/` is the landing page, built by `docs/build.py`. It loads nothing
  from any other server.
- `handover/` holds the product, architecture and design notes, the fixtures
  the tests load, and `PROGRESS.md` with the state of the work.

All names, numbers and messages in the tests and pictures are made up.
