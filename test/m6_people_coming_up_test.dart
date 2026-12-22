import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:bengal_ledger/app/format.dart';
import 'package:bengal_ledger/app/ledger_store.dart';
import 'package:bengal_ledger/app/strings.dart';
import 'package:bengal_ledger/app/theme.dart';
import 'package:bengal_ledger/data/models.dart';
import 'package:bengal_ledger/ledger/dues.dart';
import 'package:bengal_ledger/ledger/recurring.dart';
import 'package:bengal_ledger/ledger/totals.dart';
import 'package:bengal_ledger/platform/messages_app.dart';
import 'package:bengal_ledger/screens/coming_up_screen.dart';
import 'package:bengal_ledger/screens/people_screen.dart';
import 'package:bengal_ledger/screens/person_screen.dart';
import 'package:bengal_ledger/widgets/parts.dart';
import 'support/settle.dart';

Future<LedgerStore> _openDemoStore(WidgetTester tester) async {
  final store = LedgerStore();
  final raw = File('handover/data/demo-month.json').readAsStringSync();
  await tester.runAsync(() => store.init(demo: true, demoJsonOverride: raw));
  addTearDown(() => tester.runAsync(store.disposeStore));
  return store;
}

Map<String, dynamic> _expect() {
  final raw = File('handover/data/demo-month.json').readAsStringSync();
  return (jsonDecode(raw) as Map<String, dynamic>)['expect']
      as Map<String, dynamic>;
}

/// An amount the way Bangladesh groups it: 1,08,000.00.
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

