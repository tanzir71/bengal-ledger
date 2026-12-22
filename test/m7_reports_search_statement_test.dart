import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:bengal_ledger/app/ledger_store.dart';
import 'package:bengal_ledger/app/theme.dart';
import 'package:bengal_ledger/data/models.dart';
import 'package:bengal_ledger/files/statement_export.dart';
import 'package:bengal_ledger/ledger/reports.dart';
import 'package:bengal_ledger/ledger/search.dart';
import 'package:bengal_ledger/ledger/totals.dart';
import 'package:bengal_ledger/screens/reports_screen.dart';
import 'package:bengal_ledger/screens/search_screen.dart';
import 'package:bengal_ledger/screens/statement_screen.dart';

Future<({LedgerStore store, Map<String, dynamic> demo})> _loadDemo() async {
  final raw = File('handover/data/demo-month.json').readAsStringSync();
  final demo = jsonDecode(raw) as Map<String, dynamic>;
  final store = LedgerStore();
  await store.init(demo: true, demoJsonOverride: raw);
  return (store: store, demo: demo);
}

List<AccountInfo> _toAccountInfos(LedgerStore store) => store.accounts
    .where((a) => a.id != null)
    .map((a) => AccountInfo(
          id: a.id!,
          name: a.name,
          type: a.type,
          currency: a.currency,
          state: a.state,
          openingMinor: a.openingMinor,
          openingAtMs: a.openingAt,
          purse: a.purse,
          balanceStepMinor: a.balanceStepMinor,
        ))
    .toList();

List<EntryRecord> _toEntryRecords(LedgerStore store) => store.entries
    .where((e) => e.id != null)
    .map((e) => EntryRecord(
          id: e.id!,
          kind: e.kind,
          amountMinor: e.amountMinor,
          feeMinor: e.feeMinor,
          currency: e.currency,
          accountId: e.accountId,
          toAccountId: e.toAccountId,
          personId: e.personId,
          party: e.party,
          category: e.category,
          occurredAtMs: e.occurredAt,
          reference: e.reference,
          source: e.source,
          purse: e.purse,
        ))
    .toList();

