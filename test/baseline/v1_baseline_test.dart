import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'v1_reader.dart';

/// Records version 1's exact behaviour on every sample in 04-reading-messages.md
/// and every message in handover/data/demo-month.json.
/// Never edit this file after it is committed.
void main() {
  test('v1 baseline on 04-reading-messages.md samples', () {
    final cases = <(String, String, double?, String?)>[
      // bKash
      ('bKash', 'Your Send Money Tk 500.00 to 01912****77 has been reversed. Balance Tk 1,000.00. TrxID ZZ12YY34XX', 500.0, 'Expense'),
      ('bKash', 'Mobile Recharge request has failed. Tk 108.00 returned to your bKash account.', 108.0, 'Expense'),
      ('bKash', 'You have received Cashback Tk 67.30 for Payment to SHOPNO. Balance Tk 1,301.86.', 67.30, 'Income'),
      ('bKash', 'You have received remittance.\nAmount: Tk 36,597.11\nSender: JOHN DOE\nCountry: UAE\nTrxID: KL56MN78OP', 36597.11, 'Income'),
      ('bKash', 'You have received govt. incentive for remittance.\nIncentive Amount: Tk 914.93\nTrxID: QR90ST12UV', 914.93, 'Income'),
      ('bKash', 'You have received deposit from iBanking of Tk 2,500.00 from Pubali Bank. Fee Tk 0.00. Balance Tk 3,801.86. TrxID IJ12KL34MN', 2500.0, 'Income'),
      ('bKash', 'You have received Tk 10,000.00 from 01800****02. Ref family. Fee Tk 0.00. Balance Tk 15,234.56. TrxID EF12GH34IJ at 12/10/2026 18:30', 10000.0, 'Income'),
      ('bKash', 'Bill successfully paid.\nBiller: DESCO (POSTPAID)\nA/C: 12****78\nAmount: Tk 2,910.00\nFee: Tk 0.00\nTrxID: CD78EF90GH\nBalance: Tk 3,090.00', 2910.0, 'Expense'),
      ('bKash', 'Received Recharge request of Tk 400.00 for 01700****01. Balance Tk 1,000.00. TrxID WX34YZ56AB', 400.0, 'Income'),
      ('bKash', 'Payment Tk 300.00 to SHOPNO-RM12345 successful. Fee Tk 0.00. Balance Tk 1,234.56. TrxID AB12CD34EF at 12/10/2026 13:45', 300.0, 'Expense'),
      ('bKash', 'Payment of Tk. 100to Merchant is successful. Balance Tk 46.72. TrxID DJN9G0UH0V at 23/10/2026 22:14', 100.0, 'Expense'),
      ('bKash', 'Send Money Tk 500.00 to 01912****77 successful. Ref rent. Fee Tk 5.00. Balance Tk 679.56. TrxID MN90OP12QR at 12/10/2026 14:00', 500.0, 'Expense'),
      ('bKash', 'Cash Out Tk 1,000.00 to 01712****99 successful. Fee Tk 18.50. Balance Tk 2,345.00. TrxID ST34UV56WX', 1000.0, 'Expense'),
      ('bKash', 'Cash In Tk 2,000.00 from 01812****88 successful. Fee Tk 0.00. Balance Tk 4,345.00. TrxID YZ78AB90CD', 2000.0, 'Income'),
      ('bKash', 'Get 10% cashback on your next Payment with bKash! T&C apply.', null, null),
      // Nagad
      ('Nagad', 'Money Received.\nAmount: Tk 1,500.00\nSender: 01712****99\nRef: N/A\nTxnID: 73ABCD12\nBalance: Tk 2,345.67\n12/10/2026 14:05', 1500.0, 'Income'),
      ('Nagad', 'Cash In Successful.\nAmount: Tk 3,000.00\nUddokta: 01812****88\nTxnID: 73EFGH34\nBalance: Tk 5,345.67', 3000.0, 'Income'),
      ('Nagad', 'Cash Out Successful.\nAmount: Tk 1,000.00\nUddokta: 01912****77\nTxnID: 73IJKL56\nCharge: Tk 12.50\nBalance: Tk 4,333.17', 1000.0, 'Expense'),
      ('Nagad', 'Send Money Successful.\nAmount: Tk 500.00\nReceiver: 01612****66\nRef: rent\nTxnID: 73MNOP78\nCharge: Tk 5.00\nBalance: Tk 3,828.17', 500.0, 'Expense'),
      ('Nagad', 'Payment Successful.\nAmount: Tk 250.00\nMerchant: DEMO STORE\nTxnID: 73QRST90\nBalance: Tk 3,578.17', 250.0, 'Expense'),
      // DBBL
      ('DBBL', 'Dear Customer, your A/C ***1234 debited (ATM Cash Withdrawal) by Tk5,000.00 on 12-Oct-26 10:22:11. C/B Tk12,345.67', 5000.0, 'Expense'),
      ('DBBL', 'Dear Customer, your A/C ***1234 debited (POS Purchase) by Tk1,200.50 on 13-Oct-26. C/B Tk10,295.17', 1200.50, 'Expense'),
      ('DBBL', 'Dear Customer, your A/C ***1234 debited (Fund Transfer) by Tk18,000.00 on 02-Dec-26. C/B Tk75,200.00', 18000.0, 'Expense'),
      ('DBBL', 'Dear Customer, your A/C ***1234 credited (Fund Transfer) by Tk1,00,000.00 on 14-Oct-26. C/B Tk1,10,295.17', 100000.0, 'Income'),
      // EBL
      ('EBL', 'AC 101***111 is credited with BDT 25,000.00 BEFTN Inward from ACME TRADING LTD. Balance is BDT 1,02,345.67. EBL', 25000.0, 'Income'),
      ('EBL', 'AC 101***111 is debited with BDT 2,000.00 NPSB Fund Transfer to 1234****5678. Balance is BDT 98,765.43', 2000.0, 'Expense'),
      ('EBL', 'Purchase txn BDT 6,000.00 from GREEN LEAF CAFE DHAKA.Card 422222**2222 on 30-Sep-26 14:22. Your A/C 101***111 Balance BDT 45,000.00', 6000.0, 'Expense'),
      ('EBL', 'Purchase txn BDT 1,499 from DARAZ.COM.BD.Card 422222**2222 on 01-Oct-26 09:10.', 1499.0, 'Expense'),
      ('EBL', 'Cash WD BDT5000 from EBL GULSHAN BRANCH ATM. Card 422222**2222 on 06-Oct-26 20:01. Your A/C 101***111 Balance BDT 40,000.00', 5000.0, 'Expense'),
      ('EBL', 'EBL CARDS: Purchase txn BDT 1,250.50 from SHOPNO SUPERSTORE. Card 411111**1111 on 02-Oct-26. Balance: BDT 14,750.50', 1250.50, 'Expense'),
      ('EBL', 'EBL CARDS: Purchase txn USD 15.99 from NETFLIX.COM.Card 411111**1111 on 03-Oct-26.', null, null),
      ('EBL', 'EBL CARDS: Payment of USD 120.00 credited to Card 411111**1111 on 05-Oct-26.', null, null),
      ('EBL', 'EBL CARDS: Purchase transaction USD 15.99 has been reversed to card 411111**1111.', null, null),
      // City Bank and AMEX
      ('CityBank', '12-Oct-2026 / Citytouch Fund Transfer / Tk. 5,000.00 Withdrawal / Tk. 20,345.50 Balance / A/C: 9900***0042', 5000.0, 'Expense'),
      ('CityBank', '13-Oct-2026 / Salary ACME LTD / Tk. 80,000.00 Deposit / Tk. 1,00,345.50 Balance / A/C: 9900***0042', 80000.0, 'Expense'),
      ('CityBank', '14-Oct-2026 / USD rate 122.50 / AMAZON WEB SERVICES / Tk. 1,225.00 Purchased / Tk. 99,120.50 Balance / A/C: 9900***0042', 1225.0, 'Expense'),
      ('CityBank', 'Tk. 1,000.00 has been debited from your A/C: 9900***0042 for bKash transfer.', 1000.0, 'Expense'),
      ('CityBank', 'Tk. 2,500.00 credited to A/C 9900***0042 by Citytouch transfer from 1781***2210. Balance Tk. 3,000.00', 2500.0, 'Income'),
      ('AMEX', 'Tk. 3,634.00 purchased at RANG BANGLADESH LTD JAMUNA FUT / CARD NO: 371***999 / Bal Tk. 1,20,000.00', 3634.0, 'Expense'),
      ('AMEX', 'Tk. 28,260.00 payment received / CARD NO: 371***999', 28260.0, 'Income'),
      // Al-Arafah, Midland, Pathao Pay
      ('AIBL', 'Your A/C 100200****300 has been Debited by BDT 2,750.00 on 12-OCT-26. Ref: FT26285ABCD. Balance: BDT 45,678.90', 2750.0, 'Expense'),
      ('AIBL', 'Tk. 5000 has been Transfered from A/C: 100200****300 to DPS A/C.', 5000.0, 'Expense'),
      ('MDB', 'Thanks for using MDB Visa Card# 455555*5555 for BDT 1,050.00 at APON FAMILY MART on 11-Oct-2026 18:30. Balance is BDT 23,456.00', 1050.0, 'Expense'),
      ('MDB', 'Dear Cardmember, your MDB Card# 455555*5555 bill on 15-Oct-2026 is BDT 12,345.00 Dr. Min due BDT 617.00. Due date 05-Nov-2026.', 12345.0, 'Expense'),
      ('PathaoPay', 'Paid to Pathao Food.\nAmount BDT 938.00 Fee BDT 0.00\nBalance BDT 1,062.00\nTxn ID: PP12345678', 938.0, 'Expense'),
      // Traps
      ('GP', 'Buy 5GB for Tk 99, valid 7 days. Dial *121*3#.', 99.0, 'Expense'),
      ('Aarong', 'Get 20% discount with Tk 2000 purchase at all outlets.', 2000.0, 'Expense'),
      ('bKash', 'Your bKash verification code for Payment of Tk 5,000.00 is 482910.', 5000.0, 'Expense'),
      ('+8801000000000', 'Bhai I paid Tk 500 for lunch, send me when you can', 500.0, 'Expense'),
      ('PRIMEBANK', 'Your A/C 2114***0098 has been debited BDT 3,200.00 on 20-Dec-26. Balance BDT 11,800.00', 3200.0, 'Expense'),
      ('UNKNOWNBNK', 'A/C 5512***88 debited Tk ১,৫০০.০০. Balance Tk ৮,২৫০.০০', null, null),
      ('bKash', 'Auto Pay: Tk 600.00 paid for Chorki. Balance Tk 400.00. TrxID AA11BB22CC', 600.0, 'Expense'),
    ];

    for (final (sender, body, expAmt, expType) in cases) {
      final res = v1ParseMessage(sender: sender, body: body);
      if (expAmt == null) {
        expect(res, isNull, reason: 'v1 expected null for $sender: $body');
      } else {
        expect(res, isNotNull, reason: 'v1 expected non-null for $sender: $body');
        expect(res!.amount, closeTo(expAmt, 0.001), reason: '$sender: $body');
        expect(res.type, expType, reason: '$sender: $body');
      }
    }
  });

  test('v1 baseline on demo-month.json messages', () {
    final data = jsonDecode(File('handover/data/demo-month.json').readAsStringSync())
        as Map<String, dynamic>;
    final msgs = data['messages'] as List<dynamic>;
    for (final raw in msgs) {
      final m = raw as Map<String, dynamic>;
      final res = v1ParseMessage(
        sender: m['sender'] as String,
        body: m['body'] as String,
      );
      expect(res, isNotNull, reason: 'v1 recorded every December message: ${m['body']}');
    }

    // Traps in demo-month.json: v1 wrongly recorded both mustBeIgnored messages!
    for (final raw in (data['mustBeIgnored'] as List<dynamic>)) {
      final m = raw as Map<String, dynamic>;
      final res = v1ParseMessage(
        sender: m['sender'] as String,
        body: m['body'] as String,
      );
      expect(res, isNotNull);
      expect(res!.type, 'Expense');
    }
  });
}
