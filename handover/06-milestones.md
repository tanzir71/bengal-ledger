# 06. Milestones

In order. After each: run the checks, update `PROGRESS.md`, commit as
`M<n>: <title>`, push to `main`. The app must open and keep its data at the end
of every milestone. Fallbacks are for after three failed tries.

M0 to M10 are part one and end with version 2.0.0. M11 to M18 are part two and
end with version 2.1.0. Do not start M11 until M10 is done. One milestone is
one sitting: start each in a new conversation, read `AGENTS.md` and
`PROGRESS.md` first, and trust the repo over your memory of earlier work.

## The gate
`tool/verify.ps1` (and `tool/verify.sh`) is written in M0 and is the only
judge of "done". It runs, in order, and stops at the first failure:

1. `flutter analyze --no-fatal-infos` exits 0. Today the app gives 34 notices
   and no errors.
2. `flutter test` passes, and the number of tests is not lower than the last
   number written in `PROGRESS.md`.
3. `flutter build apk --release` succeeds. This machine has the Android SDK,
   so this check is required here. "Not run" is accepted only on a machine
   where `flutter doctor` shows no Android toolchain.
4. `aapt dump permissions` on the APK lists only the three names in `03`.
5. `zipalign -c -P 16 4` passes on the APK.
6. Nothing under `handover/data/` or `test/baseline/` has changed since the
   commit that added it: `git diff --quiet <that commit> HEAD -- <path>`, and
   `git status --porcelain <path>` is empty.
7. `git status --porcelain` is empty and `git rev-list origin/main..HEAD` is
   empty, when verify is run with `-AfterPush`.

A milestone is done when verify passes and its own checks below pass. Paste
verify's last lines into `PROGRESS.md`. A summary you wrote is not a result.

Never edit a file in `handover/data/` or `test/baseline/`, never delete, skip
or weaken a test to get green, and never write an expected value that you took
from your own code's output. If a fixture looks wrong, say so in `PROGRESS.md`,
take the fallback and go on.

## M0. Safety
- First, the build tools, in a commit of their own: the two edits in `03`
  under "Build tools", the debug-key fallback, `minSdk = 24` and
  `targetSdk = 36`. Run `flutter build apk --release` and see it pass before
  anything else. Commit what the build rewrites.
- Add `NOTICE.md`, bundle the two fonts and `OFL.txt`, remove `google_fonts`.
- Backup off, data extraction rules, release manifest that removes network
  permissions, delete the spare `MainActivity`.
- `tool/verify.ps1` and `tool/verify.sh` as in "The gate". With no keystore the
  check build is signed with the debug key.
- `test/offline_test.dart`: fail if `lib/` imports `dart:io` `HttpClient`,
  `package:http`, `dio` or a socket, if the release manifest stops removing
  `INTERNET`, or if the main manifest asks for a permission that `03` does not
  allow.
- `flutter_sms_inbox: 1.0.4` with no caret.

Done when: verify passes, and version 1 still works as before.

## M1. Database
- Schema 5, repositories, fingerprints, split, delete and restore, and the
  version 1 migration, all as in `03`. Point the old screens at it. Schema 5
  holds the part two tables and columns from the start. Part one leaves them
  at their defaults.
- Tests on an in-memory database, plus a seeded version 4 file with: an SMS
  row, an edited row with no body, a deleted row, a hand row, a custom sender,
  two currencies. No row lost, deleted ones still deleted, backup file made,
  and a thrown error leaves version 4 as it was.

Done when: faults 1, 2, 3, 9 and 10 each have a test that passes.

## M2. Reading messages
- Baseline first: `test/baseline/` as in `04`, with version 1's reader copied
  unchanged and its results recorded.
- The pack interface next, as in `04` under "Packs", with Bangladesh as the
  only pack, and `InboxSource` as in `03`. `test/pack_boundary_test.dart`
  passes.
- Tests next: every sample in `04`, then the reader, layout by layout, with the
  comparison run after each.
- Inbox paging with last read time, transfer joining, rules, starting
  categories.
- Load `data/demo-month.json`: `historyOpening` and `historyEntries` as booked
  entries, then December's messages through the reader, then `answers`,
  `handEntries`, `people`, `plans` and `dues`. December's totals and balances
  must equal `expect` exactly. The keys `year`, `balanceOn` and `daysCovered`
  in `expect` belong to M17. Leave them for then.

Fallback: a layout that will not pass goes to Review and is listed in
PROGRESS.md. A wrong entry is worse than a question.
Done when: every sample passes or is listed, nothing in `mustBeIgnored` is
stored, and every difference from version 1 is one the table in `04` allows.

