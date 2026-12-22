# 07. Landing page

One public page that explains the app and gives the download. Pictures are in
`landing/`. Figma: page "Landing", desktop 20:1014 (1440 wide) and mobile
21:1377 (390 wide).

## The idea
The page is a ledger too. The argument is a table: four real-looking messages,
the balance each should leave, the balance bKash printed, and one row that does
not match. Everything else follows from that. No stock pictures, no icons in
circles, no invented quotes, ratings or user counts.

## Build
- Static files in `docs/`: `index.html`, `bn.html`, `style.css`, `fonts/`,
  `img/`. No framework, no build step, no script needed to read the page.
- **No request to anyone else's server.** No analytics, web fonts, embeds or
  cookies. The page sells an app that stays offline, so it keeps the same rule.
- Relative links only, because GitHub Pages serves the page under
  `/bengal-ledger/`.
- Fonts: Anek Bangla Regular and Medium as WOFF2, cut down to Latin, Bangla and
  the taka sign, with `font-display: swap` and the licence file beside them.
- Colours, type and spacing from `data/tokens.json` (`web` holds the five page
  sizes). Follow the visitor's light or dark setting. The privacy band is always
  the dark set.
- Phone pictures: the app's own goldens from M9 at 2x, as WebP with width and
  height set. Until then use `screens/`. Do not redraw the screens in HTML.
- The message table and the bar are real HTML, not pictures.

## Layout
Desktop content is 1200 wide in 1440, sections 120 apart. Under 900 px, one
column with 20 px at the sides and 72 between sections, as in the mobile
picture. Between the two, let the hero stack and the three phones scroll
sideways in their own row. The page body never scrolls sideways.

| Section | What it holds |
|---|---|
| Bar | Mark, name, four links, Bangla, Download. Links hide on mobile |
| Hero | Headline, one paragraph, two buttons, five facts, Home in light and Cash flow in dark on a sunken panel |
| How it checks | The four messages as a table. The words the reader used are Medium. The gap in red, then one line on what the app does about it |
| Own money | One bar of every debit message in December, split into Spent, Moved, Saved and Lent. Numbers are in `expect.debitMessages` |
| Reports | Cash flow, Spending, Trend, one line each |
| Also inside | Eight features in two ruled columns |
| Privacy | Dark band. What happens to each sort of message, and how to check the permission |
| Messages it reads | The eight senders the reader knows, as text. No logos |
| Install | Three steps and the note for version 1 |
| Footer | Name, tanziro.com, a link to the code, and that the figures are made up |

Use the words in the pictures. If the app ends up different, change the page and
not the claim's meaning. One `h1`, a real `table` with headers, alt text on each
phone that says what it shows, visible focus, targets of 44 px or more.

## Every claim needs a proof
Before the page is called done, each line below must be true of the build.

| Claim | Proof |
|---|---|
| No internet permission | `verify` finds no `INTERNET` in the release APK |
| Codes and personal messages are never saved | tests on `mustBeIgnored` and the traps in `04` |
| Android 7 or newer | `minSdk` in the built APK is 24. If it differs, change the page |
| Knows these eight senders | every one has a passing sample. Drop any that does not |
| PDF or spreadsheet | drop PDF if M7 took the fallback |
| Code is public on GitHub | the repo opens without a sign-in |
| Version 1 moves across | the M1 migration test. It also needs the same signing key |
| The whole app in Bangla | the missing-string test in M9 |

The steps under "Check it yourself" follow stock Android. Wording differs by
phone maker, and the page says so.

## Download and publishing
The repo is public, or about to be. The owner flips that switch, not you.

- **Download:** the APK is an asset on the repo's GitHub release, always named
  `bengal-ledger.apk`, so the button can use one address for good:
  `https://github.com/tanzir71/bengal-ledger/releases/latest/download/bengal-ledger.apk`
- **Page:** GitHub Pages, from the `docs/` folder on `main`, with an empty
  `.nojekyll`. No Action is needed. Its address will be
  `https://tanzir71.github.io/bengal-ledger/`. Pages is switched on once in the
  repo's settings (Deploy from a branch, `main`, `/docs`), which is the owner's
  step.
- **Code:** "Public on GitHub" and "Code on GitHub" link to the repo.

`docs/build.py` holds one value, `RELEASED`, and writes the version and file size
into both pages. It stays false until the release exists and the download address
answers without a sign-in:
`curl -sIL <address>` ends in 200. While it is false, the buttons are left out and the
line reads "The first public build is not out yet." Never ship a button that leads
nowhere. If the repo is still private when you get here, build everything, leave
`RELEASED` false, and write that under "needs a person".

The repo has no licence file. Say "public", not "open source", unless the owner has
added one.

`bn.html` is the same page in Bangla. Match the tone of screen 18, and list it in
PROGRESS.md under "needs a person" for a read by a Bangla speaker.

## Part two changes (M18)
The pictures in `landing/` show the page for version 2.0. For 2.1 change the
words below and nothing about the layout.

| Section | Change |
|---|---|
| Hero | The first paragraph says who it is for: anyone whose payments are confirmed by SMS. Name the seven countries once |
| Messages it reads | Per country: Bangladesh with its eight senders as before. Then "Reads, and asks first" for India, Kenya, Nigeria and South Africa with their providers from `data/markets.json`. Then "Learning" for Pakistan and the Philippines |
| Also inside | Add: share, paste or bring in a statement when you would rather not give SMS access. Teach it a new message. A screen that shows what the app is allowed to do |
| Privacy | Add the line that the app shows its own permission list, and where (Settings, "What this app can do") |
| Install | Two ways, in this order when both exist: Google Play, then the APK. Under the APK steps: "If your phone refuses to install it, Google Play Protect is stopping an app from outside the Play Store that asks to read SMS. Use the Play Store version." Show that line only once a Play address exists |

`docs/build.py` gets one more value, `PLAY_URL`, empty by default. While it is
empty there is no Play button and no word about Play anywhere on the page.
Only the owner can set it.

More claims, each with its proof:

| Claim | Proof |
|---|---|
| Works in these seven countries | every country named has passing samples in `test/markets_test.dart`. Say "tested" for Bangladesh only |
| Works without SMS access | the M14 test that reaches Home and adds an entry three ways with SMS never granted |
| The app shows what it is allowed to do | the M18 test on screen 28 |
| Never calls a message fake | the M13 test on the strings files |
| On Google Play | `PLAY_URL` is set and answers. Otherwise the claim is not on the page |

Do not print numbers about fraud, banks' rules or Google's policies on the
page. They change, and the app cannot prove them.
