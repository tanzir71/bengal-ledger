# 05. Design

Android phone, 412 dp wide. Light and dark follow the phone. Values are in
`data/tokens.json`. Pictures are in `screens/`. Figma node ids are in brackets.
Every screen is also written out below, with its words, so this file is enough
if a picture will not open. Screens 01 to 23 are part one. 24 to 31 are part
two.

## The idea
A ruled ledger page. The app icon is a black block with three bars, and those
square bars are the only shape for sizes in the app. Balances over time are
stepped lines, because money moves in steps. Rows sit on thin
lines, dates sit in a left column, amounts line up on the right. Cards are
rare: only an original message, the working of a gap and the statement preview
get a panel. One main figure per screen, then tables. Black does the work. Green means money in or a check that passed.
Red means money is missing or could not be explained, and nothing else.

## Colour
| Token | Light | Dark | Use |
|---|---|---|---|
| canvas | #F4F6F5 | #0E1110 | page |
| surface | #FFFFFF | #171B19 | message panel, fields |
| sunken | #E9EDEB | #1F2523 | quiet strips |
| ink | #0A0A0A | #F2F5F3 | text, bars, main button |
| ink2 | #474D4B | #B5BDB9 | second text |
| ink3 | #69716E | #8D9692 | labels, moved money (not on sunken in light: too faint) |
| line | #DCE1DF | #29302D | row rules |
| lineStrong | #B7BFBC | #48524D | control borders |
| in | #0A6B4E | #5CC79E | money in, checks |
| inSoft | #DDECE6 | #16302A | spare |
| alert | #B2301B | #F08A72 | missing money |
| alertSoft | #F6E3DE | #3A1D17 | gap band on the chart |
| onInk | #FFFFFF | #0A0A0A | text on ink |
| barMuted | #C3CBC8 | #3B4541 | skipped, last month, off |

Colour is never the only sign: money in has a plus, a gap has words.

## Type
Anek Bangla for both scripts, bundled as assets in Regular and Medium, plus
SemiBold for the parts of a message the reader used (Google Fonts, SIL Open Font License; ship `OFL.txt`). Also bundle
Anek Latin as fallback, because Anek Bangla lacks the peso and naira signs.
Always set `FontFeature.tabularFigures()` on amounts. Seven styles, no others:

| Style | Size/line | Weight | Use |
|---|---|---|---|
| total | 36/42, -2% | 500 | one per screen, the main figure |
| title | 20/26, -1% | 500 | screen questions, figures, day numbers |
| strong | 15/20 | 500 | row titles, amounts, buttons |
| body | 15/20 | 400 | text |
| small | 13/18 | 400 | second lines |
| small strong | 13/18 | 500 | chips, message sender |
| label | 12/16 | 500 | tabs, column heads, chart labels, weekdays |

Text must survive a 200% font size: rows grow, and an amount wraps under its
title rather than being cut.

## Space and shape
Side padding 20. Steps 4, 8, 12, 16, 20, 28. Radius 6 for controls, 10 for
panels, 16 for sheets. Bars have square corners, 8 high in
tables and 10 to 12 elsewhere. No shadows.
Icons are Lucide at 1.75 stroke, 20 in bars, 22 for back and tabs. Nothing
under 48 dp to touch, even where the drawing is smaller.

## Money and dates
Bangladesh, India and Pakistan group as 1,03,200.00. Others group in
thousands. The sign and the grouping come from the country's pack: Kenya reads
`KSh 11,348.50`. Always two decimals, except while typing, on chart scales, and in the
In and Spent columns of Trend, which round to whole taka. The currency sign shows
on the main figure only, with a hair space after it. The decimals of the total
and title figures are ink3. Money out has no minus in lists. Statements and
changes use a true minus. Money in has a plus and is green. Moved and saved money is ink3,
regular weight. Dates: "Tue 22 Dec", "9:12 am".

## Parts (Foundations page)
- **Tab bar** (3:168): Home, Ledger, a black square Add button, People,
  Reports. The Add button is 36 square, radius 8.
