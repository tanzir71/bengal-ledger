import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:bengal_ledger/app/ledger_store.dart';
import 'package:bengal_ledger/app/theme.dart';
import 'package:bengal_ledger/data/inbox_sync.dart';
import 'package:bengal_ledger/data/models.dart';
import 'package:bengal_ledger/screens/add_entry_screen.dart';
import 'package:bengal_ledger/screens/entry_detail_screen.dart';
import 'package:bengal_ledger/screens/first_run_screen.dart';
import 'package:bengal_ledger/screens/home_screen.dart';
import 'package:bengal_ledger/screens/ledger_screen.dart';
import 'package:bengal_ledger/screens/review_screen.dart';
import 'package:bengal_ledger/screens/sms_blocked_screen.dart';
import 'package:bengal_ledger/screens/what_it_found_screen.dart';
import 'package:bengal_ledger/widgets/parts.dart';
import 'support/settle.dart';

Future<LedgerStore> _openDemoStore(WidgetTester tester) async {
  final store = LedgerStore();
  final raw = File('handover/data/demo-month.json').readAsStringSync();
  await tester.runAsync(() => store.init(demo: true, demoJsonOverride: raw));
  addTearDown(() => tester.runAsync(store.disposeStore));
  return store;
}

/// Minor units as the screen writes them for Bangladesh: "1,03,200.00".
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
      // The words of the drawing, handover/screens/01-first-run.png.
      expect(find.text('Your messages already keep your accounts'),
          findsOneWidget);
      expect(
        find.text('Bengal Ledger reads the payment SMS on this phone and '
            'writes them up as a ledger you can check.'),
        findsOneWidget,
      );
      expect(find.text('Reads'), findsOneWidget);
      expect(
        find.text('Payment messages from banks, bKash, Nagad and other wallets'),
        findsOneWidget,
      );
      expect(find.text('Skips'), findsOneWidget);
      expect(find.text('Codes, offers and everything people write to you'),
          findsOneWidget);
      expect(find.text('Sends'), findsOneWidget);
      expect(find.text('Nothing. The app has no internet permission'),
          findsOneWidget);
      expect(find.text('Read my payment messages'), findsOneWidget);
      expect(find.text('Start with cash only'), findsOneWidget);
      // The language switch, top right, names the other language.
      expect(find.text('বাংলা'), findsOneWidget);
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
      // The words of the drawing, handover/screens/02-sms-blocked.png.
      expect(find.text('Android is holding back SMS access'), findsOneWidget);
      expect(
        find.text('It does this for apps installed outside the Play Store. '
            'You can allow it once, in three taps.'),
        findsOneWidget,
      );
      expect(find.text('Open app settings'), findsNWidgets(2));
      expect(find.text('The button below takes you there'), findsOneWidget);
      expect(find.text('Tap the three dots, then Allow restricted settings'),
          findsOneWidget);
      expect(find.text('Top right of that page'), findsOneWidget);
      expect(find.text('Come back here and tap Allow'), findsOneWidget);
      expect(find.text('Android asks for SMS one more time'), findsOneWidget);
      expect(
        find.text('No three dots there? Tap Read my payment messages once, '
            'refuse it, and look again.'),
        findsOneWidget,
      );
      expect(find.text('Start with cash only'), findsOneWidget);
      await expectLater(
        find.byType(SmsBlockedScreen),
        matchesGoldenFile('goldens/02_sms_blocked.png'),
      );

      // 03 What it found
      final month = jsonDecode(
        File('handover/data/demo-month.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final payments = (month['messages'] as List).length;
      final toCheck = (month['expect'] as Map)['reviewCount'] as int;
      final skipped = (month['mustBeIgnored'] as List).length;
      expect(
        (((month['expect'] as Map)['balancesMinor']) as Map)['DBBL'],
        6751950,
      );
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s03'),
        theme: LedgerTheme.light(),
        home: WhatItFoundScreen(
          store: store,
          // What reading the demo month's inbox finds, from the fixture.
          report: SyncReport(
            readCount: payments + toCheck + skipped,
            bookedCount: payments,
            reviewCount: toCheck,
            noticeCount: 0,
            ignoredCount: skipped,
            joinedTransfers: 0,
          ),
          onContinue: () {},
        ),
      ));
      await tester.pumpAndSettle();
      // The parts and words of the drawing, 03-what-it-found.png, with the
      // demo month's own numbers.
      expect(find.text('Read ${payments + toCheck + skipped} messages'),
          findsOneWidget);
      expect(find.text('Payments'), findsOneWidget);
      expect(find.text('To check with you'), findsOneWidget);
      expect(find.text('Skipped'), findsOneWidget);
      expect(find.text('$payments'), findsOneWidget);
      expect(find.text('$toCheck'), findsOneWidget);
      expect(find.text('$skipped'), findsOneWidget);
      expect(find.text('These look like your accounts'), findsOneWidget);
      expect(find.text('DBBL'), findsOneWidget);
      expect(find.text('Account ending 1234, balance from 17 Dec'),
          findsOneWidget);
      expect(find.text('bKash'), findsOneWidget);
      expect(find.text('Wallet, balance from today, 9:12 am'), findsOneWidget);
      expect(find.text('Nagad'), findsOneWidget);
      expect(find.text('Wallet, balance from 16 Dec'), findsOneWidget);
      expect(find.text('67,519.50'), findsOneWidget);
      expect(find.text('Cash has no messages, so tell it once'),
          findsOneWidget);
      expect(find.text('Cash on you now'), findsOneWidget);
      expect(
        find.text('ATM withdrawals and cash outs add to this. What you spend '
            'in cash you add yourself.'),
        findsOneWidget,
      );
      expect(find.text('Open my ledger'), findsOneWidget);
      await expectLater(
        find.byType(WhatItFoundScreen),
        matchesGoldenFile('goldens/03_what_it_found.png'),
      );
    });

    testWidgets('04 Home and 22 lower half show exact demo figures', (tester) async {
      _setPhoneSize(tester);
      final store = await _openDemoStore(tester);
      final fixture = jsonDecode(
        File('handover/data/demo-month.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final expected = fixture['expect'] as Map<String, dynamic>;
      String taka(num minor) => _plain(minor.toInt());

      final opened = <String>[];
      await tester.pumpWidget(MaterialApp(
        theme: LedgerTheme.light(),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: store,
            builder: (context, _) => HomeScreen(
              store: store,
              onOpenSearch: () => opened.add('search'),
              onOpenSettings: () => opened.add('settings'),
              onOpenReview: () => opened.add('review'),
              onOpenAccount: (a) => opened.add('account ${a.name}'),
              onOpenGap: (c) => opened.add('gap ${c.gapMinor.abs()}'),
              onOpenEntry: (e) => opened.add('entry ${e.party}'),
              onSeeAllEntries: () => opened.add('ledger'),
              onSeeReports: () => opened.add('reports'),
              onOpenComingUp: () => opened.add('coming up'),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // The words of the drawing, handover/screens/04-home.png, with the
      // figures the fixture expects.
      expect(find.text('Tue 22 Dec'), findsOneWidget);
      expect(find.text('Total balance'), findsOneWidget);
      final total = expected['youHaveMinor'] as int;
      expect(total, 8376180);
      expect(find.text('৳\u200A83,761.80', findRichText: true), findsOneWidget);
      final change = total - (expected['openingMinor'] as int);
      expect(
        find.text('+${taka(change)} since 1 December', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('+37,801.30 since 1 December', findRichText: true),
          findsOneWidget);
      for (final range in ['Month', '3 months', 'Year', 'All']) {
        expect(find.text(range), findsOneWidget);
      }
      expect(find.text('Accounts'), findsOneWidget);
      expect(find.text('1 needs a look'), findsOneWidget);

      final balances = expected['balancesMinor'] as Map<String, dynamic>;
      final changes =
          (expected['changeThisMonthMinor'] as Map<String, dynamic>);
      const lines = {
        'DBBL': 'Matches SMS, 17 Dec',
        'Cash': 'From your entries',
        'Nagad': 'Matches SMS, 16 Dec',
        'bKash': '320.00 not explained',
      };
      double lastY = -1;
      for (final name in ['DBBL', 'Cash', 'Nagad', 'bKash']) {
        expect(find.text(name), findsOneWidget);
        expect(find.text(taka(balances[name] as int)), findsOneWidget);
        expect(find.text('+${taka(changes[name] as int)}'), findsOneWidget);
        expect(find.text(lines[name]!), findsOneWidget);
        // Largest first.
        final y = tester.getTopLeft(find.text(name)).dy;
        expect(y, greaterThan(lastY));
        lastY = y;
      }
      expect(find.text('67,519.50'), findsOneWidget);
      expect(find.text('+26,319.50'), findsOneWidget);

      // The Review strip comes after the accounts, and only counts what waits.
      expect(expected['reviewCount'], 3);
      expect(find.text('3 messages need a quick look'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('3 messages need a quick look')).dy,
        greaterThan(lastY),
      );
      await expectLater(
        find.byType(HomeScreen),
        matchesGoldenFile('goldens/04_home.png'),
      );

      // Each part leads where the design says.
      await tester.tap(find.text('3 messages need a quick look'));
      await tester.tap(find.text('DBBL'));
      await tester.tap(find.text('320.00 not explained'));
      await tester.tap(find.byTooltip('Search'));
      await tester.tap(find.byTooltip('Settings'));
      expect(opened, ['review', 'account DBBL', 'gap 32000', 'search', 'settings']);
      opened.clear();

      // 22, the lower half: the total moves into the top bar.
      await tester.drag(find.byType(ListView), const Offset(0, -700));
      await tester.pumpAndSettle();
      expect(find.text('Tue 22 Dec'), findsNothing);
      expect(find.text('৳\u200A83,761.80', findRichText: true), findsOneWidget);

      expect(find.text('December so far'), findsOneWidget);
      expect(find.text('See reports'), findsOneWidget);
      expect(find.text('In'), findsOneWidget);
      expect(find.text('Spent'), findsOneWidget);
      expect(find.text('Saved'), findsOneWidget);
      expect(find.text(taka(expected['inMinor'] as int)), findsOneWidget);
      expect(find.text(taka(expected['spentMinor'] as int)), findsOneWidget);
      expect(find.text(taka(expected['savedMinor'] as int)), findsOneWidget);
      expect(find.text('74,500.00'), findsOneWidget);
      expect(find.text('33,878.70'), findsOneWidget);
      expect(find.text('5,000.00'), findsOneWidget);

      expect(find.text('Coming up'), findsOneWidget);
      expect(find.text('See all'), findsOneWidget);
      final left = expected['leftAfterComingUpMinor'] as int;
      expect(left, 5512180);
      expect(find.text('55,121.80', findRichText: true), findsOneWidget);
      expect(find.text('About what is left on 15 January'), findsOneWidget);
      expect(find.text('Daraz parcel'), findsOneWidget);
      expect(find.text('Thu 24 Dec, keep cash ready'), findsOneWidget);
      expect(find.text('1,290.00'), findsOneWidget);
      expect(find.text('Rent'), findsOneWidget);
      expect(find.text('Sat 2 Jan, same as last 6 months'), findsOneWidget);
      expect(find.text('18,000.00'), findsOneWidget);

      expect(find.text('Latest'), findsOneWidget);
      expect(find.text('See ledger'), findsOneWidget);
      expect(find.text('Chaldal'), findsOneWidget);
      expect(find.text('Groceries, bKash, 9:12 am'), findsOneWidget);
      expect(find.text('460.00'), findsOneWidget);
      expect(find.text('Ma'), findsOneWidget);
      expect(find.text('Family, bKash, yesterday 7:45 pm'), findsOneWidget);
      expect(find.text('2,000.00'), findsOneWidget);
      expect(find.text('Kacchi Bhai'), findsOneWidget);
      expect(find.text('Eating out, cash, Sunday'), findsOneWidget);
      expect(find.text('1,180.00'), findsOneWidget);
      await expectLater(
        find.byType(HomeScreen),
        matchesGoldenFile('goldens/22_home_lower.png'),
      );

      await tester.tap(find.text('See reports'));
      await tester.tap(find.text('See all'));
      await tester.tap(find.text('See ledger'));
      await tester.tap(find.text('Chaldal'));
      expect(opened, ['reports', 'coming up', 'ledger', 'entry CHALDAL']);

      // The eye hides every amount, and the chart with them.
      await tester.drag(find.byType(ListView), const Offset(0, 900));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Hide amounts'));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
      expect(store.hideAmounts, isTrue);
      expect(find.text('67,519.50'), findsNothing);
      expect(find.textContaining('83,761', findRichText: true), findsNothing);
      expect(find.byTooltip('Show amounts'), findsOneWidget);
      await tester.tap(find.byTooltip('Show amounts'));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
      expect(find.text('67,519.50'), findsOneWidget);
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
      // The words of screen 05 as drawn in handover/screens/05-review.png.
      expect(find.text('Needs a look'), findsOneWidget);
      expect(find.text('Is this account yours?'), findsOneWidget);
      expect(
        find.text('First message from PRIMEBANK. Not counted until you say.'),
        findsOneWidget,
      );
      expect(find.text('Yes, add it'), findsOneWidget);
      expect(find.text('Not mine'), findsOneWidget);
      expect(find.text('Closed account'), findsOneWidget);
      expect(find.text('What was the 3,200.00 for?'), findsOneWidget);
      expect(find.text('Spending'), findsOneWidget);
      expect(find.text('Saving'), findsOneWidget);
      expect(find.text('Remember PRIMEBANK'), findsOneWidget);
      expect(
        find.text('Its next messages go straight into the ledger'),
        findsOneWidget,
      );
      expect(find.text('Later'), findsOneWidget);
      expect(find.text('Save, 2 to go'), findsOneWidget);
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
      // The words and figures of the drawing, handover/screens/06-ledger.png.
      expect(find.text('Ledger'), findsOneWidget);
      for (final chip in ['December', 'All accounts', 'All kinds']) {
        expect(find.text(chip), findsOneWidget, reason: chip);
      }
      final month06 = jsonDecode(
        File('handover/data/demo-month.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final expect06 = month06['expect'] as Map<String, dynamic>;
      expect(find.text('In'), findsOneWidget);
      expect(find.text(_plain(expect06['inMinor'] as int)), findsOneWidget);
      expect(find.text('74,500.00'), findsOneWidget);
      expect(find.text('Spent'), findsOneWidget);
      expect(find.text(_plain(expect06['spentMinor'] as int)), findsOneWidget);
      expect(find.text('33,878.70'), findsOneWidget);
      expect(find.text('Entries'), findsOneWidget);
      expect(expect06['entriesInDecember'], 23);
      expect(find.text('23'), findsOneWidget);
      expect(find.text('Entry'), findsOneWidget);
      expect(find.text('Amount, balance after'), findsOneWidget);
      // Each row: what it is called, its second line, the amount and the
      // balance of its account right after it.
      const rows06 = [
        ['Chaldal', 'Groceries, bKash', '460.00', '4,402.30'],
        ['Ma', 'Family, bKash, charge 5.00', '2,000.00', '4,862.30'],
        ['Kacchi Bhai', 'Eating out, cash', '1,180.00', '7,050.00'],
        ['Pathao', 'Transport, bKash', '780.00', '7,187.30'],
        ['Cashback, Shwapno', 'bKash', '+67.30', '7,967.30'],
        ['Studio North', 'Income, DBBL', '+12,500.00', '67,519.50'],
        ['Meena Bazar', 'Groceries, Nagad', '850.00', '4,790.00'],
        ['DPS', 'Saving, DBBL', '5,000.00', '55,019.50'],
        ['Link3', 'Bills, bKash', '1,050.00', '7,900.00'],
      ];
      for (final row in rows06) {
        final title = find.text(row[0]);
        expect(title, findsOneWidget, reason: row[0]);
        final y = tester.getTopLeft(title).dy;
        for (final words in row.skip(1)) {
          final near = find.text(words).evaluate().where((el) {
            final box = el.renderObject! as RenderBox;
            final dy = box.localToGlobal(Offset.zero).dy;
            return dy >= y - 4 && dy <= y + 30;
          });
          expect(near, isNotEmpty, reason: '${row[0]}: $words');
        }
      }
      // The gap sits in the list at its place in time, with no balance.
      expect(find.text('Not explained'), findsOneWidget);
      expect(find.text('bKash, 19 to 21 Dec'), findsOneWidget);
      expect(find.text('320.00'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Not explained')).dy,
        greaterThan(tester.getTopLeft(find.text('Kacchi Bhai')).dy),
      );
      expect(
        tester.getTopLeft(find.text('Not explained')).dy,
        lessThan(tester.getTopLeft(find.text('Pathao')).dy),
      );
      await expectLater(
        find.byType(LedgerScreen),
        matchesGoldenFile('goldens/06_ledger.png'),
      );

      // 07 Entry: the cash out of 4 December, as drawn in
      // handover/screens/07-entry.png.
      final cashOut =
          store.entries.firstWhere((e) => e.reference == 'DL46KQ71ZT');
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s07'),
        theme: LedgerTheme.light(),
        home: EntryDetailScreen(store: store, entryId: cashOut.id!),
      ));
      await tester.pumpAndSettle();
      for (final words in [
        'Fri 4 Dec, 5:40 pm',
        'Cash out, your own money moved',
        'What it changed',
        'Change',
        'Balance after',
        '\u22123,055.50',
        '5,855.00',
        'Cash',
        '+3,000.00',
        '5,300.00',
        'Counts as spending',
        '55.50',
        'Agent',
        '01712****99',
        'Transaction ID',
        'DL46KQ71ZT',
        'Note',
        'Add a note',
        'The message',
        '5:40 pm',
        'Bold parts are what the ledger used.',
        'Split',
        'Edit',
      ]) {
        expect(find.text(words), findsOneWidget, reason: words);
      }
      // The account, and the sender of the message.
      expect(find.text('bKash'), findsNWidgets(2));
      expect(find.text('৳\u200A3,000.00', findRichText: true), findsOneWidget);
      expect(
        find.text('55.50 charge, 1.85% of the amount', findRichText: true),
        findsOneWidget,
      );
      // A green check means that balance matches the message: bKash prints
      // 5,855.00, and nothing prints the cash.
      expect(find.byIcon(Icons.check), findsOneWidget);
      expect(
        find.textContaining('Cash Out Tk 3,000.00 to 01712****99',
            findRichText: true),
        findsOneWidget,
      );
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
      // It opens on Spent, paid in cash today. Every kind has a date.
      expect(find.text('Add'), findsOneWidget);
      for (final kind in ['Got', 'Moved', 'Lent', 'Parcel']) {
        expect(find.text(kind), findsOneWidget, reason: kind);
      }
      expect(find.text('Spent'), findsNWidgets(2));
      expect(find.text('Cash'), findsOneWidget);
      expect(find.text('Date'), findsOneWidget);
      expect(find.text('Tue 22 Dec'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);

      // The parcel of handover/screens/10-add.png, typed on the app's own
      // number pad.
      await tester.tap(find.text('Parcel'));
      await tester.pumpAndSettle();
      for (final key in ['1', '2', '9', '0']) {
        await tester.tap(find.text(key));
        await tester.pump();
      }
      await tester.tap(find.text('Add a name'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Daraz');
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      for (final words in [
        'Add',
        'Spent',
        'Got',
        'Moved',
        'Lent',
        'Parcel',
        'Keep ready in cash',
        '৳\u200A1,290',
        'From',
        'Daraz',
        'Arrives',
        'Thu 24 Dec',
        'For',
        'Shopping',
        'It joins the ledger when you tap Paid. Until then it only shows in '
            'Coming up.',
        '1',
        '2',
        '3',
        '4',
        '5',
        '6',
        '7',
        '8',
        '9',
        '.',
        '0',
        'Save parcel',
      ]) {
        expect(find.text(words), findsOneWidget, reason: words);
      }
      // Every key of the pad can be reached: none is under the button.
      final button = tester.getRect(find.text('Save parcel'));
      for (final key in ['.', '0']) {
        expect(tester.getRect(find.text(key)).bottom, lessThan(button.top));
      }
      expect(button.bottom, lessThan(892));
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

      await tapAndSettle(tester, store, find.text('Save, 2 to go'));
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

        await tapAndSettle(
          tester,
          store,
          find.text(kind == 'parcel' ? 'Save parcel' : 'Save'),
        );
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
      await tapAndSettle(tester, store, find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.text('Chaldal Groceries'), findsOneWidget);
      // Edit keeps the message.
      expect(find.text('The message'), findsOneWidget);
      expect(find.textContaining('DLM6KL10MN', findRichText: true),
          findsAtLeastNWidgets(1));
      expect(
        find.textContaining('Payment Tk 460.00 to CHALDAL successful',
            findRichText: true),
        findsOneWidget,
      );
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

      // Hold a row for delete, split and change kind (05-design.md, 06).
      await tester.longPress(find.text('Chaldal'));
      await tester.pumpAndSettle();
      expect(find.text('Change kind'), findsOneWidget);
      expect(find.text('Split'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);

      await tapAndSettle(tester, store, find.text('Delete'));
      await tester.pumpAndSettle();

      expect(store.entries.length, beforeCount - 1);
      expect(find.text('Undo'), findsOneWidget);
      // A delete shows Undo for 6 seconds.
      expect(
        tester.widget<SnackBar>(find.byType(SnackBar)).duration,
        const Duration(seconds: 6),
      );

      await tapAndSettle(tester, store, find.text('Undo'));
      await tester.pumpAndSettle();

      expect(store.entries.length, beforeCount);
    });

    testWidgets('split an entry from the hold menu: the parts add up and the balances stay',
        (tester) async {
      _setPhoneSize(tester);
      final store = await _openDemoStore(tester);
      final fixture = jsonDecode(
        File('handover/data/demo-month.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final expected = fixture['expect'] as Map<String, dynamic>;
      final beforeCount = store.entries.length;
      final chaldal = store.entries.firstWhere((e) => e.party == 'CHALDAL');
      expect(chaldal.amountMinor, 46000);
      final gapsBefore = store.computedChecks
          .where((c) => c.state == 'open')
          .map((c) => c.gapMinor)
          .toList();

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

      await tester.longPress(find.text('Chaldal'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Split'));
      await tester.pumpAndSettle();
      expect(find.text('Split this entry'), findsOneWidget);
      expect(find.text('The rest, 460.00, stays as Groceries'), findsOneWidget);

      // A part as large as the entry is refused.
      await tester.enterText(find.byType(TextField), '460');
      await tester.pumpAndSettle();
      expect(find.text('The part must be less than 460.00'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '160');
      await tester.pumpAndSettle();
      expect(find.text('The rest, 300.00, stays as Groceries'), findsOneWidget);
      await tester.tap(find.text('Health'));
      await tester.pumpAndSettle();
      await tapAndSettle(tester, store, find.widgetWithText(LedgerButton, 'Split'));
      await tester.pumpAndSettle();

      // The parent stops counting, and its two parts add up to it exactly.
      expect(store.entries.length, beforeCount + 1);
      final parts =
          store.entries.where((e) => e.parentId == chaldal.id).toList();
      expect(parts, hasLength(2));
      expect(parts.map((e) => e.amountMinor).reduce((a, b) => a + b), 46000);
      expect(
        parts.map((e) => '${e.category} ${e.amountMinor}').toSet(),
        {'Health 16000', 'Groceries 30000'},
      );
      expect(find.text('Chaldal'), findsNWidgets(2));
      expect(find.text('Health, bKash'), findsOneWidget);
      expect(find.text('160.00'), findsOneWidget);
      expect(find.text('300.00'), findsOneWidget);

      // Nothing about the money changed: every balance, the total and the
      // one open gap are what the fixture expects.
      final balances = expected['balancesMinor'] as Map<String, dynamic>;
      for (final acc in store.activeAccounts) {
        if (balances.containsKey(acc.name)) {
          expect(store.accountBalanceMinor(acc), balances[acc.name],
              reason: acc.name);
        }
      }
      expect(store.totalBalanceMinor, expected['youHaveMinor']);
      expect(
        store.computedChecks
            .where((c) => c.state == 'open')
            .map((c) => c.gapMinor)
            .toList(),
        gapsBefore,
      );
      expect(gapsBefore, [(expected['gap'] as Map<String, dynamic>)['amountMinor']]);
    });
  });

  // 05, screen 06: "Hold a row for delete, split and change kind." The sheet
  // is not drawn, so it is built from Review's parts: the kinds that go the
  // same way as the money, and the other account for a move.
  group('Change kind, from the ledger\'s hold menu', () {
    testWidgets('money out is offered the kinds for money out, and saves',
        (tester) async {
      _setPhoneSize(tester);
      final store = await _openDemoStore(tester);
      // 1,180.00 in cash, typed by hand on 20 December.
      final before = store.entries.firstWhere((e) => e.party == 'Kacchi Bhai');
      expect(before.kind, EntryKind.spend);
      expect(before.amountMinor, 118000);
      final total = store.totalBalanceMinor;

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

      await tester.longPress(find.text('Kacchi Bhai'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change kind'));
      await tester.pumpAndSettle();

      Finder inSheet(String label) => find.descendant(
            of: find.byType(BottomSheet),
            matching: find.widgetWithText(LedgerChip, label),
          );
      for (final label in ['Spending', 'Moved', 'Lent', 'Saving']) {
        expect(inSheet(label), findsOneWidget, reason: label);
      }
      // Money that went out cannot be made into money that came in.
      for (final label in ['Income', 'Paid back', 'Borrowed']) {
        expect(inSheet(label), findsNothing, reason: label);
      }
      expect(tester.widget<LedgerChip>(inSheet('Spending')).selected, isTrue);

      await tester.tap(inSheet('Lent'));
      await tester.pumpAndSettle();
      await tapAndSettle(tester, store, find.text('Save'));

      final after = store.entries.firstWhere((e) => e.id == before.id);
      expect(after.kind, EntryKind.lent);
      expect(after.amountMinor, 118000);
      expect(after.accountId, before.accountId);
      expect(after.toAccountId, isNull);
      // Lent has no spending category, and it is lent to somebody.
      expect(after.category, isNull);
      final person = store.people.firstWhere((p) => p.id == after.personId);
      expect(person.name, 'Kacchi Bhai');
      // The same money left the same account.
      expect(store.totalBalanceMinor, total);
    });

    testWidgets('money in is never offered "Spending", and a move keeps its way',
        (tester) async {
      _setPhoneSize(tester);
      final store = await _openDemoStore(tester);
      // "credited (Fund Transfer) by Tk12,500.00" on 17 December.
      final before = store.entries.firstWhere(
        (e) => e.kind == EntryKind.income && e.amountMinor == 1250000,
      );
      final bank = store.accounts.firstWhere((a) => a.id == before.accountId);
      final cash = store.accounts.firstWhere((a) => a.type == AccountType.cash);
      final total = store.totalBalanceMinor;
      final bankBalance = store.accountBalanceMinor(bank);
      final cashBalance = store.accountBalanceMinor(cash);

      final offered = await tester.runAsync(() => store.kindsFor(before));
      expect(offered, [
        EntryKind.income,
        EntryKind.move,
        EntryKind.paidBack,
        EntryKind.borrowed,
      ]);

      // It was the user's own money, from cash.
      await tester.runAsync(() => store.changeEntryKind(
            before,
            EntryKind.move,
            otherAccountId: cash.id,
          ));
      final moved = store.entries.firstWhere((e) => e.id == before.id);
      expect(moved.kind, EntryKind.move);
      expect(moved.accountId, cash.id);
      expect(moved.toAccountId, bank.id);
      // The bank holds what it held. The cash is 12,500.00 less, and so is
      // the total: the money did not come from outside.
      expect(store.accountBalanceMinor(bank), bankBalance);
      expect(store.accountBalanceMinor(cash), cashBalance - 1250000);
      expect(store.totalBalanceMinor, total - 1250000);

      // Its message is the bank's, so it is still money that came in.
      expect(await tester.runAsync(() => store.entryCameIn(moved)), isTrue);
      expect(await tester.runAsync(() => store.kindsFor(moved)), offered);

      await tester.runAsync(
        () => store.changeEntryKind(moved, EntryKind.income),
      );
      final back = store.entries.firstWhere((e) => e.id == before.id);
      expect(back.kind, EntryKind.income);
      expect(back.accountId, bank.id);
      expect(back.toAccountId, isNull);
      expect(store.accountBalanceMinor(cash), cashBalance);
      expect(store.totalBalanceMinor, total);
    });

    testWidgets('spending changed to a move reaches the other account',
        (tester) async {
      _setPhoneSize(tester);
      final store = await _openDemoStore(tester);
      // "Payment Tk 460.00 to CHALDAL successful", from the wallet.
      final before = store.entries.firstWhere(
        (e) => e.kind == EntryKind.spend && e.amountMinor == 46000,
      );
      final wallet = store.accounts.firstWhere((a) => a.id == before.accountId);
      final cash = store.accounts.firstWhere((a) => a.type == AccountType.cash);
      final total = store.totalBalanceMinor;
      final walletBalance = store.accountBalanceMinor(wallet);
      final cashBalance = store.accountBalanceMinor(cash);

      await tester.runAsync(() => store.changeEntryKind(
            before,
            EntryKind.move,
            otherAccountId: cash.id,
          ));
      final moved = store.entries.firstWhere((e) => e.id == before.id);
      expect(moved.kind, EntryKind.move);
      expect(moved.accountId, wallet.id);
      expect(moved.toAccountId, cash.id);
      expect(moved.category, isNull);
      // The wallet stands at what its messages print. The cash is 460.00
      // more: the money was moved, not spent.
      expect(store.accountBalanceMinor(wallet), walletBalance);
      expect(store.accountBalanceMinor(cash), cashBalance + 46000);
      expect(store.totalBalanceMinor, total + 46000);
      expect(await tester.runAsync(() => store.entryCameIn(moved)), isFalse);
    });
  });
}
