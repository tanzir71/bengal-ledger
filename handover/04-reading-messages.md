# 04. How a message becomes an entry

This file states rules and expected results. They have not been run as code.
Turn every sample below into a test before you write the reader, and trust
the samples over the wording of a rule. They extend a reader that works.

The layouts follow the sanitised samples in `nadimtuhin/bd-trx-parser` (MIT,
Copyright (c) 2026 Nadim Tuhin). Credit it in `NOTICE.md`. All names, numbers
and references here are made up. Banks change their layouts without notice, so
a message that does not fit must fall to Review, never to a guess.

Part one builds the Bangladesh reader. Build it as one pack among several, as
"Packs" below says, so that part two adds countries without touching it. The
samples for other countries are in `data/markets.json`. Their layout shapes
were checked against public sample lists, chiefly `pesaclarity/ujumbe-parsers`
(Apache-2.0) for Kenya. Credit it in `NOTICE.md` too. No code or text was
copied from any of them, and every message in these files is made up.

## Start from what works
The current reader is `_parseMessage` in `lib/services/sms_service.dart`. The
owner has tested the app and it works. Keep it as the baseline:

1. Before changing anything, copy that method unchanged into
   `test/baseline/v1_reader.dart` as a plain function, and write tests that record
   what it returns for every sample below and every message in
   `data/demo-month.json`. Those tests describe version 1. Never edit them.
2. Build the new reader beside it.
3. `test/baseline/compare_test.dart` runs both on the same messages. Each
   difference must match one line of the table "Where the new rules differ". Any
   other difference is a bug in the new reader.
4. **Never lose a message version 1 would have recorded.** If the new reader is not
   sure, the message goes to Review with version 1's amount and direction filled
   in. It is ignored only for a reason in the table.

### What version 1 does
- Amount: the first number that follows BDT, Tk, Tk., Amount, Total, by, for, with,
  received, paid, debited, credited, balance, payment, cod or "cash on delivery".
- Direction: in if the message holds "received", "cash in", "credited" or
  "remittance". Otherwise out.
- Any sender counts. A custom sender with no such number is still recorded, with
  the first number in the message, or 0.
- The same date, amount and sender is taken as the same message.
- Balance, charge, reference, the other party, account and transfers are not read.

### Covered already, and new
Worked out by reading the code against the samples below, not by running it. Step
1 checks it.

| Part | State |
|---|---|
| Amount in the taka samples that move money | Covered. Version 1 finds the right amount in all of them, except the one in Bangla digits |
| Direction of plain payments, purchases, bills, transfers and receipts | Covered |
| Messages from custom senders | Covered |
| Not adding a message twice | Covered, stricter than it should be |
| Balance, charge, reference, party, account | New, untested |
| Transfers joined and kept out of spending | New, untested |
| Codes, offers and personal messages left out | New, untested |
| Refunds, failed and reversed payments | New, untested |
| Bangla digits, and dollar card payments | New, untested |
| Asking when unsure, and learning from answers | New, untested |
| "Does it add up", what repeats, dues | New, untested |

### Where the new rules differ, and why
| Message | Version 1 | New | Why |
|---|---|---|---|
| bKash "Received Recharge request" | in | out | money left the wallet |
| City Bank "Deposit" with a salary | out | in | it has none of the four words for money in |
| Reversed payment, failed recharge | out | refund, in | the money came back |
| Cashback | in | refund, in | it lowers spending, it is not income |
| Bank to wallet, cash in, cash out, ATM, paying a card | in or out | move | own money |
| Transfer to a DPS account | out | saving | own money |
| Card bill with a due date | out | Coming up | nothing has been paid yet |
| Codes, offers, prices | out | ignored | no money moved |
| "I paid Tk 500" from a phone number | out | ignored | a person wrote it, not a bank |
| Bangla digits | not recorded | read | they hold a real payment |
| Card payment in USD | not recorded | recorded in USD | it holds a real payment |
| A bank the app has not seen | recorded | Review, amount filled | whose account is it |
| Same amount, sender and day, twice | second one dropped | both kept | compared by the whole message |

