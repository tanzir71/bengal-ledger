import 'dart:convert';
import 'dart:io';
import 'package:csv/csv.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:bengal_ledger/app/format.dart';
import 'package:bengal_ledger/app/ledger_store.dart';
import 'package:bengal_ledger/app/strings.dart';
import 'package:bengal_ledger/app/theme.dart';
import 'package:bengal_ledger/app/tokens.dart';
import 'package:bengal_ledger/data/models.dart';
import 'package:bengal_ledger/files/statement_export.dart';
import 'package:bengal_ledger/ledger/reports.dart';
import 'package:bengal_ledger/ledger/search.dart';
import 'package:bengal_ledger/ledger/totals.dart';
import 'package:bengal_ledger/screens/reports_screen.dart';
import 'package:bengal_ledger/screens/search_screen.dart';
import 'package:bengal_ledger/screens/statement_screen.dart';
import 'package:bengal_ledger/widgets/ledger_chart.dart';
import 'package:bengal_ledger/widgets/parts.dart';

/// An amount as Bangladesh writes it: 1,03,200.00.
String _plain(int minor) {
  final whole = (minor.abs() ~/ 100).toString();
  final frac = (minor.abs() % 100).toString().padLeft(2, '0');
  return '${_grouped(whole)}.$frac';
}

/// An amount in whole taka, halves up: 33,879.
String _whole(int minor) => _grouped(((minor.abs() + 50) ~/ 100).toString());

String _grouped(String whole) {
  if (whole.length <= 3) return whole;
  final tail = whole.substring(whole.length - 3);
  var rest = whole.substring(0, whole.length - 3);
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '${parts.join(',')},$tail';
}

/// A change, with a plus or a true minus: +350.00, −2,500.00.
String _change(int minor) => minor == 0
    ? _plain(0)
    : '${minor > 0 ? '+' : '\u2212'}${_plain(minor)}';

/// The part of the page that says [words] to a screen reader, in one
/// sentence.
Finder _says(RegExp words) => find.byWidgetPredicate(
      (w) => w is Semantics && words.hasMatch(w.properties.label ?? ''),
    );

