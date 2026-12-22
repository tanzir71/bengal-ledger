# Bengal Ledger handover: start here

You are rebuilding the interface of Bengal Ledger and adding features that all
run on the phone. It is a Flutter Android app in this repo
(`github.com/tanzir71/bengal-ledger`, branch `main`). The owner has tested the
current app and it works. You are improving a working app, not replacing a broken
one. The owner will not answer questions, test on a phone or review pull requests. Decide, write the decision
down in `handover/PROGRESS.md`, move on.

The work is in two parts. Part one (M0 to M10) is version 2.0: the ledger that
can be trusted. Part two (M11 to M18) is version 2.1: more countries, other
ways to get entries in, and proof of what the app can do. Finish part one
before you start part two.

## Read in this order
1. `01-current-state.md`: what exists, and the faults to fix
2. `02-product.md`: what the app does, feature by feature
3. `03-architecture.md`: build tools, packages, folders, database, migration
4. `04-reading-messages.md`: how an SMS becomes a ledger entry
5. `05-design.md`: tokens, components, charts, every screen
6. `07-landing-page.md`: the public web page
7. `06-milestones.md`: the work in order, with checks you can run

`AGENTS.md` holds the rules in short. It belongs in the root of the repo, where
Antigravity loads it on every turn. `GEMINI_PROMPT.md` says how to start.

`data/` holds:
- `tokens.json`: the design tokens
- `demo-month.json`: a sample ledger from July to December, and the figures the
  app must reach from it
- `markets.json`: the seven countries, made-up messages for each with what
  they must read as, and one week of M-PESA that must close
- `cases.json`: made-up cases for part two

These files are the tests' source of truth. Load them in tests. Do not copy
their values into Dart, and never edit them.

`screens/` holds a picture of every screen at 412 x 892, one pixel per dp, and
`landing/` holds the web page at 1440 and 390 wide. `05` also gives every
screen in words.

## Rules that do not bend
- **Everything stays on the phone.** No server, analytics, crash reports,
  remote config, online fonts, exchange rates or cloud backup. The release APK
  must not hold the `INTERNET` permission, or any permission that `03` does
  not list. A check in M0 proves it.
- Commit straight to `main` and push after every milestone. No branches, no
  pull requests, no force pushes. After a push, check that it arrived:
  `git rev-list origin/main..HEAD` prints nothing.
- **Nothing that works today may stop working.** The current SMS reading is the
  baseline. `04` says how to compare against it before and after each change.
- No GitHub Actions or other CI.
- The owner is making this repo public. Do not change its visibility yourself, and
  write every commit, fixture and note as if strangers read it: no real SMS, no
  phone or account number, no names, no paths from this machine.
- Never add a step that needs a person or a physical phone. Your checks are
  `flutter analyze --no-fatal-infos`, `flutter test` and
  `flutter build apk --release`, run through `tool/verify`. This machine has
  the Android SDK, so the build is required here. On a machine without one,
  write "not run" in PROGRESS.md and carry on. Never write "passed" for a
  check you did not run, and never disable a test to get green.
- Do not upgrade Flutter. M0 raises Gradle and the Android Gradle Plugin to
  the two versions in `03`, because the app does not build without them, and
  nothing else. On Flutter 3.50 `package:flutter/material.dart` shows a
  deprecation notice. Leave it.
- No keystore, password or token in git. No real SMS in fixtures, only the
  made-up ones in these files.
- Nobody's data may be lost. The version 1 database is copied before it is
  migrated, and the copy is kept.
- Copy must be true and plain. Sentence case. No italics anywhere. The app
  never calls a message fake, a scam or fraud.
- Do not redesign. If a state is not drawn, build it from the same parts and
  note it in PROGRESS.md.
- Not just Bangladesh. Nothing outside `lib/parsing/packs/` may name a
  provider, a sender id or a currency sign.

## Design source
Figma: https://www.figma.com/design/60RWyIQnYAOi7J4mIi10vq (pages "Screens",
"Landing" and "Foundations"). `05-design.md` stands alone if you cannot open it.

## The product in one paragraph
In Bangladesh, and in every country like it, the only record of most payments
is the SMS that follows them. Version 1 collects those messages and adds them
up, but its totals are often
wrong: moving money from a bank to bKash counts as spending, offers become
expenses, and "Current Balance" is only income minus expense. Version 2 is a
ledger you can trust. It takes each account's balance from the message itself,
checks that the entries explain every change, says plainly when money is
missing, and asks when it is not sure. Every decision should favour a true
number over a full-looking screen.

It should feel like a serious finance app: balances over time, comparisons,
statements that close, and a check beside every account. It stays calm because
each screen has one main figure, one chart at most, and plain ruled tables.

## Why part two exists
Three things were learned after part one was written.

- Other apps in this field read the message and stop. None checks each message
  against the balance it prints. That check is this app's reason to exist, and
  it works in every country whose messages print a balance. So the same app
  can serve Kenya, India, Nigeria and the rest, if nothing in it assumes
  Bangladesh.
- SMS is getting thinner. India lets banks drop SMS for small payments from
  January 2027. Pakistan lets app payments be confirmed without SMS. Banks in
  Nigeria and South Africa charge for it. A ledger that can say how much it
  did not see, and can take a statement or a shared message, stays useful.
  One that only reads the inbox gets worse without knowing.
- Google Play Protect now blocks, in many of these countries, the install of
  an app from a browser when the app asks to read SMS. Google Play itself
  allows such an app when its core use is managing money from SMS and the
  messages stay on the phone. So the app must also be ready for Play, and must
  work for someone who never grants SMS.

These come from desk research on 22 December 2026. Nobody tested them on a
phone. They explain the design. They are not facts to print in the app.