## Packs
Everything that belongs to one country sits in a pack in `lib/parsing/packs/`,
one folder per country (`bd/` in part one). A pack gives:

| Part | Bangladesh |
|---|---|
| id, currency, signs | `bd`, BDT, and `BDT`, `Tk`, `Tk.`, `৳` |
| grouping | lakh (1,03,200.00). Others group in thousands |
| year starts | July |
| sender rule | how a raw sender becomes a provider, or none |
| providers | name, account type, sender ids |
| layouts | in order, per provider. Each reads one message or says it does not fit |
| names to categories | the short list under "Rules from answers" |
| trust | tested |

A layout returns a reading: result, kind, direction, amount, charge, balance,
what the balance means (`money`, `available` or `credit_left`), the smallest
step of the balance (1 minor unit unless the pack says otherwise), party,
reference, the account or sub-account it names, and for a notice the due date.
The reader, the pairing and the balance check use only readings. They never
name a provider, a sender id or a currency sign. `test/pack_boundary_test.dart`
fails if a provider name or sender id from `data/markets.json` appears in
`lib/` outside `lib/parsing/packs/`.

`trust` is `tested`, `proving` or `learning`. It is the state the pack's
layouts start in. `learning` means the pack has no layouts yet.

Part one ships the Bangladesh pack and the general reader. The other six
countries keep what version 1 gave them: the general reader with that
country's signs, never higher than unsure, so nothing version 1 recorded is
lost.

## Four results
- **money**: known sender and known layout. Booked at once.
- **unsure**: an amount and a direction, but something is missing. Review.
- **notice**: a bill with a due date. Goes to Coming up, never to totals.
- **ignore**: anything else. Not stored.

## Order of work
1. Tidy: Bangla digits to 0-9, CRLF to LF, runs of spaces to one.
2. Codes: OTP, one time password, verification code, security code: ignore.
   Do this before anything else, even when an amount is present.
3. Match the sender with the pack's sender rule. In Bangladesh: ignore case,
   spaces and hyphens.
4. Try that provider's layouts in the order below. First match wins.
5. Known sender, no layout: "failed", "declined" or "insufficient" is ignore,
   otherwise go to 6 but never higher than unsure.
6. General reader for every other sender. It needs a currency and amount, an
   action word (debited, paid, purchased, withdrawn, sent, credited, received,
   deposited, refunded) and proof: a masked account or card, a reference, or a
   printed balance. With all three it is unsure. Without proof, it is still unsure
   if version 1 would have recorded it, unless it is an offer, a code or comes
   from a phone number. Those are ignore.
   A courier or shop message with "COD" or "cash on delivery" and an amount asks
   "Is this a parcel to pay for?" and a yes puts it in Coming up.
   A custom sender from version 1 is never ignored. At worst it is unsure.
7. Apply the user's rules, which may turn unsure into money.

Amounts: one of the pack's currency signs (`BDT`, `Tk`, `Tk.` or `৳` in
Bangladesh), then digits with either comma style and an optional trailing dot.
The general reader never books a number without a currency sign in front of
it. Version 1 accepts one after words like "Amount" or "paid": fill it in and
ask. A layout written for one sender may read an amount that has no sign,
because some banks print none (the State Bank of India and Zenith samples in
`data/markets.json`). That is allowed only inside that sender's own layout.
The signs of each country are in `data/markets.json`.

## Senders (Bangladesh pack)
| Provider | Sender ids |
|---|---|
| bKash | bKash, 16247 |
| Nagad | Nagad, 16167 |
| DBBL | DBBL, 16216, NexusPay |
| EBL | EBL, 16230 |
| City Bank and AMEX | CityBank, 16234, AMEX |
| Al-Arafah | AIBL, 16268 |
| Midland | Midland, MDB |
| Pathao Pay | PathaoPay |

## Layouts and samples
Result is written as kind, direction, amount, charge, balance, party. "ask"
means unsure, followed by the one thing to ask.

### bKash (account: wallet)
Reversals come before the payment they reverse.