- **Button** (3:175): Primary, Quiet, Plain. 44 high, radius 6.
- **Chip** (3:180): on is ink, off has a border. One choice per group.
- **Switch** (3:185). **Status bar** and **Mark** (3:8).
- **Entry row** (3:206): title, second line, amount, rule below. Types Out, In,
  Moved, Ask.
- **Section head** (3:209): title left, quiet action right.
- **Page tab** (14:793): words with a 2 wide ink rule under the open one.
- **Range** (14:798): plain words, the open one on sunken, radius 6.
- **Account row** (14:829): 56 high. Name and check line, line chart, balance and
  change. Types Checked and Ask (red).
- **Table row** (14:788): Head 28, Line 36, Sub 30 (indented 12), Total 40 with
  an ink rule above. Two number columns, 100 and 96 wide, lined up right. The
  second is always the comparison, in small ink3.
- **Day group**: 44 wide date column (number in title, weekday in label), rows
  to its right. The day shows once.
- **Size bar row**: label, bar from a common left edge, amount. The
  longest bar sets the scale. Smallest bar 2 wide.
- **Message panel**: surface, line border, radius 10. Sender and time on top.
  The parts the reader used are semibold ink, the rest is ink2.

## Charts
One chart at most on a screen. The same rules for all:
- Money over time is a **stepped** line, never curved. 1.5 wide, ink, with a
  round dot at today. Money still ahead is dashed.
- The thing being read is ink. The thing it is compared with is barMuted. Green
  only for money in. alertSoft shades the days of a gap.
- Two or three round grid lines in line colour. Their values sit on the right in
  label style, in a 56 wide gutter. Bars always start at zero, and that line is
  lineStrong. A line chart may start higher.
- Name lines and big jumps on the chart itself. A key only for paired bars.
- Touch and hold shows a thin upright line with the date and the amount. It
  replaces the main figure while held.
- In an account row the line is 72 x 24, with no axis.
- With under three days of data, leave the chart out.

## Screens

**01 First run** (5:124). Mark, one sentence, and three ruled facts: Reads,
Skips, Sends. Language switch top right. "Start with cash only" skips SMS.

**02 SMS blocked** (5:164). Only when Android refuses SMS for good. Three
steps and a button to this app's settings page. Check again on return.

**03 What it found** (5:229). Counts as size bars, accounts found (ticked, can
be unticked, tap to rename), one field for cash in hand. While reading, the
same screen shows the numbers climbing. No spinner.

**04 Home** (4:89) and **22 its lower half** (19:1541). One scrolling page.
Date, eye (hide amounts), search, settings. Total balance, its change since the
range began, the balance line, and the range: Month, 3 months, Year, All. Then
one Account row each, largest first: name, "Matches SMS, 17 Dec" (its latest
check passed, and the date of that message) or the gap in red, its line, its
balance and its change. Tap a row for 08, tap the gap for 09. The Review strip
shows only when something waits. Then the month's figures. On scroll the total
moves into the top bar. Below: In, Spent and Saved as size bars, Coming up with
the balance ahead and the next two, and the latest three to five. The figures
row at the bottom of 04 and the bars at the top of 22 are one block: build the
bars. Pull down to read new messages.
Empty: total 0.00, and one line, "Nothing yet. Add your first entry", in place
of Latest. Sections with nothing in them are left out.

**05 Review** (6:174). One message at a time, original on top, then only the
questions its result needs (whose account, what for, who or where, same
money?). Suggestions come from past answers. "Remember" is on by default.
"Later" keeps it waiting. The button counts what is left. At the end:
"All clear" and back to Home.

**06 Ledger** (6:304). Chips for month, account and kind. In, Spent and the
count for what is showing. Day groups, newest first. Under each amount is the
balance of its account right after it. A move shows the account it left. Gaps
sit in the list at their place in time and have no balance. Hold a row for
delete, split and change kind. A delete shows Undo for 6 seconds.