/// The words of the table row that starts with [label], left to right.
List<String> _rowOf(WidgetTester tester, String label) {
  final row = find
      .ancestor(of: find.text(label).last, matching: find.byType(Row))
      .first;
  return tester
      .widgetList<Text>(find.descendant(of: row, matching: find.byType(Text)))
      .map((t) => t.data ?? t.textSpan!.toPlainText())
      .toList();
}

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

    test('Search reads the same phrases in Bangla, and searchPathaoOver300 still matches demo expect', () async {
      final loaded = await _loadDemo();
      final store = loaded.store;
      final expectMap = loaded.demo['expect'] as Map<String, dynamic>;
      final expSearch = expectMap['searchPathaoOver300'] as Map<String, dynamic>;
      final accountsById = {
        for (final a in _toAccountInfos(store)) a.id: a,
      };
      final entries = _toEntryRecords(store);
      SearchResult run(String query) => SearchEngine.execute(
            query: query,
            entries: entries,
            accountsById: accountsById,
          );
      List<int> ids(SearchResult r) => [for (final e in r.matches) e.id];

      // "pathao over 300", as the chip writes it in Bangla and as people do.
      for (final query in [
        'pathao ৩০০-এর বেশি',
        'pathao ৩০০ এর বেশি',
        'pathao ৩০০ টাকার বেশি',
        'pathao 300-এর বেশি',
      ]) {
        final r = run(query);
        expect(r.filter.terms, ['pathao'], reason: query);
        expect(r.filter.overMinor, 30000, reason: query);
        expect(r.count, expSearch['count'], reason: query);
        expect(r.totalMinor, expSearch['totalMinor'], reason: query);
        expect(r.averageMinor, expSearch['averageMinor'], reason: query);
      }

      // "under 50".
      final under = run('৫০-এর কম');
      expect(under.filter.underMinor, 5000);
      expect(under.filter.terms, isEmpty);
      expect(ids(under), ids(run('under 50')));

      // "in november", in the two ways the app itself writes it.
      final november = run('in november');
      expect(november.count, greaterThan(0));
      for (final query in ['নভেম্বর মাসে', 'নভেম্বরে']) {
        final r = run(query);
        expect(r.filter.month, 11, reason: query);
        expect(r.filter.terms, isEmpty, reason: query);
        expect(ids(r), ids(november), reason: query);
      }
      for (var month = 1; month <= 12; month++) {
        final name = LedgerFormat.monthFull(month, bangla: true);
        expect(SearchEngine.parseQuery('$name মাসে').month, month, reason: name);
        final inMonth = LedgerFormat.monthIn(month, bangla: true);
        expect(SearchEngine.parseQuery(inMonth).month, month, reason: inMonth);
      }
      // The name of a month alone is a word to look for, as in English.
      expect(SearchEngine.parseQuery('november').month, isNull);
      expect(SearchEngine.parseQuery('নভেম্বর').month, isNull);
      expect(SearchEngine.parseQuery('নভেম্বর').terms, ['নভেম্বর']);

      // "cash" and "moved", by the app's own Bangla words for them.
      const bangla = AppStrings('bn');
      final cash = run('cash');
      expect(cash.count, greaterThan(0));
      expect(ids(run(bangla.t('cash_name'))), ids(cash));
      expect(ids(run('নগদ')), ids(cash));
      final moved = run('moved');
      expect(moved.count, greaterThan(0));
      expect(ids(run(bangla.t('kind_move'))), ids(moved));
      expect(ids(run(bangla.t('kind_spend'))), ids(run('spent')));
      expect(ids(run(bangla.t('kind_income'))), ids(run('got')));

      // What was understood is written back as a search that reads the
      // same, in either language.
      const all = SearchFilter(
        terms: ['pathao'],
        overMinor: 30000,
        underMinor: 90000,
        month: 11,
        kind: 'move',
        cashOnly: true,
      );
      for (final bn in [false, true]) {
        final again = SearchEngine.parseQuery(all.toQuery(bangla: bn));
        expect(again.terms, all.terms, reason: 'bangla $bn');
        expect(again.overMinor, all.overMinor, reason: 'bangla $bn');
        expect(again.underMinor, all.underMinor, reason: 'bangla $bn');
        expect(again.month, all.month, reason: 'bangla $bn');
        expect(again.kind, all.kind, reason: 'bangla $bn');
        expect(again.cashOnly, all.cashOnly, reason: 'bangla $bn');
      }
      for (final kind in ['spend', 'income']) {
        expect(
          SearchEngine.parseQuery(SearchFilter(kind: kind).toQuery(bangla: true))
              .kind,
          kind,
        );
      }
      // Written back in Bangla there is no English word in it.
      expect(
        const SearchFilter(
          overMinor: 30000,
          underMinor: 90000,
          month: 11,
          kind: 'move',
          cashOnly: true,
        ).toQuery(bangla: true),
        isNot(matches(RegExp('[A-Za-z]'))),
      );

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

    test('Page one of the statement is the same in the preview, the PDF and the spreadsheet', () async {
      final loaded = await _loadDemo();
      final store = loaded.store;
      final exp = loaded.demo['expect'] as Map<String, dynamic>;
      const strings = AppStrings('en');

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
      final doc = StatementExporter.buildDocument(
        report: decCf,
        entries: store.entries,
        accountsById: {
          for (final a in store.accounts)
            if (a.id != null) a.id!: a,
        },
        pack: store.primaryPack,
        periodLabel: '1 to 22 December 2026',
        strings: strings,
        partyLabel: store.partyLabel,
        accountLabel: store.accountLabel,
      );

      // Page one, with the figures the fixture expects for December.
      final gap = (exp['gap'] as Map<String, dynamic>)['amountMinor'] as int;
      final want = <(String, int)>[
        ('Opening balance', exp['openingMinor'] as int),
        ('Money in', exp['inMinor'] as int),
        ('Paid back to you', exp['paidBackMinor'] as int),
        ('Spent, after cashback', -(exp['spentMinor'] as int)),
        ('Saved', -(exp['savedMinor'] as int)),
        ('Lent', -(exp['lentMinor'] as int)),
        ('Not explained', -gap),
        ('Closing balance', exp['closingMinor'] as int),
      ];
      String shown(int minor) =>
          '${minor < 0 ? '\u2212' : ''}${_plain(minor)}';

      final page = StatementExporter.pageOne(
        doc,
        pack: store.primaryPack,
        strings: strings,
      );
      expect(page.title, 'Bengal Ledger statement');
      expect(page.period, '1 to 22 December 2026');
      expect(page.scope, 'All accounts');
      expect(
        [for (final r in page.rows) (r.label, r.value)],
        [for (final w in want) (w.$1, shown(w.$2))],
      );
      expect(page.rows.where((r) => r.strong).single.label, 'Closing balance');
      expect(page.follow, 'The ${exp['entriesInDecember']} entries follow');

      // The balances reconcile: every line between the two adds up.
      final sum = want
          .sublist(0, want.length - 1)
          .fold<int>(0, (total, w) => total + w.$2);
      expect(sum, exp['closingMinor']);

      // The PDF opens with those very lines, and then the entries.
      final pdf = StatementExporter.buildPdfLines(
        doc,
        pack: store.primaryPack,
        strings: strings,
      );
      expect(pdf.sublist(0, page.rows.length + 4), [
        page.title,
        '${page.period}\t${page.scope}',
        for (final r in page.rows) '${r.label}\t${r.value}',
        page.follow,
        '',
      ]);
      expect(pdf.length, page.rows.length + 4 + doc.lines.length);
      expect(doc.lines.length, exp['entriesInDecember']);
      expect(StatementExporter.strongPdfLines(page), [page.rows.length + 1]);
      expect(pdf[page.rows.length + 1], startsWith('Closing balance\t'));

      // So does the spreadsheet, with amounts a spreadsheet can add.
      final csv = StatementExporter.toCsv(
        doc,
        pack: store.primaryPack,
        strings: strings,
      );
      final rows = const CsvToListConverter(shouldParseNumbers: false)
          .convert(csv.substring(1));
      expect(rows[0], ['Bengal Ledger statement']);
      expect(rows[1], ['1 to 22 December 2026', 'All accounts', 'BDT']);
      expect(
        rows.sublist(2, 2 + want.length),
        [for (final w in want) [w.$1, MoneyMinor.formatPlain(w.$2)]],
      );
      expect(rows[2 + want.length], [page.follow]);
      final head = rows.indexWhere((r) => r.isNotEmpty && r.first == 'Date');
      expect(rows[head], [
        'Date', 'Who', 'For', 'Account', 'Kind', 'Amount', 'Charge',
        'Reference',
      ]);
      expect(rows.length - head - 1, exp['entriesInDecember']);

      await store.disposeStore();
    });

    testWidgets('Statement: the file that is saved or shared opens as the preview shows', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final loaded = (await tester.runAsync(_loadDemo))!;
      final store = loaded.store;
      final exp = loaded.demo['expect'] as Map<String, dynamic>;

      // Android's PDF writer, stood in for: it keeps what it was asked to
      // draw and hands back bytes.
      const channel = MethodChannel('bengalledger/pdf');
      Map<dynamic, dynamic>? asked;
      final drawn = Uint8List.fromList(utf8.encode('%PDF-test'));
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (call) async {
          expect(call.method, 'renderPdfBytes');
          asked = call.arguments as Map<dynamic, dynamic>;
          return drawn;
        },
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null));

      final saved = <(String, Uint8List, String)>[];
      final shared = <(String, Uint8List, String)>[];
      await tester.pumpWidget(MaterialApp(
        theme: LedgerTheme.light(),
        home: StatementScreen(
          store: store,
          saveFile: (name, bytes, mime) async {
            saved.add((name, bytes, mime));
            return true;
          },
          shareFile: (name, bytes, mime) async {
            shared.add((name, bytes, mime));
            return true;
          },
        ),
      ));
      await tester.pumpAndSettle();

      Future<void> press(String label) async {
        await tester.tap(find.text(label));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
      }

      // What the preview shows, read off the screen.
      final closing = _plain(exp['closingMinor'] as int);
      expect(find.text('1 to 22 December 2026'), findsOneWidget);
      expect(find.text(closing), findsOneWidget);

      // Share as a PDF: the lines sent to be drawn open with the preview.
      await press('Share');
      expect(shared, hasLength(1));
      expect(
        shared.single.$1,
        'bengal-ledger-statement-2026-12-01-to-2026-12-22.pdf',
      );
      expect(shared.single.$3, 'application/pdf');
      expect(shared.single.$2, drawn);
      final lines = (asked!['lines'] as List).cast<String>();
      expect(lines[0], 'Bengal Ledger statement');
      expect(lines[1], '1 to 22 December 2026\tAll accounts');
      for (final line in lines.sublist(1, lines.indexOf(''))) {
        for (final part in line.split('\t')) {
          expect(find.text(part), findsOneWidget, reason: part);
        }
      }
      expect(lines, contains('Closing balance\t$closing'));
      expect(asked!['pageLabel'], 'Page {page}');
      expect(
        lines[(asked!['strong'] as List).single as int],
        'Closing balance\t$closing',
      );

      // Save as a spreadsheet: numbers hidden, no message text.
      await press('Spreadsheet');
      await press('Save to phone');
      expect(saved, hasLength(1));
      expect(
        saved.single.$1,
        'bengal-ledger-statement-2026-12-01-to-2026-12-22.csv',
      );
      expect(saved.single.$3, 'text/csv');
      expect(saved.single.$2.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
      expect(find.text('Statement saved'), findsOneWidget);
      var text = utf8.decode(saved.single.$2);
      expect(text, contains('1 to 22 December 2026,All accounts,BDT'));
      expect(
        text,
        contains('Closing balance,'
            '${MoneyMinor.formatPlain(exp['closingMinor'] as int)}'),
      );
      expect(text, contains('****99'));
      expect(text, isNot(contains('01712')));
      expect(text, isNot(contains('Message')));

      // With the numbers shown and the original messages in.
      await press('Hide account and phone numbers');
      await press('Include the original messages');
      await press('Save to phone');
      expect(saved, hasLength(2));
      text = utf8.decode(saved.last.$2);
      expect(text, contains('01712****99'));
      final rows = const CsvToListConverter(shouldParseNumbers: false)
          .convert(text.substring(1));
      final head = rows.indexWhere((r) => r.isNotEmpty && r.first == 'Date');
      expect(rows[head].last, 'Message');
      final cashOut = store.entries
          .firstWhere((e) => e.reference == 'DL46KQ71ZT');
      final body = store.messagesForEntry(cashOut.id!).first.body;
      expect(
        rows.where((r) => r.length > 8 && r[7] == 'DL46KQ71ZT').single.last,
        contains(body),
      );

      // Three months back: the dates on the preview follow the chip.
      await press('Last 3 months');
      expect(find.text('1 October to 22 December 2026'), findsOneWidget);
      await press('July to June');
      expect(find.text('1 July to 22 December 2026'), findsOneWidget);
      expect(
        find.text(_plain(
            (exp['year'] as Map<String, dynamic>)['openingMinor'] as int)),
        findsOneWidget,
      );

      await tester.runAsync(() => store.disposeStore());
    });

    testWidgets('Screens 14, 20, 21, 15, 16, 23 render and match goldens', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final loaded = await tester.runAsync(_loadDemo);
      final store = loaded!.store;
      final exp = loaded.demo['expect'] as Map<String, dynamic>;
      final same = exp['sameDaysLastMonth'] as Map<String, dynamic>;
      final months = (exp['months'] as List).cast<Map<String, dynamic>>();
      final cats = (exp['categoriesMinor'] as Map).cast<String, int>();
      final lastCats = (same['categoriesMinor'] as Map).cast<String, int>();
      final groups = (exp['groupsMinor'] as Map).cast<String, int>();
      final groupChange = (exp['groupChangeMinor'] as Map).cast<String, int>();
      const light = LedgerTokens.lightPalette;

      final calls = <String>[];
      Widget reports(int tab) => Scaffold(
            body: ReportsScreen(
              store: store,
              initialTab: tab,
              onOpenStatement: () => calls.add('statement'),
              onOpenYear: () => calls.add('year'),
              onFilterLedger: ({String? kind, String? category, String? monthKey}) =>
                  calls.add('ledger $kind $category $monthKey'),
            ),
          );

      // 14 Cash flow (light), as drawn in handover/screens/14-cash-flow.png.
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s14'),
        theme: LedgerTheme.light(),
        home: reports(0),
      ));
      await tester.pumpAndSettle();
      for (final words in [
        'December 2026',
        'Cash flow',
        'Spending',
        'Trend',
        'Closing balance, 22 December',
        // The bridge: its round values, and a name under every bar.
        '1,00,000',
        '50,000',
        '0',
        '1 Dec',
        'In',
        'Back',
        'Other',
        '22 Dec',
        // The statement.
        'Statement',
        '1 to 22 Dec',
        '1 to 22 Nov',
      ]) {
        expect(find.text(words), findsOneWidget, reason: words);
      }
      // Once under its bar and once in the statement.
      expect(find.text('Spent'), findsNWidgets(2));
      expect(find.text('Saved'), findsNWidgets(2));
      expect(
        find.text('৳\u200A${_plain(exp['closingMinor'] as int)}',
            findRichText: true),
        findsOneWidget,
      );
      expect(
        find.text(
          '${months.last['leftPercent']}% of the money that came in was not spent',
          findRichText: true,
        ),
        findsOneWidget,
      );
      // The chart says in one sentence what it shows.
      expect(
        _says(RegExp(
          '${RegExp.escape(_plain(exp['openingMinor'] as int))}.*'
          '${RegExp.escape(_plain(exp['closingMinor'] as int))}',
        )),
        findsOneWidget,
      );
      // Salary and Studio North are the two sources on the drawing. Together
      // they are the money that came in.
      expect(6200000 + 1250000, exp['inMinor']);
      expect(_rowOf(tester, 'Opening balance'), [
        'Opening balance',
        _plain(exp['openingMinor'] as int),
        _plain(same['openingMinor'] as int),
      ]);
      expect(_rowOf(tester, 'Money in'), [
        'Money in',
        '+${_plain(exp['inMinor'] as int)}',
        _plain(same['inMinor'] as int),
      ]);
      expect(_rowOf(tester, 'Salary'), ['Salary', '62,000.00', '62,000.00']);
      expect(
        _rowOf(tester, 'Studio North'),
        ['Studio North', '12,500.00', '0.00'],
      );
      expect(_rowOf(tester, 'Paid back to you'), [
        'Paid back to you',
        '+${_plain(exp['paidBackMinor'] as int)}',
        _plain(same['paidBackMinor'] as int),
      ]);
      expect(_rowOf(tester, 'Spent'), [
        'Spent',
        '\u2212${_plain(exp['spentMinor'] as int)}',
        '\u2212${_plain(same['spentMinor'] as int)}',
      ]);
      expect(_rowOf(tester, 'Saved'), [
        'Saved',
        '\u2212${_plain(exp['savedMinor'] as int)}',
        '\u2212${_plain(same['savedMinor'] as int)}',
      ]);
      expect(_rowOf(tester, 'Lent'), [
        'Lent',
        '\u2212${_plain(exp['lentMinor'] as int)}',
        _plain(same['lentMinor'] as int),
      ]);
      expect(_rowOf(tester, 'Not explained'), [
        'Not explained',
        '\u2212${_plain((exp['gap'] as Map)['amountMinor'] as int)}',
        '0.00',
      ]);
      expect(_rowOf(tester, 'Closing balance'), [
        'Closing balance',
        _plain(exp['closingMinor'] as int),
        _plain(same['closingMinor'] as int),
      ]);
      // Rows that are zero in both columns are left out.
      expect(find.text('Borrowed'), findsNothing);
      expect(find.text('Repaid'), findsNothing);
      // Money in is green and has a plus. What is not explained is red.
      expect(
        tester.widget<Text>(find.text('+${_plain(exp['inMinor'] as int)}')).style!.color,
        light.inColor,
      );
      expect(
        tester.widget<Text>(find.text('\u2212320.00')).style!.color,
        light.alert,
      );
      // The statement runs top to bottom as drawn.
      final order14 = [
        'Opening balance',
        'Money in',
        'Salary',
        'Studio North',
        'Paid back to you',
        'Lent',
        'Not explained',
        'Closing balance',
      ].map((w) => tester.getTopLeft(find.text(w)).dy).toList();
      expect(order14, [...order14]..sort());
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/14_cash_flow.png'),
      );

      // The icon at top right opens 16. A row opens 06 with that filter.
      await tester.tap(find.byTooltip('Statement'));
      await tester.tap(find.text('Money in'));
      await tester.pump();
      expect(calls, ['statement', 'ledger income null 2026-12']);
      calls.clear();

      // The month in the bar opens the choice of months.
      await tester.tap(find.text('December 2026'));
      await tester.pumpAndSettle();
      expect(find.text('November 2026'), findsOneWidget);
      expect(find.text('July 2026'), findsOneWidget);
      await tester.tap(find.text('October 2026'));
      await tester.pumpAndSettle();
      expect(find.text('October 2026'), findsOneWidget);
      expect(find.text('December 2026'), findsNothing);
      expect(find.text('Closing balance, 31 October'), findsOneWidget);
      expect(
        find.text('৳\u200A${_plain(months[3]['closingMinor'] as int)}',
            findRichText: true),
        findsOneWidget,
      );
      expect(find.text('1 to 31 Oct'), findsOneWidget);
      expect(find.text('1 to 30 Sep'), findsOneWidget);

      // 20 Spending, as drawn in handover/screens/20-spending.png.
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s20'),
        theme: LedgerTheme.light(),
        home: reports(1),
      ));
      await tester.pumpAndSettle();
      for (final words in [
        'December 2026',
        'Cash flow',
        'Spending',
        'Trend',
        'Spent, 1 to 22 December',
        'Category',
        'Against Nov',
      ]) {
        expect(find.text(words), findsOneWidget, reason: words);
      }
      expect(
        find.text('৳\u200A${_plain(exp['spentMinor'] as int)}',
            findRichText: true),
        findsOneWidget,
      );
      final more = (exp['spentMinor'] as int) - (same['spentMinor'] as int);
      expect(
        find.text('${_plain(more)} more than by 22 November',
            findRichText: true),
        findsOneWidget,
      );
      // Both months as lines over the days of the month, each with its name.
      final line = tester.widget<LedgerChart>(find.byType(LedgerChart));
      expect(line.mainLabel, 'December');
      expect(line.compareLabel, 'November');
      expect(line.startLabel, '1');
      expect(line.endLabel, '31');
      expect(line.domainStart, 1);
      expect(line.domainEnd, 31);
      expect(line.points.last.x, 22);
      expect(line.points.last.value, (exp['spentMinor'] as int) / 100);
      expect(
        line.comparePoints!.lastWhere((c) => c.x == 22).value,
        (same['spentMinor'] as int) / 100,
      );
      expect(line.comparePoints!.last.x, 30);
      expect(
        line.comparePoints!.last.value,
        (months[4]['spentMinor'] as int) / 100,
      );
      expect(line.scaleLabel!(25000), '25,000');
      expect(
        _says(RegExp(
          '${RegExp.escape(_plain(exp['spentMinor'] as int))}.*'
          '${RegExp.escape(_plain(same['spentMinor'] as int))}',
        )),
        findsOneWidget,
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/20_spending.png'),
      );

      // The three groups, and under each its categories, largest first. A
      // row that can be tapped is 48 high, so the last ones are under the
      // fold of this screen.
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      final drawn20 = <String, List<String>>{
        'Fixed': ['Rent', 'Bills', 'Phone'],
        'Everyday': ['Groceries', 'Eating out', 'Shopping', 'Transport'],
        'Other': ['Family', 'Charges', 'Cashback'],
      };
      final tops20 = <double>[];
      for (final group in drawn20.entries) {
        expect(_rowOf(tester, group.key), [
          group.key,
          _plain(groups[group.key]!),
          _change(groupChange[group.key]!),
        ]);
        tops20.add(tester.getTopLeft(find.text(group.key)).dy);
        for (final cat in group.value) {
          final now = cats[cat]!;
          expect(_rowOf(tester, cat), [
            cat,
            '${now < 0 ? '\u2212' : ''}${_plain(now)}',
            _change(now - (lastCats[cat] ?? 0)),
          ], reason: cat);
          tops20.add(tester.getTopLeft(find.text(cat)).dy);
        }
      }
      expect(tops20, [...tops20]..sort());
      // The total of the groups is the figure on top.
      expect(groups.values.reduce((a, b) => a + b), exp['spentMinor']);
      await tester.tap(find.text('Groceries'));
      await tester.pump();
      expect(calls, ['ledger null Groceries 2026-12']);
      calls.clear();

      // 21 Trend, as drawn in handover/screens/21-trend.png.
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s21'),
        theme: LedgerTheme.light(),
        home: reports(2),
      ));
      await tester.pumpAndSettle();
      for (final words in [
        'December 2026',
        'Cash flow',
        'Spending',
        'Trend',
        '6 months',
        '12 months',
        'All',
        'Left over in an average month, July to November',
        'About ${(exp['daysCovered'] as Map)['daysCovered']} days of your usual spending',
        // The paired bars: round values, the months, and the key.
        '80,000',
        '40,000',
        '0',
        'Dec',
        'Month',
        'Left',
        'Closing',
        'December is not over, so it stays out of the average.',
      ]) {
        expect(find.text(words), findsOneWidget, reason: words);
      }
      // In the key under the bars and at the head of the table.
      expect(find.text('In'), findsNWidgets(2));
      expect(find.text('Spent'), findsNWidgets(2));
      expect(
        find.text('৳\u200A${_plain(exp['averageLeftMinor'] as int)}',
            findRichText: true),
        findsOneWidget,
      );
      expect(
        find.text('${exp['averageLeftPercent']}% of the money that came in',
            findRichText: true),
        findsOneWidget,
      );
      // The table, newest first. In and Spent are in whole taka.
      final tops21 = <double>[];
      for (final m in months.reversed) {
        final isDec = m['month'] == 'Dec';
        final label = isDec ? 'Dec so far' : m['month'] as String;
        // Each month that is over is under its bars and in the table.
        if (!isDec) expect(find.text(label), findsNWidgets(2), reason: label);
        expect(_rowOf(tester, label), [
          label,
          _whole(m['inMinor'] as int),
          _whole(m['spentMinor'] as int),
          '${m['leftPercent']}%',
          _plain(m['closingMinor'] as int),
        ], reason: label);
        tops21.add(tester.getTopLeft(find.text(label).last).dy);
      }
      expect(tops21, [...tops21]..sort());
      expect(_says(RegExp('July.*December')), findsOneWidget);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/21_trend.png'),
      );

      // The Year row at the foot opens 29.
      await tester.ensureVisible(find.text('Year'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Year'));
      await tester.pump();
      expect(calls, ['year']);
      calls.clear();

      // A month opens its Cash flow.
      await tester.ensureVisible(
        find.text(_plain(months[4]['closingMinor'] as int)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(_plain(months[4]['closingMinor'] as int)));
      await tester.pumpAndSettle();
      expect(find.text('November 2026'), findsOneWidget);
      expect(find.text('Closing balance, 30 November'), findsOneWidget);
      expect(
        find.text('৳\u200A${_plain(months[4]['closingMinor'] as int)}',
            findRichText: true),
        findsOneWidget,
      );

      // 15 Search
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s15'),
        theme: LedgerTheme.light(),
        home: SearchScreen(store: store, initialQuery: 'pathao over 300'),
      ));
      await tester.pumpAndSettle();
      // The words of handover/screens/15-search.png, with the figures the
      // fixture expects for "pathao over 300".
      final found = exp['searchPathaoOver300'] as Map<String, dynamic>;
      expect(found['count'], 6);
      for (final words in [
        'pathao over 300',
        'Pathao',
        'Over 300',
        'Any time',
        '6 payments',
        '${_plain(found['averageMinor'] as int)} a time on average',
        'Sep', '585.00',
        'Oct', '865.00',
        'Nov', '1,060.00',
        'Dec', '780.00',
        '19', '28', '14', '30', '11', '2',
        'Transport, bKash',
        'Transport, cash',
        'Shopping, bKash',
        'Pathao Parcel',
        '640.00', '420.00', '515.00', '350.00',
      ]) {
        expect(find.text(words), findsWidgets, reason: words);
      }
      expect(find.text('Pathao Food'), findsNWidgets(2));
      expect(find.text('Eating out, bKash'), findsNWidgets(2));
      expect(
        find.text('৳\u200A${_plain(found['totalMinor'] as int)}',
            findRichText: true),
        findsOneWidget,
      );
      expect(_plain(found['totalMinor'] as int), '3,290.00');
      expect(find.byTooltip('Back'), findsOneWidget);
      expect(find.byTooltip('Clear the search'), findsOneWidget);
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
      // The words of handover/screens/16-statement.png, with the figures the
      // fixture expects for December.
      for (final words in [
        'Statement',
        'December',
        'Last 3 months',
        'July to June',
        'PDF',
        'Spreadsheet',
        '1 to 22 December 2026',
        'All accounts',
        'Opening balance',
        _plain(exp['openingMinor'] as int),
        'Money in',
        _plain(exp['inMinor'] as int),
        'Paid back to you',
        _plain(exp['paidBackMinor'] as int),
        'Spent, after cashback',
        '\u2212${_plain(exp['spentMinor'] as int)}',
        'Saved',
        '\u2212${_plain(exp['savedMinor'] as int)}',
        'Lent',
        '\u2212${_plain(exp['lentMinor'] as int)}',
        'Not explained',
        '\u2212${_plain((exp['gap'] as Map<String, dynamic>)['amountMinor'] as int)}',
        'Closing balance',
        _plain(exp['closingMinor'] as int),
        'The ${exp['entriesInDecember']} entries follow',
        'Hide account and phone numbers',
        'Include the original messages',
        'Save to phone',
        'Share',
      ]) {
        expect(find.text(words), findsOneWidget, reason: words);
      }
      expect(_plain(exp['closingMinor'] as int), '83,761.80');
      expect(exp['entriesInDecember'], 23);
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

    testWidgets(
        'Screen 15 in Bangla: Bangla words are read, the chips are Bangla, and a chip taken out leaves a Bangla search',
        (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final loaded = await tester.runAsync(_loadDemo);
      final store = loaded!.store;
      final found = (loaded.demo['expect']
          as Map<String, dynamic>)['searchPathaoOver300'] as Map<String, dynamic>;
      await tester.runAsync(() => store.setLanguage('bn'));
      const s = AppStrings('bn');

      await tester.pumpWidget(MaterialApp(
        theme: LedgerTheme.light(),
        home: SearchScreen(store: store, initialQuery: 'pathao ৩০০-এর বেশি'),
      ));
      await tester.pumpAndSettle();
      // The two chips of what it understood, and the fixture's count.
      // "Pathao" is also the name on some of the rows found.
      final pathaoChip = find.widgetWithText(LedgerChip, 'Pathao');
      final overChip = find.widgetWithText(LedgerChip, '৩০০-এর বেশি');
      expect(pathaoChip, findsOneWidget);
      expect(overChip, findsOneWidget);
      expect(find.text(s.t('search_any_time')), findsOneWidget);
      expect(found['count'], 6);
      expect(
        find.text(s.format('search_payments_many', {'count': s.number(6)})),
        findsOneWidget,
      );
      // The hint gives its example in Bangla words.
      expect(s.t('search_hint'), contains('৩০০-এর বেশি'));
      expect(s.t('search_hint'), isNot(contains('over')));

      // "Pathao" taken out: the search that is left is written in Bangla.
      await tester.tap(pathaoChip);
      await tester.pumpAndSettle();
      final field = tester.widget<EditableText>(find.byType(EditableText));
      expect(field.controller.text, '৩০০-এর বেশি');
      expect(pathaoChip, findsNothing);
      expect(overChip, findsOneWidget);

      // A month and a kind, typed in Bangla, show as the app's own chips.
      await tester.enterText(find.byType(EditableText), 'নভেম্বরে খরচ');
      await tester.pumpAndSettle();
      final spentChip = find.widgetWithText(LedgerChip, s.t('kind_spend'));
      expect(spentChip, findsOneWidget);
      expect(
        find.widgetWithText(
          LedgerChip,
          s.format('search_in_month', {
            'month': LedgerFormat.monthFull(11, bangla: true),
          }),
        ),
        findsOneWidget,
      );
      await tester.tap(spentChip);
      await tester.pumpAndSettle();
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        'নভেম্বর মাসে',
      );

      await tester.runAsync(() => store.disposeStore());
    });

    testWidgets(
        'Reports 14, 20, 21: longer ranges, hidden amounts, Bangla and 200% text',
        (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final loaded = await tester.runAsync(_loadDemo);
      final store = loaded!.store;
      final exp = loaded.demo['expect'] as Map<String, dynamic>;
      Widget app(String key, int tab, {double scale = 1}) => MaterialApp(
            key: ValueKey(key),
            theme: LedgerTheme.light(),
            builder: (ctx, child) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(
                textScaler: TextScaler.linear(scale),
              ),
              child: child!,
            ),
            home: Scaffold(
              body: ReportsScreen(
                store: store,
                initialTab: tab,
                onOpenYear: () {},
              ),
            ),
          );

      // Trend over a longer range. The demo starts in July, so the months
      // before it stay out of the table, the bars and the average.
      await tester.pumpWidget(app('range', 2));
      await tester.pumpAndSettle();
      for (final range in ['12 months', 'All']) {
        await tester.tap(find.text(range));
        await tester.pumpAndSettle();
        expect(
          find.text('Left over in an average month, July to November'),
          findsOneWidget,
          reason: range,
        );
        expect(
          find.text('৳\u200A${_plain(exp['averageLeftMinor'] as int)}',
              findRichText: true),
          findsOneWidget,
          reason: range,
        );
        expect(find.text('Jul'), findsNWidgets(2), reason: range);
        expect(find.text('Jun'), findsNothing, reason: range);
        expect(find.text('Dec so far'), findsOneWidget, reason: range);
      }

      // With amounts hidden no figure of money is left, and no chart, on
      // any of the three tabs.
      await tester.runAsync(store.toggleHideAmounts);
      for (final tab in [0, 1, 2]) {
        await tester.pumpWidget(app('hidden$tab', tab));
        await tester.pumpAndSettle();
        expect(find.textContaining('••••'), findsWidgets, reason: '$tab');
        expect(
          find.textContaining(RegExp(r'\d[.,]\d\d')),
          findsNothing,
          reason: '$tab',
        );
        expect(find.byType(LedgerChart), findsNothing, reason: '$tab');
        // The zero of a bar chart's grid, and the names under its bars.
        expect(find.text('0'), findsNothing, reason: '$tab');
        expect(find.text('Back'), findsNothing, reason: '$tab');
        expect(find.text('Dec'), findsNothing, reason: '$tab');
      }
      await tester.runAsync(store.toggleHideAmounts);

      // Bangla: the words, the digits and the grouping switch.
      String bn(String digits) => digits.split('').map((c) {
            final i = '0123456789'.indexOf(c);
            return i < 0 ? c : '০১২৩৪৫৬৭৮৯'[i];
          }).join();
      await tester.runAsync(() => store.setLanguage('bn'));
      await tester.pumpWidget(app('bn14', 0));
      await tester.pumpAndSettle();
      expect(
        find.text('৳\u200A${bn(_plain(exp['closingMinor'] as int))}',
            findRichText: true),
        findsOneWidget,
      );
      expect(find.text('১ থেকে ২২ ডিসে'), findsOneWidget);
      expect(find.text('১ থেকে ২২ নভে'), findsOneWidget);
      expect(_rowOf(tester, 'টাকা এসেছে'), [
        'টাকা এসেছে',
        '+${bn(_plain(exp['inMinor'] as int))}',
        bn('62,000.00'),
      ]);
      expect(_rowOf(tester, 'হিসাব মেলেনি'), [
        'হিসাব মেলেনি',
        '\u2212${bn('320.00')}',
        bn('0.00'),
      ]);
      // No English is left in the words of the three tabs.
      for (final tab in [0, 1, 2]) {
        await tester.pumpWidget(app('bn$tab', tab));
        await tester.pumpAndSettle();
        final english = tester
            .widgetList<Text>(find.byType(Text))
            .map((t) => t.data ?? t.textSpan!.toPlainText())
            .where((t) => RegExp('[A-Za-z]').hasMatch(t))
            .toList();
        // Studio North is the name of who paid, as the message had it.
        expect(english.where((t) => t != 'Studio North'), isEmpty,
            reason: 'tab $tab');
      }

      // At 200% text the numbers go under their labels and nothing runs
      // off the page, in either language.
      for (final lang in ['bn', 'en']) {
        await tester.runAsync(() => store.setLanguage(lang));
        for (final tab in [0, 1, 2]) {
          await tester.pumpWidget(app('big$lang$tab', tab, scale: 2));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$lang tab $tab');
        }
      }

      await tester.runAsync(() => store.disposeStore());
    });
  });
}