| Message | Result |
|---|---|
| Your Send Money Tk 500.00 to 01912****77 has been reversed. Balance Tk 1,000.00. TrxID ZZ12YY34XX | refund, in, 500, 0, 1000, 01912****77 |
| Mobile Recharge request has failed. Tk 108.00 returned to your bKash account. | refund, in, 108, 0, none, Failed recharge |
| You have received Cashback Tk 67.30 for Payment to SHOPNO. Balance Tk 1,301.86. | refund, in, 67.30, 0, 1301.86, SHOPNO |
| You have received remittance. / Amount: Tk 36,597.11 / Sender: JOHN DOE / Country: UAE / TrxID: KL56MN78OP | income, in, 36597.11, 0, none, JOHN DOE |
| You have received govt. incentive for remittance. / Incentive Amount: Tk 914.93 / TrxID: QR90ST12UV | income, in, 914.93, 0, none, Remittance incentive |
| You have received deposit from iBanking of Tk 2,500.00 from Pubali Bank. Fee Tk 0.00. Balance Tk 3,801.86. TrxID IJ12KL34MN | move, in, 2500, 0, 3801.86, Pubali Bank |
| You have received Tk 10,000.00 from 01800****02. Ref family. Fee Tk 0.00. Balance Tk 15,234.56. TrxID EF12GH34IJ at 12/10/2026 18:30 | income, in, 10000, 0, 15234.56, 01800****02 |
| Bill successfully paid. / Biller: DESCO (POSTPAID) / A/C: 12****78 / Amount: Tk 2,910.00 / Fee: Tk 0.00 / TrxID: CD78EF90GH / Balance: Tk 3,090.00 | spend, out, 2910, 0, 3090, DESCO (POSTPAID) |
| Received Recharge request of Tk 400.00 for 01700****01. Balance Tk 1,000.00. TrxID WX34YZ56AB | spend, out, 400, 0, 1000, 01700****01 |
| Payment Tk 300.00 to SHOPNO-RM12345 successful. Fee Tk 0.00. Balance Tk 1,234.56. TrxID AB12CD34EF at 12/10/2026 13:45 | spend, out, 300, 0, 1234.56, SHOPNO (drop the -RM number) |
| Payment of Tk. 100to Merchant is successful. Balance Tk 46.72. TrxID DJN9G0UH0V at 23/10/2026 22:14 | spend, out, 100, 0, 46.72, Merchant |
| Send Money Tk 500.00 to 01912****77 successful. Ref rent. Fee Tk 5.00. Balance Tk 679.56. TrxID MN90OP12QR at 12/10/2026 14:00 | spend, out, 500, 5, 679.56, 01912****77 |
| Cash Out Tk 1,000.00 to 01712****99 successful. Fee Tk 18.50. Balance Tk 2,345.00. TrxID ST34UV56WX | move to cash, out, 1000, 18.50, 2345, 01712****99 |
| Cash In Tk 2,000.00 from 01812****88 successful. Fee Tk 0.00. Balance Tk 4,345.00. TrxID YZ78AB90CD | move from cash, in, 2000, 0, 4345, 01812****88 |
| Get 10% cashback on your next Payment with bKash! T&C apply. | ignore |

### Nagad (account: wallet)
The first line names the action. Then one field per line.

| Message | Result |
|---|---|
| Money Received. / Amount: Tk 1,500.00 / Sender: 01712****99 / Ref: N/A / TxnID: 73ABCD12 / Balance: Tk 2,345.67 / 12/10/2026 14:05 | income, in, 1500, 0, 2345.67, 01712****99 |
| Cash In Successful. / Amount: Tk 3,000.00 / Uddokta: 01812****88 / TxnID: 73EFGH34 / Balance: Tk 5,345.67 | move from cash, in, 3000, 0, 5345.67, 01812****88 |
| Cash Out Successful. / Amount: Tk 1,000.00 / Uddokta: 01912****77 / TxnID: 73IJKL56 / Charge: Tk 12.50 / Balance: Tk 4,333.17 | move to cash, out, 1000, 12.50, 4333.17, 01912****77 |
| Send Money Successful. / Amount: Tk 500.00 / Receiver: 01612****66 / Ref: rent / TxnID: 73MNOP78 / Charge: Tk 5.00 / Balance: Tk 3,828.17 | spend, out, 500, 5, 3828.17, 01612****66 |
| Payment Successful. / Amount: Tk 250.00 / Merchant: DEMO STORE / TxnID: 73QRST90 / Balance: Tk 3,578.17 | spend, out, 250, 0, 3578.17, DEMO STORE |

