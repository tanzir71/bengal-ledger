// Review, worked the way a person works it: the screen is tapped, and the
// answers go through the store and the message pipeline into a real
// database. The fixtures are handover/data. A figure that is not in a fixture
// is worked out by hand from handover/04-reading-messages.md and written next
// to the check.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:bengal_ledger/app/ledger_store.dart';
import 'package:bengal_ledger/app/review_item.dart';
import 'package:bengal_ledger/app/theme.dart';
import 'package:bengal_ledger/data/ledger_database.dart';
import 'package:bengal_ledger/data/models.dart';
import 'package:bengal_ledger/data/repositories.dart';
import 'package:bengal_ledger/parsing/models.dart';
import 'package:bengal_ledger/platform/inbox_source.dart';
import 'package:bengal_ledger/screens/review_screen.dart';

Map<String, dynamic> _json(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

int _ms(String iso) => DateTime.parse(iso).millisecondsSinceEpoch;

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(412, 892);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

Future<LedgerStore> _demoStore(WidgetTester tester) async {
  final store = LedgerStore();
  final raw = File('handover/data/demo-month.json').readAsStringSync();
  await tester.runAsync(() => store.init(demo: true, demoJsonOverride: raw));
  addTearDown(() => tester.runAsync(store.disposeStore));
  return store;
}

/// Lets the database finish what a tap began, then draws the result.
///
/// A tap runs inside the test's own clock, where nothing moves until the test
/// pumps. The database answers in real time. So the two take turns: a little
/// real time for the database, then a pump for the code that waits on it.
Future<void> _until(WidgetTester tester, bool Function() done) async {
  Future<void> turn() async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }

  for (var i = 0; i < 1200 && !done(); i++) {
    await turn();
  }
  // The answer is in the ledger. Let the screen finish what follows it.
  for (var i = 0; i < 12; i++) {
    await turn();
  }
  await tester.pumpAndSettle();
  expect(done(), isTrue, reason: 'the answer did not reach the ledger');
}

Future<void> _show(
  WidgetTester tester,
  LedgerStore store, {
  VoidCallback? onDone,
}) async {
  await tester.pumpWidget(MaterialApp(
    theme: LedgerTheme.light(),
    home: ReviewScreen(store: store, onDone: onDone),
  ));
  await tester.pumpAndSettle();
}

Future<void> _ingest(
  WidgetTester tester,
  LedgerStore store,
  List<InboxSms> messages,
) async {
  await tester.runAsync(() async {
    for (final m in messages) {
      await store.sync!.ingestMessages([m], nowMs: m.receivedAtMs);
    }
    await store.reload();
  });
  await tester.pumpAndSettle();
}

