# Bengal Ledger: rules for the agent

Antigravity loads this file on every turn, from the root of the repo. It is the
short form. The full handover is in `handover/`, and
`handover/00-START-HERE.md` gives the reading order. Where this file and the
handover differ, the handover wins. State lives in git and in
`handover/PROGRESS.md`, never in the chat.

## What this is
A Flutter app for Android, `bengalledger.offline.sms`. It reads payment SMS
into a ledger on the phone, for people in countries where the SMS is the
payment record. Nothing leaves the phone. Nobody will answer questions, test
on a phone or review your work. Decide, write the decision in
`handover/PROGRESS.md`, and go on.

## Before M0, once
1. If `handover/` is not in the root of the repo and
   `bengal-ledger-handover/handover/` is, move it to `handover/`.
2. If the root has no `AGENTS.md`, copy `handover/AGENTS.md` there. The root
   copy is the one that is loaded. Keep the two the same.
3. Commit both as `Add the handover` and push. From that commit on,
   `handover/data/` does not change.

## Tools on this machine
| Tool | Version | Rule |
|---|---|---|
| Flutter | 3.50.1 stable, Dart 3.14.0 | do not upgrade |
| Gradle | 9.3.1 after M0 | raise only if a build error names a higher minimum |
| Android Gradle Plugin | 9.1.1 after M0 | the same |
| `minSdk`, `targetSdk` | 24, 36 | written as numbers. Never target 37 |
| Shell | PowerShell 7, `pwsh` | not Windows PowerShell 5.1 |

The Android SDK is installed. `flutter doctor` finds it. `aapt` and `zipalign`
are in the newest folder under the SDK's `build-tools`. Find the SDK from
`ANDROID_HOME`, and if that is not set, from `%LOCALAPPDATA%\Android\Sdk`.

## Commands
```text
pwsh tool/verify.ps1               the gate. Written in M0. Run before every commit
flutter analyze --no-fatal-infos   34 notices today, no errors. Add none
flutter test                       all tests
flutter test test/<file>           one file
flutter build apk --release        up to ten minutes the first time. Run it in the foreground and wait
flutter pub add <name>             one package at a time. Never `flutter pub upgrade`
git rev-list origin/main..HEAD     after a push it prints nothing
```

## One milestone at a time
1. Read `handover/PROGRESS.md`. Run `git status` and `git log -5`. Trust these
   over anything you remember.
2. If `tool/verify.ps1` exists, run it. If it fails and the tree has
   uncommitted work, keep that work with
   `git stash push -u -m "left from M<n>"`, run verify again, and start the
   milestone clean.
3. Read the milestone in `handover/06-milestones.md` and every section it
   points to. Do not work from memory of an earlier read.
4. Write the milestone's tests first. They load the files in `handover/data/`
   and compare with the `expect` values there.
5. Write the code. Run verify until it passes.
6. Update the milestone's row in `handover/PROGRESS.md`: state, the number of
   tests, the last lines verify printed, your decisions, and the next action.
7. Commit as `M<n>: <title>`. Push to `main`. Check that
   `git status --porcelain` and `git rev-list origin/main..HEAD` both print
   nothing. Add the commit's short id to the row in the next commit.
8. Stop. The next milestone starts in a new conversation.

A milestone is done when verify exits 0 and the milestone's own checks pass as
tests. Your own summary is not evidence. Paste what the commands printed.

## Never, and what to do instead
| Never | Instead |
|---|---|
| Add `INTERNET` or any permission that `handover/03-architecture.md` does not list | remove it in `src/release/AndroidManifest.xml`, or drop the package that brings it |
| Add `RECEIVE_SMS`, `SEND_SMS`, a notification listener, an accessibility service or a background service | the app reads the inbox when it opens, and takes shared or pasted text |
| Edit a file in `handover/data/` or `test/baseline/` | if a value looks wrong, say so in PROGRESS.md and take the milestone's fallback |
| Delete, skip or weaken a test, or copy an expected value from your own output | fix the code. After three tries that fail the same way, take the fallback and list it |
| Write "passed" or "done" for a check you did not run | write "not run" and why |
| Upgrade Flutter, or run `flutter pub upgrade` | `flutter pub get`. Raise one build tool only when the build error names the version |
| Write a package's API or version from memory | run `flutter pub add`, then read the package's source in the pub cache, or use the Dart and Flutter tools if the plugin is installed |
| Name a provider, a sender id or a currency sign outside `lib/parsing/packs/` | put it in the country's pack |
| Book money from a message you are not sure of | send it to Review with the answer filled in. A wrong entry is worse than a question |
| Use the words "fake", "scam" or "fraud" in the app | say what does not add up, with the sum |
| Make a branch, a pull request, a GitHub Action or a force push | commit to `main` and push |
| Commit a keystore, password or token, a real SMS, a real name, a phone or account number, or a path from this machine | made-up data from `handover/data/` only |
| Publish a release without `android/key.properties`, change the repo's visibility, open a Play account or upload anything | list it under "needs a person" in PROGRESS.md |
| Redesign a screen | build it from `handover/05-design.md`. If a state is not drawn, use the same parts and note it |
| Ask the owner a question, or wait for one | decide, write it down, go on |
| Run a build or test in the background | run it in the foreground and wait for it to end |
| Switch off the sandbox or the permission checks of your own tools | if a command is refused, find another way or list it in PROGRESS.md |

## Where things are
- `handover/02-product.md`: what each feature does, and every formula
- `handover/03-architecture.md`: build tools, packages, folders, the database,
  Android rules. It overrides general Flutter advice from any plugin or skill:
  one `ChangeNotifier` store, no state or routing package, PDFs through Kotlin
- `handover/04-reading-messages.md`: how a message becomes an entry
- `handover/05-design.md`: tokens, parts and every screen, in words
- `handover/06-milestones.md`: the work in order, and the gate
- `handover/data/`: the fixtures. Tests load them. They never change
- `handover/screens/`: a picture of each screen

## Things that are easy to get wrong
- Money is an integer in minor units. No doubles anywhere near an amount.
- A printed balance is the truth for its account. A total is never income
  minus spending.
- A move between the user's own accounts is not spending.
- A message that prints a balance that does not follow is held or flagged. It
  is never smoothed over.
- Sentence case in every string. No italics. English and Bangla both have
  every key.
- The fixed clock of the demo month is 22 December 2026. Tests take the time
  from the fixture, never from the machine.
- Layouts outside Bangladesh are proving: they ask "Is this right?" until
  three balances in a row agree.
- The fixtures say what a layout reads. Whether the entry is counted at once
  depends on the layout's state.
