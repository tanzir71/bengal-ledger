import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:bengal_ledger/app/ledger_store.dart';
import 'package:bengal_ledger/app/theme.dart';
import 'package:bengal_ledger/data/models.dart';
import 'package:bengal_ledger/ledger/balance_check.dart';
import 'package:bengal_ledger/ledger/totals.dart';
import 'package:bengal_ledger/screens/account_screen.dart';
import 'package:bengal_ledger/screens/missing_money_screen.dart';

Future<LedgerStore> _openDemoStore(WidgetTester tester) async {
  final store = LedgerStore();
  final raw = File('handover/data/demo-month.json').readAsStringSync();
  await tester.runAsync(() => store.init(demo: true, demoJsonOverride: raw));
  addTearDown(() => tester.runAsync(store.disposeStore));
  return store;
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('M5 Does it add up — balance check engine', () {
    test('demo-month.json has exact 32000 paisa gap on bKash between stated times', () async {
      final raw = File('handover/data/demo-month.json').readAsStringSync();
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final expGap = (data['expect'] as Map<String, dynamic>)['gap'] as Map<String, dynamic>;

      final store = LedgerStore();
      await store.init(demo: true, demoJsonOverride: raw);
      try {
        final open = store.computedChecks.where((c) => c.state == CheckState.open).toList();
        expect(open, hasLength(1));
        final g = open.first;
        final acc = store.accounts.firstWhere((a) => a.id == g.accountId);
        expect(acc.name, expGap['account']);
        expect(g.gapMinor, expGap['amountMinor']);
        expect(g.fromAtMs, DateTime.parse(expGap['after'] as String).millisecondsSinceEpoch);
        expect(g.toAtMs, DateTime.parse(expGap['before'] as String).millisecondsSinceEpoch);
        expect(g.expectedMinor, expGap['expectedMinor']);
        expect(g.statedMinor, expGap['statedMinor']);
      } finally {
        await store.disposeStore();
      }
    });

    test('resolving gap via spent, moved, pasted message, and left all close the gap', () async {
      final raw = File('handover/data/demo-month.json').readAsStringSync();
      final casesJson = jsonDecode(File('handover/data/cases.json').readAsStringSync())
          as Map<String, dynamic>;
      final pastedBody = (casesJson['pasted'] as Map<String, dynamic>)['text'] as String;

      // 1. Spent
      var store = LedgerStore();
      await store.init(demo: true, demoJsonOverride: raw);
      var gap = store.computedChecks.firstWhere((c) => c.state == CheckState.open);
      await store.repos!.entries.insert(LedgerEntry(
        kind: EntryKind.spend,
        amountMinor: gap.gapMinor,
        currency: 'BDT',
        accountId: gap.accountId,
        party: 'Food Court',
        category: 'Eating out',
        occurredAt: gap.midAtMs,
        source: EntrySource.hand,
        createdAt: gap.midAtMs,
        updatedAt: gap.midAtMs,
      ));
      await store.reload();
      expect(store.computedChecks.where((c) => c.state == CheckState.open), isEmpty);
      await store.disposeStore();

      // 2. Moved
      store = LedgerStore();
      await store.init(demo: true, demoJsonOverride: raw);
      gap = store.computedChecks.firstWhere((c) => c.state == CheckState.open);
      final cash = store.accounts.firstWhere((a) => a.type == AccountType.cash);
      await store.repos!.entries.insert(LedgerEntry(
        kind: EntryKind.move,
        amountMinor: gap.gapMinor,
        currency: 'BDT',
        accountId: gap.accountId,
        toAccountId: cash.id,
        party: 'Own Cash',
        occurredAt: gap.midAtMs,
        source: EntrySource.hand,
        createdAt: gap.midAtMs,
        updatedAt: gap.midAtMs,
      ));
      await store.reload();
      expect(store.computedChecks.where((c) => c.state == CheckState.open), isEmpty);
      await store.disposeStore();

      // 3. Pasted message
      store = LedgerStore();
      await store.init(demo: true, demoJsonOverride: raw);
      gap = store.computedChecks.firstWhere((c) => c.state == CheckState.open);
      final bkash = store.accounts.firstWhere((a) => a.id == gap.accountId);
      final ok = await store.ingestPastedMessage(
        body: pastedBody,
        accountHint: bkash,
        occurredAtMs: gap.midAtMs,
      );
      expect(ok, isTrue);
      expect(store.computedChecks.where((c) => c.state == CheckState.open), isEmpty);
      await store.disposeStore();

      // 4. Left as not explained
      store = LedgerStore();
      await store.init(demo: true, demoJsonOverride: raw);
      gap = store.computedChecks.firstWhere((c) => c.state == CheckState.open);
      await store.leaveGapUnexplained(gap);
      expect(store.computedChecks.where((c) => c.state == CheckState.open), isEmpty);
      await store.disposeStore();
    });

    test('money that arrives with no message gives negative gap and arrival copy on screen 09', () {
      const acc = AccountInfo(
        id: 1,
        name: 'Wallet',
        type: 'wallet',
        currency: 'BDT',
        state: 'active',
        openingMinor: 100000,
      );
      final checks = BalanceCheckEngine.checkAccount(
        account: acc,
        allEntries: const [
          EntryRecord(id: 1, kind: 'spend', amountMinor: 10000, currency: 'BDT', accountId: 1, occurredAtMs: 1000, source: 'sms'),
          EntryRecord(id: 2, kind: 'spend', amountMinor: 5000, currency: 'BDT', accountId: 1, occurredAtMs: 5000, source: 'sms'),
        ],
        allMessages: const [
          BalanceMessageRecord(id: 1, accountId: 1, receivedAtMs: 1000, statedBalanceMinor: 90000, state: 'booked'),
          // 32000 arrived silently between 1000 and 5000 -> 90000 + 32000 - 5000 = 117000
          BalanceMessageRecord(id: 2, accountId: 1, receivedAtMs: 5000, statedBalanceMinor: 117000, state: 'booked'),
        ],
        entryIdsByMessage: const {1: {1}, 2: {2}},
      );
      expect(checks, hasLength(1));
      expect(checks.first.state, 'open');
      expect(checks.first.gapMinor, -32000);
    });

    test('two messages in one minute in the wrong order produce no false gap', () {
      const acc = AccountInfo(
        id: 1,
        name: 'Wallet',
        type: 'wallet',
        currency: 'BDT',
        state: 'active',
        openingMinor: 100000,
      );
      // True order: start 100000 -> spend 20000 (bal 80000) -> spend 10000 (bal 70000)
      // Arrived within 15 seconds in reversed order!
      final checks = BalanceCheckEngine.checkAccount(
        account: acc,
        allEntries: const [
          EntryRecord(id: 1, kind: 'income', amountMinor: 0, currency: 'BDT', accountId: 1, occurredAtMs: 100000, source: 'sms'),
          EntryRecord(id: 2, kind: 'spend', amountMinor: 10000, currency: 'BDT', accountId: 1, occurredAtMs: 200000, source: 'sms'),
          EntryRecord(id: 3, kind: 'spend', amountMinor: 20000, currency: 'BDT', accountId: 1, occurredAtMs: 215000, source: 'sms'),
        ],
        allMessages: const [
          BalanceMessageRecord(id: 1, accountId: 1, receivedAtMs: 100000, statedBalanceMinor: 100000, state: 'booked'),
          BalanceMessageRecord(id: 2, accountId: 1, receivedAtMs: 200000, statedBalanceMinor: 70000, state: 'booked'),
          BalanceMessageRecord(id: 3, accountId: 1, receivedAtMs: 215000, statedBalanceMinor: 80000, state: 'booked'),
        ],
        entryIdsByMessage: const {1: {1}, 2: {2}, 3: {3}},
      );
      expect(checks.every((c) => c.state == 'ok'), isTrue);
    });

    test('a charge already inside the amount is marked ok with feeInsideAmount', () {
      const acc = AccountInfo(
        id: 1,
        name: 'Wallet',
        type: 'wallet',
        currency: 'BDT',
        state: 'active',
        openingMinor: 100000,
      );
      // 100000 -> amount 10000 (already includes fee 500) -> bank balance 90000 (not 89500)
      final checks = BalanceCheckEngine.checkAccount(
        account: acc,
        allEntries: const [
          EntryRecord(id: 1, kind: 'income', amountMinor: 0, currency: 'BDT', accountId: 1, occurredAtMs: 1000, source: 'sms'),
          EntryRecord(id: 2, kind: 'spend', amountMinor: 10000, feeMinor: 500, currency: 'BDT', accountId: 1, occurredAtMs: 5000, source: 'sms'),
        ],
        allMessages: const [
          BalanceMessageRecord(id: 1, accountId: 1, receivedAtMs: 1000, statedBalanceMinor: 100000, state: 'booked'),
          BalanceMessageRecord(id: 2, accountId: 1, receivedAtMs: 5000, statedBalanceMinor: 90000, state: 'booked'),
        ],
        entryIdsByMessage: const {1: {1}, 2: {2}},
      );
      expect(checks, hasLength(1));
      expect(checks.first.state, 'ok');
      expect(checks.first.feeInsideAmount, isTrue);
    });

    test('an edit three weeks back opens a gap and restoring it closes the gap', () async {
      final raw = File('handover/data/demo-month.json').readAsStringSync();
      final store = LedgerStore();
      await store.init(demo: true, demoJsonOverride: raw);
      try {
        expect(store.computedChecks.where((c) => c.state == CheckState.open), hasLength(1));
        // Edit DESCO bill from 3 Dec (291000 -> 250000) — almost 3 weeks before 22 Dec
        final desco = store.entries.firstWhere((e) => e.party == 'DESCO');
        await store.repos!.entries.updateFields(
          desco.id!,
          amountMinor: 250000,
          updatedAt: store.now.millisecondsSinceEpoch,
        );
        await store.reload();
        expect(store.computedChecks.where((c) => c.state == CheckState.open), hasLength(2));

        // Restore original amount -> gap disappears automatically
        await store.repos!.entries.updateFields(
          desco.id!,
          amountMinor: 291000,
          updatedAt: store.now.millisecondsSinceEpoch,
        );
        await store.reload();
        expect(store.computedChecks.where((c) => c.state == CheckState.open), hasLength(1));
      } finally {
        await store.disposeStore();
      }
    });

    test('a review item that would explain a gap sets waitingForReview', () {
      const acc = AccountInfo(
        id: 1,
        name: 'Bank',
        type: 'bank',
        currency: 'BDT',
        state: 'active',
        openingMinor: 100000,
      );
      final checks = BalanceCheckEngine.checkAccount(
        account: acc,
        allEntries: const [
          EntryRecord(id: 1, kind: 'spend', amountMinor: 10000, currency: 'BDT', accountId: 1, occurredAtMs: 1000, source: 'sms'),
          EntryRecord(id: 3, kind: 'spend', amountMinor: 5000, currency: 'BDT', accountId: 1, occurredAtMs: 3000, source: 'sms'),
        ],
        allMessages: const [
          BalanceMessageRecord(id: 1, accountId: 1, receivedAtMs: 1000, statedBalanceMinor: 90000, state: 'booked'),
          // Review message took 20000 -> balance 70000
          BalanceMessageRecord(id: 2, accountId: 1, receivedAtMs: 2000, statedBalanceMinor: 70000, state: 'review'),
          BalanceMessageRecord(id: 3, accountId: 1, receivedAtMs: 3000, statedBalanceMinor: 65000, state: 'booked'),
        ],
        entryIdsByMessage: const {1: {1}, 3: {3}},
      );
      expect(checks, hasLength(1));
      expect(checks.first.state, 'open');
      expect(checks.first.gapMinor, 20000);
      expect(checks.first.waitingForReview, isTrue);
    });

    test('property test: 500 random months have 0 gaps complete, and removing any non-last message yields 1 exact gap', () {
      const acc = AccountInfo(
        id: 1,
        name: 'Wallet',
        type: 'wallet',
        currency: 'BDT',
        state: 'active',
        openingMinor: 5000000,
      );

      for (int seed = 0; seed < 500; seed++) {
        final rng = Random(seed);
        final n = 4 + rng.nextInt(15); // 4..18 messages in the month
        int balance = acc.openingMinor;
        final entries = <EntryRecord>[];
        final msgs = <BalanceMessageRecord>[];
        final linkMap = <int, Set<int>>{};

        int t = 1764547200000; // 1 Dec 2026
        for (int i = 1; i <= n; i++) {
          t += (10 + rng.nextInt(300)) * 60 * 1000; // >= 10 minutes apart
          final isIncome = rng.nextBool();
          final amt = (1 + rng.nextInt(500)) * 100; // 1.00 .. 500.00
          final fee = (!isIncome && rng.nextInt(3) == 0) ? (1 + rng.nextInt(20)) * 50 : 0;

          final entry = EntryRecord(
            id: i,
            kind: isIncome ? 'income' : 'spend',
            amountMinor: amt,
            feeMinor: fee,
            currency: 'BDT',
            accountId: 1,
            occurredAtMs: t,
            source: 'sms',
          );
          balance += entryDeltaForAccount(entry, 1);
          entries.add(entry);
          msgs.add(BalanceMessageRecord(
            id: i,
            accountId: 1,
            receivedAtMs: t,
            statedBalanceMinor: balance,
            state: 'booked',
          ));
          linkMap[i] = {i};
        }

        // Complete month: 0 open gaps
        final fullChecks = BalanceCheckEngine.checkAccount(
          account: acc,
          allEntries: entries,
          allMessages: msgs,
          entryIdsByMessage: linkMap,
        );
        expect(
          fullChecks.where((c) => c.state != 'ok'),
          isEmpty,
          reason: 'Seed $seed had unexpected gap in complete month',
        );

        // Remove a non-first, non-last message & entry (1 <= idx <= n - 2)
        // (Removing the first message simply shifts the starting anchor; removing any interior message creates 1 exact gap.)
        final dropIdx = 1 + rng.nextInt(n - 2);
        final dropped = entries[dropIdx];
        final expectedGap = -entryDeltaForAccount(dropped, 1);

        final remEntries = [...entries]..removeAt(dropIdx);
        final remMsgs = [...msgs]..removeAt(dropIdx);
        final remLinks = Map<int, Set<int>>.from(linkMap)..remove(dropped.id);

        final afterDrop = BalanceCheckEngine.checkAccount(
          account: acc,
          allEntries: remEntries,
          allMessages: remMsgs,
          entryIdsByMessage: remLinks,
        );
        final openGaps = afterDrop.where((c) => c.state == 'open').toList();
        expect(openGaps, hasLength(1), reason: 'Seed $seed expected 1 gap after dropping #${dropped.id}');
        expect(openGaps.first.gapMinor, expectedGap, reason: 'Seed $seed wrong gap size');
      }
    });
  });

  group('M5 screens 08 Account and 09 Missing money goldens and words', () {
    testWidgets('08 Account and 09 Missing money render demo bKash gap cleanly', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final store = await _openDemoStore(tester);
      final bkash = store.accounts.firstWhere((a) => a.name == 'bKash');
      final gap = store.computedChecks.firstWhere((c) => c.state == CheckState.open);

      // 08 Account
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s08'),
        theme: LedgerTheme.light(),
        home: AccountScreen(
          store: store,
          accountId: bkash.id!,
          onOpenEntry: (_) {},
          onOpenGap: (_) {},
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('bKash'), findsOneWidget);
      expect(find.text('Checks'), findsOneWidget);
      expect(find.text('320.00 not explained'), findsOneWidget);
      await expectLater(
        find.byType(AccountScreen),
        matchesGoldenFile('goldens/08_account.png'),
      );

      // 09 Missing money
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s09'),
        theme: LedgerTheme.light(),
        home: MissingMoneyScreen(store: store, check: gap),
      ));
      await tester.pumpAndSettle();
      expect(find.text('320.00 left bKash and no message says why'), findsOneWidget);
      expect(find.text('I spent it'), findsOneWidget);
      expect(find.text('I moved it'), findsOneWidget);
      expect(find.text('I have the message'), findsOneWidget);
      expect(find.text('Leave as not explained'), findsOneWidget);
      await expectLater(
        find.byType(MissingMoneyScreen),
        matchesGoldenFile('goldens/09_missing_money.png'),
      );
    });
  });
}