int _openGaps(LedgerStore store) =>
    store.computedChecks.where((k) => k.state == CheckState.open).length;

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  final demo = _json('handover/data/demo-month.json');
  final cases = _json('handover/data/cases.json');
  final markets = _json('handover/data/markets.json');
  final left = (demo['leftInReview'] as List).cast<Map<String, dynamic>>();

  group('Screen 05, the account question', () {
    testWidgets('the three messages of the demo month wait, oldest first',
        (tester) async {
      _phone(tester);
      final store = await _demoStore(tester);
      expect(store.reviewItems.length,
          (demo['expect'] as Map<String, dynamic>)['reviewCount']);
      expect(
        [for (final i in store.reviewItems) i.message!.sender],
        [for (final m in left) m['sender']],
      );
      await _show(tester, store);
      expect(find.text('Is this account yours?'), findsOneWidget);
      expect(find.text(left.first['body'] as String, findRichText: true),
          findsOneWidget);
    });

    testWidgets('"Not mine": nothing is counted, and its later messages are '
        'not kept', (tester) async {
      _phone(tester);
      final store = await _demoStore(tester);
      final entries = store.entries.length;
      final total = store.totalBalanceMinor;
      final first = store.reviewItems.first.message!;
      await _show(tester, store);

      await tester.tap(find.text('Not mine'));
      await tester.pumpAndSettle();
      // The money questions are for an account that is the user's.
      expect(find.text('What was the 3,200.00 for?'), findsNothing);
      expect(find.text('Remember PRIMEBANK'), findsNothing);

      await tester.tap(find.text('Save, 2 to go'));
      await _until(tester, () => store.reviewItems.length == 2);

      expect(store.entries.length, entries);
      expect(store.totalBalanceMinor, total);
      final account =
          store.accounts.firstWhere((a) => a.provider == 'PRIMEBANK');
      expect(account.state, AccountState.notMine);
      expect(store.messages.firstWhere((m) => m.id == first.id).state,
          MessageState.notCounted);

      // The next one is on screen, and the button counts what is left.
      expect(
        find.text('First message from PUBALIBANK. Not counted until you say.'),
        findsOneWidget,
      );
      expect(find.text('What was the 7,500.00 for?'), findsOneWidget);
      expect(find.text('Income'), findsOneWidget);
      expect(find.text('Paid back'), findsOneWidget);
      expect(find.text('Save, 1 to go'), findsOneWidget);

      // A later message of the same account is read and not kept.
      await _ingest(tester, store, [
        InboxSms(
          sender: 'PRIMEBANK',
          body: 'Your A/C 2114***0098 has been debited BDT 500.00 on '
              '22-Dec-26. Balance BDT 11,300.00',
          receivedAtMs: _ms('2026-12-22T09:00:00+06:00'),
        ),
      ]);
      expect(store.reviewItems.length, 2);
      expect(store.entries.length, entries);
      expect(store.totalBalanceMinor, total);
    });

    testWidgets('"Closed account" is not counted either', (tester) async {
      _phone(tester);
      final store = await _demoStore(tester);
      final entries = store.entries.length;
      await _show(tester, store);
      await tester.tap(find.text('Closed account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save, 2 to go'));
      await _until(tester, () => store.reviewItems.length == 2);
      expect(store.entries.length, entries);
      expect(
        store.accounts.firstWhere((a) => a.provider == 'PRIMEBANK').state,
        AccountState.closed,
      );
    });

    testWidgets('"Yes, add it" with a name: counted, remembered, and the '
        'next message goes straight in', (tester) async {
      _phone(tester);
      final store = await _demoStore(tester);
      final entries = store.entries.length;
      final total = store.totalBalanceMinor;
      final gaps = _openGaps(store);
      await _show(tester, store);

      await tester.enterText(find.byType(TextField), 'School fee');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save, 2 to go'));
      await _until(tester, () => store.reviewItems.length == 2);

      // The entry: 3,200.00 out of the new account, under the name given.
      expect(store.entries.length, entries + 1);
      final entry = store.entries.firstWhere((e) => e.party == 'School fee');
      expect(entry.kind, EntryKind.spend);
      expect(entry.amountMinor, 320000);
      expect(entry.category, 'Other');
      final account =
          store.accounts.firstWhere((a) => a.provider == 'PRIMEBANK');
      expect(account.state, AccountState.active);
      expect(entry.accountId, account.id);
      // The account stands at the balance its message prints: 11,800.00.
      expect(store.accountBalanceMinor(account), 1180000);
      expect(store.totalBalanceMinor, total + 1180000);
      expect(_openGaps(store), gaps);

      // "Remember" made one rule for money out from this sender.
      final rule = store.rules.single;
      expect(rule.sender, 'PRIMEBANK');
      expect(rule.kind, EntryKind.spend);
      expect(rule.party, 'School fee');

      // The next debit goes straight in: 11,800.00 - 500.00 = 11,300.00.
      await _ingest(tester, store, [
        InboxSms(
          sender: 'PRIMEBANK',
          body: 'Your A/C 2114***0098 has been debited BDT 500.00 on '
              '22-Dec-26. Balance BDT 11,300.00',
          receivedAtMs: _ms('2026-12-22T09:00:00+06:00'),
        ),
      ]);
      expect(store.reviewItems.length, 2);
      expect(store.entries.length, entries + 2);
      final next = store.entries.firstWhere(
        (e) => e.accountId == account.id && e.amountMinor == 50000,
      );
      expect(next.kind, EntryKind.spend);
      expect(next.party, 'School fee');
      expect(store.accountBalanceMinor(account), 1130000);
      expect(_openGaps(store), gaps);

      // Money in from the same sender is another question: the rule was an
      // answer about money out. The account is known, so it asks only what
      // the money was for.
      await _ingest(tester, store, [
        InboxSms(
          sender: 'PRIMEBANK',
          body: 'BDT 2,000.00 credited to A/C 2114***0098 on 22-Dec-26. '
              'Bal BDT 13,300.00',
          receivedAtMs: _ms('2026-12-22T10:00:00+06:00'),
        ),
      ]);
      expect(store.entries.length, entries + 2);
      expect(store.reviewItems.length, 3);
      final asked = store.reviewItems
          .firstWhere((i) => i.message!.sender == 'PRIMEBANK');
      expect(asked.type, ReviewItemType.unsure);
      expect(asked.message!.accountId, account.id);
      expect(asked.reading!.ask, AskReason.whatFor);
    });

    testWidgets('a name offered under the field fills it', (tester) async {
      _phone(tester);
      final store = await _demoStore(tester);
      await _show(tester, store);
      final offered = store.partySuggestions(inflow: false);
      expect(offered, isNotEmpty);
      await tester.tap(find.text(offered.first));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save, 2 to go'));
      await _until(tester, () => store.reviewItems.length == 2);
      final account =
          store.accounts.firstWhere((a) => a.provider == 'PRIMEBANK');
      final entry = store.entries.firstWhere((e) => e.accountId == account.id);
      expect(entry.party, offered.first);
    });

    testWidgets('"Later" keeps a message waiting and shows the next',
        (tester) async {
      _phone(tester);
      final store = await _demoStore(tester);
      var closed = 0;
      await _show(tester, store, onDone: () => closed++);

      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();
      expect(
        find.text('First message from PUBALIBANK. Not counted until you say.'),
        findsOneWidget,
      );
      expect(store.reviewItems.length, 3);
      expect(find.text('Save, 2 to go'), findsOneWidget);

      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();
      expect(
        find.text('First message from UNKNOWNBNK. Not counted until you say.'),
        findsOneWidget,
      );
      // Bangla digits are read: Tk ১,৫০০.০০ is 1,500.00.
      expect(find.text('What was the 1,500.00 for?'), findsOneWidget);
      expect(closed, 0);

      // Nothing else is left to show, so the screen closes.
      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();
      expect(closed, 1);
      expect(store.reviewItems.length, 3);
    });

    testWidgets('"Moved" asks for the other account and is not spending',
        (tester) async {
      _phone(tester);
      final store = await _demoStore(tester);
      final entries = store.entries.length;
      final cash = store.accounts.firstWhere((a) => a.type == AccountType.cash);
      final cashBefore = store.accountBalanceMinor(cash);
      await _show(tester, store);

      await tester.tap(find.text('Moved'));
      await tester.pumpAndSettle();
      expect(find.text('Moved to'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.text(cash.name));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save, 2 to go'));
      await _until(tester, () => store.reviewItems.length == 2);

      expect(store.entries.length, entries + 1);
      final account =
          store.accounts.firstWhere((a) => a.provider == 'PRIMEBANK');
      final entry = store.entries.firstWhere((e) => e.accountId == account.id);
      expect(entry.kind, EntryKind.move);
      expect(entry.toAccountId, cash.id);
      // 3,200.00 reached the cash in hand.
      expect(store.accountBalanceMinor(cash), cashBefore + 320000);
    });

    testWidgets('when the last one is answered: "All clear"', (tester) async {
      _phone(tester);
      final store = await _demoStore(tester);
      var closed = 0;
      await _show(tester, store, onDone: () => closed++);
      for (final label in ['Save, 2 to go', 'Save, 1 to go', 'Save']) {
        final before = store.reviewItems.length;
        await tester.tap(find.text(label));
        await _until(tester, () => store.reviewItems.length == before - 1);
      }
      expect(store.reviewItems, isEmpty);
      expect(store.reviewCount, 0);
      expect(find.text('All clear'), findsOneWidget);
      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();
      expect(closed, 1);
    });
  });

  group('"Is this right?" for a layout that is still proving', () {
    final kw = markets['kenyaWeek'] as Map<String, dynamic>;
    final messages = (kw['messages'] as List).cast<Map<String, dynamic>>();

    Future<LedgerStore> kenya(WidgetTester tester, int count) async {
      late LedgerStore store;
      await tester.runAsync(() async {
        final ldb = await LedgerDatabase.openInMemory();
        final repos = LedgerRepositories(ldb);
        await repos.settings.put('primary_pack', 'ke');
        await repos.settings.put('active_packs', 'ke');
        await repos.settings.put('demo_now_ms', '${_ms(kw['now'] as String)}');
        final opening = kw['opening'] as Map<String, dynamic>;
        var sort = 1;
        for (final e in (kw['accounts'] as Map<String, dynamic>).entries) {
          final isCash = e.value == AccountType.cash;
          await repos.accounts.upsert(Account(
            provider: isCash ? 'cash' : e.key,
            mask: isCash ? 'cash' : e.key,
            name: e.key,
            type: e.value as String,
            currency: 'KES',
            state: AccountState.active,
            openingMinor: (opening[e.key] as num?)?.toInt() ?? 0,
            openingAt: _ms(opening['at'] as String),
            sort: sort++,
          ));
        }
        store = LedgerStore();
        await store.init(demo: false, databaseOverride: ldb);
        await store.sync!.ingestMessages([
          for (final m in messages.take(count))
            InboxSms(
              sender: m['sender'] as String,
              body: m['body'] as String,
              receivedAtMs: _ms(m['at'] as String),
            ),
        ], nowMs: _ms(kw['now'] as String));
        await store.reload();
      });
      addTearDown(() => tester.runAsync(store.disposeStore));
      return store;
    }

    testWidgets('every answer is filled in, and "Yes, count it" counts it',
        (tester) async {
      _phone(tester);
      final store = await kenya(tester, 2);
      expect(store.entries, isEmpty);
      expect(store.reviewItems.length, 2);
      expect(store.reviewItems.first.type, ReviewItemType.isThisRight);
      await _show(tester, store);

      final first = messages[0]['expect'] as Map<String, dynamic>;
      expect(find.text('Is this right?'), findsOneWidget);
      expect(find.text('Change'), findsOneWidget);
      expect(find.text('Yes, count it'), findsOneWidget);
      // What the fixture says the layout reads, filled in.
      expect(find.text('What the app read'), findsNothing);
      expect(find.text('12,000.00'), findsOneWidget);
      expect(find.text('13,250.00'), findsOneWidget);
      expect(find.text(first['party'] as String), findsOneWidget);
      expect(find.text(first['reference'] as String), findsOneWidget);
      expect(find.text('Came in · Income'), findsOneWidget);

      await tester.tap(find.text('Yes, count it'));
      await _until(tester, () => store.reviewItems.length == 1);
      final entry = store.entries.single;
      expect(entry.kind, first['kind']);
      expect(entry.amountMinor, first['amountMinor']);
      expect(entry.party, first['party']);
      final mpesa = store.accounts.firstWhere((a) => a.name == 'M-PESA');
      expect(store.accountBalanceMinor(mpesa), first['balanceMinor']);
    });

    testWidgets('"Change" opens the answers, and a changed amount sends the '
        'layout back to the start', (tester) async {
      _phone(tester);
      final store = await kenya(tester, 1);
      final message = store.reviewItems.single.message!;
      await _show(tester, store);

      await tester.tap(find.text('Change'));
      await tester.pumpAndSettle();
      expect(find.text('Yes, count it'), findsNothing);
      expect(find.text('Went out'), findsOneWidget);
      expect(find.text('Came in'), findsOneWidget);
      expect(find.text('Amount'), findsOneWidget);
      expect(find.text('Balance after'), findsOneWidget);

      // The user says it was 1,200.00, not 12,000.00.
      final amountField = find.widgetWithText(TextField, '12,000.00');
      await tester.ensureVisible(amountField);
      await tester.enterText(amountField, '1,200.00');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await _until(tester, () => store.reviewItems.isEmpty);

      final entry = store.entries.single;
      expect(entry.amountMinor, 120000);
      expect(entry.kind, EntryKind.income);
      final layouts = await tester.runAsync(store.repos!.layouts.listAll);
      final row = layouts!.firstWhere((l) => l.template == message.layout);
      expect(row.state, LayoutState.proving);
      expect(row.agreed, 0);
    });
  });

  group('Money held as not confirmed, in Review', () {
    final c = ((cases['notConfirmed'] as Map<String, dynamic>)['cases'] as List)
        .cast<Map<String, dynamic>>()
        .first;
    final exp = c['expect'] as Map<String, dynamic>;

    Future<LedgerStore> held(WidgetTester tester) async {
      final store = await _demoStore(tester);
      await _ingest(tester, store, [
        InboxSms(
          sender: c['sender'] as String,
          body: c['body'] as String,
          receivedAtMs: _ms(c['at'] as String),
        ),
      ]);
      return store;
    }

    testWidgets('it is the fourth item, shown as screen 26 with its sum',
        (tester) async {
      _phone(tester);
      final store = await held(tester);
      expect(store.reviewCount, 4);
      expect(store.reviewItems.last.type, ReviewItemType.notConfirmed);
      var closed = 0;
      await _show(tester, store, onDone: () => closed++);
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('Later'));
        await tester.pumpAndSettle();
      }
      expect(closed, 0);
      expect(
        find.text('5,000.00 from 01712****55 is not confirmed'),
        findsOneWidget,
      );
      String money(int minor) {
        final whole = '${minor ~/ 100}';
        final head = whole.length > 3
            ? '${whole.substring(0, whole.length - 3)},'
                '${whole.substring(whole.length - 3)}'
            : whole;
        return '$head.${(minor % 100).toString().padLeft(2, '0')}';
      }

      expect(find.text(money(exp['shouldPrintMinor'] as int)), findsOneWidget);
      expect(find.text(money(exp['printsMinor'] as int)), findsOneWidget);
      expect(find.text('Came from: A phone number, not Nagad'), findsOneWidget);
    });

    testWidgets('"It never came" lets it go and counts nothing',
        (tester) async {
      _phone(tester);
      final store = await held(tester);
      final entries = store.entries.length;
      final total = store.totalBalanceMinor;
      await _show(tester, store);
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('Later'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('It never came'));
      await _until(tester, () => store.reviewItems.length == 3);
      expect(store.notConfirmedMessages, isEmpty);
      expect(store.entries.length, entries);
      expect(store.totalBalanceMinor, total);
      // Back to the first of those put off.
      expect(find.text('Is this account yours?'), findsOneWidget);
    });

    testWidgets('"It is in my balance" counts the money', (tester) async {
      _phone(tester);
      final store = await held(tester);
      final entries = store.entries.length;
      final total = store.totalBalanceMinor;
      await _show(tester, store);
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('Later'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('It is in my balance'));
      await _until(tester, () => store.reviewItems.length == 3);
      expect(store.entries.length, entries + 1);
      expect(store.totalBalanceMinor, total + 500000);
    });
  });

  group('A "worth a look" question, in Review', () {
    final c = cases['paidTwice'] as Map<String, dynamic>;

    Future<LedgerStore> asked(WidgetTester tester) async {
      final store = await _demoStore(tester);
      await _ingest(tester, store, [
        for (final m in (c['messages'] as List).cast<Map<String, dynamic>>())
          InboxSms(
            sender: m['sender'] as String,
            body: m['body'] as String,
            receivedAtMs: _ms(m['at'] as String),
          ),
      ]);
      return store;
    }

    testWidgets('screen 30 is built from the two entries, and "No, two '
        'payments" closes it without changing a total', (tester) async {
      _phone(tester);
      final store = await asked(tester);
      expect(store.reviewCount, 4);
      final entries = store.entries.length;
      final total = store.totalBalanceMinor;
      await _show(tester, store);
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('Later'));
        await tester.pumpAndSettle();
      }
      expect(find.text('Did you pay PATHAO twice?'), findsOneWidget);
      expect(find.text('4 of 4'), findsOneWidget);
      expect(
        find.text('Two payments of 780.00, four minutes apart. Both left '
            'your bKash.'),
        findsOneWidget,
      );
      for (final m in (c['messages'] as List).cast<Map<String, dynamic>>()) {
        expect(find.text(m['body'] as String, findRichText: true),
            findsOneWidget);
      }

      await tester.tap(find.text('No, two payments'));
      await _until(tester, () => store.reviewItems.length == 3);
      expect(store.entries.length, entries);
      expect(store.totalBalanceMinor, total);
      final open =
          await tester.runAsync(store.repos!.questions.listOpen);
      expect(open, isEmpty);
    });
  });

  // 04, "Rules from answers": after an answer, offer once "Also use this for
  // 6 earlier entries?" Two answers that disagree remove the rule and go
  // back to asking.
  group('Rules from answers', () {
    InboxSms debit(String at, String amount, String balance) => InboxSms(
          sender: 'PRIMEBANK',
          body: 'Your A/C 2114***0098 has been debited BDT $amount on '
              '20-Dec-26. Balance BDT $balance',
          receivedAtMs: _ms(at),
        );

    LedgerMessage waitingFrom(LedgerStore store, String sender) => store
        .reviewItems
        .map((i) => i.message)
        .whereType<LedgerMessage>()
        .firstWhere((m) => m.sender == sender);

    testWidgets(
        'two answers that disagree remove the rule, and the next message '
        'asks again', (tester) async {
      _phone(tester);
      final store = await _demoStore(tester);
      final waiting = store.reviewItems.length;

      await tester.runAsync(() => store.answerReviewMessage(
            waitingFrom(store, 'PRIMEBANK'),
            kind: EntryKind.spend,
            inflow: false,
            party: 'School fee',
          ));
      expect(store.rules.single.party, 'School fee');
      expect(store.reviewItems.length, waiting - 1);

      // The rule reads the next one: 11,800.00 - 500.00 = 11,300.00.
      await _ingest(tester, store, [
        debit('2026-12-22T09:00:00+06:00', '500.00', '11,300.00'),
      ]);
      expect(store.reviewItems.length, waiting - 1);
      final byRule = store.entries.firstWhere(
        (e) => e.party == 'School fee' && e.amountMinor == 50000,
      );

      // An answer that says the same keeps the rule.
      final same = await tester.runAsync(
        () => store.forgetRulesAgainst(byRule, kind: EntryKind.spend),
      );
      expect(same, 0);
      expect(store.rules.length, 1);

      // The user says this one was not spending. That is a second answer,
      // and it disagrees with the first: the rule goes.
      final removed = await tester.runAsync(() async {
        final n = await store.forgetRulesAgainst(byRule, kind: EntryKind.move);
        await store.reload();
        return n;
      });
      expect(removed, 1);
      expect(store.rules, isEmpty);

      // So the next one is asked about, and nothing is counted for it.
      final entries = store.entries.length;
      await _ingest(tester, store, [
        debit('2026-12-22T11:00:00+06:00', '300.00', '11,000.00'),
      ]);
      expect(store.entries.length, entries);
      expect(store.reviewItems.length, waiting);
    });

    testWidgets(
        'after an answer it offers, once, to use it for the earlier entries',
        (tester) async {
      _phone(tester);
      final store = await _demoStore(tester);

      // Answered once without "Remember": an entry, and no rule.
      await tester.runAsync(() => store.answerReviewMessage(
            waitingFrom(store, 'PRIMEBANK'),
            kind: EntryKind.spend,
            inflow: false,
            party: 'Tuition',
            remember: false,
          ));
      expect(store.rules, isEmpty);
      expect(store.ruleOffer, isNull);
      final earlier = store.entries.firstWhere((e) => e.party == 'Tuition');

      // The next one from that account waits: 11,800.00 - 500.00.
      await _ingest(tester, store, [
        debit('2026-12-20T12:00:00+06:00', '500.00', '11,300.00'),
      ]);
      final total = store.totalBalanceMinor;
      final count = store.entries.length;

      // This time the answer is remembered. One earlier entry from the same
      // sender would have been read another way.
      await tester.runAsync(() => store.answerReviewMessage(
            waitingFrom(store, 'PRIMEBANK'),
            kind: EntryKind.spend,
            inflow: false,
            party: 'School fee',
          ));
      expect(store.rules.single.party, 'School fee');
      expect(store.ruleOffer, isNotNull);
      expect(store.ruleOffer!.uses.map((u) => u.entryId), [earlier.id]);
      // Nothing has changed yet.
      expect(
        store.entries.firstWhere((e) => e.id == earlier.id).party,
        'Tuition',
      );

      await tester.runAsync(store.useRuleOffer);
      expect(
        store.entries.firstWhere((e) => e.id == earlier.id).party,
        'School fee',
      );
      expect(store.ruleOffer, isNull);
      // The same money, under another name.
      expect(store.entries.length, count + 1);
      expect(store.totalBalanceMinor, total - 50000);
    });

    testWidgets('"Not now" on the offer changes nothing, and it is not asked again',
        (tester) async {
      _phone(tester);
      final store = await _demoStore(tester);
      await tester.runAsync(() => store.answerReviewMessage(
            waitingFrom(store, 'PRIMEBANK'),
            kind: EntryKind.spend,
            inflow: false,
            party: 'Tuition',
            remember: false,
          ));
      final earlier = store.entries.firstWhere((e) => e.party == 'Tuition');
      // Older than the two that still wait, so it is the one on screen.
      await _ingest(tester, store, [
        debit('2026-12-20T12:00:00+06:00', '500.00', '11,300.00'),
      ]);
      await _show(tester, store);

      await tester.enterText(find.byType(TextField), 'School fee');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save, 2 to go'));
      await _until(
        tester,
        () => find.text('Also use this for 1 earlier entry?').evaluate().isNotEmpty,
      );
      expect(find.text('Also use this for 1 earlier entry?'), findsOneWidget);
      expect(find.text('Yes, use it'), findsOneWidget);

      await tester.tap(find.text('Not now'));
      await _until(tester, () => store.ruleOffer == null);
      expect(find.text('Also use this for 1 earlier entry?'), findsNothing);
      expect(
        store.entries.firstWhere((e) => e.id == earlier.id).party,
        'Tuition',
      );
      // The answer itself stands.
      expect(store.rules.single.party, 'School fee');
      expect(store.reviewItems.length, 2);
    });
  });
}
