# 03. Architecture

## Build tools
Checked on this machine on 22 December 2026, on a clean copy of commit
`12e43c0`, with Flutter 3.50.1 and the Android SDK that is installed here:

- As committed, `flutter build apk` fails. Flutter says the Gradle version
  (9.1.0) is lower than its minimum of 9.3.1, and then the same for the
  Android Gradle Plugin (9.0.1, minimum 9.1.1).
- With Gradle 9.3.1 and Android Gradle Plugin 9.1.1, and the Kotlin line left
  as it is, a release APK builds. Its permissions are `READ_SMS` and the app's
  own `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`. `minSdk` is 24, `targetSdk`
  is 36, and `zipalign -c -P 16 4` passes.

So M0 begins with exactly these two edits, in a commit of their own:
- `android/gradle/wrapper/gradle-wrapper.properties`: `gradle-9.3.1-all.zip`
- `android/settings.gradle.kts`: `com.android.application` version `9.1.1`

Raise nothing else. Flutter prints "will soon be dropped" warnings for these
versions. Leave them. Do not upgrade Flutter. The first build also rewrites
`pubspec.lock` and `analysis_options.yaml`. Commit what it writes with the two
edits. If a later build refuses a version, raise that one thing to the lowest
version the error names, in a commit of its own, and note it in PROGRESS.md.

In `android/app/build.gradle.kts`:
- Write `minSdk = 24` and `targetSdk = 36` as numbers, in place of Flutter's
  defaults. Android 17 holds back, for three hours, SMS that carry a code from
  apps that target 37, and nobody has shown how it decides. The target stays
  at 36. Google Play accepts 36.
- The release build type points at the release key. With no
  `android/key.properties`, sign with the debug key so the check build works:
  `signingConfig = if (keystorePropertiesFile.exists()) signingConfigs.getByName("release") else signingConfigs.getByName("debug")`.
  A build signed this way is for checks only and is never published.

## Packages
Keep `sqflite`, `path_provider`, `permission_handler`, `flutter_sms_inbox`,
`csv`, `intl`, and `sqflite_common_ffi` for tests. Remove `google_fonts`.
Add `local_auth`, `share_plus`, `file_picker`, `cryptography`, `crypto` and
`flutter_localizations`. Use what `flutter pub add` resolves and record it. If
one fails to build, use the platform API through a small Kotlin channel
instead. State: one `LedgerStore extends ChangeNotifier` with
`ListenableBuilder`. No other state or routing package.

- Write `flutter_sms_inbox: 1.0.4` with no caret. That is the version in
  `pubspec.lock`, the one the owner tested. Version 1.0.5 is reported to stop
  every read at the newest 1,000 messages. That report was not tested here.
- Your knowledge of package versions and their APIs may be a year old. Do not
  write either from memory. Run `flutter pub add`, then read the package's own
  source in the pub cache, or use the Dart and Flutter tools if the plugin is
  installed.
- No package that brings a network library into the release build. After
  adding any package, run verify. The permission check is the judge.
- Part two needs no new package. For XLSX statements `excel_community` may be
  added if it resolves and builds. If not, statements are CSV only.

## Folders
```text
lib/
  app/        main widget, routes, tokens, theme, strings (en, bn)
  data/       database, migration, repositories
  parsing/    message reader, general reader, templates (pure Dart)
    packs/    one folder per country: bd/ in part one, then in/ ke/ ng/ za/
  ledger/     pairing, balance check, balance history, totals, reports,
              recurring, dues (pure Dart)
  files/      statement, csv, backup, statement import
  platform/   inbox source, proof source: an interface, the real one, a fake
  widgets/    shared parts from 05-design.md
  screens/    one file per screen
```
`parsing/` and `ledger/` import neither Flutter nor sqflite, so they test fast.
Only `parsing/packs/` may name a provider, a sender id or a currency sign.

## Android
- Main manifest: `READ_SMS`, `USE_BIOMETRIC`, `android:allowBackup="false"`,
  and `dataExtractionRules` that exclude everything from cloud backup and
  device transfer.
- `src/release/AndroidManifest.xml`: remove `INTERNET` and
  `ACCESS_NETWORK_STATE` with `tools:node="remove"`, so no package can add
  them. Debug and profile keep `INTERNET` for Flutter's tools.
- **The release APK may hold these permissions and no others:** `READ_SMS`,
  `USE_BIOMETRIC`, and
  `bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`. Verify
  fails on any other name. If a package adds one, remove it in the release
  manifest or drop the package.
- Never add `RECEIVE_SMS`, `SEND_SMS`, a notification listener, an
  accessibility service, `CAMERA`, `QUERY_ALL_PACKAGES`, a background service
  or a boot receiver. Google Play Protect blocks the install of an app from a
  browser when it holds SMS, notification or accessibility access, in many of
  the countries this app is for. `READ_SMS` is the one the product needs. The
  others would only make that worse.
