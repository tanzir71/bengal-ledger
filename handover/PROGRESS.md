# Progress

Update after every milestone. States: todo, doing, done, skipped (say why).
"Tests" is the number `flutter test` reports as passed. The gate reads the
largest number in that column and fails if the count has fallen below it.

Next action: do "Before M0, once" in `AGENTS.md`, then start M0.

## Part one, version 2.0.0

| Milestone | State | Commit | Tests | Checks run and result | Decisions and anything not done |
|---|---|---|---|---|---|
| Before M0 | todo | | 1 | | |
| M0 Safety | todo | | | | |
| M1 Database | todo | | | | |
| M2 Reading messages | todo | | | | |
| M3 Design system and shell | todo | | | | |
| M4 Every day | todo | | | | |
| M5 Does it add up | todo | | | | |
| M6 People and coming up | todo | | | | |
| M7 Reports, search, statement | todo | | | | |
| M8 Your data | todo | | | | |
| M9 Bangla, dark, release | todo | | | | |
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