**07 Entry** (6:421). Kind in plain words, amount, charge and its share of the
amount. "What it changed" lists every account the entry touched, the change,
and the balance after. A green check means that balance matches the message.
Then facts, then the original message, always. Edit keeps the message. For
two-message transfers, show both.

**08 Account** (6:488). Balance and the time of its message, change, the line
with any gap shaded, range, then Came in, Went out and Charges for the range.
Three tabs. **Checks**: every message that printed a balance, newest first,
what the entries give, what the bank says, and a check or a red arrow to 09.
Cash has no Checks tab. **Entries**: 06 for this account. **Charges**: by month,
with the kind of charge under it. Menu: rename, set balance (cash only), close
account.

**09 Missing money** (7:357). The sum in five lines, then four ways to answer.
"I spent it" and "I moved it" open Add with the amount and date filled.
"I have the message" takes pasted text through the reader. If money arrived
instead of left, the title is "320.00 arrived in bKash and no message says
why" and the answers are "Someone sent it", "I moved it", and the last two.

**10 Add** (7:436). Own number pad. Kinds: Spent, Got, Moved, Lent, Parcel.
Fields change with the kind; every kind has a date. Lent has a switch, "I owe
them". Moved asks from and to. Default account is cash.

**11 People** (7:498). Owed to you minus what you owe. When you owe more, the
label is "You owe, after what is owed to you". Open dues with their age in
days. Then everyone, largest first, with You paid and You got since the ledger
began or since January, whichever is later. Shops are not people: list only
named people and phone numbers. Tap a bare number to name it.

**12 Person** (7:610). What is open, the history, how new payments count.
"Write a reminder" opens the phone's messages app with "Hi Nadia, a reminder
about the 2,500.00 taka from 8 December." The user picks the contact and
sends it, because the number in the SMS is often masked.

**13 Coming up** (8:528). About what will be left once everything here is paid,
the balance ahead as a dashed line, then day groups with the amount and what is
left after it. The second line says how the app knows. The date in the label is
that of the last item. Parcels get a Paid button when their day comes. Hold to
pause, change the date or amount, or remove. The closing line about salary
stays.

**Reports** is one page with a month picker and three tabs. The icon at top
right opens 16. Tapping any row opens 06 with that filter.
- **14 Cash flow** (8:652), **23 dark** (19:1616). Closing balance, the share of
  money in that was not spent, a bridge from opening to closing, and the
  statement. "Other" on the bridge is lent, borrowed, repaid and not explained
  together. Statement rows that are zero in both columns are left out. Money in
  opens into its sources, up to four. The last row has an ink rule above it.
  The two columns must each close.
- **20 Spending** (18:1063). Spent, the difference from the same days last
  month, both months as lines, then the three groups with size bars and the
  change. One bar scale for all groups. The total of the groups is the figure
  on top.
- **21 Trend** (18:1217). Average left over from complete months, paired bars,
  and a table, newest first. Tap a month to open its Cash flow. With one month
  of data, show the table only.

**15 Search** (8:796). Reads plain words: a name, "over 300", "under 50",
"in november", "cash", "moved". What it understood shows as chips that can be
removed. Count, total, average, then a bar per month (up to six), then results.

**16 Statement** (8:871). Period, format, a live preview of page one, two
switches. The preview must match the file.

**17 Settings** (9:602). As drawn. "Clear deleted" and "Restore" ask first.

**18 Home in Bangla** (9:694), **19 Home, dark** (9:830). Same layout, no
special cases.

**Not drawn, build from the same parts**: Accounts list, What it has learned,
Deleted entries, passphrase and restore, lock screen (Mark and one button).
In part one the country is one row in Settings that opens a plain list.

### Part two screens
The figures on 24 to 30 come from `data/demo-month.json` and
`data/cases.json`. Screen 31 uses `kenyaWeek` in `data/markets.json`.