- `MainActivity` extends `FlutterFragmentActivity` (needed by `local_auth`).
- `FLAG_SECURE` while the app is locked or amounts are hidden.

## Database, version 5
Same file, `bengal_ledger.db`. Money is `INTEGER` in minor units (paisa, cents,
kobo). Every currency in the list has two decimals. Times are epoch
milliseconds. Foreign keys on. The columns part two needs are here from the
start, so there is one migration and no version 6.

```sql
accounts(id, provider, mask, name,
         type,                                  -- bank | wallet | card | cash | savings | credit
         currency, state,                       -- active | asked | not_mine | closed
         opening_minor, opening_at, sort,
         purse,                                 -- personal | work
         balance_step_minor)                    -- 1, or 100 where the bank rounds
                                                -- UNIQUE(provider, mask)
messages(id, fingerprint UNIQUE, sender, body, received_at,
         state,                                 -- booked | review | notice | not_confirmed | not_counted
         origin,                                -- inbox | shared | pasted | statement
         layout, stated_balance_minor, account_id)
entries(id, kind, amount_minor, fee_minor, currency, account_id, to_account_id,
        person_id, party, category, occurred_at, reference, note,
        source,                                 -- sms | hand | gap | old | statement
        purse,                                  -- personal | work
        parent_id, deleted_at, created_at, updated_at)
entry_messages(entry_id, message_id)            -- one transfer can have two
people(id, name, number, default_kind, default_category)
rules(id, provider, sender, layout, party, kind, category, person_id, uses, created_at)
checks(id, account_id, from_message_id, to_message_id, gap_minor,
       state, entry_id)                         -- ok | open | explained | left
plans(id, party, category, kind, amount_minor, amount_varies,
      rhythm, next_at, state, source)           -- found | hand; active | paused | done
layouts(id, country, provider, sender, template, kind, direction,
        origin,                                 -- pack | taught | file
        state,                                  -- tested | proving | proved | off
        agreed, safe_copy, created_at)
questions(id, kind,                             -- charge_higher | paid_twice | price_changed
          entry_id, other_entry_id,
          state, created_at)                    -- open | fine | acted
settings(key PRIMARY KEY, value)
```
`kind`: income, spend, move, saving, refund, lent, paid_back, borrowed,
repaid. Index `entries(occurred_at)`, `entries(account_id, occurred_at)`,
`entries(person_id)`, `entries(account_id, reference)`,
`messages(account_id, received_at)`.

A sub-account with no number of its own (Pochi, M-Shwari, Fuliza) uses its name
as `mask`. A credit account's balance is what is owed. `layouts` holds a row
for every layout: pack layouts are written at first run with their state, and
only their `state` and `agreed` change afterwards. Part one writes the
Bangladesh rows as `tested` and never reads the table for anything else.

**Fingerprint** is SHA-256 of sender, received time in milliseconds and body.
It replaces the old date, amount and sender test. For a pasted or shared
message and for a statement row it is SHA-256 of the origin and the body. A
deleted entry keeps its message row, so it never comes back. "Clear deleted"
removes the entry and the message body and keeps the fingerprint.

**What is stored.** Only messages that are booked, in review, notices, or held
as not confirmed. Codes, offers and personal messages are read in memory and
never written. First run counts them only to show the number skipped. Keep
three counters in `settings`: messages read, kept, and not kept.

**Balance history** is worked out, not stored. For a bank or wallet it is a list
of steps: every printed balance at its time, and entries without one applied in
between. A gap drops halfway between its two messages. Cash is its opening
amount plus and minus entries. The total is the sum of the steps of the bank,
wallet and cash accounts.
Cache it per account and drop the cache when an entry in that account changes.

**Splitting** makes child entries with `parent_id`. The parent stops counting
and the children must add up to it exactly.

## Moving version 1 data
In one transaction, after copying the file to `bengal_ledger_v4_backup.db`:
1. Each `transactions` row with `source = 'sms'` and a `description` is run
   through the new reader. If it is understood, it becomes a message and an
   entry. If not, it becomes an entry with `source = 'old'` that keeps its
   amount and type.
2. Rows without a body (erased by fault 1) and `manual_cod` rows become
   entries, cash account, `source = 'old'` or `'hand'`.
3. `is_deleted = 1` becomes `deleted_at`, and still blocks a re-import.
4. A changed `vendor_or_website` or `notes` wins over what the reader finds.
5. `custom_senders` become accounts in state `asked`.
6. On the next scan, an inbox message that matches an old row by sender, date
   and time attaches to that row instead of making a new one.
