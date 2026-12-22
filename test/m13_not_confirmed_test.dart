import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:bengal_ledger/app/ledger_store.dart';
import 'package:bengal_ledger/app/strings.dart';
import 'package:bengal_ledger/app/theme.dart';
import 'package:bengal_ledger/data/inbox_sync.dart';
import 'package:bengal_ledger/data/models.dart';
import 'package:bengal_ledger/ledger/not_confirmed.dart';
import 'package:bengal_ledger/parsing/message_reader.dart';
import 'package:bengal_ledger/parsing/packs/packs.dart';
import 'package:bengal_ledger/parsing/text_tidy.dart';
import 'package:bengal_ledger/platform/inbox_source.dart';
import 'package:bengal_ledger/screens/not_confirmed_screen.dart';

Future<LedgerStore> _freshDemoStore() async {
  final raw = File('handover/data/demo-month.json').readAsStringSync();
  final store = LedgerStore();
  await store.init(demo: true, demoJsonOverride: raw);
  return store;
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final casesJson = jsonDecode(
    File('handover/data/cases.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final ncData = casesJson['notConfirmed'] as Map<String, dynamic>;
  final ncCases = (ncData['cases'] as List).cast<Map<String, dynamic>>();
  final settledLater = (ncData['settledLater'] as List).cast<Map<String, dynamic>>();

  group('M13: Not confirmed, settling table, and same payment twice', () {
    test('All three notConfirmed.cases give exact expect and held messages change no total', () async {
      final lastNagad = (ncData['lastStatedMinor'] as Map<String, dynamic>)['Nagad'] as int;

      for (final c in ncCases) {
        final store = await _freshDemoStore();
        final totalBefore = store.totalBalanceMinor;
        final nagadAcc = store.accounts.firstWhere((a) => a.name == 'Nagad');
        expect(store.accountBalanceMinor(nagadAcc), lastNagad);

        final sender = c['sender'] as String;
        final body = c['body'] as String;
        final atMs = DateTime.parse(c['at'] as String).millisecondsSinceEpoch;
        final exp = c['expect'] as Map<String, dynamic>;

        // Pure engine evaluation check
        final reader = MessageReader(primaryPack: PackRegistry.bangladesh);
        final parsed = reader.readBodyWithoutSender(body: body, receivedAtMs: atMs)!;
        final eval = NotConfirmedEngine.evaluateIncoming(
          senderIsPhoneNumber: isPhoneNumberSender(sender),
          amountMinor: parsed.amountMinor!,
          feeMinor: parsed.feeMinor,
          printsMinor: parsed.balanceMinor,
          lastStatedMinor: lastNagad,
          countedSinceMinor: 0,
          accountHasOpenGap: false,
        );
        expect(eval.state, exp['state'], reason: c['name'] as String);
        expect(eval.booked, exp['booked'], reason: c['name'] as String);
        expect(eval.reasons, List<String>.from(exp['reasons'] as List),
            reason: c['name'] as String);
        if (exp.containsKey('shouldPrintMinor')) {
          expect(eval.shouldPrintMinor, exp['shouldPrintMinor']);
          expect(eval.printsMinor, exp['printsMinor']);
          expect(eval.differenceMinor, exp['differenceMinor']);
        }

        // End-to-end DB ingest check
        final sync = InboxSyncService(
          repos: store.repos!,
          inboxSource: FakeInboxSource(const []),
          reader: reader,
        );
        await sync.ingestMessages(
          [InboxSms(sender: sender, body: body, receivedAtMs: atMs)],
          nowMs: atMs,
        );
        await store.reload();

        final storedMsg = store.messages.firstWhere(
          (m) => m.receivedAt == atMs && m.sender == sender,
        );
        expect(storedMsg.state, exp['state'], reason: 'DB state for ${c['name']}');

        if (exp['booked'] == false) {
          expect(store.totalBalanceMinor, totalBefore,
              reason: 'Held message must change no total');
          expect(store.accountBalanceMinor(nagadAcc), lastNagad);
        } else {
          expect(store.accountBalanceMinor(nagadAcc), exp['balanceMinor']);
        }

        await store.disposeStore();
      }
    });

    test('Both settledLater cases settle the held message cleanly with 0 open gaps on Nagad', () async {
      final secondCase = ncCases[1]; // "the right sender name, the wrong balance"

      for (final s in settledLater) {
        final store = await _freshDemoStore();
        final sync = InboxSyncService(
          repos: store.repos!,
          inboxSource: FakeInboxSource(const []),
          reader: MessageReader(primaryPack: PackRegistry.bangladesh),
        );

        final firstAt = DateTime.parse(secondCase['at'] as String).millisecondsSinceEpoch;
        await sync.ingestMessages([
          InboxSms(
            sender: secondCase['sender'] as String,
            body: secondCase['body'] as String,
            receivedAtMs: firstAt,
          ),
        ], nowMs: firstAt);

        final next = s['next'] as Map<String, dynamic>;
        final nextAt = DateTime.parse(next['at'] as String).millisecondsSinceEpoch;
        await sync.ingestMessages([
          InboxSms(
            sender: next['sender'] as String,
            body: next['body'] as String,
            receivedAtMs: nextAt,
          ),
        ], nowMs: nextAt);
        await store.reload();

        final exp = s['expect'] as Map<String, dynamic>;
        final firstMsg = store.messages.firstWhere(
          (m) => m.receivedAt == firstAt && m.sender == secondCase['sender'],
        );
        expect(firstMsg.state, exp['firstMessageState'], reason: s['name'] as String);

        final nagadAcc = store.accounts.firstWhere((a) => a.name == 'Nagad');
        expect(store.accountBalanceMinor(nagadAcc), exp['balanceMinor'],
            reason: s['name'] as String);

        final nagadOpenGaps = store.computedChecks
            .where((c) => c.accountId == nagadAcc.id && c.state == CheckState.open)
            .length;
        expect(nagadOpenGaps, exp['openGaps'], reason: s['name'] as String);

        await store.disposeStore();
      }
    });

    test('Row 3 of settling table: next balance follows held balance -> counts message and opens 1 gap', () async {
      final secondCase = ncCases[1]; // Nagad last 479000, held +500000 printing 564000
      final store = await _freshDemoStore();
      final sync = InboxSyncService(
        repos: store.repos!,
        inboxSource: FakeInboxSource(const []),
        reader: MessageReader(primaryPack: PackRegistry.bangladesh),
      );

      final firstAt = DateTime.parse(secondCase['at'] as String).millisecondsSinceEpoch;
      await sync.ingestMessages([
        InboxSms(
          sender: secondCase['sender'] as String,
          body: secondCase['body'] as String,
          receivedAtMs: firstAt,
        ),
      ], nowMs: firstAt);

      // Next real message spends 250.00 and prints 5,390.00 (= held 5,640.00 - 250.00)
      final nextAt = DateTime.parse('2026-12-22T15:30:00+06:00').millisecondsSinceEpoch;
      await sync.ingestMessages([
        InboxSms(
          sender: 'Nagad',
          body: 'Payment Successful.\nAmount: Tk 250.00\nMerchant: DEMO STORE\nTxnID: 74MNOP09\nBalance: Tk 5,390.00',
          receivedAtMs: nextAt,
        ),
      ], nowMs: nextAt);
      await store.reload();

      final firstMsg = store.messages.firstWhere(
        (m) => m.receivedAt == firstAt && m.sender == 'Nagad',
      );
      expect(firstMsg.state, MessageState.booked);

      final nagadAcc = store.accounts.firstWhere((a) => a.name == 'Nagad');
      expect(store.accountBalanceMinor(nagadAcc), 539000);

      final nagadOpenGaps = store.computedChecks
          .where((c) => c.accountId == nagadAcc.id && c.state == CheckState.open)
          .toList();
      expect(nagadOpenGaps.length, 1);
      // Missing prior outflow: 479000 + 500000 - 564000 = 415000
      expect(nagadOpenGaps.first.gapMinor, 415000);

      await store.disposeStore();
    });

    test('sameMessageTwice creates one entry and preserves balance', () async {
      final smt = casesJson['sameMessageTwice'] as Map<String, dynamic>;
      final msgs = (smt['messages'] as List).cast<Map<String, dynamic>>();
      final exp = smt['expect'] as Map<String, dynamic>;

      final store = await _freshDemoStore();
      final countBefore = store.entries.length;
      final gapsBefore = store.computedChecks
          .where((c) => c.state == CheckState.open)
          .length;
      final sync = InboxSyncService(
        repos: store.repos!,
        inboxSource: FakeInboxSource(const []),
        reader: MessageReader(primaryPack: PackRegistry.bangladesh),
      );

      final smsList = msgs
          .map((m) => InboxSms(
                sender: m['sender'] as String,
                body: m['body'] as String,
                receivedAtMs: DateTime.parse(m['at'] as String).millisecondsSinceEpoch,
              ))
          .toList();
      await sync.ingestMessages(smsList, nowMs: smsList.last.receivedAtMs);
      await store.reload();

      expect(store.entries.length - countBefore, exp['entries']);
      final bkash = store.accounts.firstWhere((a) => a.name == 'bKash');
      expect(store.accountBalanceMinor(bkash), exp['balanceMinor']);
      // The second telling changes nothing, so it opens no gap either.
      expect(
        store.computedChecks
            .where((c) => c.state == CheckState.open)
            .length,
        gapsBefore,
      );

      await store.disposeStore();
    });

    test('Words "fake", "scam", and "fraud" never appear in either strings file', () {
      final forbidden = RegExp(r'\b(fake|scam|fraud)\b', caseSensitive: false);
      for (final entry in [...AppStrings.en.entries, ...AppStrings.bn.entries]) {
        expect(
          forbidden.hasMatch(entry.value),
          isFalse,
          reason: 'Forbidden word found in key ${entry.key}: "${entry.value}"',
        );
      }
    });

    testWidgets('Screen 26 Not confirmed renders exact sum, phone warning, and matches golden', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(_freshDemoStore))!;
      final firstCase = ncCases[0];

      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s26'),
        theme: LedgerTheme.light(),
        home: NotConfirmedScreen(
          store: store,
          accountName: 'Nagad',
          party: '01712****55',
          amountMinor: 500000,
          lastBalanceMinor: 479000,
          lastBalanceDate: DateTime(2026, 12, 16),
          shouldPrintMinor: 979000,
          printsMinor: 564000,
          sender: firstCase['sender'] as String,
          messageBody: firstCase['body'] as String,
          messageTime: DateTime.parse(firstCase['at'] as String).toLocal(),
          reasons: const [
            NotConfirmedReason.senderIsPhoneNumber,
            NotConfirmedReason.balanceDoesNotFollow,
          ],
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('5,000.00 from 01712****55 is not confirmed'), findsOneWidget);
      expect(find.text('Came from: A phone number, not Nagad'), findsOneWidget);
      expect(find.text('It never came'), findsOneWidget);
      expect(find.text('It is in my balance'), findsOneWidget);
      // The sum of screen 26 in handover/05-design.md, line by line.
      expect(
        find.text('This message says money came in, but its balance does '
            'not follow from your last Nagad balance. It is not counted.'),
        findsOneWidget,
      );
      expect(find.text('Nagad balance, 16 Dec'), findsOneWidget);
      expect(find.text('4,790.00'), findsOneWidget);
      expect(find.text('This message adds'), findsOneWidget);
      expect(find.text('+5,000.00'), findsOneWidget);
      expect(find.text('So it should print'), findsOneWidget);
      expect(find.text('9,790.00'), findsOneWidget);
      expect(find.text('It prints'), findsOneWidget);
      expect(find.text('5,640.00'), findsOneWidget);
      expect(
        find.text('Open Nagad and look at your balance before you send '
            'anything back or hand over goods.'),
        findsOneWidget,
      );

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/26_not_confirmed.png'),
      );

      await tester.runAsync(() => store.disposeStore());
    });
  });
}
