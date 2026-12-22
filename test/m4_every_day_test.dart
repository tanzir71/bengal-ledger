import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:bengal_ledger/app/ledger_store.dart';
import 'package:bengal_ledger/app/theme.dart';
import 'package:bengal_ledger/screens/add_entry_screen.dart';
import 'package:bengal_ledger/screens/entry_detail_screen.dart';
import 'package:bengal_ledger/screens/first_run_screen.dart';
import 'package:bengal_ledger/screens/home_screen.dart';
import 'package:bengal_ledger/screens/ledger_screen.dart';
import 'package:bengal_ledger/screens/review_screen.dart';
import 'package:bengal_ledger/screens/sms_blocked_screen.dart';
import 'package:bengal_ledger/screens/what_it_found_screen.dart';

Future<LedgerStore> _openDemoStore(WidgetTester tester) async {
  final store = LedgerStore();
  final raw = File('handover/data/demo-month.json').readAsStringSync();
  await tester.runAsync(() => store.init(demo: true, demoJsonOverride: raw));
  addTearDown(() => tester.runAsync(store.disposeStore));
  return store;
}

void _setPhoneSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(412, 892);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('M4 screens words, figures, and goldens at 412x892', () {
    testWidgets('01 First run, 02 SMS blocked, 03 What it found', (tester) async {
      _setPhoneSize(tester);
      final store = await _openDemoStore(tester);

      // 01 First run
      await tester.pumpWidget(MaterialApp(
        theme: LedgerTheme.light(),
        home: FirstRunScreen(store: store, onAllowSms: () {}, onCashOnly: () {}),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Bengal Ledger'), findsOneWidget);
      expect(find.text('Reads'), findsOneWidget);
      expect(find.text('Skips'), findsOneWidget);
      expect(find.text('Sends'), findsOneWidget);
      expect(find.text('Start with cash only'), findsOneWidget);
      await expectLater(
        find.byType(FirstRunScreen),
        matchesGoldenFile('goldens/01_first_run.png'),
      );

      // 02 SMS blocked
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s02'),
        theme: LedgerTheme.light(),
        home: SmsBlockedScreen(store: store, onGranted: () {}, onCashOnly: () {}),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Android blocked SMS access'), findsOneWidget);
      expect(find.text('Open app settings'), findsOneWidget);
      await expectLater(
        find.byType(SmsBlockedScreen),
        matchesGoldenFile('goldens/02_sms_blocked.png'),
      );

      // 03 What it found
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s03'),
        theme: LedgerTheme.light(),
        home: WhatItFoundScreen(
          store: store,
          bookedCount: 19,
          reviewCount: 3,
          skippedCount: 2,
          onContinue: () {},
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('What it found'), findsOneWidget);
      expect(find.text('Cash in hand today'), findsOneWidget);
      expect(find.text('DBBL'), findsOneWidget);
      await expectLater(
        find.byType(WhatItFoundScreen),
        matchesGoldenFile('goldens/03_what_it_found.png'),
      );
    });

    testWidgets('04 Home and 22 lower half show exact demo figures', (tester) async {
      _setPhoneSize(tester);
      final store = await _openDemoStore(tester);

      await tester.pumpWidget(MaterialApp(
        theme: LedgerTheme.light(),
        home: Scaffold(
          body: HomeScreen(
            store: store,
            onOpenSearch: () {},
            onOpenSettings: () {},
            onOpenReview: () {},
            onOpenAccount: (_) {},
            onOpenEntry: (_) {},
            onSeeAllEntries: () {},
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Tue 22 Dec'), findsOneWidget);
      expect(find.textContaining('83,761'), findsOneWidget);
      expect(find.text('3 waiting in Review'), findsOneWidget);
      expect(find.text('DBBL'), findsOneWidget);
      expect(find.text('Cash'), findsOneWidget);
      expect(find.text('Nagad'), findsOneWidget);
      expect(find.text('bKash'), findsOneWidget);
      await expectLater(
        find.byType(HomeScreen),
        matchesGoldenFile('goldens/04_home.png'),
      );

      // Scroll down to screen 22 lower half
      await tester.drag(find.byType(ListView), const Offset(0, -550));
      await tester.pumpAndSettle();
      expect(find.text('This month'), findsOneWidget);
      expect(find.text('74,500.00'), findsOneWidget);
      expect(find.text('33,878.70'), findsOneWidget);
      expect(find.text('Coming up'), findsOneWidget);
      expect(find.text('Daraz parcel'), findsOneWidget);
      await expectLater(
        find.byType(HomeScreen),
        matchesGoldenFile('goldens/22_home_lower.png'),
      );
    });

    testWidgets('05 Review, 06 Ledger, 07 Entry, 10 Add goldens and figures', (tester) async {
      _setPhoneSize(tester);
      final store = await _openDemoStore(tester);

      // 05 Review
      await tester.pumpWidget(MaterialApp(
        theme: LedgerTheme.light(),
        home: ReviewScreen(store: store),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Review'), findsOneWidget);
      expect(find.text('Save (3 left)'), findsOneWidget);
      await expectLater(
        find.byType(ReviewScreen),
        matchesGoldenFile('goldens/05_review.png'),
      );

      // 06 Ledger
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s06'),
        theme: LedgerTheme.light(),
        home: Scaffold(
          body: LedgerScreen(store: store, onOpenEntry: (_) {}),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Ledger'), findsOneWidget);
      expect(find.text('CHALDAL'), findsOneWidget);
      expect(find.text('460.00'), findsOneWidget);
      expect(find.text('4,402.30'), findsOneWidget);
      await expectLater(
        find.byType(LedgerScreen),
        matchesGoldenFile('goldens/06_ledger.png'),
      );

      // 07 Entry (CHALDAL SMS entry)
      final chaldal = store.entries.firstWhere((e) => e.party == 'CHALDAL');
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s07'),
        theme: LedgerTheme.light(),
        home: EntryDetailScreen(store: store, entryId: chaldal.id!),
      ));
      await tester.pumpAndSettle();
      expect(find.text('What it changed'), findsOneWidget);
      expect(find.text('Original message'), findsOneWidget);
      expect(find.textContaining('DLM6KL10MN'), findsAtLeastNWidgets(1));
      await expectLater(
        find.byType(EntryDetailScreen),
        matchesGoldenFile('goldens/07_entry.png'),
      );

      // 10 Add
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s10'),
        theme: LedgerTheme.light(),
        home: AddEntryScreen(store: store),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Add an entry'), findsOneWidget);
      expect(find.text('Spent'), findsOneWidget);
      expect(find.text('Got'), findsOneWidget);
      expect(find.text('Moved'), findsOneWidget);
      expect(find.text('Lent'), findsOneWidget);
      expect(find.text('Parcel'), findsOneWidget);
      expect(find.text('Date'), findsOneWidget);
      await expectLater(
        find.byType(AddEntryScreen),
        matchesGoldenFile('goldens/10_add.png'),
      );
    });
  });

  group('M4 core interactions', () {
    testWidgets('answer a review item decreases review count and books entry', (tester) async {
      _setPhoneSize(tester);
      final store = await _openDemoStore(tester);
      final beforeEntries = store.entries.length;
      expect(store.reviewMessages.length, 3);

      await tester.pumpWidget(MaterialApp(
        theme: LedgerTheme.light(),
        home: ListenableBuilder(
          listenable: store,
          builder: (_, __) => ReviewScreen(store: store),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save (3 left)'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pumpAndSettle();

      expect(store.reviewMessages.length, 2);
      expect(store.entries.length, beforeEntries + 1);
    });

    testWidgets('add an entry in each kind (Spent, Got, Moved, Lent, Parcel)', (tester) async {
      _setPhoneSize(tester);
      final store = await _openDemoStore(tester);

      for (final kind in ['spend', 'income', 'move', 'lent', 'parcel']) {
        final beforeEntries = store.entries.length;
        final beforePlans = store.plans.length;

        await tester.pumpWidget(MaterialApp(
          key: ValueKey('add_$kind'),
          theme: LedgerTheme.light(),
          home: AddEntryScreen(
            store: store,
            initialKind: kind,
            initialAmountMinor: 12500,
          ),
        ));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Save'));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
        await tester.pumpAndSettle();

        if (kind == 'parcel') {
          expect(store.plans.length, beforePlans + 1);
        } else {
          expect(store.entries.length, beforeEntries + 1);
        }
      }
    });

    testWidgets('edit an SMS entry and still see its original message', (tester) async {
      _setPhoneSize(tester);
      final store = await _openDemoStore(tester);
      final chaldal = store.entries.firstWhere((e) => e.party == 'CHALDAL');

      await tester.pumpWidget(MaterialApp(
        theme: LedgerTheme.light(),
        home: ListenableBuilder(
          listenable: store,
          builder: (_, __) => EntryDetailScreen(store: store, entryId: chaldal.id!),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'Chaldal Groceries');
      await tester.tap(find.text('Save'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pumpAndSettle();

      expect(find.text('Chaldal Groceries'), findsOneWidget);
      expect(find.text('Original message'), findsOneWidget);
      expect(find.textContaining('DLM6KL10MN'), findsAtLeastNWidgets(1));
    });

    testWidgets('delete an entry and undo restores it', (tester) async {
      _setPhoneSize(tester);
      final store = await _openDemoStore(tester);
      final beforeCount = store.entries.length;

      await tester.pumpWidget(MaterialApp(
        theme: LedgerTheme.light(),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: store,
            builder: (_, __) => LedgerScreen(store: store, onOpenEntry: (_) {}),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.longPress(find.text('CHALDAL'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Delete'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pumpAndSettle();

      expect(store.entries.length, beforeCount - 1);
      expect(find.text('Undo'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pumpAndSettle();

      expect(store.entries.length, beforeCount);
    });
  });
}