7. Version 1's figures were tested and are trusted. If the new reader finds a
   different amount for a row, keep the old amount and put the message in Review. If
   only the kind or direction changes, for a reason in the table in `04`, change it
   and count it. After the update, show once: "12 entries are now counted as your own
   money moving, 3 as refunds", with a link to them in the ledger.
If any step throws, roll back, keep version 4 untouched, and show "Your old
ledger is safe. This update could not read it." with an option to export it.

## Reading the inbox
All inbox reading goes through one interface, `InboxSource`, with one method:
a page of messages, newest first, given a start and a count. The real one
wraps `flutter_sms_inbox`. Tests and demo mode use a fake that serves a list.
No other file imports the SMS package. If the package ever has to go, only
this one class changes.

On open and on resume: ask for 200 messages at a time, newest first, and stop
at the first page made up only of messages at or before the last read time.
First run reads everything, off the first frame, with a count on screen. Save
the last read time only after the batch is committed.

If SMS is refused, or refused for good because Android restricts apps
installed from outside the Play Store, show screen 02. Everything else works
with cash only, and in part two with shared, pasted and statement entries.

## Files
- **PDF**: draw with Android's `PdfDocument` and `StaticLayout` through a
  Kotlin channel. Dart PDF packages do not shape Bangla letters correctly.
  A4, bundled font, page numbers.
- **Spreadsheet**: CSV with a UTF-8 byte order mark so Bangla opens properly.
  Prefix any text cell that starts with `=`, `+`, `-` or `@` with an
  apostrophe, because party names come from messages.
- **Saving**: `file_picker` save dialog. **Sharing**: `share_plus`.
- **Backup** (`.bledger`): a header with format version, salt, nonce and key
  settings, then all tables as JSON, gzipped and encrypted with AES-256-GCM.
  Key from the passphrase with Argon2id. Restore checks the format, decrypts
  fully before touching anything, copies the present database, then replaces
  it in one transaction. A forgotten passphrase cannot be recovered. Say so
  before the user sets one.

# Part two

## Packs and layouts
A pack is Dart code in `lib/parsing/packs/<country>/`, behind the interface in
`04`. `data/markets.json` lists what each pack must hold: currency, signs, the
sign to show, grouping, the month the year starts, providers with their sender
ids, `trust`, and the `leftOut` lines. Copy those values into the packs and
test that they match the file.

A taught layout and a layout from a file are data, not code: a row in
`layouts` with a template (`04`, "Teaching a layout"). One class reads any
template. A layout file is JSON with the extension `.blpack`:

```json
{"format": 1, "country": "bd", "sender": "ABCBANK", "kind": "spend",
 "direction": "out",
 "template": "Your A/C {account} debited Tk {amount} at {party} on {date}. Avl Bal Tk {balance}. Ref {reference}",
 "safeCopy": "Your A/C 0000***00 debited Tk 0,000.00 at NAME on 00-Dec-00. Avl Bal Tk 0,000.00. Ref 000000"}
```
Refuse a file with another format number, a template with no `{amount}` or
with fewer than three fixed words, or one longer than 2,000 characters. Show the safe copy and the sender before the
user accepts it. A layout from a file can only make entries that wait as
proving. It cannot change, hide or delete anything.

## Share and paste
One intent filter on `MainActivity`: `android.intent.action.SEND` with
`text/plain`. It needs no permission. The text goes to the same code as a
pasted message (`04`). Paste is offered on screen 09, on Review when it is
empty, and in Settings under "Other ways in".

## Statement import
`file_picker` opens a CSV. Parse it with `csv`, in memory, off the main
isolate. Each row that is kept is stored as a message with origin `statement`,
with the row as its body, so checks and "the original message" on screen 07
keep working. Rules are in `04`. PDF statements are not built. Do not add a
PDF reader.

## What this app can do
One Kotlin channel, `bengalledger/proof`, with one method that returns:
- `requestedPermissions` from `PackageManager.getPackageInfo` with
  `GET_PERMISSIONS`
- `versionName`
- the SHA-256 of the first signing certificate, from `GET_SIGNING_CERTIFICATES`

It reads only this app's own package, which needs no permission. Dart sees it
through a `ProofSource` interface with a fake for tests and demo mode. The
screen maps known names to plain words and lists any other name as it is. It
never hides one.

## Shortcut
A static shortcut in `res/xml/shortcuts.xml`, "Add an entry", that opens
screen 10. No permission.

## Google Play
Play is a second way to install, beside the APK on the release page. The app
qualifies under Play's exception for apps whose core use is managing money
from SMS, as long as the messages never leave the phone, which the missing
internet permission proves. M18 builds the bundle (`flutter build appbundle
--release`) and writes the listing text and the answer for the permissions
form into `play/`. Sending it to Google is a person's step.