**24 Where you bank** (34:1009). After 01 on first run, and from Settings.
Title "Which country are your accounts in?", then "This sets the senders the
app knows, the currency and how numbers are written. You can change it in
Settings." Seven ruled rows, A to Z: the country, and under it the pack's
`summary` ("bKash, Nagad, Pathao Pay and 5 banks", or "Learning. It asks
before it counts"). The chosen row has a check. Below, a panel headed
"In Kenya" with that pack's `leftOut` lines, one paragraph each. One button,
"Continue".

**25 Teach this message** (34:1064). From Review, on a message no layout
fits. Close icon, "Teach this message". Title "Tap each part of the message",
then "The app will then read every message from ABCBANK that is written this
way." The message panel: tapping a number or a name in it fills the next empty
row below, and the picked parts turn semibold. A panel with five rows: Amount,
Balance after, Who or where, Charge, Reference. An empty row reads "Tap it in
the message" in ink3. A row the user skips reads "Not in this message". Label
"This money" with chips Went out, Came in, Moved. Then "14 more messages from
ABCBANK are written this way. They are counted only if their balances follow
one another." Buttons "Not now" and "Save and read 14 more". The main button
is off until an amount is picked.

**26 Not confirmed** (34:1119). From Review and from the account row. Close
icon and the account's name. Title "5,000.00 from 01712****55 is not
confirmed", then "This message says money came in, but its balance does not
follow from your last Nagad balance. It is not counted." A panel with the sum:
"Nagad balance, 16 Dec 4,790.00", "This message adds +5,000.00" in green, "So
it should print 9,790.00", "It prints 5,640.00" in red, and, only when the
sender is a phone number, "Came from: A phone number, not Nagad" in red. The
message panel, with the sender as it arrived. Then "Open Nagad and look at
your balance before you send anything back or hand over goods." Buttons "It
never came" and "It is in my balance". On Home the account row takes the Ask
type and reads "5,000.00 not confirmed".

**27 Bring in a statement** (35:1032). After the user picks a file and, if the
app cannot tell, the account. Label "statement.csv, for bKash", title "12
rows, 1 to 22 December". A panel: "Already in your ledger 11", "New 1", "Could
not read 0". Label "Columns in the file", then six ruled rows: what the app
needs on the left (Date and time, What it was, Money out, Money in, Charge,
Balance after), the file's column name on the right with a small chevron.
Tapping a row lists the file's columns. Label "New", then an Entry row for
each new row: "FOOD COURT", "Sun 20 Dec, 2:10 pm · bKash", "320.00". When
the rows close a gap, a green check and "This closes the 320.00 gap in bKash".
Buttons "Cancel" and "Add 1 entry".

**28 What this app can do** (35:1109). From Settings, and from the "Sends"
fact on 01. Title "This app cannot use the internet", then "Android keeps the
list of what each app may do. The list below is read from Android each time
this screen opens." A panel: "Use the internet No" (the No in green), "Read
SMS Yes", "Send SMS No", "Contacts No", "Fingerprint or face, to lock the app
Yes". Label "On this phone", panel: "Messages read 26", "Kept as entries or
questions 24", "Read and not kept 2". Label "This build", panel: "Version
2.1.0", "Signed with A1:4F … 9C:27" (the first two and last two bytes;
tap for all of it). Then "Compare the signature with the one on the download
page. If they differ, this is not the published app." One quiet button,
"Share this list". In a debug build, where the internet is allowed, the title
is "This test build can use the internet" and the first row says Yes in red.