### DBBL
"C/B" is the balance. DBBL never names the shop or the other side.

| Message | Result |
|---|---|
| Dear Customer, your A/C ***1234 debited (ATM Cash Withdrawal) by Tk5,000.00 on 12-Oct-26 10:22:11. C/B Tk12,345.67 | move to cash, out, 5000, 0, 12345.67, ATM |
| Dear Customer, your A/C ***1234 debited (POS Purchase) by Tk1,200.50 on 13-Oct-26. C/B Tk10,295.17 | ask where, out, 1200.50, 0, 10295.17 |
| Dear Customer, your A/C ***1234 debited (Fund Transfer) by Tk18,000.00 on 02-Dec-26. C/B Tk75,200.00 | ask what for, out, 18000, 0, 75200 |
| Dear Customer, your A/C ***1234 credited (Fund Transfer) by Tk1,00,000.00 on 14-Oct-26. C/B Tk1,10,295.17 | ask what for, in, 100000, 0, 110295.17 |

### EBL
"EBL CARDS" is a credit card: its balance is credit left.

| Message | Result |
|---|---|
| AC 101***111 is credited with BDT 25,000.00 BEFTN Inward from ACME TRADING LTD. Balance is BDT 1,02,345.67. EBL | income, in, 25000, 0, 102345.67, ACME TRADING LTD |
| AC 101***111 is debited with BDT 2,000.00 NPSB Fund Transfer to 1234****5678. Balance is BDT 98,765.43 | ask what for, out, 2000, 0, 98765.43, 1234****5678 |
| Purchase txn BDT 6,000.00 from GREEN LEAF CAFE DHAKA.Card 422222**2222 on 30-Sep-26 14:22. Your A/C 101***111 Balance BDT 45,000.00 | spend, out, 6000, 0, 45000, GREEN LEAF CAFE DHAKA, account 101***111 |
| Purchase txn BDT 1,499 from DARAZ.COM.BD.Card 422222**2222 on 01-Oct-26 09:10. | spend, out, 1499, 0, none, DARAZ.COM.BD |
| Cash WD BDT5000 from EBL GULSHAN BRANCH ATM. Card 422222**2222 on 06-Oct-26 20:01. Your A/C 101***111 Balance BDT 40,000.00 | move to cash, out, 5000, 0, 40000, account 101***111 |
| EBL CARDS: Purchase txn BDT 1,250.50 from SHOPNO SUPERSTORE. Card 411111**1111 on 02-Oct-26. Balance: BDT 14,750.50 | spend, out, 1250.50, 0, credit left 14750.50, SHOPNO SUPERSTORE |
| EBL CARDS: Purchase txn USD 15.99 from NETFLIX.COM.Card 411111**1111 on 03-Oct-26. | spend, out, USD 15.99, NETFLIX.COM |
| EBL CARDS: Payment of USD 120.00 credited to Card 411111**1111 on 05-Oct-26. | move to card, in, USD 120 |
| EBL CARDS: Purchase transaction USD 15.99 has been reversed to card 411111**1111. | refund, in, USD 15.99 |