## M3. Design system and shell
- Tokens, theme, parts, strings file, tab shell, demo mode
  (`--dart-define=DEMO=true`) that loads the demo month and its fixed clock
  into an in-memory database.
- One chart widget for lines, bars and the bridge, following Charts in `05`.
- A widget test per part, in light and dark, at 100% and 200% text. One test
  reads `data/tokens.json` and fails if a colour, size or radius in the theme
  differs from it.

Done when: each part matches its picture and nothing overflows at 200%.

## M4. Every day
Screens 01 to 07, 10 and 22, with balance history behind Home and the balance
after each entry in the ledger. Remove the old dashboard, monthly, list and COD
screens.

Done when: golden tests at 412 x 892 in demo mode are made and compared by eye
with `screens/`, and widget tests cover: answer a review item, add in each
kind, edit an SMS entry and still see its message, undo a delete. A golden you
made yourself proves the screen is stable, not that it is right. For each
screen, also test that the words and figures `05` gives for it are on screen.

## M5. Does it add up
The balance check, screens 08 and 09, the gap on Home and in the ledger.
Tests: the demo gap is 32000 paisa between the two stated times. Then: spent,
moved, pasted message, left; money that arrives with no message; two messages
in one minute in the wrong order; a charge already inside the amount; an edit
three weeks back that opens and closes a gap; a review item that would explain
one.