List<BalanceMessageRecord> _toPrinted(LedgerStore store) => store.messages
    .where((m) =>
        m.id != null && m.accountId != null && m.statedBalanceMinor != null)
    .map((m) => BalanceMessageRecord(
          id: m.id!,
          accountId: m.accountId!,
          receivedAtMs: m.receivedAt,
          statedBalanceMinor: m.statedBalanceMinor!,
          state: m.state,
        ))
    .toList();

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('M7: Reports, search, statement', () {
    test('Cash flow, bridge, groups, sameDaysLastMonth, trend match demo expect', () async {
      final loaded = await _loadDemo();
      final store = loaded.store;
      final expectMap = loaded.demo['expect'] as Map<String, dynamic>;

      final accounts = _toAccountInfos(store);
      final entries = _toEntryRecords(store);
      final printed = _toPrinted(store);
      final now = store.now; // 2026-12-22

      final decFrom = DateTime(2026, 12, 1);
      final decTo = DateTime(2026, 12, 22);
      final prevRange = ReportsEngine.sameDaysLastMonthRange(decTo);
      expect(prevRange.from, DateTime(2026, 11, 1));
      expect(prevRange.to, DateTime(2026, 11, 22));

      final decCf = ReportsEngine.cashFlow(
        accounts: accounts,
        entries: entries,
        printedMessages: printed,
        entryIdsByMessage: store.entryIdsByMessage,
        checks: store.computedChecks,
        from: decFrom,
        to: decTo,
        currency: 'BDT',
      );
      final prevCf = ReportsEngine.cashFlow(
        accounts: accounts,
        entries: entries,
        printedMessages: printed,
        entryIdsByMessage: store.entryIdsByMessage,
        checks: store.computedChecks,
        from: prevRange.from,
        to: prevRange.to,
        currency: 'BDT',
      );

      // Both columns close
      expect(decCf.closes, isTrue);
      expect(prevCf.closes, isTrue);
      expect(decCf.openingMinor, expectMap['openingMinor']);
      expect(decCf.closingMinor, expectMap['closingMinor']);
      expect(decCf.inMinor, expectMap['inMinor']);
      expect(decCf.spentMinor, expectMap['spentMinor']);
      expect(decCf.savedMinor, expectMap['savedMinor']);
      expect(decCf.lentMinor, expectMap['lentMinor']);
      expect(decCf.paidBackMinor, expectMap['paidBackMinor']);
      expect(decCf.notExplainedMinor, -32000);

      // Bridge ends on closing balance
      final otherMinor = decCf.paidBackMinor +
          decCf.borrowedIntoAccountMinor -
          decCf.lentMinor -
          decCf.repaidMinor +
          decCf.notExplainedMinor;
      final bridgeEnd = decCf.openingMinor +
          decCf.inMinor -
          decCf.spentMinor -
          decCf.savedMinor +
          otherMinor;
      expect(bridgeEnd, decCf.closingMinor);

      // sameDaysLastMonth exact match
      final expSame = expectMap['sameDaysLastMonth'] as Map<String, dynamic>;
      expect(prevCf.openingMinor, expSame['openingMinor']);
      expect(prevCf.inMinor, expSame['inMinor']);
      expect(prevCf.spentMinor, expSame['spentMinor']);
      expect(prevCf.savedMinor, expSame['savedMinor']);
      expect(prevCf.paidBackMinor, expSame['paidBackMinor']);
      expect(prevCf.lentMinor, expSame['lentMinor']);
      expect(prevCf.closingMinor, expSame['closingMinor']);
      expect(prevCf.categoriesMinor, expSame['categoriesMinor']);

      // Spending groups add up to Spent and match expect
      final spending = ReportsEngine.spending(
        current: decCf,
        previousSameDays: prevCf,
        entries: entries,
        currency: 'BDT',
      );
      final groupSum = spending.groupsMinor.values.fold<int>(0, (a, b) => a + b);
      expect(groupSum, spending.spentMinor);
      expect(spending.groupsMinor, expectMap['groupsMinor']);
      expect(spending.groupChangeMinor, expectMap['groupChangeMinor']);

      // Trend months & average match expect
      final trend = ReportsEngine.trend(
        accounts: accounts,
        entries: entries,
        printedMessages: printed,
        entryIdsByMessage: store.entryIdsByMessage,
        checks: store.computedChecks,
        now: now,
        currency: 'BDT',
      );
      final expMonths = expectMap['months'] as List<dynamic>;
      expect(trend.months.length, expMonths.length);
      for (int i = 0; i < expMonths.length; i++) {
        final em = expMonths[i] as Map<String, dynamic>;
        final actual = trend.months[i];
        expect(actual.shortLabel, em['month']);
        expect(actual.inMinor, em['inMinor']);
        expect(actual.spentMinor, em['spentMinor']);
        expect(actual.leftPercent, em['leftPercent']);
        expect(actual.closingMinor, em['closingMinor']);
      }
      expect(trend.averageLeftMinor, expectMap['averageLeftMinor']);
      expect(trend.averageLeftPercent, expectMap['averageLeftPercent']);

      await store.disposeStore();
    });

    test('Empty month and 31st vs 30-day month edge cases', () async {
      final loaded = await _loadDemo();
      final store = loaded.store;

      final emptyCf = ReportsEngine.cashFlow(
        accounts: _toAccountInfos(store),
        entries: _toEntryRecords(store),
        printedMessages: _toPrinted(store),
        entryIdsByMessage: store.entryIdsByMessage,
        checks: store.computedChecks,
        from: DateTime(2026, 1, 1),
        to: DateTime(2026, 1, 31),
        currency: 'BDT',
      );
      expect(emptyCf.inMinor, 0);
      expect(emptyCf.spentMinor, 0);
      expect(emptyCf.shareLeftPercent, isNull);
      expect(emptyCf.closes, isTrue);

      // 31st compared with a 30-day month (Oct 31 -> Sep 30, Mar 31 -> Feb 28)
      final octVsSep = ReportsEngine.sameDaysLastMonthRange(DateTime(2026, 10, 31));
      expect(octVsSep.from, DateTime(2026, 9, 1));
      expect(octVsSep.to, DateTime(2026, 9, 30));

      final marVsFeb = ReportsEngine.sameDaysLastMonthRange(DateTime(2026, 3, 31));
      expect(marVsFeb.from, DateTime(2026, 2, 1));
      expect(marVsFeb.to, DateTime(2026, 2, 28));

      await store.disposeStore();
    });

    test('Search phrases and searchPathaoOver300 match demo expect', () async {
      final loaded = await _loadDemo();
      final store = loaded.store;
      final expectMap = loaded.demo['expect'] as Map<String, dynamic>;
      final expSearch = expectMap['searchPathaoOver300'] as Map<String, dynamic>;

      final accountsById = {
        for (final a in _toAccountInfos(store)) a.id: a,
      };
      final entries = _toEntryRecords(store);

      final pathao = SearchEngine.execute(
        query: 'pathao over 300',
        entries: entries,
        accountsById: accountsById,
      );
      expect(pathao.count, expSearch['count']);
      expect(pathao.totalMinor, expSearch['totalMinor']);
      expect(pathao.averageMinor, expSearch['averageMinor']);
      expect(pathao.filter.toChips(), containsAll(['pathao', 'over 300']));

      final nov = SearchEngine.execute(
        query: 'in november',
        entries: entries,
        accountsById: accountsById,
      );
      expect(nov.count, greaterThan(0));
      expect(
        nov.matches.every(
          (e) => DateTime.fromMillisecondsSinceEpoch(e.occurredAtMs).month == 11,
        ),
        isTrue,
      );

      final cash = SearchEngine.execute(
        query: 'cash',
        entries: entries,
        accountsById: accountsById,
      );
      expect(cash.count, greaterThan(0));
      expect(
        cash.matches.every((e) => accountsById[e.accountId]?.type == 'cash'),
        isTrue,
      );

      final moved = SearchEngine.execute(
        query: 'moved',
        entries: entries,
        accountsById: accountsById,
      );
      expect(moved.count, greaterThan(0));
      expect(moved.matches.every((e) => e.kind == 'move'), isTrue);

      final under50 = SearchEngine.execute(
        query: 'under 50',
        entries: entries,
        accountsById: accountsById,
      );
      expect(under50.matches.every((e) => e.amountMinor < 5000), isTrue);

      await store.disposeStore();
    });

    test('Statement closes to closingMinor, CSV escapes =1+1, PDF text keeps Bangla', () async {
      final loaded = await _loadDemo();
      final store = loaded.store;
      final expectMap = loaded.demo['expect'] as Map<String, dynamic>;

      final decCf = ReportsEngine.cashFlow(
        accounts: _toAccountInfos(store),
        entries: _toEntryRecords(store),
        printedMessages: _toPrinted(store),
        entryIdsByMessage: store.entryIdsByMessage,
        checks: store.computedChecks,
        from: DateTime(2026, 12, 1),
        to: DateTime(2026, 12, 22),
        currency: 'BDT',
      );
      final accById = {
        for (final a in store.accounts)
          if (a.id != null) a.id!: a,
      };
      final doc = StatementExporter.buildDocument(
        report: decCf,
        entries: store.entries,
        accountsById: accById,
        pack: store.primaryPack,
        periodLabel: 'December 2026',
      );
      expect(doc.reconciledClosingMinor, expectMap['closingMinor']);
      expect(doc.closingMinor, expectMap['closingMinor']);

      // Synthetic entries testing CSV formula injection and Bangla text in PDF lines
      final nowMs = DateTime(2026, 12, 15, 10, 0).millisecondsSinceEpoch;
      final extraEntries = [
        ...store.entries,
        LedgerEntry(
          id: 999901,
          kind: EntryKind.spend,
          amountMinor: 10000,
          currency: 'BDT',
          accountId: store.accounts.first.id,
          party: '=1+1',
          category: 'Other',
          occurredAt: nowMs,
          source: EntrySource.hand,
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
        LedgerEntry(
          id: 999902,
          kind: EntryKind.spend,
          amountMinor: 25000,
          currency: 'BDT',
          accountId: store.accounts.first.id,
          party: 'নাদিয়া',
          category: 'Family',
          occurredAt: nowMs + 1000,
          source: EntrySource.hand,
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
      ];

      final docWithSpecial = StatementExporter.buildDocument(
        report: decCf,
        entries: extraEntries,
        accountsById: accById,
        pack: store.primaryPack,
        periodLabel: 'December 2026',
      );

      final csv = StatementExporter.toCsv(docWithSpecial, pack: store.primaryPack);
      expect(csv.startsWith('\uFEFF'), isTrue);
      expect(csv, contains("'=1+1"));
      expect(csv, isNot(contains(',=1+1,')));

      final pdfLines = StatementExporter.buildPdfLines(
        docWithSpecial,
        pack: store.primaryPack,
      );
      expect(pdfLines.any((l) => l.contains('নাদিয়া')), isTrue);

      await store.disposeStore();
    });

    testWidgets('Screens 14, 20, 21, 15, 16, 23 render and match goldens', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final loaded = await tester.runAsync(_loadDemo);
      final store = loaded!.store;

      // 14 Cash flow (light)
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s14'),
        theme: LedgerTheme.light(),
        home: Scaffold(body: ReportsScreen(store: store, initialTab: 0)),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Cash flow'), findsOneWidget);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/14_cash_flow.png'),
      );

      // 20 Spending
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s20'),
        theme: LedgerTheme.light(),
        home: Scaffold(body: ReportsScreen(store: store, initialTab: 1)),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Fixed'), findsOneWidget);
      expect(find.text('Everyday'), findsOneWidget);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/20_spending.png'),
      );

      // 21 Trend
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s21'),
        theme: LedgerTheme.light(),
        home: Scaffold(body: ReportsScreen(store: store, initialTab: 2)),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Average left over'), findsOneWidget);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/21_trend.png'),
      );

      // 15 Search
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s15'),
        theme: LedgerTheme.light(),
        home: SearchScreen(store: store, initialQuery: 'pathao over 300'),
      ));
      await tester.pumpAndSettle();
      expect(find.text('pathao ×'), findsOneWidget);
      expect(find.text('over 300 ×'), findsOneWidget);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/15_search.png'),
      );

      // 16 Statement
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s16'),
        theme: LedgerTheme.light(),
        home: StatementScreen(store: store),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Bengal Ledger statement'), findsOneWidget);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/16_statement.png'),
      );

      // 23 Cash flow dark
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s23'),
        theme: LedgerTheme.dark(),
        home: Scaffold(body: ReportsScreen(store: store, initialTab: 0)),
      ));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/23_cash_flow_dark.png'),
      );

      await tester.runAsync(() => store.disposeStore());
    });
  });
}