### City Bank and AMEX
| Message | Result |
|---|---|
| 12-Oct-2026 / Citytouch Fund Transfer / Tk. 5,000.00 Withdrawal / Tk. 20,345.50 Balance / A/C: 9900***0042 | ask what for, out, 5000, 0, 20345.50 |
| 13-Oct-2026 / Salary ACME LTD / Tk. 80,000.00 Deposit / Tk. 1,00,345.50 Balance / A/C: 9900***0042 | income, in, 80000, 0, 100345.50, Salary ACME LTD |
| 14-Oct-2026 / USD rate 122.50 / AMAZON WEB SERVICES / Tk. 1,225.00 Purchased / Tk. 99,120.50 Balance / A/C: 9900***0042 | spend, out, 1225, 0, 99120.50, AMAZON WEB SERVICES |
| Tk. 1,000.00 has been debited from your A/C: 9900***0042 for bKash transfer. | move to bKash, out, 1000 |
| Tk. 2,500.00 credited to A/C 9900***0042 by Citytouch transfer from 1781***2210. Balance Tk. 3,000.00 | income, in, 2500, 0, 3000, 1781***2210 |
| Tk. 3,634.00 purchased at RANG BANGLADESH LTD JAMUNA FUT / CARD NO: 371***999 / Bal Tk. 1,20,000.00 | spend, out, 3634, 0, credit left 120000, RANG BANGLADESH LTD JAMUNA FUT |
| Tk. 28,260.00 payment received / CARD NO: 371***999 | move to card, in, 28260 |

In the line style, the balance comes before the word "Balance".

### Al-Arafah, Midland, Pathao Pay
| Message | Result |
|---|---|
| AIBL: Your A/C 100200****300 has been Debited by BDT 2,750.00 on 12-OCT-26. Ref: FT26285ABCD. Balance: BDT 45,678.90 | ask what for, out, 2750, 0, 45678.90 |
| AIBL: Tk. 5000 has been Transfered from A/C: 100200****300 to DPS A/C. | saving, out, 5000, DPS |
| MDB: Thanks for using MDB Visa Card# 455555*5555 for BDT 1,050.00 at APON FAMILY MART on 11-Oct-2026 18:30. Balance is BDT 23,456.00 | spend, out, 1050, credit left 23456, APON FAMILY MART |
| MDB: Dear Cardmember, your MDB Card# 455555*5555 bill on 15-Oct-2026 is BDT 12,345.00 Dr. Min due BDT 617.00. Due date 05-Nov-2026. | notice, 12345, due 5 Nov 2026 |
| PathaoPay: Paid to Pathao Food. / Amount BDT 938.00 Fee BDT 0.00 / Balance BDT 1,062.00 / Txn ID: PP12345678 | spend, out, 938, 0, 1062, Pathao Food |

### Traps
| Sender and message | Result |
|---|---|
| GP: Buy 5GB for Tk 99, valid 7 days. Dial *121*3#. | ignore |
| Aarong: Get 20% discount with Tk 2000 purchase at all outlets. | ignore |
| bKash: Your bKash verification code for Payment of Tk 5,000.00 is 482910. | ignore |
| +8801000000000: Bhai I paid Tk 500 for lunch, send me when you can | ignore |
| PRIMEBANK: Your A/C 2114***0098 has been debited BDT 3,200.00 on 20-Dec-26. Balance BDT 11,800.00 | ask whose account, out, 3200, 0, 11800 |
| UNKNOWNBNK: A/C 5512***88 debited Tk ১,৫০০.০০. Balance Tk ৮,২৫০.০০ | ask whose account, out, 1500, 0, 8250 |
| bKash: Auto Pay: Tk 600.00 paid for Chorki. Balance Tk 400.00. TrxID AA11BB22CC | ask, out, 600, 0, 400 |

## Joining the two sides of a transfer
An out and an in form one move when all of these hold:
- they are on two different accounts of the user, in the same currency
- the amounts are equal, or differ by exactly the charge of the out side
- they are within 30 minutes, and there is only one candidate
- the out side is `move`, or an unsure bank transfer, and the in side is
  `move`

Up to 24 hours apart, or with more than one candidate, ask in Review: "Is this
the same money?" Cash out, ATM and cash in have one message only. Their other
side is always the cash account.

## Does it add up
For each account, take its messages that print a balance, oldest first:

