# Google Play listing: Bengal Ledger 2.1.0

Nothing here has been uploaded. A person opens the Play account, pastes this
text and sends the permissions form.

## Short description
Your payment SMS as a ledger. Checks every balance. Never uses the internet.

## Full description
Bengal Ledger turns the payment SMS already on your phone into a ledger you can trust. It is for anyone whose bank or mobile wallet confirms each payment by SMS. Everything stays on your phone. The app has no internet permission, no account and no sign-in.

WHAT IT READS
- Bangladesh, tested: bKash, Nagad, Pathao Pay, DBBL, EBL, City Bank and AMEX, Al-Arafah, Midland.
- India, Kenya, Nigeria and South Africa, where it reads and asks first: HDFC Bank, State Bank of India, Axis Bank, M-PESA, Airtel Money, KCB, Equity Bank, Co-operative Bank, GTBank, Zenith Bank, Moniepoint, OPay, FNB, Absa, Capitec. Here the app asks "Is this right?" before it counts an entry, until three printed balances in a row agree with its own sum.
- Pakistan and the Philippines: learning. Teach it a message by tapping the amount, the balance, the name and the reference once.
- Verification codes, offers and personal messages are never saved.

BALANCES THAT ADD UP
- The balance a message prints is the truth for its account.
- A move between your own accounts is not counted as spending.
- When a balance does not follow, the app shows the gap with the sum and asks what happened.
- A message from a phone number, or one whose balance does not follow, is held as not confirmed and changes no total.
- A charge higher than usual, the same payment twice, or a bill whose price changed is pointed out.

WORKS WITHOUT SMS ACCESS
- Add an entry by hand, also from the app icon's shortcut.
- Share a message from your messages app, paste one, or bring in a CSV statement.

REPORTS AND YOUR DATA
- Cash flow, spending, trend, the year, the balance on any date, people and dues, and what is coming up.
- A statement as a PDF or a spreadsheet, made on the phone.
- An encrypted backup file that you keep, a lock with your fingerprint or PIN, and hidden amounts.
- Settings, "What this app can do", shows the permissions Android has given the app, read fresh each time.
- English and Bangla. Light and dark.

## Permissions form: `READ_SMS`

### Core functionality
Personal finance: a ledger built from payment messages (SMS-based money management).

### Why the app needs `READ_SMS`
In the countries the app serves, a bank or mobile wallet confirms each payment with an SMS that prints the amount, the charge, a reference and the balance after it. People rely on that message as their record. Bengal Ledger reads the inbox on the phone when the user opens the app, turns payment messages into ledger entries, and checks each printed balance against its own sum. That check is the app's main feature and needs the text of the messages.

### How the app uses the permission
- It reads the inbox only when the app is open. There is no background service, no `RECEIVE_SMS` and no `SEND_SMS`.
- It keeps payment messages only. Verification codes, offers and personal messages are read in memory and never written to the database.
- It asks for the permission after a screen that explains why, and the user can refuse.

### How the data is protected
1. The release build has no `INTERNET` and no `ACCESS_NETWORK_STATE` permission. Both are removed in the release manifest, so the app cannot send anything by itself.
2. Cloud backup and device transfer are switched off (`android:allowBackup="false"` and data extraction rules that exclude everything).
3. A file leaves the phone only when the user saves or shares it: a statement, or a backup that is encrypted with the user's passphrase.
4. The app asks for `READ_SMS` and `USE_BIOMETRIC` only. It has no contacts access, no notification listener and no accessibility service.
5. The app works without the permission: entries by hand, shared or pasted messages, and a CSV statement.
