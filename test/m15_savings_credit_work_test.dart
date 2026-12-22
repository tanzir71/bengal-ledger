import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:bengal_ledger/app/ledger_store.dart';
import 'package:bengal_ledger/app/theme.dart';
import 'package:bengal_ledger/data/inbox_sync.dart';
import 'package:bengal_ledger/data/ledger_database.dart';
import 'package:bengal_ledger/data/models.dart';
import 'package:bengal_ledger/data/repositories.dart';
import 'package:bengal_ledger/ledger/totals.dart';
import 'package:bengal_ledger/parsing/message_reader.dart';
import 'package:bengal_ledger/parsing/packs/packs.dart';
import 'package:bengal_ledger/platform/inbox_source.dart';
import 'package:bengal_ledger/screens/home_screen.dart';

import 'support/review_answers.dart';

Future<
    ({
      LedgerStore store,
      SyncReport report,
      Map<String, dynamic> exp,
      int entriesBeforeAnswers,
      int answered,
    })> _loadKenyaWeek() async {
  final marketsJson = jsonDecode(
    File('handover/data/markets.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final kw = marketsJson['kenyaWeek'] as Map<String, dynamic>;
  final opening = kw['opening'] as Map<String, dynamic>;
  final accTypes = kw['accounts'] as Map<String, dynamic>;
  final nowMs = DateTime.parse(kw['now'] as String).millisecondsSinceEpoch;
  final openAtMs = DateTime.parse(opening['at'] as String).millisecondsSinceEpoch;

  final ldb = await LedgerDatabase.openInMemory();
  final repos = LedgerRepositories(ldb);
  await repos.settings.put('primary_pack', 'ke');
  await repos.settings.put('active_packs', 'ke');
  await repos.settings.put('demo_now_ms', nowMs.toString());

  int sort = 1;
  for (final e in accTypes.entries) {
    final name = e.key;
    final type = e.value as String;
    final openBal = (opening[name] as num?)?.toInt() ?? 0;
    await repos.accounts.upsert(Account(
      provider: type == AccountType.cash ? 'cash' : name,
      mask: type == AccountType.cash ? 'cash' : name,
      name: name,
      type: type,
      currency: 'KES',
      state: AccountState.active,
      openingMinor: openBal,
      openingAt: openAtMs,
      sort: sort++,
    ));
  }

  final msgs = (kw['messages'] as List)
      .cast<Map<String, dynamic>>()
      .map((m) => InboxSms(
            sender: m['sender'] as String,
            body: m['body'] as String,
            receivedAtMs: DateTime.parse(m['at'] as String).millisecondsSinceEpoch,
          ))
      .toList();

  final sync = InboxSyncService(
    repos: repos,
    inboxSource: FakeInboxSource(msgs),
    reader: MessageReader(
      primaryPack: PackRegistry.kenya,
      activePacks: [PackRegistry.kenya],
    ),
  );
  final report = await sync.ingestMessages(msgs, nowMs: nowMs);

  // Kenya is a proving pack, so its layouts ask "Is this right?" until three
  // balances in a row agree. M15 loads the week answering each with yes.
  final entriesBeforeAnswers = (await repos.entries.listActive()).length;
  final answered = await answerEveryIsThisRight(sync, repos, nowMs: nowMs);

  final store = LedgerStore();
  await store.init(demo: false, databaseOverride: ldb);
  return (
    store: store,
    report: report,
    exp: kw['expect'] as Map<String, dynamic>,
    entriesBeforeAnswers: entriesBeforeAnswers,
    answered: answered,
  );
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('M15: Savings, credit, work (kenyaWeek & Screen 31)', () {
    test('Every key in kenyaWeek.expect matches exactly and Fuliza shares ref for 2 entries', () async {
      final loaded = await _loadKenyaWeek();
      final store = loaded.store;
      final report = loaded.report;
      final exp = loaded.exp;

      // The week has five messages in the layout for money sent or paid.
      // The first three print balances that follow one another, so the
      // layout proves itself on the third and all five are counted. Every
      // other layout appears once or twice, so its seven messages ask.
      expect(loaded.entriesBeforeAnswers, 5);
      expect(report.waitingCount, 7);
      expect(loaded.answered, 7);
      expect(store.reviewMessages, isEmpty);

      // Account balances
      final expBals = exp['balancesMinor'] as Map<String, dynamic>;
      for (final e in expBals.entries) {
        final acc = store.accounts.firstWhere((a) => a.name == e.key);
        expect(store.accountBalanceMinor(acc), e.value, reason: 'Balance of ${e.key}');
      }

      // Totals
      expect(store.totalBalanceMinor, exp['totalBalanceMinor']);
      expect(store.putAwayMinor, exp['putAwayMinor']);
      expect(store.creditOwedMinor, exp['youOweMinor']);

      // What the accounts in the total held when the week opened, as the
      // store has it: M-PESA and Cash. M-Shwari is put away, outside it.
      final openAtMs = DateTime.parse(
        ((jsonDecode(File('handover/data/markets.json').readAsStringSync())
                    as Map<String, dynamic>)['kenyaWeek']
                as Map<String, dynamic>)['opening']['at'] as String,
      ).millisecondsSinceEpoch;
      var openingTotal = 0;
      for (final a in store.activeAccounts) {
        if (a.type == AccountType.savings || a.type == AccountType.credit) {
          continue;
        }
        openingTotal += store.accountBalanceMinor(a, asOfMs: openAtMs);
      }
      expect(openingTotal, exp['openingTotalMinor']);
      expect(store.totalBalanceMinor - openingTotal, exp['changeMinor']);

      // Period flows
      final recs = store.entries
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
                purse: e.purse,
              ))
          .toList();
      final summary = summarizeEntries(recs);

      expect(summary.inMinor, exp['inMinor']);
      expect(summary.spentMinor, exp['spentMinor']);
      expect(summary.chargesMinor, exp['chargesMinor']);
      expect(summary.movedMinor, exp['movedMinor']);
      expect(summary.savedMinor, exp['savedMinor']);
      expect(summary.borrowedIntoAccountMinor, exp['borrowedMinor']);
      expect(summary.repaidMinor, exp['repaidMinor']);

      // Entry count, open gaps, ignored count
      expect(store.entries.length, exp['entries']);
      final openGaps = store.computedChecks
          .where((c) => c.state == CheckState.open)
          .length;
      expect(openGaps, exp['openGaps']);
      expect(report.ignoredCount, exp['ignored']);

      // Statement closes: openingTotal + in - spent - saved == totalBalance
      expect(
        openingTotal + summary.inMinor - summary.spentMinor - summary.savedMinor,
        exp['totalBalanceMinor'],
      );

      // Fuliza and Corner Butchery share one reference UL21GH78IJ and make two entries
      final sharedRef = store.entries
          .where((e) => e.reference == 'UL21GH78IJ')
          .toList();
      expect(sharedRef.length, 2);
      expect(sharedRef.map((e) => e.kind).toSet(), {EntryKind.spend, EntryKind.borrowed});

      await store.disposeStore();
    });

    test('Purse chips: All equals no chips, and Personal + Work equals All', () async {
      final loaded = await _loadKenyaWeek();
      final store = loaded.store;
      final exp = loaded.exp;

      // Every figure of the week, under the fixture's own names, for the
      // chip that is chosen.
      Map<String, int> figures() {
        final sum = summarizeEntries(store.filteredEntries
            .map((e) => EntryRecord(
                  id: e.id!,
                  kind: e.kind,
                  amountMinor: e.amountMinor,
                  feeMinor: e.feeMinor,
                  currency: e.currency,
                  accountId: e.accountId,
                  toAccountId: e.toAccountId,
                  occurredAtMs: e.occurredAt,
                  source: e.source,
                  purse: e.purse,
                ))
            .toList());
        return {
          'totalBalanceMinor': store.totalBalanceMinor,
          'putAwayMinor': store.putAwayMinor,
          'youOweMinor': store.creditOwedMinor,
          'inMinor': sum.inMinor,
          'spentMinor': sum.spentMinor,
          'chargesMinor': sum.chargesMinor,
          'movedMinor': sum.movedMinor,
          'savedMinor': sum.savedMinor,
          'borrowedMinor': sum.borrowedIntoAccountMinor,
          'repaidMinor': sum.repaidMinor,
          'entries': store.filteredEntries.length,
        };
      }

      // The week as the fixture gives it. Nothing is for work yet, so no
      // chips are shown: these are the figures with no chips.
      final fromFixture = {
        for (final key in figures().keys) key: exp[key] as int,
      };
      expect(store.hasWorkItems, isFalse);
      expect(figures(), fromFixture);

      // Ingest Pochi sample (marked work)
      final sync = InboxSyncService(
        repos: store.repos!,
        inboxSource: FakeInboxSource(const []),
        reader: MessageReader(
          primaryPack: PackRegistry.kenya,
          activePacks: [PackRegistry.kenya],
        ),
      );
      final pochiAt = DateTime.parse('2026-12-23T08:40:00+03:00').millisecondsSinceEpoch;
      await sync.ingestMessages([
        InboxSms(
          sender: 'MPESA',
          body: 'UL23AB78CD Confirmed.You have received Ksh200.00 from JANE DOE 0733***222 on 23/12/26 at 8:40 AM New Pochi balance is Ksh1,200.00.',
          receivedAtMs: pochiAt,
        ),
      ], nowMs: pochiAt);
      await answerEveryIsThisRight(sync, store.repos!, nowMs: pochiAt);
      await store.reload();

      expect(store.hasWorkItems, isTrue);

      // "All" leaves nothing out: the week, and the one message for work.
      // It says Ksh200.00 came in and the till holds Ksh1,200.00.
      store.setPurseFilter('all');
      final all = figures();
      expect(all, {
        ...fromFixture,
        'totalBalanceMinor': fromFixture['totalBalanceMinor']! + 120000,
        'inMinor': fromFixture['inMinor']! + 20000,
        'entries': fromFixture['entries']! + 1,
      });

      // Personal is the week by itself: every figure as it was with no chips.
      store.setPurseFilter(Purse.personal);
      final personal = figures();
      expect(personal, fromFixture);

      // Work is the till alone.
      store.setPurseFilter(Purse.work);
      final work = figures();
      expect(work, {
        for (final key in fromFixture.keys) key: 0,
        'totalBalanceMinor': 120000,
        'inMinor': 20000,
        'entries': 1,
      });

      // Personal plus Work equals All, figure by figure.
      for (final key in all.keys) {
        expect(personal[key]! + work[key]!, all[key], reason: key);
      }

      await store.disposeStore();
    });

    testWidgets('Screen 31 Home Kenya renders KSh 11,348.50, M-Shwari Put away, and matches golden', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final loaded = (await tester.runAsync(_loadKenyaWeek))!;
      final store = loaded.store;

      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s31'),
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

      expect(find.text('M-PESA'), findsOneWidget);
      expect(find.text('M-Shwari'), findsOneWidget);
      expect(find.text('Put away. Not in the total'), findsOneWidget);
      // Fuliza has 0 owed so it is left out of Home!
      expect(find.text('Fuliza'), findsNothing);

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/31_home_kenya.png'),
      );

      await tester.runAsync(() => store.disposeStore());
    });
  });
}
