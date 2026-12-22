import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:bengal_ledger/app/ledger_store.dart';
import 'package:bengal_ledger/app/theme.dart';
import 'package:bengal_ledger/ledger/dues.dart';
import 'package:bengal_ledger/ledger/recurring.dart';
import 'package:bengal_ledger/ledger/totals.dart';
import 'package:bengal_ledger/screens/coming_up_screen.dart';
import 'package:bengal_ledger/screens/people_screen.dart';
import 'package:bengal_ledger/screens/person_screen.dart';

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

    testWidgets('screens 11, 12, 13 render demo data, goldens match, and Paid converts parcel to entry', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final store = await _openDemoStore(tester);

      // 11 People
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s11'),
        theme: LedgerTheme.light(),
        home: Scaffold(
          body: PeopleScreen(
            store: store,
            onOpenPerson: (_) {},
            onOpenComingUp: () {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.textContaining('1,640'), findsOneWidget);
      expect(find.text('Nadia'), findsAtLeastNWidgets(1));
      expect(find.text('Karim Store'), findsOneWidget);
      await expectLater(
        find.byType(PeopleScreen),
        matchesGoldenFile('goldens/11_people.png'),
      );

      // 12 Person (Nadia)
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
          onOpenEntry: (_) {},
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Nadia'), findsAtLeastNWidgets(1));
      expect(find.text('Write a reminder'), findsOneWidget);
      await expectLater(
        find.byType(PersonScreen),
        matchesGoldenFile('goldens/12_person.png'),
      );

      // 13 Coming up + tap Paid on Daraz parcel
      final beforeEntries = store.entries.length;
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s13'),
        theme: LedgerTheme.light(),
        home: ListenableBuilder(
          listenable: store,
          builder: (_, __) => ComingUpScreen(store: store),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.textContaining('55,121'), findsAtLeastNWidgets(1));
      expect(find.text('Daraz parcel'), findsOneWidget);
      expect(find.text('Paid'), findsOneWidget);
      await expectLater(
        find.byType(ComingUpScreen),
        matchesGoldenFile('goldens/13_coming_up.png'),
      );

      await tester.tap(find.text('Paid'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pumpAndSettle();

      expect(store.entries.length, beforeEntries + 1);
      expect(find.text('Daraz parcel'), findsNothing);
    });
  });
}
