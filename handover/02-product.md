# 02. What the app does

Twenty-two features. 1 to 12 are part one and ship as version 2.0. 13 to 22 are
part two and ship as version 2.1. Each works with no network and no AI model.

The app is for every country where an SMS is the main record of a payment.
Bangladesh is the first and the one the owner has tested. India, Pakistan, the
Philippines, Kenya, Nigeria and South Africa are in the country list today.
Nothing in part one may be built so that only Bangladesh fits. `03` and `04`
say how.

## Part one

## 1. Real balances
An account's balance is the one printed in its latest message, plus or minus
any entries after it. Cash is what the user typed once, plus and minus cash
entries. Home adds the accounts up, draws the total over time, and shows each
account with its own line, its change this month and whether it matches the
bank. Credit cards are listed but left out of
the total, because their messages print credit left, not money.

## 2. Does it add up?
Between two messages that print a balance, the entries must explain the
change. If they do not, the difference is shown in red on Home, in the ledger
and on the account, with the sum written out (screen 09). Each account has a
Checks tab that lists every printed balance beside the one the entries give
(screen 08). The user can say it
was spent, say it was moved, paste the missing message, or leave it as not
explained. This is what makes the ledger worth trusting, so get it right
first. No other app in this field does it, in any of the seven countries.

## 3. Your own money is not spending
Bank to wallet, wallet to bank, cash out, cash in and ATM withdrawals are
"moved". Two messages about one transfer become one entry. Only the charge
counts as spending.

## 4. A review pile that shrinks
A message goes straight in only when the app knows the layout. Otherwise it
waits in Review, uncounted, with one or two questions. Each answer can become
a rule. Rules are listed in Settings and can be removed.

## 5. Charges
Cash-out and send-money fees are read from the message, counted as spending
under Charges, and totalled for the month and year.

## 6. People and dues
Payments to and from the same number gather under a person the user can name.
Lent and owed money stays open until it is settled. When money arrives from a
person who owes, Review asks whether it settles the debt. A shop tab counts as
spending on the day it is paid. "Write a reminder" opens the phone's own
messages app with the text ready. The app itself never sends anything.

## 7. Coming up
Bills, rent, recharges and savings that repeat are found from past entries and
given a next date. Parcels to be paid on delivery are added by hand with their
date, and join the ledger when the user taps Paid. This replaces the old COD
form. The screen also shows about what will be left after each payment. Money
not yet received, salary included, is never counted.

## 8. Reports
Three reports for any month. **Cash flow** goes from the opening balance to the
closing one, as a bridge chart and a statement with the same days of last month
beside it. **Spending** compares with last month day by day, then lists
categories in three groups with the change in each. **Trend** shows in, spent,
share left and closing balance for six months, twelve or all.

## 9. Search that adds up
"pathao over 300" finds the entries and gives their total,
average and amount per month.

## 10. Statement
PDF or spreadsheet for a month, three months, any range, or the country's own
year (July to June in Bangladesh; see 19). It opens and closes with balances
that reconcile. Account and phone numbers are hidden by default.

## 11. Your data is yours
A backup is one file, locked with a passphrase, saved where the user picks.
Restore works on a new phone. App lock by fingerprint or phone PIN. One tap
hides all amounts.

## 12. Bangla
The whole app in Bangla, with Bangla digits, and light and dark themes that
follow the phone.

## Part two

Start part two only when M0 to M10 are done. Each feature below names its
screen in `05` and its test data in `data/`.

## 13. Countries
Each country is a pack: its senders, message layouts, currency signs, number
grouping, the month its year starts, and a short, honest list of what messages
there leave out. The user picks a country on first run and can change it in
Settings (screen 24). A pack has one of three states, and the screen shows it:

- **Tested**: Bangladesh. A known layout is counted at once.
- **Proving**: India, Kenya, Nigeria, South Africa. The layouts come from
  public samples, not from a phone. The app reads the message and fills
  everything in, but counts it by itself only after three messages in a row
  from that layout have agreed with the printed balance on this phone. Until
  then each one waits in Review with one question, "Is this right?".
- **Learning**: Pakistan, the Philippines. No layouts yet. The general reader
  fills in what it can and always asks. The user can teach it (14).

More than one pack can be on, for someone with accounts in two countries. The
chosen country sets the currency of the totals. Entries in another currency
follow the rule under "What counts, exactly".

## 14. Teach it a message
In Review, when no layout fits, the user taps the parts of the message itself:
the amount, the balance, the other party, the reference. Then they say what
kind it was. That becomes a layout for that sender, kept on this phone, and it
starts as proving (screen 25). "What it has learned" lists these layouts. Each
can be switched off, removed, or shared as a small file in which every digit
and name is replaced, so nothing personal leaves. Another user can bring that
file in. A layout that came from a file starts as proving too.

## 15. Not confirmed
A message that says money arrived is held as "not confirmed" when it follows a
provider's layout but came from a phone number, or when its printed balance
does not follow from the last one on an account whose balances have added up
so far (screen 26). It is shown and not counted. The next message from the real
sender settles it without the user: the money came, or it did not. The user can
also answer by hand after checking the provider's own app.

