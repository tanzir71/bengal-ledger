import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:bengal_ledger/app/ledger_store.dart';
import 'package:bengal_ledger/app/theme.dart';
import 'package:bengal_ledger/data/ledger_database.dart';
import 'package:bengal_ledger/data/models.dart';
import 'package:bengal_ledger/files/statement_import.dart';
import 'package:bengal_ledger/ledger/totals.dart';
import 'package:bengal_ledger/parsing/message_reader.dart';
import 'package:bengal_ledger/parsing/packs/packs.dart';
import 'package:bengal_ledger/screens/home_screen.dart';
import 'package:bengal_ledger/screens/statement_import_screen.dart';

import 'support/settle.dart';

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

  group('M14: Other ways in (paste, CSV statement import, SMS-never-granted)', () {
    test('cases.json pasted gives its expect and closes the bKash 320.00 gap', () async {
      final pasted = casesJson['pasted'] as Map<String, dynamic>;
      final text = pasted['text'] as String;
      final exp = pasted['expect'] as Map<String, dynamic>;

      final store = await _freshDemoStore();
      final bkash = store.accounts.firstWhere((a) => a.name == 'bKash');

      // Verify provider and single-account resolution without asking
      final reader = MessageReader(primaryPack: PackRegistry.bangladesh);
      final reading = reader.readBodyWithoutSender(
        body: text,
        receivedAtMs: DateTime.parse(exp['at'] as String).millisecondsSinceEpoch,
      )!;
      expect(reading.provider, exp['provider']);
      expect(reading.kind, exp['kind']);
      expect(reading.amountMinor, exp['amountMinor']);
      expect(reading.balanceMinor, exp['balanceMinor']);

      final matchingAccs = store.accounts
          .where((a) => a.name.toLowerCase() == reading.provider!.toLowerCase())
          .toList();
      expect(matchingAccs.length == 1, isTrue);
      expect(exp['askWhichAccount'], isFalse);

      // Ingest pasted message (extracting date/time from body)
      final entriesBefore = store.entries.length;
      final waitingBefore = store.reviewItems.length;
      final ok = await store.ingestPastedMessage(body: text);
      expect(ok, isTrue);

      // `askWhichAccount` is false: with no account named, the entry is on
      // the one account of that provider, at the time the message gives, and
      // nothing new waits for an answer.
      expect(store.entries.length, entriesBefore + 1);
      expect(store.reviewItems.length, waitingBefore);
      final booked = store.entries.firstWhere(
        (e) => e.amountMinor == exp['amountMinor'] && e.party == 'FOOD COURT',
      );
      expect(booked.kind, exp['kind']);
      expect(booked.accountId, bkash.id);
      expect(
        booked.occurredAt,
        DateTime.parse(exp['at'] as String).millisecondsSinceEpoch,
      );
      // At that time the account stood at what the message prints. Later
      // messages have moved it on since.
      expect(
        store.accountBalanceMinor(bkash, asOfMs: booked.occurredAt),
        exp['balanceMinor'],
      );

      final openBkashGaps = store.computedChecks
          .where((c) => c.accountId == bkash.id && c.state == CheckState.open)
          .toList();
      expect(openBkashGaps, isEmpty);
      expect(exp['gapAfterMinor'], 0);

      await store.disposeStore();
    });

    test('cases.json statement gives exact counts, closes gap, updates Spent, and duplicate import adds 0', () async {
      final stmt = casesJson['statement'] as Map<String, dynamic>;
      final exp = stmt['expect'] as Map<String, dynamic>;

      final store = await _freshDemoStore();
      final bkash = store.accounts.firstWhere((a) => a.name == 'bKash');

      final gapBefore = store.computedChecks
          .firstWhere((c) => c.accountId == bkash.id && c.state == CheckState.open);
      expect(gapBefore.gapMinor, exp['gapBeforeMinor']);

      final analysis = StatementImportService.analyzeCsv(
        fileName: stmt['fileName'] as String,
        csvText: stmt['csv'] as String,
        account: bkash,
        existingEntries: store.entries,
        existingMessages: store.messages,
      );

      expect(analysis.totalRows, exp['rows']);
      expect(analysis.alreadyInLedger, exp['alreadyInLedger']);
      expect(analysis.newRows.length, exp['new']);
      expect(analysis.unclearRowNumbers.length, exp['unclear']);

      final expNew = (exp['newEntries'] as List).first as Map<String, dynamic>;
      final actualNew = analysis.newRows.first;
      expect(actualNew.kind, expNew['kind']);
      expect(actualNew.amountMinor, expNew['amountMinor']);
      expect(actualNew.party, expNew['party']);
      expect(actualNew.reference, expNew['reference']);

      // Commit import
      final added = await StatementImportService.commitImport(
        repos: store.repos!,
        account: bkash,
        analysis: analysis,
        nowMs: store.now.millisecondsSinceEpoch,
      );
      expect(added, 1);
      await store.reload();

      // Verify source == 'statement'
      final importedEntry = store.entries.firstWhere((e) => e.reference == expNew['reference']);
      expect(importedEntry.source, expNew['source']);
      // The entry that was booked, not only the row that was read.
      expect(importedEntry.kind, expNew['kind']);
      expect(importedEntry.amountMinor, expNew['amountMinor']);
      expect(importedEntry.party, expNew['party']);
      expect(importedEntry.accountId, bkash.id);
      expect(
        importedEntry.occurredAt,
        DateTime.parse(expNew['at'] as String).millisecondsSinceEpoch,
      );

      // Verify gap closed (0), Spent == spentAfterMinor, balance == balanceAfterMinor
      final openGapsAfter = store.computedChecks
          .where((c) => c.accountId == bkash.id && c.state == CheckState.open)
          .toList();
      expect(openGapsAfter, isEmpty);

      final decStart = DateTime(2026, 12, 1).millisecondsSinceEpoch;
      final decEnd = DateTime(2026, 12, 31, 23, 59, 59, 999).millisecondsSinceEpoch;
      final decEntries = store.entries
          .where((e) => e.occurredAt >= decStart && e.occurredAt <= decEnd)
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
                reference: e.reference,
                source: e.source,
              ))
          .toList();
      final decSummary = summarizeEntries(decEntries);
      expect(decSummary.spentMinor, exp['spentAfterMinor']);
      expect(store.accountBalanceMinor(bkash), exp['balanceAfterMinor']);

      // Bringing the same file in twice adds nothing
      final secondAnalysis = StatementImportService.analyzeCsv(
        fileName: stmt['fileName'] as String,
        csvText: stmt['csv'] as String,
        account: bkash,
        existingEntries: store.entries,
        existingMessages: store.messages,
      );
      expect(secondAnalysis.newRows, isEmpty);
      expect(secondAnalysis.alreadyInLedger, exp['rows']);
      final secondAdded = await StatementImportService.commitImport(
        repos: store.repos!,
        account: bkash,
        analysis: secondAnalysis,
        nowMs: store.now.millisecondsSinceEpoch,
      );
      expect(secondAdded, 0);

      await store.disposeStore();
    });

    test('Reordered columns work after mapping; headerless CSV is refused clearly', () async {
      final store = await _freshDemoStore();
      final bkash = store.accounts.firstWhere((a) => a.name == 'bKash');

      // Reordered custom column names
      const reorderedCsv =
          'RefCode,ColA,ColB,ColC,ColD\n'
          'NEWREF99,2026-12-22 10:00,Payment TEA STALL,50.00,4352.30\n';

      final mapped = StatementImportService.analyzeCsv(
        fileName: 'custom.csv',
        csvText: reorderedCsv,
        account: bkash,
        existingEntries: store.entries,
        existingMessages: store.messages,
        columnOverride: const StatementColumnMap(
          reference: 'RefCode',
          date: 'ColA',
          details: 'ColB',
          outCol: 'ColC',
          balance: 'ColD',
        ),
      );
      expect(mapped.newRows.length, 1);
      expect(mapped.newRows.first.party, 'TEA STALL');
      expect(mapped.newRows.first.amountMinor, 5000);
      expect(mapped.newRows.first.balanceMinor, 435230);

      // Headerless CSV -> refused with clear error
      const headerlessCsv =
          '2026-12-20 14:10,320.00,0.00,6867.30\n'
          '2026-12-21 19:45,2000.00,5.00,4862.30\n';
      expect(
        () => StatementImportService.analyzeCsv(
          fileName: 'no_header.csv',
          csvText: headerlessCsv,
          account: bkash,
          existingEntries: store.entries,
          existingMessages: store.messages,
        ),
        throwsA(
          isA<StatementImportException>().having(
            (e) => e.message.toLowerCase(),
            'message',
            contains('no header'),
          ),
        ),
      );

      await store.disposeStore();
    });

    testWidgets('With SMS never granted, app reaches Home and accepts hand, pasted, and statement entries', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ldb = await LedgerDatabase.openInMemory();
        final st = LedgerStore();
        await st.init(demo: false, databaseOverride: ldb);
        final cash = await st.repos!.accounts.ensureCashAccount('BDT');
        final nowMs = DateTime(2026, 12, 22, 10, 0).millisecondsSinceEpoch;

        // 1. Hand entry
        await st.repos!.entries.insert(LedgerEntry(
          kind: EntryKind.spend,
          amountMinor: 15000,
          currency: 'BDT',
          accountId: cash.id,
          party: 'Tea shop',
          category: 'Eating out',
          occurredAt: nowMs,
          source: EntrySource.hand,
          createdAt: nowMs,
          updatedAt: nowMs,
        ));

        // 2. Pasted message
        await st.ingestPastedMessage(
          body: 'Payment Tk 320.00 to FOOD COURT successful. Fee Tk 0.00. Balance Tk 6,867.30. TrxID DLK7PQ21RS at 20/12/2026 14:10',
        );

        // 3. Statement import
        final bkash = st.accounts.firstWhere((a) => a.name == 'bKash');
        final analysis = StatementImportService.analyzeCsv(
          fileName: 'stmt.csv',
          csvText: 'Date,Details,Out,In,Charge,Balance,Reference\n'
              '2026-12-21 12:00,Payment BOOK SHOP,250.00,,0.00,6617.30,STMT001\n',
          account: bkash,
          existingEntries: st.entries,
          existingMessages: st.messages,
        );
        await StatementImportService.commitImport(
          repos: st.repos!,
          account: bkash,
          analysis: analysis,
          nowMs: nowMs,
        );
        await st.reload();
        return st;
      }))!;

      // All 3 entries exist without ever touching SMS inbox
      expect(store.entries.length, 3);
      expect(store.entries.any((e) => e.source == EntrySource.hand), isTrue);
      expect(store.entries.any((e) => e.source == EntrySource.statement), isTrue);
      expect(store.messages.any((m) => m.origin == MessageOrigin.pasted), isTrue);

      // Home renders cleanly
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('no_sms_home'),
        theme: LedgerTheme.light(),
        home: Scaffold(
          body: HomeScreen(
            store: store,
            onOpenSearch: () {},
            onOpenSettings: () {},
            onOpenReview: () {},
            onOpenAccount: (_) {},
            onOpenGap: (_) {},
            onOpenEntry: (_) {},
            onSeeAllEntries: () {},
            onOpenComingUp: () {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Accounts'), findsOneWidget);

      await tester.runAsync(() => store.disposeStore());
    });

    testWidgets(
        'Screen 27: a file whose columns the app cannot name works after the '
        'user maps them', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(_freshDemoStore))!;
      addTearDown(() => tester.runAsync(store.disposeStore));
      final bkash = store.accounts.firstWhere((a) => a.name == 'bKash');
      final entriesBefore = store.entries.length;

      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s27_map'),
        theme: LedgerTheme.light(),
        home: StatementImportScreen(
          store: store,
          account: bkash,
          fileName: 'custom.csv',
          // The balance first and the date last, under names that say
          // nothing: 50.00 for tea on 22 December.
          csvText: 'ColD,RefCode,ColC,ColB,ColA\n'
              '4352.30,NEWREF99,50.00,Payment TEA STALL,2026-12-22 10:00\n',
        ),
      ));
      await tester.pumpAndSettle();

      // Before the user says which column is which, nothing can be added.
      expect(find.text('TEA STALL'), findsNothing);
      expect(find.text('Add 1 entry'), findsNothing);

      Future<void> map(String row, String header) async {
        await tester.ensureVisible(find.text(row));
        await tester.pumpAndSettle();
        await tester.tap(find.text(row));
        await tester.pumpAndSettle();
        await tester.tap(find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text(header),
        ));
        await tester.pumpAndSettle();
      }

      await map('Date and time', 'ColA');
      await map('What it was', 'ColB');
      await map('Money out', 'ColC');
      await map('Balance after', 'ColD');

      expect(find.text('TEA STALL'), findsOneWidget);
      expect(find.text('50.00'), findsOneWidget);
      await tester.ensureVisible(find.text('Add 1 entry'));
      await tester.pumpAndSettle();
      await tapAndSettle(tester, store, find.text('Add 1 entry'));

      expect(store.entries.length, entriesBefore + 1);
      final added = store.entries.firstWhere((e) => e.party == 'TEA STALL');
      expect(added.kind, EntryKind.spend);
      expect(added.amountMinor, 5000);
      expect(added.accountId, bkash.id);
      expect(added.source, EntrySource.statement);
      expect(
        added.occurredAt,
        DateTime.parse('2026-12-22T10:00:00+06:00').millisecondsSinceEpoch,
      );
    });

    testWidgets(
        'Screen 27: a file with no header row is refused, and the line says so',
        (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(_freshDemoStore))!;
      addTearDown(() => tester.runAsync(store.disposeStore));
      final bkash = store.accounts.firstWhere((a) => a.name == 'bKash');
      final entriesBefore = store.entries.length;

      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s27_no_header'),
        theme: LedgerTheme.light(),
        home: StatementImportScreen(
          store: store,
          account: bkash,
          fileName: 'no_header.csv',
          csvText: '2026-12-20 14:10,320.00,0.00,6867.30\n'
              '2026-12-21 19:45,2000.00,5.00,4862.30\n',
        ),
      ));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'This file has no header row. Its first row must name the columns',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Add '), findsNothing);
      expect(store.entries.length, entriesBefore);
    });

    testWidgets('Screen 27 Bring in a statement renders exact preview and matches golden', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final stmt = casesJson['statement'] as Map<String, dynamic>;
      final store = (await tester.runAsync(_freshDemoStore))!;
      final bkash = store.accounts.firstWhere((a) => a.name == 'bKash');

      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s27'),
        theme: LedgerTheme.light(),
        home: StatementImportScreen(
          store: store,
          account: bkash,
          fileName: stmt['fileName'] as String,
          csvText: stmt['csv'] as String,
        ),
      ));
      await tester.pumpAndSettle();

      // The words of handover/screens/27-bring-in-a-statement.png.
      for (final words in [
        'Bring in a statement',
        'statement.csv, for bKash',
        '12 rows, 1 to 22 December',
        'Already in your ledger',
        '11',
        'Could not read',
        'Columns in the file',
        'Date and time',
        'What it was',
        'Money out',
        'Money in',
        'Balance after',
        // The file's own names for its columns, on the right.
        'Date',
        'Details',
        'Out',
        'In',
        'Balance',
        'Sun 20 Dec, 2:10 pm \u00B7 bKash',
        '320.00',
        'Cancel',
      ]) {
        expect(find.text(words), findsOneWidget, reason: words);
      }
      // "New" names both the count and the list, and the file calls its
      // charge column what the app calls it.
      expect(find.text('New'), findsNWidgets(2));
      expect(find.text('Charge'), findsNWidgets(2));
      expect(find.text('FOOD COURT'), findsOneWidget);
      expect(find.text('This closes the 320.00 gap in bKash'), findsOneWidget);
      expect(find.text('Add 1 entry'), findsOneWidget);

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/27_bring_in_a_statement.png'),
      );

      await tester.runAsync(() => store.disposeStore());
    });
  });
}
