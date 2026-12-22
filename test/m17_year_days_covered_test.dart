import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:bengal_ledger/app/ledger_store.dart';
import 'package:bengal_ledger/app/theme.dart';
import 'package:bengal_ledger/data/models.dart';
import 'package:bengal_ledger/ledger/reports.dart';
import 'package:bengal_ledger/ledger/totals.dart';
import 'package:bengal_ledger/parsing/packs/packs.dart';
import 'package:bengal_ledger/screens/coming_up_screen.dart';
import 'package:bengal_ledger/screens/year_screen.dart';

Future<({LedgerStore store, Map<String, dynamic> demo})> _loadDemo() async {
  final raw = File('handover/data/demo-month.json').readAsStringSync();
  final demo = jsonDecode(raw) as Map<String, dynamic>;
  final store = LedgerStore();
  await store.init(demo: true, demoJsonOverride: raw);
  return (store: store, demo: demo);
}

/// Minor units as the screen writes them for Bangladesh: "1,03,200.00".
String _grouped(int minor) {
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

List<AccountInfo> _accs(LedgerStore store) => store.accounts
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

List<EntryRecord> _entries(LedgerStore store) => store.entries
    .where((e) => e.id != null)
    .map((e) => EntryRecord(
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
          source: e.source,
          purse: e.purse,
        ))
    .toList();

List<BalanceMessageRecord> _printed(LedgerStore store) => store.messages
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

  group('M17: The year, balance on any date, and days covered', () {
    test('expect.year, expect.balanceOn, and expect.daysCovered match demo-month.json exactly', () async {
      final loaded = await _loadDemo();
      final store = loaded.store;
      final exp = loaded.demo['expect'] as Map<String, dynamic>;
      final accounts = _accs(store);
      final entries = _entries(store);
      final printed = _printed(store);

      // 1. expect.year
      final expYear = exp['year'] as Map<String, dynamic>;
      final fy = ReportsEngine.fiscalYearRange(
        yearStartsMonth: store.primaryPack.yearStartsMonth,
        asOf: store.now,
      );
      expect(fy.label, expYear['label']);
      expect(fy.from, DateTime.parse(expYear['from'] as String));
      expect(fy.to, DateTime.parse(expYear['to'] as String));

      final yearCf = ReportsEngine.cashFlow(
        accounts: accounts,
        entries: entries,
        printedMessages: printed,
        entryIdsByMessage: store.entryIdsByMessage,
        checks: store.computedChecks,
        from: fy.from,
        to: DateTime.parse(expYear['asOf'] as String),
        currency: 'BDT',
      );
      expect(yearCf.openingMinor, expYear['openingMinor']);
      expect(yearCf.inMinor, expYear['inMinor']);
      expect(yearCf.inBySourceMinor, expYear['inBySourceMinor']);
      expect(yearCf.spentMinor, expYear['spentMinor']);
      expect(yearCf.chargesMinor, expYear['chargesMinor']);
      expect(yearCf.savedMinor, expYear['savedMinor']);
      expect(yearCf.lentMinor, expYear['lentMinor']);
      expect(yearCf.paidBackMinor, expYear['paidBackMinor']);
      expect(yearCf.notExplainedMinor, expYear['notExplainedMinor']);
      expect(yearCf.closingMinor, expYear['closingMinor']);
      expect(yearCf.closes, isTrue);

      // Verify rows sum to closingMinor
      final rowSum = yearCf.openingMinor +
          yearCf.inMinor +
          yearCf.paidBackMinor -
          yearCf.spentMinor -
          yearCf.savedMinor -
          yearCf.lentMinor +
          yearCf.notExplainedMinor;
      expect(rowSum, expYear['closingMinor']);

      // 2. expect.balanceOn
      final expBalOn = exp['balanceOn'] as Map<String, dynamic>;
      for (final entry in expBalOn.entries) {
        final date = DateTime.parse(entry.key);
        final expectedMap = entry.value as Map<String, dynamic>;
        final actual = ReportsEngine.balanceOnDate(
          accounts: accounts,
          entries: entries,
          printedMessages: printed,
          entryIdsByMessage: store.entryIdsByMessage,
          date: date,
          currency: 'BDT',
        );
        expect(actual.totalMinor, expectedMap['total'], reason: 'total on ${entry.key}');
        for (final k in expectedMap.keys) {
          if (k == 'total') continue;
          expect(actual.byAccount[k], expectedMap[k], reason: '$k on ${entry.key}');
        }
      }

      // 3. expect.daysCovered
      final expDc = exp['daysCovered'] as Map<String, dynamic>;
      final dc = ReportsEngine.daysCovered(
        entries: entries,
        now: store.now,
        currency: 'BDT',
        totalBalanceMinor: store.totalBalanceMinor,
      );
      expect(dc, isNotNull);
      expect(dc!.months, List<String>.from(expDc['months'] as List));
      expect(dc.spentMinor, expDc['spentMinor']);
      expect(dc.days, expDc['days']);
      expect(dc.perDayMinor, expDc['perDayMinor']);
      expect(dc.daysCovered, expDc['daysCovered']);

      await store.disposeStore();
    });

    test('Fiscal year start matches every one of the seven countries', () {
      final marketsJson = jsonDecode(
        File('handover/data/markets.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final asOf = DateTime(2026, 12, 22);

      for (final m in (marketsJson['markets'] as List).cast<Map<String, dynamic>>()) {
        final pack = PackRegistry.byId(m['id'] as String);
        final expectedStart = m['yearStartsMonth'] as int;
        expect(pack.yearStartsMonth, expectedStart);

        final fy = ReportsEngine.fiscalYearRange(
          yearStartsMonth: pack.yearStartsMonth,
          asOf: asOf,
        );
        expect(fy.from.month, expectedStart, reason: pack.country);
        expect(fy.from.day, 1);
        final expectedEndMonth = expectedStart == 1 ? 12 : expectedStart - 1;
        expect(fy.to.month, expectedEndMonth, reason: pack.country);
      }
    });

    test('Days covered is left out with 2 complete months and shown with 3 complete months', () {
      final now = DateTime(2026, 12, 22);
      EntryRecord spendIn(int month, int day, int minor) => EntryRecord(
            id: month * 100 + day,
            kind: EntryKind.spend,
            amountMinor: minor,
            currency: 'BDT',
            accountId: 1,
            occurredAtMs: DateTime(2026, month, day, 12, 0).millisecondsSinceEpoch,
            source: EntrySource.hand,
          );

      // Only 2 complete months (Oct + Nov) -> null
      final twoMonths = [
        spendIn(10, 5, 100000),
        spendIn(11, 5, 100000),
        spendIn(12, 5, 50000),
      ];
      expect(
        ReportsEngine.daysCovered(
          entries: twoMonths,
          now: now,
          currency: 'BDT',
          totalBalanceMinor: 500000,
        ),
        isNull,
      );

      // 3 complete months (Sep + Oct + Nov) -> non-null
      final threeMonths = [
        spendIn(9, 5, 100000),
        ...twoMonths,
      ];
      final res = ReportsEngine.daysCovered(
        entries: threeMonths,
        now: now,
        currency: 'BDT',
        totalBalanceMinor: 500000,
      );
      expect(res, isNotNull);
      expect(res!.months, ['Sep', 'Oct', 'Nov']);
      expect(res.daysCovered, greaterThan(0));
    });

    testWidgets('Screen 29 Year and Coming up days covered line render cleanly and match golden', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final loaded = (await tester.runAsync(_loadDemo))!;
      final store = loaded.store;

      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s29'),
        theme: LedgerTheme.light(),
        home: YearScreen(store: store),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Jul 2026 to Jun 2027'), findsOneWidget);

      // The words of handover/screens/29-year.png, with the figures the
      // fixture expects for the year.
      final year = (loaded.demo['expect'] as Map<String, dynamic>)['year']
          as Map<String, dynamic>;
      String plain(String key) => _grouped(year[key] as int);
      final sources = year['inBySourceMinor'] as Map<String, dynamic>;
      for (final words in [
        'Year',
        'Jul 2025 to Jun 2026',
        'Came in, 1 Jul to 22 Dec',
        'This year so far',
        'Balance on 1 Jul 2026',
        plain('openingMinor'),
        'Came in',
        plain('inMinor'),
        'Salary',
        _grouped(sources['Salary'] as int),
        'Studio North',
        _grouped(sources['Studio North'] as int),
        'Paid back to you',
        plain('paidBackMinor'),
        'Spent',
        '\u2212${plain('spentMinor')}',
        'of it, charges',
        plain('chargesMinor'),
        'Saved',
        '\u2212${plain('savedMinor')}',
        'Lent',
        '\u2212${plain('lentMinor')}',
        'Not explained',
        '\u2212${_grouped(-(year['notExplainedMinor'] as int))}',
        'Balance on 22 Dec 2026',
        plain('closingMinor'),
        'Spreadsheet',
        'PDF',
      ]) {
        expect(find.text(words), findsOneWidget, reason: words);
      }
      expect(
        find.text('৳\u200A${plain('inMinor')}', findRichText: true),
        findsOneWidget,
      );
      expect(plain('inMinor'), '4,12,000.00');
      expect(plain('closingMinor'), '83,761.80');

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/29_year.png'),
      );

      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(find.text('Balance on any date'), findsOneWidget);
      expect(
        find.text('These are your own figures for the year. The app does not work out tax.'),
        findsOneWidget,
      );

      // Verify Coming up shows days covered when passed
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s13_dc'),
        theme: LedgerTheme.light(),
        home: ComingUpScreen(store: store, daysCovered: 45),
      ));
      await tester.pumpAndSettle();
      expect(find.text('About 45 days of your usual spending'), findsOneWidget);

      await tester.runAsync(() => store.disposeStore());
    });
  });
}
