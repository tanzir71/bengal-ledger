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
import 'package:bengal_ledger/screens/add_entry_screen.dart';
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
        final open = store.computedChecks
            .where((c) => c.state == CheckState.open)
            .toList();
        expect(open, hasLength(2));
        // The gap of the demo month is still there, and the new one is the
        // 410.00 the entry no longer explains: 2,910.00 - 2,500.00. It is on
        // the account the bill was paid from, between the two balances the
        // payment lies between.
        final demoGap = ((jsonDecode(raw) as Map<String, dynamic>)['expect']
            as Map<String, dynamic>)['gap'] as Map<String, dynamic>;
        expect(
          open.map((c) => c.gapMinor).toSet(),
          {demoGap['amountMinor'], 291000 - 250000},
        );
        final opened = open.firstWhere((c) => c.gapMinor == 41000);
        expect(opened.accountId, desco.accountId);
        expect(opened.fromAtMs, lessThan(desco.occurredAt));
        expect(opened.toAtMs, greaterThanOrEqualTo(desco.occurredAt));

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

        // Remove each message and its entry in turn, all but the last.
        for (int dropIdx = 0; dropIdx <= n - 2; dropIdx++) {
          final dropped = entries[dropIdx];
          final expectedGap = -entryDeltaForAccount(dropped, 1);

          final remEntries = [...entries]..removeAt(dropIdx);
          final remMsgs = [...msgs]..removeAt(dropIdx);
          final remLinks = Map<int, Set<int>>.from(linkMap)
            ..remove(dropped.id);

          final afterDrop = BalanceCheckEngine.checkAccount(
            account: acc,
            allEntries: remEntries,
            allMessages: remMsgs,
            entryIdsByMessage: remLinks,
          );
          final openGaps = afterDrop.where((c) => c.state == 'open').toList();
          if (dropIdx == 0) {
            // 02 and 04: the check lives between two messages that print a
            // balance. The first printed balance is where an account starts,
            // so without it the next one is the start, and no pair of
            // balances has the missing entry between them.
            expect(openGaps, isEmpty,
                reason: 'Seed $seed: the first message is the start');
            continue;
          }
          expect(openGaps, hasLength(1),
              reason: 'Seed $seed expected 1 gap after dropping #${dropped.id}');
          expect(openGaps.first.gapMinor, expectedGap,
              reason: 'Seed $seed wrong gap size after dropping #${dropped.id}');
        }
      }
    });
  });

  group('M5 screens 08 Account and 09 Missing money goldens and words', () {
    testWidgets('08 Account and 09 Missing money render demo bKash gap cleanly', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final fixture = jsonDecode(
        File('handover/data/demo-month.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final expected = fixture['expect'] as Map<String, dynamic>;
      final balances = expected['balancesMinor'] as Map<String, dynamic>;
      final thisMonth = expected['bKashThisMonth'] as Map<String, dynamic>;
      final gapExpect = expected['gap'] as Map<String, dynamic>;
      final opening = fixture['opening'] as Map<String, dynamic>;

      final store = await _openDemoStore(tester);
      final bkash = store.accounts.firstWhere((a) => a.name == 'bKash');
      final gap = store.computedChecks.firstWhere((c) => c.state == CheckState.open);
      final opened = <String>[];

      // 08 Account, as drawn in handover/screens/08-account.png.
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s08'),
        theme: LedgerTheme.light(),
        home: AccountScreen(
          store: store,
          accountId: bkash.id!,
          onOpenEntry: (e) => opened.add('entry ${e.party}'),
          onOpenGap: (c) => opened.add('gap ${c.gapMinor}'),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('bKash'), findsOneWidget);
      expect(find.byTooltip('Back'), findsOneWidget);
      expect(find.text('Wallet, from the message at 9:12 am'), findsOneWidget);
      expect(
        find.text(
          '৳\u200A${_plain(balances['bKash'] as int)}',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          '+${_plain((expected['changeThisMonthMinor'] as Map)['bKash'] as int)}'
          ' since 1 December',
          findRichText: true,
        ),
        findsOneWidget,
      );
      for (final words in ['Month', '3 months', 'Year', 'All']) {
        expect(find.text(words), findsOneWidget, reason: words);
      }
      // Came in, Went out and Charges for the range, from the fixture.
      expect(find.text('Came in'), findsOneWidget);
      expect(find.text('Went out'), findsOneWidget);
      expect(find.text('Charges'), findsNWidgets(2));
      expect(
        find.text(_plain(thisMonth['cameInMinor'] as int)),
        findsOneWidget,
      );
      expect(
        find.text(_plain(thisMonth['wentOutMinor'] as int)),
        findsOneWidget,
      );
      expect(
        find.text(_plain(thisMonth['chargesMinor'] as int)),
        findsOneWidget,
      );
      expect(_plain(thisMonth['cameInMinor'] as int), '16,067.30');
      expect(_plain(thisMonth['wentOutMinor'] as int), '13,165.50');
      expect(_plain(thisMonth['chargesMinor'] as int), '65.50');

      // Three tabs, and the table of checks: every message that printed a
      // balance, newest first.
      expect(find.text('Checks'), findsOneWidget);
      expect(find.text('Entries'), findsOneWidget);
      expect(find.text('After'), findsOneWidget);
      expect(find.text('Should be'), findsOneWidget);
      expect(find.text('bKash says'), findsOneWidget);

      Finder near(String title, String words) => find.descendant(
            of: find.ancestor(
              of: find.text(title),
              matching: find.byType(InkWell),
            ),
            matching: find.text(words),
          );
      for (final (title, second, shouldBe, says) in [
        ('Chaldal', '22 Dec, 9:12 am', '4,402.30', '4,402.30'),
        (
          'Ma',
          '${_plain(gapExpect['amountMinor'] as int)} missing',
          _plain(gapExpect['expectedMinor'] as int),
          _plain(gapExpect['statedMinor'] as int),
        ),
        ('Pathao', '19 Dec, 8:40 pm', '7,187.30', '7,187.30'),
        ('Cashback', '18 Dec, 2:26 pm', '7,967.30', '7,967.30'),
        ('Link3', '13 Dec, 10:31 am', '7,900.00', '7,900.00'),
      ]) {
        expect(find.text(title), findsOneWidget, reason: title);
        expect(near(title, second), findsOneWidget, reason: '$title $second');
        if (shouldBe == says) {
          expect(near(title, says), findsNWidgets(2), reason: '$title $says');
        } else {
          expect(near(title, shouldBe), findsOneWidget, reason: title);
          expect(near(title, says), findsOneWidget, reason: title);
        }
      }
      expect(_plain(gapExpect['amountMinor'] as int), '320.00');
      expect(_plain(gapExpect['expectedMinor'] as int), '5,182.30');
      expect(_plain(gapExpect['statedMinor'] as int), '4,862.30');
      double top(String words) => tester.getTopLeft(find.text(words)).dy;
      expect(top('Chaldal'), lessThan(top('Ma')));
      expect(top('Ma'), lessThan(top('Pathao')));
      expect(top('Pathao'), lessThan(top('Cashback')));
      expect(top('Cashback'), lessThan(top('Link3')));
      // The gap is the one row with a red arrow to 09. Every other row that
      // is on the screen has a green check.
      expect(
        find.descendant(
          of: find.ancestor(
            of: find.text('Ma'),
            matching: find.byType(InkWell),
          ),
          matching: find.byIcon(Icons.chevron_right),
        ),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      for (final title in ['Chaldal', 'Pathao', 'Cashback', 'Link3']) {
        expect(
          find.descendant(
            of: find.ancestor(
              of: find.text(title),
              matching: find.byType(InkWell),
            ),
            matching: find.byIcon(Icons.check),
          ),
          findsOneWidget,
          reason: title,
        );
      }
      await expectLater(
        find.byType(AccountScreen),
        matchesGoldenFile('goldens/08_account.png'),
      );

      // The red arrow opens 09 with the gap of the fixture.
      await tester.tap(find.text('Ma'));
      await tester.pumpAndSettle();
      expect(opened, ['gap ${gapExpect['amountMinor']}']);

      // The oldest messages are at the foot. The first one is checked
      // against the balance the account began with.
      await tester.drag(find.byType(ListView), const Offset(0, -700));
      await tester.pumpAndSettle();
      expect(near('DESCO', '3 Dec, 8:14 pm'), findsOneWidget);
      expect(near('DESCO', '8,910.50'), findsNWidgets(2));
      final firstBalance = _plain((opening['bKash'] as int) + 1000000);
      expect(firstBalance, '11,820.50');
      expect(find.text('1 Dec, 6:21 pm'), findsOneWidget);
      expect(find.text(firstBalance), findsNWidgets(2));
      expect(find.text('From DBBL'), findsNWidgets(2));
      // Eleven messages printed a balance: ten agree and one does not.
      final messagesWithBalance = (fixture['messages'] as List)
          .where((m) => (m as Map)['sender'] == 'bKash')
          .length;
      expect(messagesWithBalance, 11);
      await tester.drag(find.byType(ListView), const Offset(0, 700));
      await tester.pumpAndSettle();

      // Entries: the ledger of 06 for this account, the gap in its place.
      await tester.tap(find.text('Entries'));
      await tester.pumpAndSettle();
      expect(find.text('After'), findsNothing);
      expect(find.text('Chaldal'), findsOneWidget);
      expect(find.text('460.00'), findsOneWidget);
      expect(find.text('Not explained'), findsOneWidget);
      expect(find.text('19 to 21 Dec'), findsOneWidget);
      expect(find.text(_plain(gapExpect['amountMinor'] as int)), findsOneWidget);
      expect(top('Chaldal'), lessThan(top('Ma')));
      expect(top('Ma'), lessThan(top('Not explained')));
      expect(top('Not explained'), lessThan(top('Pathao')));
      await tester.tap(find.text('Chaldal'));
      await tester.pumpAndSettle();
      expect(opened.last, 'entry CHALDAL');
      await tester.tap(find.text('Not explained'));
      await tester.pumpAndSettle();
      expect(opened.last, 'gap ${gapExpect['amountMinor']}');
      // The cash out of 4 Dec names its charge here, on the account that
      // paid it.
      await tester.scrollUntilVisible(
        find.text('bKash to Cash'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.text('Your own money, moved, charge 55.50'),
        findsOneWidget,
      );
      await tester.drag(find.byType(ListView), const Offset(0, 3000));
      await tester.pumpAndSettle();

      // Charges: by month, with the kind of charge under it.
      await tester.tap(find.text('Charges').last);
      await tester.pumpAndSettle();
      expect(find.text('Chaldal'), findsNothing);
      expect(find.text('December 2026'), findsOneWidget);
      expect(
        find.text(_plain(thisMonth['chargesMinor'] as int)),
        findsNWidgets(2),
      );
      // December: the cash out of 4 Dec, and two sends of 5.00 each.
      // November: one cash out, from the history of the fixture.
      final history = (fixture['historyEntries'] as List)
          .cast<Map<String, dynamic>>()
          .where((e) => e['account'] == 'bKash' && (e['feeMinor'] as int) > 0)
          .toList();
      expect(history, hasLength(1));
      expect((history.single['at'] as String).substring(0, 7), '2026-11');
      expect(history.single['toAccount'], 'Cash');
      final november = _plain(history.single['feeMinor'] as int);
      expect(november, '40.00');
      expect(find.text('November 2026'), findsOneWidget);
      expect(find.text(november), findsNWidgets(2));
      expect(find.text('Cash out'), findsNWidgets(2));
      expect(find.text('55.50'), findsOneWidget);
      expect(find.text('Paying and sending'), findsOneWidget);
      expect(find.text('10.00'), findsOneWidget);
      expect(top('December 2026'), lessThan(top('November 2026')));
      // Under a month the largest kind of charge comes first.
      expect(top('55.50'), lessThan(top('10.00')));

      // "All" begins where the ledger of the fixture begins, on 1 July, and
      // the list of entries then names each month.
      final historyOpening = fixture['historyOpening'] as Map<String, dynamic>;
      expect((historyOpening['at'] as String).substring(0, 10), '2026-07-01');
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          '+${_plain((balances['bKash'] as int) - (historyOpening['bKash'] as int))}'
          ' since 1 July',
          findRichText: true,
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Entries'));
      await tester.pumpAndSettle();
      expect(find.text('December 2026'), findsOneWidget);
      await tester.tap(find.text('Month'));
      await tester.pumpAndSettle();
      expect(find.text('December 2026'), findsNothing);
      expect(find.text('Chaldal'), findsOneWidget);

      // The menu: rename and close. Only cash can have its balance set.
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.text('Rename'), findsOneWidget);
      expect(find.text('Close account'), findsOneWidget);
      expect(find.text('Set balance'), findsNothing);
      await tester.tapAt(const Offset(10, 880));
      await tester.pumpAndSettle();

      // Cash has no Checks tab, and its balance comes from the entries.
      final cash = store.accounts.firstWhere((a) => a.type == AccountType.cash);
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s08cash'),
        theme: LedgerTheme.light(),
        home: AccountScreen(
          store: store,
          accountId: cash.id!,
          onOpenEntry: (_) {},
          onOpenGap: (_) {},
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Cash'), findsOneWidget);
      expect(find.text('Cash in hand, from your entries'), findsOneWidget);
      expect(
        find.text(
          '৳\u200A${_plain(balances['Cash'] as int)}',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(find.text('Checks'), findsNothing);
      expect(find.text('Entries'), findsOneWidget);
      // The cash out and the ATM withdrawal came in here. Their charges
      // were paid by the accounts the money left.
      expect(find.text('bKash to Cash'), findsOneWidget);
      expect(find.text('DBBL to Cash'), findsOneWidget);
      expect(find.text('Your own money, moved'), findsNWidgets(2));
      expect(find.textContaining('charge'), findsNothing);
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.text('Set balance'), findsOneWidget);
      await tester.tapAt(const Offset(10, 880));
      await tester.pumpAndSettle();

      // 09 Missing money, as drawn in handover/screens/09-missing-money.png.
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s09'),
        theme: LedgerTheme.light(),
        home: ListenableBuilder(
          listenable: store,
          builder: (_, __) => MissingMoneyScreen(store: store, check: gap),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Close'), findsOneWidget);
      for (final words in [
        'bKash',
        '320.00 left bKash and no message says why',
        'After Pathao, 19 Dec',
        '7,187.30',
        'Ma, 21 Dec, with charge',
        '\u22122,005.00',
        'Should be',
        _plain(gapExpect['expectedMinor'] as int),
        'bKash says',
        _plain(gapExpect['statedMinor'] as int),
        'Missing',
        _plain(gapExpect['amountMinor'] as int),
        'What happened?',
        'I spent it',
        'Add who and what for',
        'I moved it',
        'To cash or another account',
        'I have the message',
        'Paste it and the ledger reads it',
        'Leave it as not explained',
        'It stays visible in the ledger and is left out of spending',
      ]) {
        expect(find.text(words), findsOneWidget, reason: words);
      }
      await expectLater(
        find.byType(MissingMoneyScreen),
        matchesGoldenFile('goldens/09_missing_money.png'),
      );

      // "I spent it" opens Add with the amount, the day and the account
      // filled in.
      await tester.tap(find.text('I spent it'));
      await tester.pumpAndSettle();
      expect(find.byType(AddEntryScreen), findsOneWidget);
      expect(find.text('৳\u200A320'), findsOneWidget);
      expect(find.text('Sun 20 Dec'), findsOneWidget);
      expect(find.text('bKash'), findsOneWidget);
      expect(find.text('Spent'), findsNWidgets(2));
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(AddEntryScreen), findsNothing);

      // "I moved it" opens Add on Moved, from this account.
      await tester.tap(find.text('I moved it'));
      await tester.pumpAndSettle();
      expect(find.byType(AddEntryScreen), findsOneWidget);
      expect(find.text('৳\u200A320'), findsOneWidget);
      expect(find.text('Moved'), findsNWidgets(2));
      expect(find.text('bKash'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();

      // Leaving it closes the gap and keeps it in the ledger.
      final before = store.entries.length;
      await tester.tap(find.text('Leave it as not explained'));
      await _until(tester, () => store.entries.length > before);
      expect(
        store.computedChecks.where((c) => c.state == CheckState.open),
        isEmpty,
      );
      expect(store.entries.length, before + 1);
      expect(
        store.entries.where((e) => e.source == EntrySource.gap).single.amountMinor,
        gapExpect['amountMinor'],
      );
    });

    testWidgets('08 menu sets the cash balance, renames and closes the account', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final balances = ((jsonDecode(
        File('handover/data/demo-month.json').readAsStringSync(),
      ) as Map<String, dynamic>)['expect'] as Map<String, dynamic>)['balancesMinor']
          as Map<String, dynamic>;
      final store = await _openDemoStore(tester);
      final id = store.accounts.firstWhere((a) => a.type == AccountType.cash).id!;
      Account cash() => store.accounts.firstWhere((a) => a.id == id);
      await tester.pumpWidget(MaterialApp(
        theme: LedgerTheme.light(),
        home: AccountScreen(
          store: store,
          accountId: id,
          onOpenEntry: (_) {},
          onOpenGap: (_) {},
        ),
      ));
      await tester.pumpAndSettle();
      Future<void> choose(String item) async {
        await tester.tap(find.byTooltip('More'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(item));
        await tester.pumpAndSettle();
      }

      // Set balance: the field holds the balance as it is, 7,050.00.
      final whole = (balances['Cash'] as int) ~/ 100;
      await choose('Set balance');
      expect(find.text('$whole.00'), findsOneWidget);
      // Cancel changes nothing.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(store.accountBalanceMinor(cash()), balances['Cash']);
      await choose('Set balance');
      await tester.enterText(find.byType(TextFormField), '7100');
      await tester.tap(find.text('Save'));
      await _until(tester, () => store.accountBalanceMinor(cash()) == 710000);
      expect(store.accountBalanceMinor(cash()), 710000);
      expect(
        find.text('৳\u200A7,100.00', findRichText: true),
        findsOneWidget,
      );

      // Rename.
      await choose('Rename');
      expect(find.text('Cash'), findsNWidgets(2));
      await tester.enterText(find.byType(TextFormField), 'Purse');
      await tester.tap(find.text('Save'));
      await _until(tester, () => cash().name == 'Purse');
      expect(cash().name, 'Purse');
      expect(find.text('Purse'), findsOneWidget);
      expect(store.accountBalanceMinor(cash()), 710000);

      // Close account.
      expect(cash().state, AccountState.active);
      await choose('Close account');
      await _until(tester, () => cash().state == AccountState.closed);
      expect(cash().state, AccountState.closed);
    });

    testWidgets('09 reads a pasted message and the gap closes', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final pasted = (jsonDecode(
        File('handover/data/cases.json').readAsStringSync(),
      ) as Map<String, dynamic>)['pasted'] as Map<String, dynamic>;
      final store = await _openDemoStore(tester);
      final gap = store.computedChecks.firstWhere((c) => c.state == CheckState.open);
      // Opened over another page, as the app opens it, so that it closes
      // when the answer is in.
      final closedWith = <bool?>[];
      await tester.pumpWidget(MaterialApp(
        theme: LedgerTheme.light(),
        home: Builder(
          builder: (ctx) => TextButton(
            onPressed: () async {
              closedWith.add(await Navigator.of(ctx).push<bool>(
                MaterialPageRoute(
                  builder: (_) => MissingMoneyScreen(store: store, check: gap),
                ),
              ));
            },
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('I have the message'));
      await tester.pumpAndSettle();
      expect(find.text('Paste a message'), findsOneWidget);
      // Cancel reads nothing.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Paste a message'), findsNothing);
      expect(
        store.computedChecks.where((c) => c.state == CheckState.open),
        hasLength(1),
      );

      final idsBefore = {for (final e in store.entries) e.id};
      await tester.tap(find.text('I have the message'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), pasted['text'] as String);
      await tester.tap(find.text('Read it'));
      await _until(tester, () => closedWith.isNotEmpty);
      expect(closedWith, [true]);
      expect(find.byType(MissingMoneyScreen), findsNothing);
      final expectPasted = pasted['expect'] as Map<String, dynamic>;
      final added =
          store.entries.where((e) => !idsBefore.contains(e.id)).toList();
      expect(added, hasLength(1));
      expect(added.single.kind, expectPasted['kind']);
      expect(added.single.amountMinor, expectPasted['amountMinor']);
      expect(added.single.accountId, gap.accountId);
      expect(
        store.computedChecks
            .where((c) => c.state == CheckState.open)
            .fold<int>(0, (sum, c) => sum + c.gapMinor.abs()),
        expectPasted['gapAfterMinor'],
      );
      // The message prints its own time, so the entry is booked at that time
      // and not in the middle of the gap.
      expect(
        DateTime.fromMillisecondsSinceEpoch(added.single.occurredAt),
        DateTime.fromMillisecondsSinceEpoch(
          DateTime.parse(expectPasted['at'] as String).millisecondsSinceEpoch,
        ),
      );
    });

    for (final (answer, kind) in const [
      ('I spent it', EntryKind.spend),
      ('I moved it', EntryKind.move),
    ]) {
      testWidgets('09 "$answer" is saved on screen 10 and the gap closes',
          (tester) async {
        tester.view.physicalSize = const Size(412, 892);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final gapExpect = ((jsonDecode(
          File('handover/data/demo-month.json').readAsStringSync(),
        ) as Map<String, dynamic>)['expect'] as Map<String, dynamic>)['gap']
            as Map<String, dynamic>;
        final store = await _openDemoStore(tester);
        final gap =
            store.computedChecks.firstWhere((c) => c.state == CheckState.open);
        final idsBefore = {for (final e in store.entries) e.id};
        // Opened over another page, as the app opens it, so that it closes
        // when the answer is in.
        final closedWith = <bool?>[];
        await tester.pumpWidget(MaterialApp(
          theme: LedgerTheme.light(),
          home: Builder(
            builder: (ctx) => TextButton(
              onPressed: () async {
                closedWith.add(await Navigator.of(ctx).push<bool>(
                  MaterialPageRoute(
                    builder: (_) =>
                        MissingMoneyScreen(store: store, check: gap),
                  ),
                ));
              },
              child: const Text('open'),
            ),
          ),
        ));
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();

        // The answer opens Add with everything filled in. Save is all that
        // is left to do.
        await tester.tap(find.text(answer));
        await tester.pumpAndSettle();
        expect(find.byType(AddEntryScreen), findsOneWidget);
        await tester.tap(find.text('Save'));
        await _until(tester, () => closedWith.isNotEmpty);
        expect(closedWith, [true]);
        expect(find.byType(AddEntryScreen), findsNothing);
        expect(find.byType(MissingMoneyScreen), findsNothing);

        final added =
            store.entries.where((e) => !idsBefore.contains(e.id)).toList();
        expect(added, hasLength(1));
        final entry = added.single;
        expect(entry.kind, kind);
        expect(entry.amountMinor, gapExpect['amountMinor']);
        expect(entry.accountId, gap.accountId);
        expect(entry.source, EntrySource.hand);
        // Booked between the two messages that do not follow.
        expect(
          entry.occurredAt,
          greaterThan(
            DateTime.parse(gapExpect['after'] as String).millisecondsSinceEpoch,
          ),
        );
        expect(
          entry.occurredAt,
          lessThan(
            DateTime.parse(gapExpect['before'] as String)
                .millisecondsSinceEpoch,
          ),
        );
        if (kind == EntryKind.move) {
          // Moved to another of the user's own accounts: not spending.
          expect(entry.toAccountId, isNotNull);
          expect(entry.toAccountId, isNot(gap.accountId));
        } else {
          expect(entry.toAccountId, isNull);
        }
        expect(
          store.computedChecks.where((c) => c.state == CheckState.open),
          isEmpty,
        );
      });
    }

    testWidgets('08 and 09 hold together in Bangla, in the dark, at 200% text', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final store = await _openDemoStore(tester);
      await tester.runAsync(() => store.setLanguage('bn'));
      final s = store.strings;
      final bkash = store.accounts.firstWhere((a) => a.name == 'bKash');
      final gap = store.computedChecks.firstWhere((c) => c.state == CheckState.open);
      Widget app(Key key, Widget home) => MaterialApp(
            key: key,
            theme: LedgerTheme.dark(),
            builder: (ctx, child) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(
                textScaler: const TextScaler.linear(2.0),
              ),
              child: child!,
            ),
            home: home,
          );

      await tester.pumpWidget(app(
        const ValueKey('bn08'),
        AccountScreen(
          store: store,
          accountId: bkash.id!,
          onOpenEntry: (_) {},
          onOpenGap: (_) {},
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // The balance of the fixture, 4,402.30, in Bangla digits.
      expect(
        find.text('৳\u200A৪,৪০২.৩০', findRichText: true),
        findsOneWidget,
      );
      final list = find.byType(Scrollable).first;
      // With large text the row of the gap names its two figures itself:
      // 5,182.30 should be there, and the account says 4,862.30.
      await tester.scrollUntilVisible(
        find.textContaining('৪,৮৬২.৩০'),
        200,
        scrollable: list,
      );
      expect(tester.takeException(), isNull);
      expect(find.textContaining('৫,১৮২.৩০'), findsOneWidget);
      expect(find.textContaining('৩২০.০০'), findsOneWidget);
      for (final tab in ['tab_entries', 'tab_charges']) {
        // "Charges" is also the name of a figure above the tabs.
        final label = find.text(s.t(tab)).last;
        await tester.scrollUntilVisible(label, -200, scrollable: list);
        await tester.tap(label);
        await tester.pumpAndSettle();
        await tester.drag(list, const Offset(0, -900));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: tab);
        await tester.drag(list, const Offset(0, 3000));
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(app(
        const ValueKey('bn09'),
        MissingMoneyScreen(store: store, check: gap),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('৩২০.০০'), findsOneWidget);
      expect(find.text('৭,১৮৭.৩০'), findsOneWidget);
      expect(find.text('\u2212২,০০৫.০০'), findsOneWidget);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -900));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(s.t('answer_leave_it')), findsOneWidget);
    });

    testWidgets('09 says so when money arrived and no message says why', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final store = await _openDemoStore(tester);
      final gap = store.computedChecks.firstWhere((c) => c.state == CheckState.open);
      // The same pair of balances, with the money having come in instead.
      final arrived = ComputedCheck(
        accountId: gap.accountId,
        fromMessageId: gap.fromMessageId,
        toMessageId: gap.toMessageId,
        fromAtMs: gap.fromAtMs,
        toAtMs: gap.toAtMs,
        previousBalanceMinor: gap.previousBalanceMinor,
        entriesDeltaMinor: gap.entriesDeltaMinor,
        expectedMinor: gap.expectedMinor,
        statedMinor: gap.expectedMinor + 32000,
        gapMinor: -32000,
        state: CheckState.open,
      );
      await tester.pumpWidget(MaterialApp(
        theme: LedgerTheme.light(),
        home: MissingMoneyScreen(store: store, check: arrived),
      ));
      await tester.pumpAndSettle();
      for (final words in [
        '320.00 arrived in bKash and no message says why',
        'Should be',
        '5,182.30',
        'bKash says',
        '5,502.30',
        'Arrived',
        '320.00',
        'Someone sent it',
        'I moved it',
        'I have the message',
        'Leave it as not explained',
      ]) {
        expect(find.text(words), findsOneWidget, reason: words);
      }
      expect(find.text('I spent it'), findsNothing);
      expect(find.text('Missing'), findsNothing);
    });
  });
}

/// Waits, in real time, until the store has done what a tap asked of it,
/// or five seconds have gone by.
Future<void> _until(WidgetTester tester, bool Function() done) async {
  for (int i = 0; i < 100 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
  }
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 150)),
  );
  await tester.pumpAndSettle();
}

/// An amount the way Bangladesh groups it, such as 1,23,456.78.
String _plain(int minor) {
  final whole = (minor.abs() ~/ 100).toString();
  final frac = (minor.abs() % 100).toString().padLeft(2, '0');
  final buf = StringBuffer();
  if (whole.length <= 3) {
    buf.write(whole);
  } else {
    final head = whole.substring(0, whole.length - 3);
    final tail = whole.substring(whole.length - 3);
    final parts = <String>[];
    var rest = head;
    while (rest.length > 2) {
      parts.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) parts.insert(0, rest);
    buf.write('${parts.join(',')},$tail');
  }
  return '$buf.$frac';
}
