import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:bengal_ledger/app/format.dart';
import 'package:bengal_ledger/app/ledger_store.dart';
import 'package:bengal_ledger/app/theme.dart';
import 'package:bengal_ledger/data/inbox_sync.dart';
import 'package:bengal_ledger/data/ledger_database.dart';
import 'package:bengal_ledger/data/models.dart';
import 'package:bengal_ledger/data/repositories.dart';
import 'package:bengal_ledger/ledger/questions.dart';
import 'package:bengal_ledger/ledger/totals.dart';
import 'package:bengal_ledger/parsing/message_reader.dart';
import 'package:bengal_ledger/parsing/packs/packs.dart';
import 'package:bengal_ledger/platform/inbox_source.dart';
import 'package:bengal_ledger/screens/question_screen.dart';

EntryRecord _toRec(LedgerEntry e) => EntryRecord(
      id: e.id!,
      kind: e.kind,
      amountMinor: e.amountMinor,
      feeMinor: e.feeMinor,
      currency: e.currency,
      accountId: e.accountId,
      toAccountId: e.toAccountId,
      party: e.party,
      category: e.category,
      occurredAtMs: e.occurredAt,
      reference: e.reference,
      source: e.source,
      purse: e.purse,
    );

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final casesJson = jsonDecode(
    File('handover/data/cases.json').readAsStringSync(),
  ) as Map<String, dynamic>;

  group('M16: Worth a look (charge_higher, paid_twice, price_changed, Screen 30)', () {
    test('chargeCheck, paidTwice, and priceChange match cases.json expect exactly', () async {
      // 1. chargeCheck
      final cc = casesJson['chargeCheck'] as Map<String, dynamic>;
      final ccExp = cc['expect'] as Map<String, dynamic>;
      final ccMsg = cc['message'] as Map<String, dynamic>;
      final reader = MessageReader(primaryPack: PackRegistry.bangladesh);
      final ccAt = DateTime.parse(ccMsg['at'] as String).millisecondsSinceEpoch;
      final ccRead = reader.read(
        sender: ccMsg['sender'] as String,
        body: ccMsg['body'] as String,
        receivedAtMs: ccAt,
      );

      final earlierCharges = <EntryRecord>[];
      int idSeq = 1;
      for (final raw in (cc['earlier'] as List).cast<Map<String, dynamic>>()) {
        earlierCharges.add(EntryRecord(
          id: idSeq++,
          kind: EntryKind.move,
          amountMinor: raw['amountMinor'] as int,
          feeMinor: raw['feeMinor'] as int,
          currency: 'BDT',
          accountId: 1,
          toAccountId: 99,
          occurredAtMs: ccAt - idSeq * 86400000,
          source: EntrySource.sms,
        ));
      }
      final newChargeEntry = EntryRecord(
        id: 100,
        kind: EntryKind.move,
        amountMinor: ccRead.amountMinor!,
        feeMinor: ccRead.feeMinor,
        currency: 'BDT',
        accountId: 1,
        toAccountId: 99,
        occurredAtMs: ccAt,
        reference: ccRead.reference,
        source: EntrySource.sms,
      );
      final ccFinding = QuestionEngine.checkChargeHigher(
        entry: newChargeEntry,
        earlierEntries: earlierCharges,
      );
      expect(ccFinding, isNotNull);
      expect(ccFinding!.question, ccExp['question']);
      expect(ccFinding.usualRateHundredthsOfPercent,
          ccExp['usualRateHundredthsOfPercent']);
      expect(ccFinding.thisRateHundredthsOfPercent,
          ccExp['thisRateHundredthsOfPercent']);
      expect(ccFinding.usualFeeMinor, ccExp['usualFeeMinor']);
      expect(ccFinding.moreThanUsualMinor, ccExp['moreThanUsualMinor']);

      // 2. paidTwice (keeps BOTH entries and raises paid_twice)
      final pt = casesJson['paidTwice'] as Map<String, dynamic>;
      final ptExp = pt['expect'] as Map<String, dynamic>;
      final ptMsgs = (pt['messages'] as List).cast<Map<String, dynamic>>();

      final demoRaw = File('handover/data/demo-month.json').readAsStringSync();
      final store = LedgerStore();
      await store.init(demo: true, demoJsonOverride: demoRaw);
      final countBefore = store.entries.length;

      final sync = InboxSyncService(
        repos: store.repos!,
        inboxSource: FakeInboxSource(const []),
        reader: reader,
      );
      final smsList = ptMsgs
          .map((m) => InboxSms(
                sender: m['sender'] as String,
                body: m['body'] as String,
                receivedAtMs: DateTime.parse(m['at'] as String).millisecondsSinceEpoch,
              ))
          .toList();
      await sync.ingestMessages(smsList, nowMs: smsList.last.receivedAtMs);
      await store.reload();

      // Both entries kept
      expect(store.entries.length - countBefore, ptExp['entries']);
      final bkash = store.accounts.firstWhere((a) => a.name == 'bKash');
      expect(store.accountBalanceMinor(bkash), ptExp['balanceMinor']);

      final recs = store.entries.map(_toRec).toList()
        ..sort((a, b) => a.occurredAtMs.compareTo(b.occurredAtMs));
      final secondEntry = recs.firstWhere((r) => r.reference == 'DLN2CC25GH');
      final ptFinding = QuestionEngine.checkPaidTwice(
        entry: secondEntry,
        earlierEntries: recs.where((r) => r.occurredAtMs <= secondEntry.occurredAtMs).toList(),
      );
      expect(ptFinding, isNotNull);
      expect(ptFinding!.question, ptExp['question']);
      expect(ptFinding.party, ptExp['party']);
      expect(ptFinding.amountMinor, ptExp['amountMinor']);
      expect(ptFinding.minutesApart, ptExp['minutesApart']);

      // 3. priceChange
      final pc = casesJson['priceChange'] as Map<String, dynamic>;
      final pcExp = pc['expect'] as Map<String, dynamic>;
      final pcMsg = pc['message'] as Map<String, dynamic>;
      final pcAt = DateTime.parse(pcMsg['at'] as String).millisecondsSinceEpoch;
      final pcRead = reader.read(
        sender: pcMsg['sender'] as String,
        body: pcMsg['body'] as String,
        receivedAtMs: pcAt,
      );
      final pcEntry = EntryRecord(
        id: 999,
        kind: EntryKind.spend,
        amountMinor: pcRead.amountMinor!,
        currency: 'BDT',
        accountId: bkash.id,
        party: pcRead.party,
        occurredAtMs: pcAt,
        source: EntrySource.sms,
      );
      final pcFinding = QuestionEngine.checkPriceChanged(
        entry: pcEntry,
        earlierEntries: recs,
      );
      expect(pcFinding, isNotNull);
      expect(pcFinding!.question, pcExp['question']);
      expect(pcFinding.wasMinor, pcExp['wasMinor']);
      expect(pcFinding.nowMinor, pcExp['nowMinor']);
      expect(pcFinding.differenceMinor, pcExp['differenceMinor']);
      expect(pcFinding.months, pcExp['months']);

      await store.disposeStore();
    });

    test('Demo month and Kenya week raise 0 questions; small tiered payment raises nothing', () async {
      // 1. Demo month raises 0 questions and reviewCount stays 3
      final demoRaw = File('handover/data/demo-month.json').readAsStringSync();
      final demoJson = jsonDecode(demoRaw) as Map<String, dynamic>;
      final demoStore = LedgerStore();
      await demoStore.init(demo: true, demoJsonOverride: demoRaw);
      expect(demoStore.reviewMessages.length, demoJson['expect']['reviewCount']);

      final demoRecs = demoStore.entries.map(_toRec).toList()
        ..sort((a, b) => a.occurredAtMs.compareTo(b.occurredAtMs));
      final decStart = DateTime(2026, 12, 1).millisecondsSinceEpoch;
      for (int i = 0; i < demoRecs.length; i++) {
        if (demoRecs[i].occurredAtMs < decStart) continue;
        final earlier = demoRecs.sublist(0, i);
        expect(
          QuestionEngine.checkChargeHigher(entry: demoRecs[i], earlierEntries: earlier),
          isNull,
        );
        expect(
          QuestionEngine.checkPaidTwice(entry: demoRecs[i], earlierEntries: earlier),
          isNull,
        );
        expect(
          QuestionEngine.checkPriceChanged(entry: demoRecs[i], earlierEntries: earlier),
          isNull,
        );
      }
      await demoStore.disposeStore();

      // 2. Kenya week raises 0 questions
      final marketsJson = jsonDecode(
        File('handover/data/markets.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final kw = marketsJson['kenyaWeek'] as Map<String, dynamic>;
      final ldb = await LedgerDatabase.openInMemory();
      final repos = LedgerRepositories(ldb);
      final msgs = (kw['messages'] as List)
          .cast<Map<String, dynamic>>()
          .map((m) => InboxSms(
                sender: m['sender'] as String,
                body: m['body'] as String,
                receivedAtMs: DateTime.parse(m['at'] as String).millisecondsSinceEpoch,
              ))
          .toList();
      final sync = InboxSyncService(
        repos: repos,
        inboxSource: FakeInboxSource(msgs),
        reader: MessageReader(
          primaryPack: PackRegistry.kenya,
          activePacks: [PackRegistry.kenya],
        ),
      );
      await sync.ingestMessages(msgs, nowMs: msgs.last.receivedAtMs);
      final keRecs = (await repos.entries.listActive()).map(_toRec).toList()
        ..sort((a, b) => a.occurredAtMs.compareTo(b.occurredAtMs));
      for (int i = 0; i < keRecs.length; i++) {
        final earlier = keRecs.sublist(0, i);
        expect(
          QuestionEngine.checkChargeHigher(entry: keRecs[i], earlierEntries: earlier),
          isNull,
        );
        expect(
          QuestionEngine.checkPaidTwice(entry: keRecs[i], earlierEntries: earlier),
          isNull,
        );
        expect(
          QuestionEngine.checkPriceChanged(entry: keRecs[i], earlierEntries: earlier),
          isNull,
        );
      }
      await ldb.close();

      // 3. Small payment with higher rate than usual and NO earlier payment of that size or more with smaller charge -> null!
      final smallTiered = QuestionEngine.checkChargeHigher(
        entry: const EntryRecord(
          id: 3,
          kind: EntryKind.spend,
          amountMinor: 50000, // 500 -> rate 1.4% (7.00 fee)
          feeMinor: 700,
          currency: 'KES',
          accountId: 1,
          occurredAtMs: 3000,
          source: EntrySource.sms,
        ),
        earlierEntries: const [
          EntryRecord(
            id: 1,
            kind: EntryKind.spend,
            amountMinor: 650000, // 6500 -> rate 0.35% (23.00 fee, LARGER fee!)
            feeMinor: 2300,
            currency: 'KES',
            accountId: 1,
            occurredAtMs: 1000,
            source: EntrySource.sms,
          ),
          EntryRecord(
            id: 2,
            kind: EntryKind.spend,
            amountMinor: 180000, // 1800 -> rate 0.83% (15.00 fee, LARGER fee!)
            feeMinor: 1500,
            currency: 'KES',
            accountId: 1,
            occurredAtMs: 2000,
            source: EntrySource.sms,
          ),
        ],
      );
      expect(smallTiered, isNull);
    });

    test('Provider message holds both references, both times, amount, and NO other ledger numbers', () {
      final msg = QuestionEngine.buildPaidTwiceProviderMessage(
        providerName: 'bKash',
        party: 'PATHAO',
        formattedAmount: '780.00',
        firstReference: 'DLN2CC22DD',
        firstTime: '1:10 pm on 22 Dec',
        secondReference: 'DLN2CC25GH',
        secondTime: '1:14 pm on 22 Dec',
      );

      expect(msg, contains('bKash'));
      expect(msg, contains('PATHAO'));
      expect(msg, contains('780.00'));
      expect(msg, contains('DLN2CC22DD'));
      expect(msg, contains('DLN2CC25GH'));
      expect(msg, contains('1:10 pm on 22 Dec'));
      expect(msg, contains('1:14 pm on 22 Dec'));
      // No balance or total figures from the ledger
      expect(msg, isNot(contains('3,622.30')));
      expect(msg, isNot(contains('2,842.30')));
      expect(msg, isNot(contains('83,761.80')));
    });

    // M16: "The text for the provider holds both references, both times and
    // the amount, and no other number from the ledger." This is the text
    // screen 30 hands to the phone's share sheet.
    testWidgets('Screen 30 shares a text with both references, both times and the amount, and no other number', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final demoRaw = File('handover/data/demo-month.json').readAsStringSync();
      final store = (await tester.runAsync(() async {
        final st = LedgerStore();
        await st.init(demo: true, demoJsonOverride: demoRaw);
        return st;
      }))!;
      addTearDown(() => tester.runAsync(store.disposeStore));

      final pt = casesJson['paidTwice'] as Map<String, dynamic>;
      final msgs = (pt['messages'] as List).cast<Map<String, dynamic>>();
      final firstAt = DateTime.parse(msgs[0]['at'] as String).toLocal();
      final secondAt = DateTime.parse(msgs[1]['at'] as String).toLocal();
      // The two references are in the two messages themselves.
      expect(msgs[0]['body'] as String, contains('DLN2CC22DD'));
      expect(msgs[1]['body'] as String, contains('DLN2CC25GH'));

      String? shared;
      const channel = MethodChannel('dev.fluttercommunity.plus/share');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (call) async {
          if (call.method == 'share') {
            shared = (call.arguments as Map)['text'] as String?;
          }
          return 'shared';
        },
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null));

      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s30_share'),
        theme: LedgerTheme.light(),
        home: PaidTwiceQuestionScreen(
          store: store,
          providerName: 'bKash',
          party: (pt['expect'] as Map)['party'] as String,
          amountMinor: (pt['expect'] as Map)['amountMinor'] as int,
          minutesApart: (pt['expect'] as Map)['minutesApart'] as int,
          firstTimeLabel: '',
          firstTime: firstAt,
          firstReference: 'DLN2CC22DD',
          firstMessageBody: msgs[0]['body'] as String,
          firstBalanceMinor: 362230,
          secondTimeLabel: '',
          secondTime: secondAt,
          secondReference: 'DLN2CC25GH',
          secondMessageBody: msgs[1]['body'] as String,
          secondBalanceMinor: (pt['expect'] as Map)['balanceMinor'] as int,
          index: 1,
          totalCount: 2,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Yes, by mistake'));
      for (var i = 0; i < 100 && shared == null; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump();
      }
      expect(shared, isNotNull, reason: 'nothing reached the share sheet');
      final text = shared!;

      String when(DateTime at) =>
          '${LedgerFormat.dayDate(at)}, ${LedgerFormat.time12h(at)}';
      // 78000 minor units, as the screen writes them.
      expect((pt['expect'] as Map)['amountMinor'], 78000);
      final parts = [
        'DLN2CC22DD',
        'DLN2CC25GH',
        when(firstAt),
        when(secondAt),
        '780.00',
      ];
      for (final part in parts) {
        expect(text, contains(part), reason: part);
      }
      expect(text, contains('bKash'));
      expect(text, contains('PATHAO'));
      // The two times differ, and each is said once.
      expect(when(firstAt), isNot(when(secondAt)));

      // No other number: with those five taken out, no digit is left. A
      // balance, a total or any other figure of the ledger would leave one.
      var rest = text;
      for (final part in parts) {
        rest = rest.replaceAll(part, '');
      }
      expect(RegExp(r'\d').hasMatch(rest), isFalse, reason: rest);
    });

    testWidgets('Screen 30 Paid twice renders and matches golden', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final demoRaw = File('handover/data/demo-month.json').readAsStringSync();
      final store = (await tester.runAsync(() async {
        final st = LedgerStore();
        await st.init(demo: true, demoJsonOverride: demoRaw);
        return st;
      }))!;

      final pt = casesJson['paidTwice'] as Map<String, dynamic>;
      final msgs = (pt['messages'] as List).cast<Map<String, dynamic>>();

      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s30'),
        theme: LedgerTheme.light(),
        home: PaidTwiceQuestionScreen(
          store: store,
          providerName: 'bKash',
          party: 'PATHAO',
          amountMinor: 78000,
          minutesApart: 4,
          firstTimeLabel: '',
          firstTime: DateTime.parse(msgs[0]['at'] as String).toLocal(),
          firstReference: 'DLN2CC22DD',
          firstMessageBody: msgs[0]['body'] as String,
          firstBalanceMinor: 362230,
          secondTimeLabel: '',
          secondTime: DateTime.parse(msgs[1]['at'] as String).toLocal(),
          secondReference: 'DLN2CC25GH',
          secondMessageBody: msgs[1]['body'] as String,
          secondBalanceMinor: (pt['expect'] as Map)['balanceMinor'] as int,
          index: 1,
          totalCount: 2,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Did you pay PATHAO twice?'), findsOneWidget);
      expect(find.text('No, two payments'), findsOneWidget);
      expect(find.text('Yes, by mistake'), findsOneWidget);
      // The words of screen 30 in handover/05-design.md.
      expect(find.text('Review'), findsOneWidget);
      expect(find.text('1 of 2'), findsOneWidget);
      expect(
        find.text('Two payments of 780.00, four minutes apart. Both left '
            'your bKash.'),
        findsOneWidget,
      );
      expect(
        find.text('If it was a mistake, the app writes the message to bKash '
            'and you send it. The app sends nothing itself.'),
        findsOneWidget,
      );

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/30_paid_twice.png'),
      );

      await tester.runAsync(() => store.disposeStore());
    });
  });
}