List<ComingUpItem> _comingUp(LedgerStore store) => RecurringEngine.buildComingUp(
      entries: store.entries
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
                source: e.source,
              ))
          .toList(),
      storedPlans: store.plans
          .map((pl) => StoredPlanInput(
                id: pl.id!,
                party: pl.party,
                category: pl.category,
                kind: pl.kind,
                amountMinor: pl.amountMinor,
                amountVaries: pl.amountVaries,
                rhythm: pl.rhythm,
                nextAtMs: pl.nextAt,
                state: pl.state,
                source: pl.source,
              ))
          .toList(),
      currency: 'BDT',
      now: store.now,
      totalBalanceMinor: store.totalBalanceMinor,
    );

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('M6 People, dues, and coming up', () {
    test('demo-month.json duesNetMinor and comingUp match expect exactly', () async {
      final raw = File('handover/data/demo-month.json').readAsStringSync();
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final exp = data['expect'] as Map<String, dynamic>;

      final store = LedgerStore();
      await store.init(demo: true, demoJsonOverride: raw);
      try {
        final entryRecs = store.entries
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
                  source: e.source,
                ))
            .toList();

        // Dues check
        final dues = DuesEngine.compute(
          entries: entryRecs,
          people: store.people
              .map((p) => PersonRecord(id: p.id!, name: p.name, number: p.number))
              .toList(),
          currency: 'BDT',
          now: store.now,
        );
        expect(dues.netMinor, exp['duesNetMinor']);

        // Coming up check
        final comingUp = RecurringEngine.buildComingUp(
          entries: entryRecs,
          storedPlans: store.plans
              .map((pl) => StoredPlanInput(
                    id: pl.id!,
                    party: pl.party,
                    category: pl.category,
                    kind: pl.kind,
                    amountMinor: pl.amountMinor,
                    amountVaries: pl.amountVaries,
                    rhythm: pl.rhythm,
                    nextAtMs: pl.nextAt,
                    state: pl.state,
                    source: pl.source,
                  ))
              .toList(),
          currency: 'BDT',
          now: store.now,
          totalBalanceMinor: store.totalBalanceMinor,
        );

        final expComing = (exp['comingUp'] as List<dynamic>).cast<Map<String, dynamic>>();
        expect(comingUp.length, expComing.length);
        for (int i = 0; i < expComing.length; i++) {
          expect(comingUp[i].isoDate, expComing[i]['date'], reason: 'item $i date');
          expect(comingUp[i].party, expComing[i]['party'], reason: 'item $i party');
          expect(comingUp[i].amountMinor, expComing[i]['amountMinor'], reason: 'item $i amount');
          expect(comingUp[i].leftAfterMinor, expComing[i]['leftAfterMinor'], reason: 'item $i leftAfter');
        }
        expect(comingUp.last.leftAfterMinor, exp['leftAfterComingUpMinor']);
      } finally {
        await store.disposeStore();
      }
    });

    test('loan paid back in two parts settles to zero', () {
      final now = DateTime.utc(2026, 12, 22);
      final entries = [
        EntryRecord(id: 1, kind: 'lent', amountMinor: 300000, currency: 'BDT', accountId: 1, party: 'Sadia', occurredAtMs: DateTime.utc(2026, 12, 1).millisecondsSinceEpoch, source: 'sms'),
        EntryRecord(id: 2, kind: 'paid_back', amountMinor: 120000, currency: 'BDT', accountId: 1, party: 'Sadia', occurredAtMs: DateTime.utc(2026, 12, 10).millisecondsSinceEpoch, source: 'sms'),
      ];
      var dues = DuesEngine.compute(entries: entries, people: const [], currency: 'BDT', now: now);
      expect(dues.owedToYouMinor, 180000);

      entries.add(EntryRecord(id: 3, kind: 'paid_back', amountMinor: 180000, currency: 'BDT', accountId: 1, party: 'Sadia', occurredAtMs: DateTime.utc(2026, 12, 20).millisecondsSinceEpoch, source: 'sms'));
      dues = DuesEngine.compute(entries: entries, people: const [], currency: 'BDT', now: now);
      expect(dues.owedToYouMinor, 0);
      expect(dues.openDues, isEmpty);
    });

    test('shop tab raises youOwe without touching account balance until repaid', () {
      const cash = AccountInfo(id: 1, name: 'Cash', type: 'cash', currency: 'BDT', state: 'active', openingMinor: 100000);
      final entries = [
        EntryRecord(id: 1, kind: 'borrowed', amountMinor: 45000, currency: 'BDT', accountId: null, party: 'Corner Shop', occurredAtMs: DateTime.utc(2026, 12, 15).millisecondsSinceEpoch, source: 'hand'),
      ];
      expect(computeAccountBalance(account: cash, entries: entries, printedMessages: const []), 100000);
      var dues = DuesEngine.compute(entries: entries, people: const [], currency: 'BDT', now: DateTime.utc(2026, 12, 22));
      expect(dues.youOweMinor, 45000);

      // Repay from Cash
      entries.add(EntryRecord(id: 2, kind: 'repaid', amountMinor: 45000, currency: 'BDT', accountId: 1, party: 'Corner Shop', occurredAtMs: DateTime.utc(2026, 12, 20).millisecondsSinceEpoch, source: 'hand'));
      expect(computeAccountBalance(account: cash, entries: entries, printedMessages: const []), 55000);
      dues = DuesEngine.compute(entries: entries, people: const [], currency: 'BDT', now: DateTime.utc(2026, 12, 22));
      expect(dues.youOweMinor, 0);
    });

    test('plan whose day drifts by 2 is detected; plan 10+ days late is dropped', () {
      final drifting = [
        EntryRecord(id: 1, kind: 'spend', amountMinor: 100000, currency: 'BDT', accountId: 1, party: 'WASA', category: 'Bills', occurredAtMs: DateTime(2026, 10, 5).millisecondsSinceEpoch, source: 'sms'),
        EntryRecord(id: 2, kind: 'spend', amountMinor: 100000, currency: 'BDT', accountId: 1, party: 'WASA', category: 'Bills', occurredAtMs: DateTime(2026, 11, 7).millisecondsSinceEpoch, source: 'sms'),
        EntryRecord(id: 3, kind: 'spend', amountMinor: 100000, currency: 'BDT', accountId: 1, party: 'WASA', category: 'Bills', occurredAtMs: DateTime(2026, 12, 6).millisecondsSinceEpoch, source: 'sms'),
      ];
      final found = RecurringEngine.buildComingUp(
        entries: drifting,
        storedPlans: const [],
        currency: 'BDT',
        now: DateTime(2026, 12, 22),
        totalBalanceMinor: 500000,
      );
      expect(found, hasLength(1));
      expect(found.first.party, 'WASA');
      expect(found.first.isoDate, '2027-01-06');

      // Stopped plan: expected on 6 Jan 2027, now it is 20 Jan 2027 (14 days late -> dropped)
      final stopped = RecurringEngine.buildComingUp(
        entries: drifting,
        storedPlans: const [],
        currency: 'BDT',
        now: DateTime(2027, 1, 20),
        totalBalanceMinor: 500000,
      );
      expect(stopped, isEmpty);
    });

    test('an age is counted in days of the calendar, as on screen 11', () {
      // Lent at 9:10 in the evening of the 8th, read at 9:30 in the morning
      // of the 22nd: the drawing says 14 days.
      final dues = DuesEngine.compute(
        entries: [
          EntryRecord(id: 1, kind: 'lent', amountMinor: 250000, currency: 'BDT', accountId: 1, party: 'Nadia', occurredAtMs: DateTime(2026, 12, 8, 21, 10).millisecondsSinceEpoch, source: 'sms'),
          EntryRecord(id: 2, kind: 'borrowed', amountMinor: 86000, currency: 'BDT', accountId: null, party: 'Karim Store', occurredAtMs: DateTime(2026, 12, 17, 12).millisecondsSinceEpoch, source: 'hand'),
        ],
        people: const [],
        currency: 'BDT',
        now: DateTime(2026, 12, 22, 9, 30),
      );
      final nadia = dues.openDues.firstWhere((d) => d.party == 'Nadia');
      final shop = dues.openDues.firstWhere((d) => d.party == 'Karim Store');
      expect(nadia.ageDays, 14);
      expect(shop.ageDays, 5);
    });

    test('a recharge of a number is not a payment to a person, and a payment under a category goes to the person kept for it', () {
      int at(int month, int day) => DateTime(2026, month, day, 9).millisecondsSinceEpoch;
      final dues = DuesEngine.compute(
        entries: [
          EntryRecord(id: 1, kind: 'spend', amountMinor: 40000, currency: 'BDT', accountId: 1, party: '01700****01', category: 'Phone', occurredAtMs: at(12, 9), source: 'sms'),
          EntryRecord(id: 2, kind: 'spend', amountMinor: 50000, currency: 'BDT', accountId: 1, party: '01612****66', category: 'Shopping', occurredAtMs: at(9, 16), source: 'sms'),
          EntryRecord(id: 3, kind: 'spend', amountMinor: 1800000, currency: 'BDT', accountId: 1, party: 'Rent', category: 'Rent', occurredAtMs: at(11, 2), source: 'sms'),
          EntryRecord(id: 4, kind: 'spend', amountMinor: 1800000, currency: 'BDT', accountId: 1, party: 'Rent', category: 'Rent', occurredAtMs: at(12, 2), source: 'sms'),
        ],
        people: const [PersonRecord(id: 7, name: 'Landlord', category: 'Rent')],
        currency: 'BDT',
        now: DateTime(2026, 12, 22, 9, 30),
      );
      expect(dues.everyone.map((p) => p.name), ['Landlord', '01612****66']);
      final landlord = dues.everyone.first;
      expect(landlord.youPaidMinor, 3600000);
      expect(landlord.spendCount, 2);
      expect(landlord.topCategory, 'Rent');
      expect(landlord.entryIds, [3, 4]);
      expect(dues.everyone.last.named, isFalse);
      // The ledger began on 16 September, which is later than 1 January.
      expect(DateTime.fromMillisecondsSinceEpoch(dues.sinceMs).month, 9);
    });

    test('a payment the user changed takes the place of the one found, until it is paid', () {
      List<EntryRecord> rent(List<DateTime> days) => [
            for (int i = 0; i < days.length; i++)
              EntryRecord(id: i + 1, kind: 'spend', amountMinor: 1800000, currency: 'BDT', accountId: 1, party: 'Rent', category: 'Rent', occurredAtMs: days[i].millisecondsSinceEpoch, source: 'sms'),
          ];
      final paid = [DateTime(2026, 10, 2), DateTime(2026, 11, 2), DateTime(2026, 12, 2)];
      final changed = StoredPlanInput(
        id: 9,
        party: 'Rent',
        category: 'Rent',
        kind: 'spend',
        amountMinor: 1900000,
        rhythm: RecurringEngine.changedRhythm,
        nextAtMs: DateTime(2027, 1, 5).millisecondsSinceEpoch,
        state: 'active',
        source: 'found',
      );

      var found = RecurringEngine.buildComingUp(
        entries: rent(paid),
        storedPlans: [changed],
        currency: 'BDT',
        now: DateTime(2026, 12, 22),
        totalBalanceMinor: 5000000,
      );
      expect(found, hasLength(1));
      expect(found.single.isoDate, '2027-01-05');
      expect(found.single.amountMinor, 1900000);
      expect(found.single.basis, 'changed');
      expect(found.single.planId, 9);
      expect(found.single.leftAfterMinor, 3100000);

      // Paid on 4 January: the change has done its work, and the next one
      // is found from the entries again.
      found = RecurringEngine.buildComingUp(
        entries: rent([...paid, DateTime(2027, 1, 4)]),
        storedPlans: [changed],
        currency: 'BDT',
        now: DateTime(2027, 1, 6),
        totalBalanceMinor: 5000000,
      );
      expect(found, hasLength(1));
      expect(found.single.basis, 'monthly');
      expect(found.single.date.month, 2);
      expect(found.single.amountMinor, 1800000);

      // Paused: it is not counted at all.
      found = RecurringEngine.buildComingUp(
        entries: rent(paid),
        storedPlans: [
          StoredPlanInput(id: 9, party: 'Rent', kind: 'spend', amountMinor: 1800000, rhythm: 'monthly', nextAtMs: DateTime(2027, 1, 2).millisecondsSinceEpoch, state: 'paused', source: 'found'),
        ],
        currency: 'BDT',
        now: DateTime(2026, 12, 22),
        totalBalanceMinor: 5000000,
      );
      expect(found, isEmpty);
    });

    test('a recharge is known by the days between two of them', () async {
      final raw = File('handover/data/demo-month.json').readAsStringSync();
      final store = LedgerStore();
      await store.init(demo: true, demoJsonOverride: raw);
      try {
        final items = _comingUp(store);
        final recharge = items.firstWhere((i) => i.party == 'Recharge');
        expect(recharge.basis, 'every_days');
        // The 9th of every month since July: 30 or 31 days apart.
        expect(recharge.basisCount, inInclusiveRange(30, 31));
        final rent = items.firstWhere((i) => i.party == 'Rent');
        expect(rent.basis, 'monthly');
        expect(rent.basisDay, 2);
        expect(rent.basisCount, 6);
      } finally {
        await store.disposeStore();
      }
    });
  });

  group('M6 screens as drawn', () {
    testWidgets('11 People: words, figures and order of handover/screens/11-people.png, and a bare number is named', (tester) async {
      _setPhoneSize(tester);
      final store = await _openDemoStore(tester);
      final exp = _expect();
      final opened = <String>[];

      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s11'),
        theme: LedgerTheme.light(),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: store,
            builder: (_, __) => PeopleScreen(
              store: store,
              onOpenPerson: (p) => opened.add('person ${p.name}'),
              onOpenComingUp: () => opened.add('coming up'),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('People'), findsOneWidget);
      expect(find.byTooltip('Search'), findsOneWidget);
      expect(find.text('Owed to you, after what you owe'), findsOneWidget);
      expect(
        find.text('৳\u200A${_plain(exp['duesNetMinor'] as int)}', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.text('2,500.00 owed to you, 860.00 you owe', findRichText: true),
        findsOneWidget,
      );
      for (final words in [
        'Open',
        'Age',
        'Amount',
        'Owes you, lent 8 Dec',
        '14 days',
        '2,500.00',
        'Karim Store',
        'You owe, since 17 Dec',
        '5 days',
        '860.00',
        'Everyone, since July',
        'You paid',
        'You got',
        'Landlord',
        'Rent, 6 payments',
        '1,08,000.00',
        'Studio North',
        'Income, 3 payments',
        '40,000.00',
        'Ma',
        'Family, 6 payments',
        '12,000.00',
        'Rafi',
        'Paid you back 7 Dec',
        '5,000.00',
        'Lent, 2 times',
        '3,500.00',
        '1,000.00',
        '01612****66',
        'Not named yet, 3 payments',
        '1,450.00',
      ]) {
        expect(find.text(words), findsOneWidget, reason: words);
      }
      // Nadia has something open and is one of everyone.
      expect(find.text('Nadia'), findsNWidgets(2));
      // Nothing paid or nothing got is written as a quiet 0.00.
      expect(find.text('0.00'), findsNWidgets(5));
      // A recharge goes to a phone, not to a person.
      expect(find.text('01700****01'), findsNothing);

      // Everyone, largest first.
      double top(String words) => tester.getTopLeft(find.text(words).last).dy;
      final order = ['Landlord', 'Studio North', 'Ma', 'Rafi', 'Nadia', '01612****66'];
      for (int i = 1; i < order.length; i++) {
        expect(top(order[i - 1]), lessThan(top(order[i])), reason: order[i]);
      }
      expect(top('Karim Store'), lessThan(top('Everyone, since July')));

      await expectLater(
        find.byType(PeopleScreen),
        matchesGoldenFile('goldens/11_people.png'),
      );

      await tester.tap(find.text('Landlord'));
      await tester.tap(find.text('Karim Store'));
      await tester.tap(find.text('Coming up'));
      expect(opened, ['person Landlord', 'person Karim Store', 'coming up']);

      // Search by a name or a number.
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'nad');
      await tester.pumpAndSettle();
      expect(find.text('Landlord'), findsNothing);
      expect(find.text('Karim Store'), findsNothing);
      expect(find.text('Nadia'), findsNWidgets(2));
      await tester.enterText(find.byType(TextField), '0161');
      await tester.pumpAndSettle();
      expect(find.text('01612****66'), findsOneWidget);
      expect(find.text('Nadia'), findsNothing);
      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pumpAndSettle();
      expect(find.text('No one by that name or number'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Landlord'), findsOneWidget);

      // Tap a bare number to name it.
      await tester.tap(find.text('01612****66'));
      await tester.pumpAndSettle();
      expect(find.text('Name this number'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), 'Tailor');
      await tapAndSettle(tester, store, find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Tailor'), findsOneWidget);
      expect(find.text('01612****66'), findsNothing);
      expect(find.text('Shopping, 3 payments'), findsOneWidget);
      expect(find.text('1,450.00'), findsOneWidget);
      final tailor = store.people.firstWhere((p) => p.name == 'Tailor');
      expect(tailor.number, '01612****66');
    });

    testWidgets('12 Person: words and figures of handover/screens/12-person.png, the reminder and Paid back', (tester) async {
      _setPhoneSize(tester);
      final store = await _openDemoStore(tester);
      final exp = _expect();
      final messages = _FakeMessagesApp();
      final openedEntries = <LedgerEntry>[];

      final nadia = store.people.firstWhere((p) => p.name == 'Nadia');
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s12'),
        theme: LedgerTheme.light(),
        home: PersonScreen(
          store: store,
          person: PersonActivity(
            personId: nadia.id,
            name: nadia.name,
            number: nadia.number,
            youPaidMinor: 350000,
            youGotMinor: 100000,
            openOwedToYouMinor: 250000,
            openYouOweMinor: 0,
          ),
          onOpenEntry: openedEntries.add,
          messagesApp: messages,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Back'), findsOneWidget);
      expect(find.byTooltip('More'), findsOneWidget);
      expect(find.text('৳\u200A2,500.00', findRichText: true), findsOneWidget);
      for (final words in [
        'Nadia',
        'Owes you',
        'Lent on Tue 8 Dec from bKash',
        'Closes when they pay you back',
        'When money arrives from 01912****77, the ledger asks if it settles this.',
        'Between you',
        '8 Dec 2026, bKash, charge 5.00',
        '2,500.00',
        '2 Nov 2026, Nagad',
        '+1,000.00',
        '14 Oct 2026, cash',
        '1,000.00',
        'Number',
        '01912****77',
        'New payments count as',
        'Ask me',
        'Write a reminder',
      ]) {
        expect(find.text(words), findsOneWidget, reason: words);
      }
      expect(find.text('Lent'), findsNWidgets(2));
      // A row of the history, and the button at the foot.
      expect(find.text('Paid back'), findsNWidgets(2));

      await expectLater(
        find.byType(PersonScreen),
        matchesGoldenFile('goldens/12_person.png'),
      );

      // The reminder is handed to the phone's messages app. The app sends
      // nothing itself.
      await tester.tap(find.text('Write a reminder'));
      await tester.pumpAndSettle();
      expect(messages.texts, [
        'Hi Nadia, a reminder about the 2,500.00 taka from 8 December.',
      ]);

      await tester.tap(find.text('8 Dec 2026, bKash, charge 5.00'));
      expect(openedEntries, hasLength(1));
      expect(openedEntries.single.amountMinor, 250000);
      expect(openedEntries.single.kind, 'lent');

      // Paid back, into cash: nothing is open after it.
      final before = store.entries.length;
      await tester.tap(find.widgetWithText(LedgerButton, 'Paid back'));
      await tester.pumpAndSettle();
      expect(find.text('Nadia paid you back'), findsOneWidget);
      await tapAndSettle(tester, store, find.text('Save'));
      await tester.pumpAndSettle();
      expect(store.entries.length, before + 1);
      final back = store.entries.firstWhere(
        (e) => e.kind == 'paid_back' && e.amountMinor == 250000,
      );
      expect(back.personId, nadia.id);
      expect(store.totalBalanceMinor, (exp['youHaveMinor'] as int) + 250000);
      expect(find.text('Nothing open'), findsOneWidget);
      expect(find.text('Write a reminder'), findsNothing);
      expect(find.text('Paid back'), findsNWidgets(2));
    });

    testWidgets('13 Coming up: words and figures of handover/screens/13-coming-up.png, the hold menu and Paid', (tester) async {
      _setPhoneSize(tester);
      final store = await _openDemoStore(tester);
      final exp = _expect();
      final coming = (exp['comingUp'] as List<dynamic>).cast<Map<String, dynamic>>();
      final left = exp['leftAfterComingUpMinor'] as int;
      final now = exp['youHaveMinor'] as int;
      final sum = coming.fold<int>(0, (a, c) => a + (c['amountMinor'] as int));
      var added = 0;

      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s13'),
        theme: LedgerTheme.light(),
        home: ComingUpScreen(store: store, onAdd: () => added++),
      ));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Back'), findsOneWidget);
      expect(find.byTooltip('Add a payment'), findsOneWidget);
      expect(find.text('Coming up'), findsOneWidget);
      expect(find.text('About what is left on 15 January'), findsOneWidget);
      expect(find.text('৳\u200A${_plain(left)}', findRichText: true), findsOneWidget);
      expect(
        find.text('${_plain(now)} now, less ${_plain(sum)} coming up', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('Payment'), findsOneWidget);
      expect(find.text('Amount, left after'), findsOneWidget);

      // The day, the month, the name, how the app knows, and the amount, as
      // drawn. What is left after each comes from the fixture.
      const drawn = [
        ('24', 'Dec', 'Daraz parcel', 'Cash on delivery, added by you', '1,290.00'),
        ('2', 'Jan', 'Rent', '2nd of the month, last 6 months', '18,000.00'),
        ('3', 'Jan', 'DESCO', 'Around the 3rd, amount changes', 'about 2,900.00'),
        ('9', 'Jan', 'Recharge', 'Every 30 days or so', '400.00'),
        ('13', 'Jan', 'Link3', '13th of the month, last 6 months', '1,050.00'),
        ('15', 'Jan', 'DPS', '15th of the month, saving', '5,000.00'),
      ];
      expect(drawn.length, coming.length);
      for (int i = 0; i < drawn.length; i++) {
        final (day, month, party, how, amount) = drawn[i];
        expect(party, coming[i]['party']);
        expect(find.text(party), findsOneWidget, reason: party);
        expect(find.text(how), findsOneWidget, reason: how);
        expect(find.text(amount), findsOneWidget, reason: amount);
        expect(
          find.text(_plain(coming[i]['leftAfterMinor'] as int)),
          findsOneWidget,
          reason: '$party left after',
        );
        // The day stands at the left of its row.
        final row = tester.getTopLeft(find.text(party)).dy;
        final dayAt = tester.getTopLeft(find.text(day)).dy;
        expect((dayAt - row).abs(), lessThan(12), reason: 'day of $party');
        expect(month, anyOf('Dec', 'Jan'));
      }
      expect(find.text('Dec'), findsOneWidget);
      expect(find.text('Jan'), findsNWidgets(5));
      expect(
        find.text('Your next salary is not counted until it arrives.'),
        findsOneWidget,
      );
      // The parcel comes on the 24th. Today is the 22nd: no button yet.
      expect(find.text('Paid'), findsNothing);

      await expectLater(
        find.byType(ComingUpScreen),
        matchesGoldenFile('goldens/13_coming_up.png'),
      );

      await tester.tap(find.byTooltip('Add a payment'));
      expect(added, 1);

      var reloadsSeen = store.reloadsDone;
      Future<void> settle() async {
        await untilReloaded(tester, store, since: reloadsSeen);
        reloadsSeen = store.reloadsDone;
      }

      // Hold to pause: the rent is not counted, and waits under "Paused".
      await tester.longPress(find.text('Rent'));
      await tester.pumpAndSettle();
      expect(find.text('Pause'), findsOneWidget);
      expect(find.text('Change the date or amount'), findsOneWidget);
      expect(find.text('Remove'), findsOneWidget);
      await tester.tap(find.text('Pause'));
      await settle();
      expect(
        find.text('৳\u200A${_plain(left + 1800000)}', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('Paused'), findsOneWidget);
      expect(find.text('2nd of the month, last 6 months'), findsNothing);
      await tester.longPress(find.text('Rent'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Resume'));
      await settle();
      expect(find.text('৳\u200A${_plain(left)}', findRichText: true), findsOneWidget);
      expect(find.text('2nd of the month, last 6 months'), findsOneWidget);
      expect(find.text('Paused'), findsNothing);

      // Hold to change the amount: 1,050.00 becomes 1,200.00.
      await tester.longPress(find.text('Link3'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change the date or amount'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '1200');
      await tester.tap(find.text('Save'));
      await settle();
      expect(find.text('1,200.00'), findsOneWidget);
      expect(find.text('Changed by you'), findsOneWidget);
      expect(
        find.text('৳\u200A${_plain(left - 15000)}', findRichText: true),
        findsOneWidget,
      );

      // Hold to remove: it is not expected any more.
      await tester.longPress(find.text('Link3'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await settle();
      expect(find.text('Link3'), findsNothing);
      expect(
        find.text('৳\u200A${_plain(left + 105000)}', findRichText: true),
        findsOneWidget,
      );

      // The day the parcel comes it gets a Paid button, and Paid makes it an
      // entry.
      await tester.runAsync(() async {
        await store.repos!.settings.put(
          'demo_now_ms',
          DateTime(2026, 12, 24, 10).millisecondsSinceEpoch.toString(),
        );
        await store.reload();
      });
      await tester.pumpAndSettle();
      expect(find.text('Paid'), findsOneWidget);
      final beforeEntries = store.entries.length;
      await tester.tap(find.text('Paid'));
      await settle();
      expect(store.entries.length, beforeEntries + 1);
      final parcel = store.entries.firstWhere((e) => e.party == 'Daraz parcel');
      expect(parcel.kind, 'spend');
      expect(parcel.amountMinor, 129000);
      expect(find.text('Daraz parcel'), findsNothing);
    });

    testWidgets('a parcel that comes early is paid from the hold menu', (tester) async {
      _setPhoneSize(tester);
      final store = await _openDemoStore(tester);
      await tester.pumpWidget(MaterialApp(
        theme: LedgerTheme.light(),
        home: ComingUpScreen(store: store),
      ));
      await tester.pumpAndSettle();
      final beforeEntries = store.entries.length;
      await tester.longPress(find.text('Daraz parcel'));
      await tester.pumpAndSettle();
      await tapAndSettle(tester, store, find.text('Paid'));
      await tester.pumpAndSettle();
      expect(store.entries.length, beforeEntries + 1);
      expect(find.text('Daraz parcel'), findsNothing);
    });

    testWidgets('11, 12 and 13 in Bangla, dark, at the usual and at twice the text size: every word fits', (tester) async {
      _setPhoneSize(tester);
      final store = await _openDemoStore(tester);
      await tester.runAsync(() => store.setLanguage('bn'));
      const bn = AppStrings.bn;
      final messages = _FakeMessagesApp();
      final nadia = store.people.firstWhere((p) => p.name == 'Nadia');

      Widget at(double scale, Widget child) => MaterialApp(
            key: UniqueKey(),
            theme: LedgerTheme.dark(),
            builder: (context, app) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: app!,
            ),
            home: child,
          );

      // At twice the size a list is longer than the screen: a row is built
      // once it is scrolled to.
      Future<void> see(String words) async {
        final found = find.text(words);
        if (found.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            found,
            160,
            scrollable: find.byType(Scrollable).first,
          );
        }
        expect(found, findsOneWidget, reason: words);
      }

      for (final scale in [1.0, 2.0]) {
        // 11 People. A screen that does not fit throws, and the test fails.
        await tester.pumpWidget(at(
          scale,
          Scaffold(
            body: PeopleScreen(
              store: store,
              onOpenPerson: (_) {},
              onOpenComingUp: () {},
            ),
          ),
        ));
        await tester.pumpAndSettle();
        await see(bn['owed_to_you_net']!);
        await see('১৪ দিন');
        await see('২,৫০০.০০');
        await see('১,০৮,০০০.০০');
        await see('০১৬১২****৬৬');
        // No figure is left in Latin digits.
        expect(find.textContaining(RegExp(r'[0-9]')), findsNothing);

        // 12 Person
        await tester.pumpWidget(at(
          scale,
          PersonScreen(
            store: store,
            person: PersonActivity(
              personId: nadia.id,
              name: nadia.name,
              number: nadia.number,
              youPaidMinor: 0,
              youGotMinor: 0,
              openOwedToYouMinor: 0,
              openYouOweMinor: 0,
            ),
            onOpenEntry: (_) {},
            messagesApp: messages,
          ),
        ));
        await tester.pumpAndSettle();
        await see(bn['owes_you']!);
        await see(bn['between_you']!);
        await see('০১৯১২****৭৭');
        expect(find.textContaining(RegExp(r'[0-9]')), findsNothing);
        await tester.tap(find.text(bn['write_reminder']!));
        await tester.pumpAndSettle();
        // The money word comes from the country's pack.
        expect(messages.texts.last, contains('২,৫০০.০০ টাকা'));
        expect(messages.texts.last, contains('Nadia'));
        expect(messages.texts.last, contains('৮ ডিসেম্বর'));

        // 13 Coming up
        await tester.pumpWidget(at(
          scale,
          ComingUpScreen(store: store, daysCovered: 45, onAdd: () {}),
        ));
        await tester.pumpAndSettle();
        await see(bn['coming_payment_head']!);
        await see(bn['how_parcel']!);
        await see('মাসের ২ তারিখ, গত ৬ মাস');
        await see('প্রায় প্রতি ৩০ দিনে');
        await see('প্রায় ২,৯০০.০০');
        await see('৫৫,১২১.৮০');
        await see(bn['salary_note']!);
        // A name is shown as it was printed. Every figure is in Bangla.
        expect(
          tester
              .widgetList<Text>(find.textContaining(RegExp(r'[0-9]')))
              .map((t) => t.data),
          ['Link3'],
        );
      }
    });
  });

  // Home and Coming up say the same number of days for the same payment:
  // "Sat 9 Jan, about every 30 days" and "Every 30 days or so".
  group('The days between two payments, in words', () {
    test('from 20 days up they are said to the nearest five', () {
      expect(LedgerFormat.roundDays(31), 30);
      expect(LedgerFormat.roundDays(30), 30);
      expect(LedgerFormat.roundDays(28), 30);
      expect(LedgerFormat.roundDays(27), 25);
      expect(LedgerFormat.roundDays(33), 35);
      expect(LedgerFormat.roundDays(60), 60);
    });

    test('a shorter gap is said as it is', () {
      expect(LedgerFormat.roundDays(19), 19);
      expect(LedgerFormat.roundDays(14), 14);
      expect(LedgerFormat.roundDays(7), 7);
    });
  });
}

class _FakeMessagesApp implements MessagesApp {
  final List<String> texts = [];

  @override
  Future<bool> compose({required String body, String? number}) async {
    texts.add(body);
    return true;
  }
}