**29 Year** (35:1169). From a "Year" row at the foot of Trend, and from the
period chips on 16. Back, "Year", and a download icon that opens 16 with the
year chosen. Two chips named by their months: "Jul 2026 to Jun 2027" (on) and
"Jul 2025 to Jun 2026". Label "Came in, 1 Jul to 22 Dec" and the main figure
"৳ 4,12,000.00". Then Table rows with one number column: head "This year so
far"; "Balance on 1 Jul 2026 11,250.50"; "Came in 4,12,000.00" with a Sub row
per source ("Salary 3,72,000.00", "Studio North 40,000.00"); "Paid back to you
6,000.00"; "Spent −3,11,668.70" with the Sub row "of it, charges 110.50";
"Saved −30,000.00"; "Lent −3,500.00"; "Not explained −320.00"; and the Total
row "Balance on 22 Dec 2026 83,761.80". The rows must add up to the last one.
A ruled row "Balance on any date", "Every account at the end of that day",
with a chevron. Then "These are your own figures for the year. The app does
not work out tax." Buttons "Spreadsheet" and "PDF".

**30 Paid twice** (35:1256). A Review item. Close, "Review", "1 of 2". Title
"Did you pay PATHAO twice?", then "Two payments of 780.00, four minutes apart.
Both left your bKash." The two message panels, 1:10 pm and 1:14 pm on 22 Dec,
with the amount, party, balance and reference in semibold. Then "If it was a
mistake, the app writes the message to bKash and you send it. The app sends
nothing itself." Buttons "No, two payments" and "Yes, by mistake".

**31 Home, Kenya** (36:1112). Screen 04 with the Kenya pack. "KSh 11,348.50",
"+9,598.50 since 14 December", the grid at 12,000, 8,000 and 4,000. Accounts,
with the action "All match": "M-PESA", "Matches SMS, 22 Dec", "8,848.50",
"+7,598.50"; "Cash", "From your entries", "2,500.00", "+2,000.00". Under them
a quieter ruled row with no chart: "M-Shwari", "Put away. Not in the total",
and "1,500.00" in ink3. A credit account with something owed shows the same
way: "Fuliza", "You owe. Not in the total", "151.50". With nothing owed it is
left out. Figures: In 21,000.00, Spent 10,901.50, Saved 500.00. The section
head in the picture reads "Since 14 December" because the sample week starts
there. Build the head as on 04.

**Not drawn in part two, build from the same parts**:
- The other two "worth a look" questions, laid out as 30. "This cash out cost
  more than usual", a panel with "This charge 50.00", "Usual for 2,000.00
  37.09", "More than usual 12.91", and the answers "It is fine" and "Write to
  the provider". "Link3 went from 1,050.00 to 1,200.00", the last six amounts
  as size bars, and the answers "It is fine" and "Stop expecting it".
- "Is this right?" for a proving layout: screen 05 with every answer filled in
  and the buttons "Change" and "Yes, count it".
- Days covered: one small ink2 line under the main figure of 13 and of 21,
  "About 45 days of your usual spending".
- Work and personal: one Chip group under the top bar of Home, Ledger and
  Reports, "All", "Personal", "Work", shown only when something is marked.
- Other ways in: a Settings section with three ruled rows, "Paste a message",
  "Bring in a statement" and "Share from your messages app" (one line that
  says how). The same three under the steps on 02.
- What it has learned: taught layouts as rows with the sender, the safe copy
  in small, and "Asks first, 2 of 3" or "Counted by itself". Hold a row for
  Share, Switch off and Remove. A row "Bring in a layout" at the foot.
- Balance on a date: the account rows of 04 with no charts, the date on top
  and the total below.
- More than one country: under the list on 24, when opened from Settings,
  "Also read messages from" with a Switch per other country.

## Bangla
All strings live in one file per language. Digits, dates and grouping switch
too. The wallet Nagad and the word for cash are both "নগদ" in Bangla. Always
call cash "হাতে" (in hand) and keep "নগদ" for the wallet. Original messages
are never translated. Labels on 18 are the approved wording. Match its plain
tone for the rest.

## Motion
150 ms fades between tabs. Bars grow once, 250 ms, when Home first opens. No
other movement, and none when the phone asks for less motion.

## Screen readers
An account row reads "bKash, 4,402.30 taka, 320.00 not explained". Charts have
one sentence that says what they show. Hidden amounts read "amount hidden".
In the message panel on 25 each part that can be picked is its own button, and
its label says what it is: "amount, 1,500.00".
