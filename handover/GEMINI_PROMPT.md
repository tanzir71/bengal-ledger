# Running this with Gemini Neon

This is for the person who starts the run. The agent's own rules are in
`AGENTS.md`.

The `agy` commands below come from Google's Antigravity documentation as read
on 22 December 2026. Antigravity was not installed on the machine where this
handover was written, so none of them was run. If one is refused,
`agy --help` is the judge.

## Once, before the first run
From the root of the repo, in PowerShell 7 (`pwsh`). Windows PowerShell 5.1 is
reported to hang on the agent's commands.

1. Check that `handover\` and `AGENTS.md` are both in the root of the repo.
   Antigravity reads `AGENTS.md` from the root of the workspace only, not from
   a folder below it. If the folder is still inside `bengal-ledger-handover\`,
   move it and copy the rules file:

   ```powershell
   Move-Item bengal-ledger-handover\handover handover
   ```
   ```powershell
   Copy-Item handover\AGENTS.md AGENTS.md
   ```
2. Bring the tools up to date and look at what is there.

   ```powershell
   agy update
   ```
   ```powershell
   agy models
   ```
   The model should be listed as `gemini-4-neon`. Use the name the list shows.
3. Optional, and useful: Google's Dart and Flutter plugin, so the agent can
   look up packages and run the analyzer through tools instead of memory.

   ```powershell
   agy plugin install flutter@antigravity-plugins-official
   ```
4. Check that `git push` works from this folder without asking for a
   password. The agent pushes to `main` after every milestone.
5. Stop the PC from sleeping for the length of the run.

## Start, and resume
The same text starts the work and picks it up again. It holds no state. The
agent finds where it is from git and `handover/PROGRESS.md`.

```powershell
agy --model gemini-4-neon --mode auto
```

Then paste:

```text
/goal Read AGENTS.md, then handover/00-START-HERE.md and handover/PROGRESS.md. Follow "One milestone at a time" in AGENTS.md. Do the first milestone in handover/06-milestones.md that PROGRESS.md does not mark done, and only that one. Ask me nothing. The goal is met only when all of this is true: `pwsh tool/verify.ps1` exits 0 and its last lines are pasted into the milestone's row in handover/PROGRESS.md; the milestone's own checks in handover/06-milestones.md exist as tests and pass; the row says done; the commit is on origin/main, so `git status --porcelain` and `git rev-list origin/main..HEAD` both print nothing. If you fail the same way three times, take the fallback in the milestone, write it in PROGRESS.md and go on.
```

`/goal` keeps the agent from ending its turn until it can show that evidence.
A conversation takes one goal, so start a new conversation for the next
milestone and paste the same text. There are 19 milestones: M0 to M10, then
M11 to M18.

If your version has no `/goal`, paste the text without that word.

## Leaving it to run
One command per milestone, with the check made by the script and not by the
model. This is a sketch. It was not run. Read it before you use it.

```powershell
$log = Join-Path $env:TEMP "bengal-ledger-run.log"
$prompt = "Read AGENTS.md, then handover/00-START-HERE.md and handover/PROGRESS.md. Follow 'One milestone at a time' in AGENTS.md. Do the first milestone in handover/06-milestones.md that PROGRESS.md does not mark done, and only that one. Ask nothing."
while (Select-String -Path handover\PROGRESS.md -Pattern '\| (todo|doing) \|' -Quiet) {
  $before = git rev-parse HEAD
  agy -p $prompt --model gemini-4-neon --output-format json | Add-Content $log
  if ((git rev-parse HEAD) -eq $before) { "No new commit. Stopping."; break }
  pwsh tool\verify.ps1 -AfterPush
  if ($LASTEXITCODE -ne 0) { "The gate failed. Stopping."; break }
}
```

It stops when a run makes no commit, when the gate fails, or when no milestone
is left. `agy -p` is documented to run in `auto` mode, inside the sandbox.

## How to tell that it did the work
- Do not go by the agent's last message, or by the exit code of `agy`. A
  refused command still ends with exit code 0, and on Windows the printed
  output can go missing.
- Run the gate yourself. It builds the app, lists the APK's permissions and
  compares the fixtures with the commit that added them.

  ```powershell
  pwsh tool\verify.ps1 -AfterPush
  ```
- Read `handover/PROGRESS.md`. Every row marked done carries a commit and the
  lines the gate printed. Look at "Not done, needs a person" at the end.
- Look at `git log --oneline`. One commit per milestone, `M<n>: <title>`.
- If the agent says a test was wrong and changed it, look at that commit
  before you trust the rest.

## When it stops early
- Out of quota: the Gemini models share a five-hour limit and a weekly one.
  `agy usage` shows what is left. Start again with the same text when it
  resets.
- A milestone that will not pass: the row in PROGRESS.md says what was tried.
  The agent's unfinished work is kept in `git stash list`.
- If quota allows, raise the effort (`/effort`) for M1, M2, M5 and M13: the
  migration, the reader, the balance check and the not-confirmed rule. A
  quiet mistake costs the most there.

## Keep the safety on
Run in `auto` mode with the sandbox. Do not switch off the permission checks
to make a run go faster. The agent works in your repo and pushes to `main`,
and the handover gives it no reason to touch anything outside the repo. If you
would rather look before the world does, keep the repo private until part one
is done.