Done when: all pass. Run a property test with 500 random months: with every
entry present, there are no gaps, and removing any one message and its entry (except
an account's last) gives exactly one gap of that size. A plain loop over 500
seeds with `Random(seed)` is enough. No package is needed for it.

## M6. People and coming up
Screens 11, 12, 13, dues, repeating plans, parcels.
Tests: a loan paid back in two parts, a shop tab, a plan whose day drifts by 2,
one that stops, a parcel that becomes an entry.

Done when: demo mode shows screens 11 to 13 without a crash and dues match the
file. The found plans, dates, amounts and the balance after each must equal
`expect.comingUp`.

## M7. Reports, search, statement
Screens 14, 20, 21, 15, 16, 23, PDF through Kotlin, CSV.
Tests: both statement columns close, the bridge ends on the closing balance,
groups add up to Spent, `sameDaysLastMonth`, `months` and the average equal
`expect`, a month with nothing in it, a 31st compared with a 30 day
month, statement closes to `closingMinor`, search phrases and
`searchPathaoOver300`, CSV with a party named `=1+1`, a Bangla name in the PDF text.

Fallback: if the PDF channel cannot be built here, ship CSV and hide the PDF
chip. Never show a control that does nothing.

## M8. Your data
Backup, restore, app lock, hide amounts, deleted entries, learned rules,
accounts list.
Tests: a backup restores to the same totals, a wrong passphrase changes
nothing, a cut-off file changes nothing, a future format version is refused
with a clear line.

## M9. Bangla, dark, release
- All strings in Bangla. A test fails if a key is missing in either language.
- Goldens for all 23 screens. Contrast test on the token pairs in use.
- 20,000 made-up messages read in under 30 seconds on this machine, and the
  ledger list scrolls lazily.
- Version `2.0.0+4`. README rewritten to match what the app does.
- Build the release APK. If `android/key.properties` exists, sign it and
  attach it to a GitHub release `v2.0.0` as `bengal-ledger.apk`, with its SHA-256
  in the notes. If not, leave signing under "needs a
  person" and do not publish a debug build as the release. A build signed with
  another key cannot update version 1, and removing version 1 to install it
  would erase the owner's data.

Done when: verify passes with every check run or marked "not run", and
PROGRESS.md says what is left.

## M10. Landing page
- `docs/` as in `07`, with both languages and the app's own pictures.
- `test/site_test.dart`: fail if a file in `docs/` loads anything from an
  `http` or `https` address (plain links are fine), if an image or local link
  target is missing, or if a download button exists while `RELEASED` is false.
- If a browser is on this machine, take pictures at 1440, 768 and 390 and
  compare the first and last with `landing/`. If not, write "not run".

Done when: every row of the claims table is marked true or the claim is gone.
Turning on GitHub Pages is listed under "needs a person".

# Part two

Features 13 to 22 in `02`. Rules in `04` under "Part two". Screens 24 to 31 in
`05`. Each milestone adds goldens for its screens and the same word-and-figure
tests as M4. Every part one test must still pass after every milestone.

## M11. Countries
- Packs for India, Kenya, Nigeria and South Africa with the layouts their
  samples need, and Pakistan and the Philippines as learning. Values from
  `data/markets.json`.
- Layout states and proving, as in `04`. Screen 24, and the country's sign,
  grouping and year start everywhere a figure is shown.
- "Is this right?" in Review for proving layouts.

Tests: `test/markets_test.dart` loads `data/markets.json` and checks every
sample in `samples` and every message in `kenyaWeek.messages` against its
`expect`. Each pack's values equal the file. The four proving steps in
`data/cases.json` `taught.proving`. Grouping: 1,03,200.00 for `lakh` and
103,200.00 for `thousand`.

Fallback: a layout that will not pass is left out, so its messages fall to the
general reader and ask. List it in PROGRESS.md. If a whole country will not
pass, ship it as learning.
Done when: all pass or are listed, and the Bangladesh results of M2 are
unchanged.

## M12. Teach a message
Screen 25, the template reader, "What it has learned" with taught layouts, the
safe copy, sharing a `.blpack` file and bringing one in.

Tests, from `data/cases.json` `taught`: the picks on `first` give `template`
exactly; the safe copy equals `safeCopy` and holds no digit other than 0; the
three messages in `then` give their `expect`; a file with a wrong format
number, no `{amount}` or an over-long template is refused and changes nothing;
a layout from a file starts as proving.

## M13. Not confirmed
The rules in `04` under "Not confirmed", screen 26, the account row on Home,
and the same payment twice.

Tests, from `data/cases.json`: the three `notConfirmed.cases` give their
`expect`, and a held message changes no total; both `settledLater` cases; the
third row of the settling table (your own test: the next balance follows from
the held message's balance, so the message is counted and one gap opens);
`sameMessageTwice` gives one entry. A test fails if the words "fake", "scam"
or "fraud" appear in either strings file.

## M14. Other ways in
The share intent, paste, statement import with the column picker, screen 27,
the Settings section, the three rows on screen 02, and the "Add an entry"
shortcut.

Tests, from `data/cases.json`: `pasted` gives its `expect` and closes the gap;
`statement` gives `rows`, `alreadyInLedger`, `new`, `unclear` and
`newEntries`, the gap goes from `gapBeforeMinor` to `gapAfterMinor`, and Spent
and the bKash balance become `spentAfterMinor` and `balanceAfterMinor`;
bringing the same file in twice adds nothing; a file with the columns in
another order works after the user maps them; a file with no header row is
refused with a clear line. With SMS never granted, the app reaches Home, and
an entry can be made in each of the three ways.

Fallback: if the share intent cannot be tested here, ship paste and statement
and list the intent under "needs a person" for a check on a phone.

## M15. Savings, credit, work
Account types `savings` and `credit`, the two rows on Home (screen 31), "You
owe" with providers, the purse on accounts and entries, and the three chips.

Tests: load `kenyaWeek` (`opening`, then `messages` in order, answering every
"Is this right?" with yes). Every key in `kenyaWeek.expect` matches:
balances, total, put away, you owe, in, spent, charges, moved, saved,
borrowed, repaid, 12 entries, no open gap, 1 message ignored. The Fuliza
message and its payment share one reference and make two entries. With "All"
chosen, every figure equals the figure with no chips. Personal plus Work
equals All.

## M16. Worth a look
The three questions in `04`, screen 30 and its two undrawn siblings, and the
text for the provider.

Tests, from `data/cases.json`: `chargeCheck`, `paidTwice` and `priceChange`
give their `expect`. `paidTwice` keeps both entries. The demo month by itself
raises no question, and `expect.reviewCount` is unchanged. The Kenya week
raises none either. Your own test: a small payment with a higher rate than
usual, and no earlier payment of that size or more with a smaller charge,
raises nothing. The text for the
provider holds both references, both times and the amount, and no other
number from the ledger.

## M17. The year, and days covered
Screen 29, "Balance on any date", the year as a period on 16, and the days
covered line on 13 and 21.

Tests: `expect.year`, `expect.balanceOn` and `expect.daysCovered` in
`data/demo-month.json` match exactly, and the year's rows add up to
`closingMinor`. Year start for each of the seven countries. Days covered is
left out with two complete months and shown with three.

## M18. What this app can do, and release
- Screen 28 with the proof channel in `03`.
- Bangla for every new string. Goldens for screens 24 to 31. The M9 speed
  test still passes.
- Version `2.1.0+5`. README and the landing page updated as `07` says.
- `flutter build appbundle --release`, and `play/listing.md` with the short
  and full description and the answer for Google's permissions form. Do not
  create a Play account, and do not upload anything.
- The release APK as in M9, as `v2.1.0`, only if `android/key.properties`
  exists.

Tests: with the fake proof source, the screen lists what the fake returns,
shows an unknown permission by its own name, and says "can use the internet"
only when `INTERNET` is in the list. The counts equal the counters in
`settings`. Verify passes.

Done when: verify passes and PROGRESS.md lists what is left for a person.