```text
expected = previous balance + everything booked on the account since then
gap      = expected - stated balance
```
"Everything booked" includes the message's own entry, its charge, the other
side of moves, hand entries and entries left as not explained.
- gap 0: ok.
- Same minute: try the messages in the other order before calling it a gap.
- gap equal to the message's own charge: the amount already held the charge.
  Mark it and carry on.
- otherwise: an open check, holding the gap and both messages.

Run it again from the changed point whenever an entry is added, edited,
deleted, split or restored. When a gap closes, it goes away without a word.
Skip credit cards and accounts whose messages print no balance, and show
"worked out from your entries" for the latter. Entries still in Review hold a
stated balance too: until they are answered, a gap they would explain says
"waiting for your answer" instead of "missing".

## Rules from answers
A rule is sender, layout and party, giving kind, category and person. The most
exact rule wins. After an answer, offer once: "Also use this for 6 earlier
entries?" Two answers that disagree remove the rule and go back to asking.

Starting categories: Rent, Groceries, Bills, Transport, Shopping, Eating out,
Phone, Family, Health, School, Charges, Other. Ship a short list of common
names to categories (DESCO, DPDC, WASA, Titas, Link3 to Bills; Shwapno, Meena
Bazar, Unimart, Chaldal to Groceries; Pathao, Uber to Transport; Foodpanda to
Eating out; Daraz to Shopping). A user's rule always wins.

## What repeats
Group by person or party. Three or more entries are needed.
- Monthly: the day of the month varies by 3 or less over the last 3 months.
- Every n days: the middle gap, when most gaps are within 20% of it.
- Amount: fixed if the last 3 are equal, otherwise the middle of the last six,
  rounded to the nearest 100 and shown with "about".
Drop a plan that is 10 days late with no entry. Coming up covers the next 30
days. Its headline date is that of the last item in the list.

# Part two

The rules below are for M11 to M16. Their samples are in `data/markets.json`
(`samples` and `kenyaWeek`) and `data/cases.json`. In those files `expect`
holds what a layout reads. One table-driven test per file compares every key
in `expect` except `note`, `trap`, `why` and `joins`, which are explanations.
Do not copy the samples into Dart. Load the files.

In `expect`, a `balanceMinor` of `null` means the message prints no balance.
`ask` names the first question of an unsure result: `what for` (the kind is
not known), `who or where` (no party), `same money?` (it may be the other side
of a move) and `is this right?` (the general reader in a learning country).

## Sender rules
- **India**: senders look like `VM-HDFCBK-S`. Take the six letters after the
  first hyphen as the sender. Accept the endings `-S` (service) and `-T`
  (transaction). Ignore `-P` (advert) and `-G` (government), whatever the body
  says. A sender with no ending is matched on its six letters.
- **Kenya, Nigeria, South Africa, Pakistan, the Philippines**: as Bangladesh.
- **Every country**: a sender is a phone number when it starts with `+` or has
  eight or more digits. A short code of three to six digits is not one.

## Proving
A layout has a state: `tested`, `proving`, `proved` or `off`. Layouts of the
Bangladesh pack are tested. Layouts of the other packs, taught layouts and
layouts from a file start as proving.

- A proving layout reads the message in full. The entry waits in Review with
  everything filled in and one question, "Is this right?".
- Count the messages in a row, per layout, whose printed balance agrees: the
  balance check between this message and the last printed balance on the
  account gives no gap. Entries that wait are part of that check, as if they
  were counted. A message with no earlier balance to compare with counts
  neither way. A layout that prints no balance counts "yes" answers given
  without a change instead.
- At three in a row the layout is proved on this phone. Its waiting entries
  that agreed are counted at once, and new ones are counted as they come.
- If the user corrects the amount, direction or balance of an entry from a
  proved layout, the layout goes back to proving and the count to zero.
- On first run, read oldest first. A layout then proves itself on old messages,
  and nothing is left to answer when the balances agree.

`data/cases.json` `taught.proving` gives the four steps: asks, asks, asks,
books.

## What differs by country
`leftOut` in `data/markets.json` says what each country's messages do not
tell. Show those lines on screen 24. The traps the samples cover:

