import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:bengal_ledger/parsing/message_reader.dart';
import 'package:bengal_ledger/parsing/models.dart';
import 'package:bengal_ledger/parsing/packs/packs.dart';
import 'v1_reader.dart';

/// Compares v1 reader and the new reader on every sample in 04-reading-messages.md
/// and every message in handover/data/demo-month.json.
/// Every difference must match an allowed rule from "Where the new rules differ".
void main() {
  final reader = MessageReader(primaryPack: PackRegistry.bangladesh);
  final ts = DateTime.utc(2026, 12, 15, 12, 0).millisecondsSinceEpoch;

  bool isAllowedDifference({
    required String sender,
    required String body,
    required V1Result? v1,
    required Reading v2,
  }) {
    final lower = body.toLowerCase();

    // 1. Both ignored
    if (v1 == null && v2.result == ParseResult.ignore) return true;

    // 2. New reads Bangla digits or USD card payments that v1 missed
    if (v1 == null && v2.result != ParseResult.ignore) {
      final hasBanglaDigits = RegExp(r'[\u09E6-\u09EF]').hasMatch(body);
      final isUsdCard = lower.contains('usd');
      return hasBanglaDigits || isUsdCard;
    }

    // 3. v1 recorded, new ignores -> must be code, offer/price, or personal phone number
    if (v1 != null && v2.result == ParseResult.ignore) {
      final isOtp = lower.contains('verification code') || lower.contains('otp');
      final isOffer = lower.contains('buy 5gb') ||
          lower.contains('discount') ||
          lower.contains('t&c apply') ||
          lower.contains('offer ends');
      final isPhone = sender.startsWith('+');
      return isOtp || isOffer || isPhone;
    }

    // 4. Card bill with due date -> notice (Coming up)
    if (v2.result == ParseResult.notice && lower.contains('due date')) {
      return true;
    }

    // 5. Same amount check (in minor units)
    final v1Minor = (v1!.amount * 100).round();
    if (v2.amountMinor != v1Minor) return false;

    final v1Dir = v1.type == 'Income' ? FlowDirection.inflow : FlowDirection.outflow;
    if (v2.direction == v1Dir && v2.result == ParseResult.money) {
      return true;
    }

    // 6. Allowed kind/direction/review differences from table in 04-reading-messages.md:
    // - Received Recharge request: v1=in, new=out
    if (lower.contains('received recharge request') &&
        v2.direction == FlowDirection.outflow) {
      return true;
    }
    // - City Bank Deposit: v1=out, new=in
    if (lower.contains('deposit') && v2.direction == FlowDirection.inflow) {
      return true;
    }
    // - Reversed payment / failed recharge / cashback -> refund, in
    if (v2.kind == 'refund' && v2.direction == FlowDirection.inflow) {
      return true;
    }
    // - Bank to wallet, cash in, cash out, ATM, paying a card -> move
    if (v2.kind == 'move') {
      return true;
    }
    // - Transfer to DPS -> saving
    if (v2.kind == 'saving') {
      return true;
    }
    // - Unknown bank or DBBL/EBL/AIBL/City needing user answer -> Review (unsure) with amount filled
    if (v2.result == ParseResult.unsure && v2.amountMinor == v1Minor) {
      return true;
    }

    return false;
  }

  test('every difference between v1 and v2 on 04 samples and demo-month is allowed', () {
    final samples = <(String, String)>[
      ('bKash', 'Your Send Money Tk 500.00 to 01912****77 has been reversed. Balance Tk 1,000.00. TrxID ZZ12YY34XX'),
      ('bKash', 'Mobile Recharge request has failed. Tk 108.00 returned to your bKash account.'),
      ('bKash', 'You have received Cashback Tk 67.30 for Payment to SHOPNO. Balance Tk 1,301.86.'),
      ('bKash', 'You have received remittance.\nAmount: Tk 36,597.11\nSender: JOHN DOE\nCountry: UAE\nTrxID: KL56MN78OP'),
      ('bKash', 'You have received govt. incentive for remittance.\nIncentive Amount: Tk 914.93\nTrxID: QR90ST12UV'),
      ('bKash', 'You have received deposit from iBanking of Tk 2,500.00 from Pubali Bank. Fee Tk 0.00. Balance Tk 3,801.86. TrxID IJ12KL34MN'),
      ('bKash', 'You have received Tk 10,000.00 from 01800****02. Ref family. Fee Tk 0.00. Balance Tk 15,234.56. TrxID EF12GH34IJ at 12/10/2026 18:30'),
      ('bKash', 'Bill successfully paid.\nBiller: DESCO (POSTPAID)\nA/C: 12****78\nAmount: Tk 2,910.00\nFee: Tk 0.00\nTrxID: CD78EF90GH\nBalance: Tk 3,090.00'),
      ('bKash', 'Received Recharge request of Tk 400.00 for 01700****01. Balance Tk 1,000.00. TrxID WX34YZ56AB'),
      ('bKash', 'Payment Tk 300.00 to SHOPNO-RM12345 successful. Fee Tk 0.00. Balance Tk 1,234.56. TrxID AB12CD34EF at 12/10/2026 13:45'),
      ('bKash', 'Payment of Tk. 100to Merchant is successful. Balance Tk 46.72. TrxID DJN9G0UH0V at 23/10/2026 22:14'),
      ('bKash', 'Send Money Tk 500.00 to 01912****77 successful. Ref rent. Fee Tk 5.00. Balance Tk 679.56. TrxID MN90OP12QR at 12/10/2026 14:00'),
      ('bKash', 'Cash Out Tk 1,000.00 to 01712****99 successful. Fee Tk 18.50. Balance Tk 2,345.00. TrxID ST34UV56WX'),
      ('bKash', 'Cash In Tk 2,000.00 from 01812****88 successful. Fee Tk 0.00. Balance Tk 4,345.00. TrxID YZ78AB90CD'),
      ('bKash', 'Get 10% cashback on your next Payment with bKash! T&C apply.'),
      ('Nagad', 'Money Received.\nAmount: Tk 1,500.00\nSender: 01712****99\nRef: N/A\nTxnID: 73ABCD12\nBalance: Tk 2,345.67\n12/10/2026 14:05'),
      ('Nagad', 'Cash In Successful.\nAmount: Tk 3,000.00\nUddokta: 01812****88\nTxnID: 73EFGH34\nBalance: Tk 5,345.67'),
      ('Nagad', 'Cash Out Successful.\nAmount: Tk 1,000.00\nUddokta: 01912****77\nTxnID: 73IJKL56\nCharge: Tk 12.50\nBalance: Tk 4,333.17'),
      ('Nagad', 'Send Money Successful.\nAmount: Tk 500.00\nReceiver: 01612****66\nRef: rent\nTxnID: 73MNOP78\nCharge: Tk 5.00\nBalance: Tk 3,828.17'),
      ('Nagad', 'Payment Successful.\nAmount: Tk 250.00\nMerchant: DEMO STORE\nTxnID: 73QRST90\nBalance: Tk 3,578.17'),
      ('DBBL', 'Dear Customer, your A/C ***1234 debited (ATM Cash Withdrawal) by Tk5,000.00 on 12-Oct-26 10:22:11. C/B Tk12,345.67'),
      ('DBBL', 'Dear Customer, your A/C ***1234 debited (POS Purchase) by Tk1,200.50 on 13-Oct-26. C/B Tk10,295.17'),
      ('DBBL', 'Dear Customer, your A/C ***1234 debited (Fund Transfer) by Tk18,000.00 on 02-Dec-26. C/B Tk75,200.00'),
      ('DBBL', 'Dear Customer, your A/C ***1234 credited (Fund Transfer) by Tk1,00,000.00 on 14-Oct-26. C/B Tk1,10,295.17'),
      ('EBL', 'AC 101***111 is credited with BDT 25,000.00 BEFTN Inward from ACME TRADING LTD. Balance is BDT 1,02,345.67. EBL'),
      ('EBL', 'AC 101***111 is debited with BDT 2,000.00 NPSB Fund Transfer to 1234****5678. Balance is BDT 98,765.43'),
      ('EBL', 'Purchase txn BDT 6,000.00 from GREEN LEAF CAFE DHAKA.Card 422222**2222 on 30-Sep-26 14:22. Your A/C 101***111 Balance BDT 45,000.00'),
      ('EBL', 'Purchase txn BDT 1,499 from DARAZ.COM.BD.Card 422222**2222 on 01-Oct-26 09:10.'),
      ('EBL', 'Cash WD BDT5000 from EBL GULSHAN BRANCH ATM. Card 422222**2222 on 06-Oct-26 20:01. Your A/C 101***111 Balance BDT 40,000.00'),
      ('EBL', 'EBL CARDS: Purchase txn BDT 1,250.50 from SHOPNO SUPERSTORE. Card 411111**1111 on 02-Oct-26. Balance: BDT 14,750.50'),
      ('EBL', 'EBL CARDS: Purchase txn USD 15.99 from NETFLIX.COM.Card 411111**1111 on 03-Oct-26.'),
      ('EBL', 'EBL CARDS: Payment of USD 120.00 credited to Card 411111**1111 on 05-Oct-26.'),
      ('EBL', 'EBL CARDS: Purchase transaction USD 15.99 has been reversed to card 411111**1111.'),
      ('CityBank', '12-Oct-2026 / Citytouch Fund Transfer / Tk. 5,000.00 Withdrawal / Tk. 20,345.50 Balance / A/C: 9900***0042'),
      ('CityBank', '13-Oct-2026 / Salary ACME LTD / Tk. 80,000.00 Deposit / Tk. 1,00,345.50 Balance / A/C: 9900***0042'),
      ('CityBank', '14-Oct-2026 / USD rate 122.50 / AMAZON WEB SERVICES / Tk. 1,225.00 Purchased / Tk. 99,120.50 Balance / A/C: 9900***0042'),
      ('CityBank', 'Tk. 1,000.00 has been debited from your A/C: 9900***0042 for bKash transfer.'),
      ('CityBank', 'Tk. 2,500.00 credited to A/C 9900***0042 by Citytouch transfer from 1781***2210. Balance Tk. 3,000.00'),
      ('AMEX', 'Tk. 3,634.00 purchased at RANG BANGLADESH LTD JAMUNA FUT / CARD NO: 371***999 / Bal Tk. 1,20,000.00'),
      ('AMEX', 'Tk. 28,260.00 payment received / CARD NO: 371***999'),
      ('AIBL', 'Your A/C 100200****300 has been Debited by BDT 2,750.00 on 12-OCT-26. Ref: FT26285ABCD. Balance: BDT 45,678.90'),
      ('AIBL', 'Tk. 5000 has been Transfered from A/C: 100200****300 to DPS A/C.'),
      ('MDB', 'Thanks for using MDB Visa Card# 455555*5555 for BDT 1,050.00 at APON FAMILY MART on 11-Oct-2026 18:30. Balance is BDT 23,456.00'),
      ('MDB', 'Dear Cardmember, your MDB Card# 455555*5555 bill on 15-Oct-2026 is BDT 12,345.00 Dr. Min due BDT 617.00. Due date 05-Nov-2026.'),
      ('PathaoPay', 'Paid to Pathao Food.\nAmount BDT 938.00 Fee BDT 0.00\nBalance BDT 1,062.00\nTxn ID: PP12345678'),
      ('GP', 'Buy 5GB for Tk 99, valid 7 days. Dial *121*3#.'),
      ('Aarong', 'Get 20% discount with Tk 2000 purchase at all outlets.'),
      ('bKash', 'Your bKash verification code for Payment of Tk 5,000.00 is 482910.'),
      ('+8801000000000', 'Bhai I paid Tk 500 for lunch, send me when you can'),
      ('PRIMEBANK', 'Your A/C 2114***0098 has been debited BDT 3,200.00 on 20-Dec-26. Balance BDT 11,800.00'),
      ('UNKNOWNBNK', 'A/C 5512***88 debited Tk ১,৫০০.০০. Balance Tk ৮,২৫০.০০'),
      ('bKash', 'Auto Pay: Tk 600.00 paid for Chorki. Balance Tk 400.00. TrxID AA11BB22CC'),
    ];

    final demo = jsonDecode(File('handover/data/demo-month.json').readAsStringSync())
        as Map<String, dynamic>;
    for (final key in const ['messages', 'leftInReview', 'mustBeIgnored']) {
      for (final raw in (demo[key] as List<dynamic>)) {
        final m = raw as Map<String, dynamic>;
        samples.add((m['sender'] as String, m['body'] as String));
      }
    }

    for (final (sender, body) in samples) {
      final v1 = v1ParseMessage(sender: sender, body: body);
      final v2 = reader.read(sender: sender, body: body, receivedAtMs: ts);
      expect(
        isAllowedDifference(sender: sender, body: body, v1: v1, v2: v2),
        isTrue,
        reason: 'Disallowed diff on $sender: "$body" -> v1=$v1, v2=(${v2.result}, ${v2.kind}, ${v2.direction}, ${v2.amountMinor})',
      );
    }
  });
}
