import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:bengal_ledger/data/inbox_sync.dart';
import 'package:bengal_ledger/data/ledger_database.dart';
import 'package:bengal_ledger/data/repositories.dart';
import 'package:bengal_ledger/parsing/message_reader.dart';
import 'package:bengal_ledger/parsing/models.dart';
import 'package:bengal_ledger/parsing/packs/packs.dart';
import 'package:bengal_ledger/platform/inbox_source.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  final reader = MessageReader(primaryPack: PackRegistry.bangladesh);
  final ts = DateTime.utc(2026, 10, 15, 12, 0).millisecondsSinceEpoch;

  group('Bangladesh pack layouts from 04-reading-messages.md', () {
    test('bKash layouts', () {
      var r = reader.read(
        sender: 'bKash',
        body: 'Your Send Money Tk 500.00 to 01912****77 has been reversed. Balance Tk 1,000.00. TrxID ZZ12YY34XX',
        receivedAtMs: ts,
      );
      expect(r.result, ParseResult.money);
      expect(r.kind, 'refund');
      expect(r.direction, FlowDirection.inflow);
      expect(r.amountMinor, 50000);
      expect(r.feeMinor, 0);
      expect(r.balanceMinor, 100000);
      expect(r.party, '01912****77');

      r = reader.read(
        sender: '16247',
        body: 'Mobile Recharge request has failed. Tk 108.00 returned to your bKash account.',
        receivedAtMs: ts,
      );
      expect(r.result, ParseResult.money);
      expect(r.kind, 'refund');
      expect(r.amountMinor, 10800);
      expect(r.balanceMinor, isNull);
      expect(r.party, 'Failed recharge');

      r = reader.read(
        sender: 'bKash',
        body: 'You have received Cashback Tk 67.30 for Payment to SHOPNO. Balance Tk 1,301.86.',
        receivedAtMs: ts,
      );
      expect(r.kind, 'refund');
      expect(r.amountMinor, 6730);
      expect(r.balanceMinor, 130186);
      expect(r.party, 'SHOPNO');

      r = reader.read(
        sender: 'bKash',
        body: 'You have received remittance.\nAmount: Tk 36,597.11\nSender: JOHN DOE\nCountry: UAE\nTrxID: KL56MN78OP',
        receivedAtMs: ts,
      );
      expect(r.kind, 'income');
      expect(r.amountMinor, 3659711);
      expect(r.party, 'JOHN DOE');

      r = reader.read(
        sender: 'bKash',
        body: 'You have received govt. incentive for remittance.\nIncentive Amount: Tk 914.93\nTrxID: QR90ST12UV',
        receivedAtMs: ts,
      );
      expect(r.kind, 'income');
      expect(r.amountMinor, 91493);
      expect(r.party, 'Remittance incentive');

      r = reader.read(
        sender: 'bKash',
        body: 'You have received deposit from iBanking of Tk 2,500.00 from Pubali Bank. Fee Tk 0.00. Balance Tk 3,801.86. TrxID IJ12KL34MN',
        receivedAtMs: ts,
      );
      expect(r.kind, 'move');
      expect(r.direction, FlowDirection.inflow);
      expect(r.amountMinor, 250000);
      expect(r.balanceMinor, 380186);
      expect(r.party, 'Pubali Bank');

      r = reader.read(
        sender: 'bKash',
        body: 'You have received Tk 10,000.00 from 01800****02. Ref family. Fee Tk 0.00. Balance Tk 15,234.56. TrxID EF12GH34IJ at 12/10/2026 18:30',
        receivedAtMs: ts,
      );
      expect(r.kind, 'income');
      expect(r.amountMinor, 1000000);
      expect(r.balanceMinor, 1523456);
      expect(r.party, '01800****02');

      r = reader.read(
        sender: 'bKash',
        body: 'Bill successfully paid.\nBiller: DESCO (POSTPAID)\nA/C: 12****78\nAmount: Tk 2,910.00\nFee: Tk 0.00\nTrxID: CD78EF90GH\nBalance: Tk 3,090.00',
        receivedAtMs: ts,
      );
      expect(r.kind, 'spend');
      expect(r.amountMinor, 291000);
      expect(r.balanceMinor, 309000);
      expect(r.party, 'DESCO (POSTPAID)');

      r = reader.read(
        sender: 'bKash',
        body: 'Received Recharge request of Tk 400.00 for 01700****01. Balance Tk 1,000.00. TrxID WX34YZ56AB',
        receivedAtMs: ts,
      );
      expect(r.kind, 'spend');
      expect(r.direction, FlowDirection.outflow);
      expect(r.amountMinor, 40000);
      expect(r.balanceMinor, 100000);
      expect(r.party, '01700****01');

      r = reader.read(
        sender: 'bKash',
        body: 'Payment Tk 300.00 to SHOPNO-RM12345 successful. Fee Tk 0.00. Balance Tk 1,234.56. TrxID AB12CD34EF at 12/10/2026 13:45',
        receivedAtMs: ts,
      );
      expect(r.kind, 'spend');
      expect(r.amountMinor, 30000);
      expect(r.balanceMinor, 123456);
      expect(r.party, 'SHOPNO');

      r = reader.read(
        sender: 'bKash',
        body: 'Payment of Tk. 100to Merchant is successful. Balance Tk 46.72. TrxID DJN9G0UH0V at 23/10/2026 22:14',
        receivedAtMs: ts,
      );
      expect(r.kind, 'spend');
      expect(r.amountMinor, 10000);
      expect(r.balanceMinor, 4672);
      expect(r.party, 'Merchant');

      r = reader.read(
        sender: 'bKash',
        body: 'Send Money Tk 500.00 to 01912****77 successful. Ref rent. Fee Tk 5.00. Balance Tk 679.56. TrxID MN90OP12QR at 12/10/2026 14:00',
        receivedAtMs: ts,
      );
      expect(r.kind, 'spend');
      expect(r.amountMinor, 50000);
      expect(r.feeMinor, 500);
      expect(r.balanceMinor, 67956);
      expect(r.party, '01912****77');

      r = reader.read(
        sender: 'bKash',
        body: 'Cash Out Tk 1,000.00 to 01712****99 successful. Fee Tk 18.50. Balance Tk 2,345.00. TrxID ST34UV56WX',
        receivedAtMs: ts,
      );
      expect(r.kind, 'move');
      expect(r.isToCash, isTrue);
      expect(r.amountMinor, 100000);
      expect(r.feeMinor, 1850);
      expect(r.balanceMinor, 234500);

      r = reader.read(
        sender: 'bKash',
        body: 'Cash In Tk 2,000.00 from 01812****88 successful. Fee Tk 0.00. Balance Tk 4,345.00. TrxID YZ78AB90CD',
        receivedAtMs: ts,
      );
      expect(r.kind, 'move');
      expect(r.isFromCash, isTrue);
      expect(r.amountMinor, 200000);
      expect(r.balanceMinor, 434500);

      r = reader.read(
        sender: 'bKash',
        body: 'Get 10% cashback on your next Payment with bKash! T&C apply.',
        receivedAtMs: ts,
      );
      expect(r.result, ParseResult.ignore);
    });

    test('Nagad layouts', () {
      var r = reader.read(
        sender: 'Nagad',
        body: 'Money Received.\nAmount: Tk 1,500.00\nSender: 01712****99\nRef: N/A\nTxnID: 73ABCD12\nBalance: Tk 2,345.67\n12/10/2026 14:05',
        receivedAtMs: ts,
      );
      expect(r.kind, 'income');
      expect(r.amountMinor, 150000);
      expect(r.balanceMinor, 234567);
      expect(r.party, '01712****99');

      r = reader.read(
        sender: '16167',
        body: 'Cash In Successful.\nAmount: Tk 3,000.00\nUddokta: 01812****88\nTxnID: 73EFGH34\nBalance: Tk 5,345.67',
        receivedAtMs: ts,
      );
      expect(r.kind, 'move');
      expect(r.isFromCash, isTrue);
      expect(r.amountMinor, 300000);
      expect(r.balanceMinor, 534567);

      r = reader.read(
        sender: 'Nagad',
        body: 'Cash Out Successful.\nAmount: Tk 1,000.00\nUddokta: 01912****77\nTxnID: 73IJKL56\nCharge: Tk 12.50\nBalance: Tk 4,333.17',
        receivedAtMs: ts,
      );
      expect(r.kind, 'move');
      expect(r.isToCash, isTrue);
      expect(r.amountMinor, 100000);
      expect(r.feeMinor, 1250);
      expect(r.balanceMinor, 433317);

      r = reader.read(
        sender: 'Nagad',
        body: 'Send Money Successful.\nAmount: Tk 500.00\nReceiver: 01612****66\nRef: rent\nTxnID: 73MNOP78\nCharge: Tk 5.00\nBalance: Tk 3,828.17',
        receivedAtMs: ts,
      );
      expect(r.kind, 'spend');
      expect(r.amountMinor, 50000);
      expect(r.feeMinor, 500);
      expect(r.balanceMinor, 382817);
      expect(r.party, '01612****66');

      r = reader.read(
        sender: 'Nagad',
        body: 'Payment Successful.\nAmount: Tk 250.00\nMerchant: DEMO STORE\nTxnID: 73QRST90\nBalance: Tk 3,578.17',
        receivedAtMs: ts,
      );
      expect(r.kind, 'spend');
      expect(r.amountMinor, 25000);
      expect(r.balanceMinor, 357817);
      expect(r.party, 'DEMO STORE');
    });

    test('DBBL, EBL, City/AMEX, AIBL, Midland, Pathao Pay, and Traps', () {
      // DBBL
      var r = reader.read(
        sender: 'DBBL',
        body: 'Dear Customer, your A/C ***1234 debited (ATM Cash Withdrawal) by Tk5,000.00 on 12-Oct-26 10:22:11. C/B Tk12,345.67',
        receivedAtMs: ts,
      );
      expect(r.result, ParseResult.money);
      expect(r.kind, 'move');
      expect(r.isToCash, isTrue);
      expect(r.amountMinor, 500000);
      expect(r.balanceMinor, 1234567);

      r = reader.read(
        sender: 'DBBL',
        body: 'Dear Customer, your A/C ***1234 debited (POS Purchase) by Tk1,200.50 on 13-Oct-26. C/B Tk10,295.17',
        receivedAtMs: ts,
      );
      expect(r.result, ParseResult.unsure);
      expect(r.ask, AskReason.whoOrWhere);
      expect(r.amountMinor, 120050);
      expect(r.balanceMinor, 1029517);

      r = reader.read(
        sender: 'DBBL',
        body: 'Dear Customer, your A/C ***1234 credited (Fund Transfer) by Tk1,00,000.00 on 14-Oct-26. C/B Tk1,10,295.17',
        receivedAtMs: ts,
      );
      expect(r.result, ParseResult.unsure);
      expect(r.direction, FlowDirection.inflow);
      expect(r.amountMinor, 10000000);
      expect(r.balanceMinor, 11029517);

      // EBL
      r = reader.read(
        sender: 'EBL',
        body: 'AC 101***111 is credited with BDT 25,000.00 BEFTN Inward from ACME TRADING LTD. Balance is BDT 1,02,345.67. EBL',
        receivedAtMs: ts,
      );
      expect(r.kind, 'income');
      expect(r.amountMinor, 2500000);
      expect(r.balanceMinor, 10234567);
      expect(r.party, 'ACME TRADING LTD');

      r = reader.read(
        sender: 'EBL',
        body: 'AC 101***111 is debited with BDT 2,000.00 NPSB Fund Transfer to 1234****5678. Balance is BDT 98,765.43',
        receivedAtMs: ts,
      );
      expect(r.result, ParseResult.unsure);
      expect(r.ask, AskReason.whatFor);
      expect(r.amountMinor, 200000);
      expect(r.balanceMinor, 9876543);

      r = reader.read(
        sender: 'EBL',
        body: 'Purchase txn BDT 6,000.00 from GREEN LEAF CAFE DHAKA.Card 422222**2222 on 30-Sep-26 14:22. Your A/C 101***111 Balance BDT 45,000.00',
        receivedAtMs: ts,
      );
      expect(r.kind, 'spend');
      expect(r.amountMinor, 600000);
      expect(r.balanceMinor, 4500000);
      expect(r.accountMask, '101***111');
      expect(r.party, 'GREEN LEAF CAFE DHAKA');

      r = reader.read(
        sender: 'EBL',
        body: 'Purchase txn BDT 1,499 from DARAZ.COM.BD.Card 422222**2222 on 01-Oct-26 09:10.',
        receivedAtMs: ts,
      );
      expect(r.kind, 'spend');
      expect(r.amountMinor, 149900);
      expect(r.balanceMinor, isNull);
      expect(r.party, 'DARAZ.COM.BD');

      r = reader.read(
        sender: 'EBL',
        body: 'Cash WD BDT5000 from EBL GULSHAN BRANCH ATM. Card 422222**2222 on 06-Oct-26 20:01. Your A/C 101***111 Balance BDT 40,000.00',
        receivedAtMs: ts,
      );
      expect(r.kind, 'move');
      expect(r.isToCash, isTrue);
      expect(r.amountMinor, 500000);
      expect(r.balanceMinor, 4000000);
      expect(r.accountMask, '101***111');

      r = reader.read(
        sender: 'EBL',
        body: 'EBL CARDS: Purchase txn BDT 1,250.50 from SHOPNO SUPERSTORE. Card 411111**1111 on 02-Oct-26. Balance: BDT 14,750.50',
        receivedAtMs: ts,
      );
      expect(r.kind, 'spend');
      expect(r.balanceMeaning, BalanceMeaning.creditLeft);
      expect(r.balanceMinor, 1475050);

      r = reader.read(
        sender: 'EBL',
        body: 'EBL CARDS: Purchase txn USD 15.99 from NETFLIX.COM.Card 411111**1111 on 03-Oct-26.',
        receivedAtMs: ts,
      );
      expect(r.kind, 'spend');
      expect(r.currency, 'USD');
      expect(r.amountMinor, 1599);
      expect(r.party, 'NETFLIX.COM');

      r = reader.read(
        sender: 'EBL',
        body: 'EBL CARDS: Payment of USD 120.00 credited to Card 411111**1111 on 05-Oct-26.',
        receivedAtMs: ts,
      );
      expect(r.kind, 'move');
      expect(r.isToCard, isTrue);
      expect(r.currency, 'USD');
      expect(r.amountMinor, 12000);

      r = reader.read(
        sender: 'EBL',
        body: 'EBL CARDS: Purchase transaction USD 15.99 has been reversed to card 411111**1111.',
        receivedAtMs: ts,
      );
      expect(r.kind, 'refund');
      expect(r.currency, 'USD');
      expect(r.amountMinor, 1599);

      // City Bank & AMEX
      r = reader.read(
        sender: 'CityBank',
        body: '12-Oct-2026 / Citytouch Fund Transfer / Tk. 5,000.00 Withdrawal / Tk. 20,345.50 Balance / A/C: 9900***0042',
        receivedAtMs: ts,
      );
      expect(r.result, ParseResult.unsure);
      expect(r.amountMinor, 500000);
      expect(r.balanceMinor, 2034550);

      r = reader.read(
        sender: 'CityBank',
        body: '13-Oct-2026 / Salary ACME LTD / Tk. 80,000.00 Deposit / Tk. 1,00,345.50 Balance / A/C: 9900***0042',
        receivedAtMs: ts,
      );
      expect(r.kind, 'income');
      expect(r.amountMinor, 8000000);
      expect(r.balanceMinor, 10034550);
      expect(r.party, 'Salary ACME LTD');

      r = reader.read(
        sender: 'CityBank',
        body: '14-Oct-2026 / USD rate 122.50 / AMAZON WEB SERVICES / Tk. 1,225.00 Purchased / Tk. 99,120.50 Balance / A/C: 9900***0042',
        receivedAtMs: ts,
      );
      expect(r.kind, 'spend');
      expect(r.amountMinor, 122500);
      expect(r.balanceMinor, 9912050);
      expect(r.party, 'AMAZON WEB SERVICES');

      r = reader.read(
        sender: 'CityBank',
        body: 'Tk. 1,000.00 has been debited from your A/C: 9900***0042 for bKash transfer.',
        receivedAtMs: ts,
      );
      expect(r.kind, 'move');
      expect(r.amountMinor, 100000);

      r = reader.read(
        sender: 'CityBank',
        body: 'Tk. 2,500.00 credited to A/C 9900***0042 by Citytouch transfer from 1781***2210. Balance Tk. 3,000.00',
        receivedAtMs: ts,
      );
      expect(r.kind, 'income');
      expect(r.amountMinor, 250000);
      expect(r.balanceMinor, 300000);

      r = reader.read(
        sender: 'AMEX',
        body: 'Tk. 3,634.00 purchased at RANG BANGLADESH LTD JAMUNA FUT / CARD NO: 371***999 / Bal Tk. 1,20,000.00',
        receivedAtMs: ts,
      );
      expect(r.kind, 'spend');
      expect(r.balanceMeaning, BalanceMeaning.creditLeft);
      expect(r.amountMinor, 363400);
      expect(r.balanceMinor, 12000000);

      r = reader.read(
        sender: 'AMEX',
        body: 'Tk. 28,260.00 payment received / CARD NO: 371***999',
        receivedAtMs: ts,
      );
      expect(r.kind, 'move');
      expect(r.isToCard, isTrue);
      expect(r.amountMinor, 2826000);

      // AIBL, Midland, Pathao Pay
      r = reader.read(
        sender: 'AIBL',
        body: 'Your A/C 100200****300 has been Debited by BDT 2,750.00 on 12-OCT-26. Ref: FT26285ABCD. Balance: BDT 45,678.90',
        receivedAtMs: ts,
      );
      expect(r.result, ParseResult.unsure);
      expect(r.amountMinor, 275000);
      expect(r.balanceMinor, 4567890);

      r = reader.read(
        sender: 'AIBL',
        body: 'Tk. 5000 has been Transfered from A/C: 100200****300 to DPS A/C.',
        receivedAtMs: ts,
      );
      expect(r.kind, 'saving');
      expect(r.amountMinor, 500000);
      expect(r.party, 'DPS');

      r = reader.read(
        sender: 'MDB',
        body: 'Thanks for using MDB Visa Card# 455555*5555 for BDT 1,050.00 at APON FAMILY MART on 11-Oct-2026 18:30. Balance is BDT 23,456.00',
        receivedAtMs: ts,
      );
      expect(r.kind, 'spend');
      expect(r.balanceMeaning, BalanceMeaning.creditLeft);
      expect(r.amountMinor, 105000);
      expect(r.balanceMinor, 2345600);

      r = reader.read(
        sender: 'MDB',
        body: 'Dear Cardmember, your MDB Card# 455555*5555 bill on 15-Oct-2026 is BDT 12,345.00 Dr. Min due BDT 617.00. Due date 05-Nov-2026.',
        receivedAtMs: ts,
      );
      expect(r.result, ParseResult.notice);
      expect(r.amountMinor, 1234500);
      expect(r.dueAtMs, DateTime.utc(2026, 11, 5).millisecondsSinceEpoch);

      r = reader.read(
        sender: 'PathaoPay',
        body: 'Paid to Pathao Food.\nAmount BDT 938.00 Fee BDT 0.00\nBalance BDT 1,062.00\nTxn ID: PP12345678',
        receivedAtMs: ts,
      );
      expect(r.kind, 'spend');
      expect(r.amountMinor, 93800);
      expect(r.balanceMinor, 106200);
      expect(r.party, 'Pathao Food');

      // Traps
      expect(reader.read(sender: 'GP', body: 'Buy 5GB for Tk 99, valid 7 days. Dial *121*3#.', receivedAtMs: ts).result, ParseResult.ignore);
      expect(reader.read(sender: 'Aarong', body: 'Get 20% discount with Tk 2000 purchase at all outlets.', receivedAtMs: ts).result, ParseResult.ignore);
      expect(reader.read(sender: 'bKash', body: 'Your bKash verification code for Payment of Tk 5,000.00 is 482910.', receivedAtMs: ts).result, ParseResult.ignore);
      expect(reader.read(sender: '+8801000000000', body: 'Bhai I paid Tk 500 for lunch, send me when you can', receivedAtMs: ts).result, ParseResult.ignore);

      r = reader.read(
        sender: 'PRIMEBANK',
        body: 'Your A/C 2114***0098 has been debited BDT 3,200.00 on 20-Dec-26. Balance BDT 11,800.00',
        receivedAtMs: ts,
      );
      expect(r.result, ParseResult.unsure);
      expect(r.ask, AskReason.whoseAccount);
      expect(r.amountMinor, 320000);
      expect(r.balanceMinor, 1180000);

      r = reader.read(
        sender: 'UNKNOWNBNK',
        body: 'A/C 5512***88 debited Tk ১,৫০০.০০. Balance Tk ৮,২৫০.০০',
        receivedAtMs: ts,
      );
      expect(r.result, ParseResult.unsure);
      expect(r.amountMinor, 150000);
      expect(r.balanceMinor, 825000);

      r = reader.read(
        sender: 'bKash',
        body: 'Auto Pay: Tk 600.00 paid for Chorki. Balance Tk 400.00. TrxID AA11BB22CC',
        receivedAtMs: ts,
      );
      expect(r.result, ParseResult.unsure);
      expect(r.amountMinor, 60000);
      expect(r.balanceMinor, 40000);
    });

    test('inbox paging stops at last_read_at and saves counters', () async {
      final ldb = await LedgerDatabase.openInMemory();
      try {
        final repos = LedgerRepositories(ldb);
        final t1 = DateTime.utc(2026, 12, 1, 10, 0).millisecondsSinceEpoch;
        final t2 = DateTime.utc(2026, 12, 2, 10, 0).millisecondsSinceEpoch;
        final t3 = DateTime.utc(2026, 12, 3, 10, 0).millisecondsSinceEpoch;

        final source1 = FakeInboxSource([
          InboxSms(sender: 'bKash', body: 'Payment Tk 100.00 to SHOPNO successful. Fee Tk 0.00. Balance Tk 900.00. TrxID T1', receivedAtMs: t1),
          InboxSms(sender: 'GP', body: 'Buy 5GB for Tk 99, valid 7 days. Dial *121*3#.', receivedAtMs: t2),
        ]);
        final sync1 = InboxSyncService(repos: repos, inboxSource: source1);
        final rep1 = await sync1.syncInbox(nowMs: t2);
        expect(rep1.readCount, 2);
        expect(rep1.bookedCount, 1);
        expect(rep1.ignoredCount, 1);
        expect(await repos.settings.getInt('last_read_at'), t2);

        // Second sync with an older + one new message only reads the new one
        final source2 = FakeInboxSource([
          InboxSms(sender: 'bKash', body: 'Payment Tk 100.00 to SHOPNO successful. Fee Tk 0.00. Balance Tk 900.00. TrxID T1', receivedAtMs: t1),
          InboxSms(sender: 'GP', body: 'Buy 5GB for Tk 99, valid 7 days. Dial *121*3#.', receivedAtMs: t2),
          InboxSms(sender: 'bKash', body: 'Payment Tk 200.00 to CHALDAL successful. Fee Tk 0.00. Balance Tk 700.00. TrxID T3', receivedAtMs: t3),
        ]);
        final sync2 = InboxSyncService(repos: repos, inboxSource: source2);
        final rep2 = await sync2.syncInbox(nowMs: t3);
        expect(rep2.readCount, 1);
        expect(rep2.bookedCount, 1);
        expect(await repos.settings.getInt('messages_read'), 3);
        expect(await repos.settings.getInt('messages_kept'), 2);
        expect(await repos.settings.getInt('messages_not_kept'), 1);
      } finally {
        await ldb.close();
      }
    });

    test('learned rule turns unsure message into booked money', () {
      final r = reader.read(
        sender: 'DBBL',
        body: 'Dear Customer, your A/C ***1234 debited (Fund Transfer) by Tk18,000.00 on 02-Dec-26. C/B Tk75,200.00',
        receivedAtMs: ts,
        rules: const [
          ParsingRule(
            sender: 'DBBL',
            layout: 'bd_dbbl_debit',
            kind: 'spend',
            category: 'Rent',
          ),
        ],
      );
      expect(r.result, ParseResult.money);
      expect(r.kind, 'spend');
      expect(r.categoryHint, 'Rent');
      expect(r.ask, isNull);
    });
  });
}