| Country | Trap | Rule |
|---|---|---|
| Kenya | "Amount you can transact within the day is 493,500.00" ends many M-PESA messages | never a balance. Only "M-PESA balance is" gives one |
| Kenya | a payment and its Fuliza message carry the same code | the Fuliza message is a `borrowed` entry from the credit account, joined to the payment. Its charge is the access fee. What is owed is the outstanding amount in the message |
| Kenya | "used to fully pay your outstanding Fuliza" | `repaid`, to the credit account |
| Kenya | "transferred to M-Shwari account" prints two balances | `saving`, to the savings account. The second balance is that account's |
| Kenya | "New Pochi balance is" | a separate wallet account, marked work, with its own chain of balances |
| Kenya | "Give Ksh2,000.00 cash to" an agent | money in from cash: a `move` |
| Kenya | "Failed. Insufficient funds" prints a balance | ignore. Nothing moved |
| Kenya | numbers are partly hidden, such as `0722***111` | keep the party as printed |
| India | some UPI debits print no balance and no currency sign | read by that sender's own layout only. The account says "worked out from your entries" |
| India | no year in the date | take the year from the time the SMS arrived |
| India | "Your account balance is Rs.500. Maintain minimum balance." | ignore. Nothing moved |
| Nigeria | a fee arrives as its own debit, "Commission on NIP Transfer" | the reading has kind `charge`. It becomes the charge of the transfer just before it on the same account, within two minutes. With no such transfer it is a `spend` in Charges |
| Nigeria | "OWN ACCOUNT TRANSFER" | ask "Is this the same money?" |
| South Africa | "Avail R51276" is rounded to whole rand | the balance step is 100 minor units. A gap smaller than one step is not a gap |
| South Africa | "reserved for purchase" | a `spend`. A "REVERSAL" that follows is a `refund` |
| South Africa | the balance is the available balance | the reading says `available`. Checks still run, with the step above |
| Pakistan, Philippines | no layouts yet | general reader. The result is unsure with "Is this right?" |

Dates inside a message vary (`14/12/26`, `27-04-2026`, `26Apr26`, `2Apr`,
`5-Sep`). A layout names its own date form. When the message has no time, or a
date that cannot be read, use the time the SMS arrived.

## Teaching a layout
From Review, on a message no layout fits (screen 25). The user taps the amount,
the balance, the other party, the charge and the reference where the message
has them, and picks the kind: went out, came in or moved. Build a template from
the message. Each picked part becomes a slot with its name: `{amount}`,
`{balance}`, `{party}`, `{charge}`, `{reference}`. Every other run that holds
a digit becomes a slot too. A run goes on to the next space, and a full stop
or comma at its end is not part of it. It is `{date}` if it reads as a date
(`21-Dec-26`), `{account}` if it holds a star or follows "A/C", "AC", "Acct"
or "Account" (`5512***88`), and `{n1}`, `{n2}` and so on otherwise. The words
between stay fixed. `data/cases.json` `taught` shows the message, the picks and the
template:

```text
Your A/C {account} debited Tk {amount} at {party} on {date}. Avl Bal Tk {balance}. Ref {reference}
```

A template fits a message when the fixed words match in order and every slot
is filled: an amount by digits with separators, the party by any text up to
the next fixed word. It is tried only for the sender it was taught on, after
the pack's own layouts, and after the check for codes in step 2. The kind and
direction are the ones the user picked, so a "credited" message does not fit a
template made from "debited". Taught layouts live in the `layouts` table and
start as proving. The screen says how many earlier messages from that sender
fit, and reads them when the user saves.

**Safe copy.** To share a layout, replace every digit in the first message
with `0` and the party with `NAME`. Keep month names and fixed words. The file
holds the template, the kind, the sender id, the country and the safe copy. It
never holds a real message. A layout brought in from a file must have an
amount slot and at least three fixed words, and starts as proving.

## Not confirmed
For a message that says money came in.

1. **From a phone number.** If the body fits a layout of a known provider but
   the sender is a phone number, hold it: state `not_confirmed`, nothing
   counted. If it fits no layout it is ignored, as in part one.