The app never calls a message fake or a scam. A late or missing message gives
the same sum as a false one, so the app says only what it knows: "The balance
in this message does not follow from your last one."

## 16. Other ways in
Three ways that need no SMS permission:
- **Share**: from the phone's messages app, share a message to Bengal Ledger.
- **Paste**: paste a message anywhere the app asks for one.
- **Bring in a statement**: a CSV file from the bank or wallet. The app guesses
  which column is which and the user can change it (screen 27). Rows already in
  the ledger are not added twice. New rows are listed first, and nothing is
  added until the user says so. A statement row with a balance counts as a
  check, so a statement can close a gap.

Someone who refuses SMS, or whose phone will not allow it, can use the whole
app this way. This matters more every year: banks in several of these
countries are moving small alerts out of SMS.

## 17. What this app can do
A screen that asks Android for this app's own permission list each time it
opens and shows it in plain words, with "Use the internet: No" first (screen
28). Below: how many messages were read, kept and not kept, the version, and
the fingerprint of the key the build was signed with, to compare with the
download page.

## 18. Worth a look
Three quiet questions in Review. They are questions, never warnings:
- a charge higher than this account usually pays for that kind of payment
- two payments of the same amount to the same party within ten minutes
  (screen 30)
- a regular bill with a fixed amount that has changed

Both payments are still counted, because both left the account. If the user
says it was a mistake, the app writes a message for the provider with the
reference, time and amount, and opens the share sheet. The user sends it. The
app sends nothing.

## 19. The year, and a balance on any date
The year follows the country: July to June in Bangladesh and Pakistan, April to
March in India, March to February in South Africa, January to December in
Kenya, Nigeria and the Philippines. The Year screen (29) is the statement for
the year so far and closes the same way a month does. "Balance on any date"
gives every account at the end of that day. These are the user's own figures.
The app does not work out tax and says so on the screen.

## 20. Days covered
One line on Coming up and on Trend: "About 45 days of your usual spending". It
is the total balance divided by the average spent per day over the last three
complete months. With fewer than three complete months it is left out.

## 21. Money put away, and money owed to a provider
Two more kinds of account.
- **Savings**: a DPS, a fixed deposit, M-Shwari. Listed on Home under the
  accounts as "Put away", outside the total (screen 31).
- **Credit**: Fuliza, an overdraft, a wallet loan. It is what the user owes a
  provider. It adds to "You owe" and is outside the total.

The total balance is bank, wallet and cash, and nothing else. When a payment is
partly paid by credit, the provider sends a second message with the same
reference. That is a second entry on the same payment, not a second payment.

## 22. Work and personal
An account or an entry can be marked as work. A till account, such as Pochi la
Biashara, is work from the start. When anything is marked, Home, Ledger and
Reports show three chips: All, Personal, Work. "All" always equals the figures
without the chips.

Also in part two: holding the app icon offers "Add an entry", which opens
screen 10.

## What it is not
No budgets, scores, tips, streaks, ads or accounts. No loan offers. No reading
of other apps' notifications. No background service and no SMS receiver: the
inbox keeps the messages, so reading new ones each time the app opens misses
nothing. No camera, no AI model, no tax advice. It never calls a message fake.

## What counts, exactly
All sums use the chosen country's currency. Entries in another currency (a
dollar card payment) show in their own currency and stay out of totals, with
a line under the total such as "2 entries in USD not included".

| Figure | Formula |
|---|---|
| In | sum of `income` |
| Spent | sum of `spend`, plus all charges, minus `refund` |
| Saved | sum of `saving` |
| Total balance | latest balance of every active bank, wallet and cash account. Credit cards, savings accounts and credit accounts are left out |
| Put away | latest balance of every active savings account |
| Owed to you | open `lent` minus `paid_back` |
| You owe | open `borrowed` minus `repaid`, people and providers together |
| Statement | opening + in + paid back + borrowed into an account - spent - saved - lent - repaid - not explained = closing |
| Change since a date | balance now - balance at the start of that day |
| Share left | (in - spent) / in, one decimal. Hidden when nothing came in |
| Average month | mean of in - spent over the complete months in range, at least two |
| Same days last month | from the 1st to the end of the same day number, or the month's last day if it is shorter |
| Varying bill | middle of the last six, rounded to the nearest 100, shown with "about" |
| Left after coming up | total balance minus the payments due in the next 30 days |
| Year | from the first day of the country's year to today, with the statement formula |
| Balance on a date | each account's balance history at the end of that day |
| Days covered | total balance / (spent in the last three complete months / days in those months), rounded down |
| Usual charge | this amount x (sum of charges / sum of amounts) over earlier entries of the same kind on the same account that carry a charge, rounded to the nearest minor unit |

Groups: **Fixed** is Rent, Bills, Phone and School. **Everyday** is Groceries,
Eating out, Shopping, Transport and Health. **Other** is Family, Charges,
Cashback and the rest.

"Not explained" is the net of open gaps. It is negative when money went out.

A shop tab is a `borrowed` entry with no account. It raises "You owe" and leaves
balances and the statement alone until it is paid.

Money borrowed from a credit account and paid back to it cancels out in the
statement: `borrowed into an account` and `repaid` are both in the formula.
A message held as not confirmed is in no figure until it is settled.