2. **The balance does not follow.** The message prints a balance. Work out
   what it should print: the last printed balance on that account, plus
   everything counted since, plus this amount. If the two differ by more than
   the balance step, and the account's last check was ok, hold it. If the
   account already has an open gap, count the message and treat the difference
   as a gap, as in part one. This keeps the rule quiet where messages often go
   missing.

A message can be held for both reasons. Keep each one
(`sender_is_a_phone_number`, `balance_does_not_follow`), because screen 26
shows them.

A held message is in no total, and its printed balance is not used as a check.
It is settled by the next message on that account that prints a balance and
comes from the real sender, or by the user. "Counted since" below includes
that next message's own amount and charge:

| The next balance equals | Then |
|---|---|
| last balance + this amount + what was counted since | the money came. Count it. No gap |
| last balance + what was counted since | it did not come. State `not_counted`. No gap |
| the held message's own balance + what was counted since | the message was real and something before it is missing. Count it, and open a gap for the difference, placed before it |
| none of these | leave it held and keep the question in Review |

The user's answers are "It is in my balance" and "It never came". Say what
does not follow, with the sum, as on screen 26. The words "fake", "scam" and
"fraud" appear nowhere in the app. `data/cases.json` `notConfirmed` has three
messages and the two ways the second one is settled.

**The same payment twice.** Two messages on one account with the same
reference, read by the same layout, are one payment. The second attaches to
the entry and makes no new one (`sameMessageTwice`). The same reference read
by a different layout is a second entry on the same payment (the Fuliza case).

## Pasted and shared messages, and statement rows
A pasted or shared message has no sender and no arrival time. Try every layout
of the packs that are on. If the layouts of one provider fit and the user has
one account with that provider, use it. Otherwise ask which account. Take the
time from the message. If it has none, ask for the date. Nobody vouches for
the sender, so money in from pasted text is counted only when its balance
follows or it closes a gap. Otherwise it is held as not confirmed. Money out
that does not fit the balance goes to Review.

A statement is a CSV file with one header row (`data/cases.json` `statement`).
- Guess the columns from the header: date, details, money out, money in (or
  one signed amount), charge, balance, reference. The user can change each.
  Amounts may be quoted and use either comma style.
- A row is already in the ledger when the account has an entry with the same
  reference. With no reference: the same amount and direction within two
  minutes, or, when the file has dates only, the same day and the same balance
  after.
- A new row becomes an entry with `source = statement`. Its kind comes from the
  general reader's action words in the details, else from its column: out is
  `spend`, in is `income`. Its party is the details without a leading
  "Payment", "Purchase", "Paid to", "Transfer to" or "Transfer from".
- A row's balance is kept as a printed balance, so the checks run again from
  the first new row.
- Rows that cannot be read are counted and listed. Nothing is added until the
  user taps the button.

## Worth a look
Raised when a message is counted. Each is a Review item with its own two
answers. None changes a total.

| Question | When | Answers |
|---|---|---|
| `charge_higher` | all of these: the entry has a charge. The account has at least two earlier entries of the same kind with a charge (for a move, to the same account). None of them had this same charge. One of them was for the same amount or more and had a smaller charge. This charge is at least a quarter above the usual charge (see `02`) | "It is fine", "Write to the provider" |
| `paid_twice` | two `spend` entries of the same amount to the same party from the same account within ten minutes, with different references | "No, two payments", "Yes, by mistake" |
| `price_changed` | a `spend` plan whose last three amounts were equal gets a different amount | "It is fine", "Stop expecting it" |

"Write to the provider" and "Yes, by mistake" build a plain text with the
provider's name, the references, the times and the amount, and open the share
sheet. The app sends nothing.

The fourth condition of `charge_higher` keeps it quiet where charges go up in
steps with the amount, as M-PESA's do: a small payment has a high rate and
that is normal. Paying more than an equal or larger payment cost before is
not. Entries loaded as history count as earlier entries, but only a message
that is counted now can raise a question. Loading the demo month by itself
raises none of the three, and neither does the Kenya week.
