// The way in, worked as a person works it: the whole app is on screen, the
// buttons are tapped, and the inbox is read through the real pipeline into a
// real database. Android's answers are played by the fakes in lib/platform.
// The messages and the figures are handover/data/demo-month.json.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:bengal_ledger/app/format.dart';
import 'package:bengal_ledger/app/ledger_store.dart';
import 'package:bengal_ledger/data/inbox_sync.dart';
import 'package:bengal_ledger/data/ledger_database.dart';
import 'package:bengal_ledger/data/migration.dart';
import 'package:bengal_ledger/data/models.dart';
import 'package:bengal_ledger/data/repositories.dart';
import 'package:bengal_ledger/main.dart';
import 'package:bengal_ledger/platform/inbox_source.dart';
import 'package:bengal_ledger/platform/incoming_source.dart';
import 'package:bengal_ledger/platform/proof_source.dart';
import 'package:bengal_ledger/platform/sms_access.dart';
import 'package:bengal_ledger/screens/add_entry_screen.dart';
import 'package:bengal_ledger/screens/first_run_screen.dart';
import 'package:bengal_ledger/screens/home_screen.dart';
import 'package:bengal_ledger/screens/ledger_screen.dart';
import 'package:bengal_ledger/screens/review_screen.dart';
import 'package:bengal_ledger/screens/settings_screen.dart';
import 'package:bengal_ledger/screens/sms_blocked_screen.dart';
import 'package:bengal_ledger/screens/statement_import_screen.dart';
import 'package:bengal_ledger/screens/what_app_can_do_screen.dart';
import 'package:bengal_ledger/screens/what_it_found_screen.dart';
import 'package:bengal_ledger/screens/where_you_bank_screen.dart';
import 'package:bengal_ledger/widgets/parts.dart';

import 'support/version1_ledger.dart';

Map<String, dynamic> _json(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

int _ms(String iso) => DateTime.parse(iso).millisecondsSinceEpoch;

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(412, 892);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// The database answers in real time and the screen moves on the test's own
/// clock, so the two take turns until [done] holds.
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
  for (var i = 0; i < 12; i++) {
    await turn();
  }
  await tester.pumpAndSettle();
  expect(done(), isTrue, reason: 'the app did not get there');
}

/// An inbox that answers only when the test lets it.
class _HeldInbox implements InboxSource {
  final InboxSource inner;
  final Completer<void> gate = Completer<void>();
  _HeldInbox(this.inner);

  @override
  Future<List<InboxSms>> fetchPage({
    required int start,
    required int count,
  }) async {
    await gate.future;
    return inner.fetchPage(start: start, count: count);
  }
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  final demo = _json('handover/data/demo-month.json');
  final expected = demo['expect'] as Map<String, dynamic>;
  final balances = expected['balancesMinor'] as Map<String, dynamic>;
  final nowMs = _ms(demo['now'] as String);

  List<InboxSms> part(String key) => [
        for (final m in (demo[key] as List).cast<Map<String, dynamic>>())
          InboxSms(
            sender: m['sender'] as String,
            body: m['body'] as String,
            receivedAtMs: _ms(m['at'] as String),
          ),
      ];
  final payments = part('messages');
  final unsure = part('leftInReview');
  final noise = part('mustBeIgnored');
  final inbox = [...payments, ...unsure, ...noise];

  /// A phone on which the app has never been opened. The clock is the demo
  /// month's, kept in the database as the app keeps it.
  Future<LedgerStore> newPhone(
    WidgetTester tester, {
    required SmsAccess access,
    InboxSource? source,
  }) async {
    final store = LedgerStore();
    await tester.runAsync(() async {
      final ldb = await LedgerDatabase.openInMemory();
      await LedgerRepositories(ldb).settings.put('demo_now_ms', '$nowMs');
      await store.init(
        demo: false,
        databaseOverride: ldb,
        inboxSource: source ?? FakeInboxSource(inbox),
        smsAccess: access,
      );
    });
    addTearDown(() => tester.runAsync(store.disposeStore));
    return store;
  }

  Future<void> open(
    WidgetTester tester,
    LedgerStore store, {
    IncomingSource? incoming,
    DateTime Function()? clock,
  }) async {
    await tester.pumpWidget(BengalLedgerApp(
      store: store,
      incoming: incoming ?? FakeIncomingSource(),
      proofSource: FakeProofSource.demo,
      clock: clock ?? DateTime.now,
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  /// 01, 24 and Android's question, as far as screen 03 with the inbox read.
  Future<void> readTheInbox(WidgetTester tester, LedgerStore store) async {
    await tap(tester, 'Read my payment messages');
    expect(find.byType(WhereYouBankScreen), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await _until(
      tester,
      () => !store.readingInbox && store.messages.isNotEmpty,
    );
    expect(find.byType(WhatItFoundScreen), findsOneWidget);
  }

  Future<void> away(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
  }

  Future<void> back(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
  }

  group('A new phone', () {
    testWidgets('01, 24, Android asks once, 03 with the inbox read, Home',
        (tester) async {
      _phone(tester);
      final access = FakeSmsAccess(
        SmsAccessState.denied,
        afterAsk: SmsAccessState.granted,
      );
      final store = await newPhone(tester, access: access);
      expect(store.firstRunDone, isFalse);
      await open(tester, store);

      // 01. Nothing is asked of Android before the user asks for it.
      expect(find.byType(FirstRunScreen), findsOneWidget);
      expect(find.text('Your messages already keep your accounts'),
          findsOneWidget);
      expect(access.asked, 0);
      expect(store.messages, isEmpty);

      // 24 comes after 01 on first run.
      await tap(tester, 'Read my payment messages');
      expect(find.text('Which country are your accounts in?'), findsOneWidget);
      expect(find.text('In Bangladesh'), findsOneWidget);
      expect(access.asked, 0);

      await tester.tap(find.text('Continue'));
      await _until(
        tester,
        () => !store.readingInbox && store.messages.isNotEmpty,
      );
      expect(access.asked, 1);

      // 03, with what the reading found.
      expect(find.byType(WhatItFoundScreen), findsOneWidget);
      expect(find.text('Read ${inbox.length} messages'), findsOneWidget);
      final soFar = store.readingSoFar;
      expect(soFar.readCount, inbox.length);
      expect(soFar.ignoredCount + soFar.noticeCount, noise.length);
      // Every payment message is either counted or waits with a question.
      // The three that the fixture leaves in Review wait, and so does any
      // other the app is not sure of: the fixture's `answers` are a person's,
      // and on a first read nobody has given them yet.
      // Two messages that tell of one move between the user's own accounts
      // are one entry, so they are counted once in `bookedCount`.
      final counted = soFar.bookedCount + soFar.joinedTransfers;
      expect(counted + soFar.reviewCount, payments.length + unsure.length);
      expect(soFar.reviewCount, greaterThanOrEqualTo(unsure.length));
      expect(soFar.reviewCount,
          lessThanOrEqualTo(unsure.length + (demo['answers'] as List).length));
      expect(find.text('Payments'), findsOneWidget);
      expect(find.text('$counted'), findsOneWidget);
      expect(find.text('To check with you'), findsOneWidget);
      expect(find.text('${soFar.reviewCount}'), findsOneWidget);
      expect(find.text('Skipped'), findsOneWidget);
      expect(find.text('${noise.length}'), findsOneWidget);
      expect(find.text('These look like your accounts'), findsOneWidget);
      for (final name in ['DBBL', 'bKash', 'Nagad']) {
        expect(find.text(name), findsOneWidget);
      }
      // The printed balance is the truth for its account: each account
      // stands at the balance its latest counted message prints. Every
      // wallet message of the month is counted, so the wallets stand where
      // the fixture says. The bank has messages that wait for an answer, so
      // it stands at its latest counted one until they are answered.
      int latestCounted(Account a) => store.messages
          .lastWhere(
            (m) => m.accountId == a.id && m.state == MessageState.booked,
          )
          .statedBalanceMinor!;
      Account named(String name) =>
          store.accounts.firstWhere((a) => a.name == name);
      for (final name in ['DBBL', 'bKash', 'Nagad']) {
        expect(
          store.accountBalanceMinor(named(name)),
          latestCounted(named(name)),
          reason: name,
        );
      }
      expect(store.accountBalanceMinor(named('bKash')), balances['bKash']);
      expect(store.accountBalanceMinor(named('Nagad')), balances['Nagad']);
      expect(
        find.textContaining('Account ending 1234, balance from '),
        findsOneWidget,
      );
      expect(find.text('Wallet, balance from today, 9:12 am'), findsOneWidget);
      expect(find.text('Wallet, balance from 16 Dec'), findsOneWidget);

      // The first run is not over until the user says so.
      expect(store.firstRunDone, isFalse);

      // Cash has no messages, so it is told once.
      final cash = balances['Cash'] as int;
      await tester.enterText(
        find.byType(EditableText),
        '${cash ~/ 100}.${(cash % 100).toString().padLeft(2, '0')}',
      );
      await tester.pump();
      await tester.tap(find.text('Open my ledger'));
      await _until(tester, () => store.firstRunDone);

      expect(find.byType(HomeScreen), findsOneWidget);
      // Cash stands at what was typed, from now on.
      expect(store.accountBalanceMinor(named('Cash')), cash);
      expect(
        store.totalBalanceMinor,
        latestCounted(named('DBBL')) +
            (balances['bKash'] as int) +
            (balances['Nagad'] as int) +
            cash,
      );
      expect(store.reviewItems.length, soFar.reviewCount + soFar.questionCount);
      final kept = await tester.runAsync(
        () => store.repos!.settings.get('first_run_done'),
      );
      expect(kept, '1');
    });

    testWidgets('while it reads, 03 shows the count and no spinner, and the '
        'ledger cannot be opened yet', (tester) async {
      _phone(tester);
      final held = _HeldInbox(FakeInboxSource(inbox));
      final store = await newPhone(
        tester,
        access: FakeSmsAccess(SmsAccessState.granted),
        source: held,
      );
      await open(tester, store);
      await tap(tester, 'Read my payment messages');
      await tester.tap(find.text('Continue'));
      await _until(tester, () => store.readingInbox);

      expect(find.byType(WhatItFoundScreen), findsOneWidget);
      expect(find.text('Read 0 messages'), findsOneWidget);
      expect(find.text('Payments'), findsOneWidget);
      expect(find.text('These look like your accounts'), findsNothing);
      expect(find.text('Cash on you now'), findsNothing);
      expect(
        find.byWidgetPredicate(
          (w) => w.runtimeType.toString().contains('ProgressIndicator'),
        ),
        findsNothing,
      );
      await tester.tap(find.text('Open my ledger'));
      await tester.pump();
      expect(store.firstRunDone, isFalse);

      held.gate.complete();
      await _until(
        tester,
        () => !store.readingInbox && store.messages.isNotEmpty,
      );
      expect(find.text('Read ${inbox.length} messages'), findsOneWidget);
      expect(find.text('Cash on you now'), findsOneWidget);
    });

    testWidgets('"Start with cash only" skips SMS and opens an empty ledger',
        (tester) async {
      _phone(tester);
      final access = FakeSmsAccess(SmsAccessState.denied);
      final store = await newPhone(tester, access: access);
      await open(tester, store);

      await tap(tester, 'Start with cash only');
      expect(find.byType(WhereYouBankScreen), findsOneWidget);
      await tester.tap(find.text('Continue'));
      await _until(tester, () => store.firstRunDone);

      expect(access.asked, 0);
      expect(store.messages, isEmpty);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.text('Nothing yet. Add your first entry'), findsOneWidget);
    });

    testWidgets('a plain "no" from Android goes back to 01, where both ways '
        'are still open', (tester) async {
      _phone(tester);
      final access = FakeSmsAccess(SmsAccessState.denied);
      final store = await newPhone(tester, access: access);
      await open(tester, store);

      await tap(tester, 'Read my payment messages');
      await tester.tap(find.text('Continue'));
      await _until(tester, () => access.asked == 1);

      expect(find.byType(FirstRunScreen), findsOneWidget);
      expect(find.byType(SmsBlockedScreen), findsNothing);
      expect(store.firstRunDone, isFalse);
      expect(store.messages, isEmpty);
    });

    testWidgets('the language switch on 01 turns the screen to Bangla',
        (tester) async {
      _phone(tester);
      final store = await newPhone(
        tester,
        access: FakeSmsAccess(SmsAccessState.denied),
      );
      await open(tester, store);
      await tester.tap(find.text('বাংলা'));
      await _until(tester, () => store.lang == 'bn');
      expect(find.text('Your messages already keep your accounts'),
          findsNothing);
      expect(find.text(store.strings.t('first_run_title')), findsOneWidget);
      expect(find.text('English'), findsOneWidget);
    });

    testWidgets('the "Sends" fact on 01 opens screen 28', (tester) async {
      _phone(tester);
      final store = await newPhone(
        tester,
        access: FakeSmsAccess(SmsAccessState.denied),
      );
      await open(tester, store);
      await tap(tester, 'Nothing. The app has no internet permission');
      expect(find.byType(WhatAppCanDoScreen), findsOneWidget);
    });
  });

  group('Screen 02, when Android refuses SMS for good', () {
    testWidgets('three steps, the settings button, and a check on return',
        (tester) async {
      _phone(tester);
      final access = FakeSmsAccess(SmsAccessState.blockedForGood);
      final store = await newPhone(tester, access: access);
      await open(tester, store);

      await tap(tester, 'Read my payment messages');
      await tester.tap(find.text('Continue'));
      await _until(tester, () => access.asked == 1);
      expect(find.byType(SmsBlockedScreen), findsOneWidget);
      expect(find.text('Android is holding back SMS access'), findsOneWidget);

      // The same three other ways in, under the steps.
      await tester.scrollUntilVisible(
        find.text('Share from your messages app'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Paste a message'), findsOneWidget);
      expect(find.text('Bring in a statement'), findsOneWidget);
      expect(find.text('Share from your messages app'), findsOneWidget);

      await tester.tap(find.text('Open app settings').last);
      await tester.pump();
      expect(access.openedSettings, 1);

      // Back from the settings page with nothing changed: it asks, is
      // refused, and stays.
      await away(tester);
      await back(tester);
      await _until(tester, () => access.asked == 2);
      expect(find.byType(SmsBlockedScreen), findsOneWidget);
      expect(store.messages, isEmpty);

      // Back again after "Allow restricted settings": Android asks one more
      // time, the user allows it, and the inbox is read.
      access.afterAsk = SmsAccessState.granted;
      await away(tester);
      await back(tester);
      await _until(
        tester,
        () => !store.readingInbox && store.messages.isNotEmpty,
      );
      expect(access.asked, 3);
      expect(find.byType(WhatItFoundScreen), findsOneWidget);
      expect(find.text('Read ${inbox.length} messages'), findsOneWidget);
    });

    testWidgets('"Start with cash only" on 02 opens the ledger',
        (tester) async {
      _phone(tester);
      final access = FakeSmsAccess(SmsAccessState.blockedForGood);
      final store = await newPhone(tester, access: access);
      await open(tester, store);
      await tap(tester, 'Read my payment messages');
      await tester.tap(find.text('Continue'));
      await _until(tester, () => access.asked == 1);

      await tester.tap(find.text('Start with cash only'));
      await _until(tester, () => store.firstRunDone);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(store.messages, isEmpty);
    });

    testWidgets('a message pasted on 02 starts the ledger', (tester) async {
      _phone(tester);
      final access = FakeSmsAccess(SmsAccessState.blockedForGood);
      final store = await newPhone(tester, access: access);
      await open(tester, store);
      await tap(tester, 'Read my payment messages');
      await tester.tap(find.text('Continue'));
      await _until(tester, () => access.asked == 1);

      await tester.scrollUntilVisible(
        find.text('Paste a message'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(tester, 'Paste a message');
      // The last payment of the demo month: money out, with its own time.
      final last = payments.last;
      await tester.enterText(find.byType(EditableText), last.body);
      await tester.tap(find.text('Read it'));
      await _until(tester, () => store.firstRunDone);

      expect(store.messages.single.origin, MessageOrigin.pasted);
      expect(store.messages.single.body, last.body);
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    // M14: "With SMS never granted, the app reaches Home, and an entry can be
    // made in each of the three ways."
    testWidgets(
        'with SMS never granted, an entry is made by hand, from a pasted '
        'message and from a statement', (tester) async {
      _phone(tester);
      final access = FakeSmsAccess(SmsAccessState.blockedForGood);
      final store = await newPhone(tester, access: access);
      await open(tester, store);
      await tap(tester, 'Read my payment messages');
      await tester.tap(find.text('Continue'));
      await _until(tester, () => access.asked == 1);
      await tester.tap(find.text('Start with cash only'));
      await _until(tester, () => store.firstRunDone);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(store.entries, isEmpty);
      expect(store.messages, isEmpty);

      // 1. By hand: the button at the foot of the screen opens screen 10.
      await tester.tap(find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == 'Add an entry',
      ));
      await tester.pumpAndSettle();
      expect(find.byType(AddEntryScreen), findsOneWidget);
      for (final key in ['1', '5', '0']) {
        await tester.tap(find.text(key));
        await tester.pump();
      }
      await tester.tap(find.text('Save'));
      await _until(
        tester,
        () => store.entries.length == 1 && !store.reloading,
      );
      final byHand = store.entries.single;
      expect(byHand.source, EntrySource.hand);
      expect(byHand.kind, EntryKind.spend);
      expect(byHand.amountMinor, 15000);
      expect(find.byType(AddEntryScreen), findsNothing);

      // 2. A pasted message, from Settings: 320.00 out of a wallet the app
      // has not seen before.
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Paste a message'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(tester, 'Paste a message');
      final pasted = (_json('handover/data/cases.json')['pasted']
          as Map<String, dynamic>);
      final want = pasted['expect'] as Map<String, dynamic>;
      await tester.enterText(
        find.byType(EditableText),
        pasted['text'] as String,
      );
      await tester.tap(find.text('Read it'));
      await _until(
        tester,
        () => store.entries.length == 2 && !store.reloading,
      );
      expect(store.messages.single.origin, MessageOrigin.pasted);
      final fromPaste =
          store.entries.firstWhere((e) => e.source == EntrySource.sms);
      expect(fromPaste.kind, want['kind']);
      expect(fromPaste.amountMinor, want['amountMinor']);
      expect(fromPaste.occurredAt, _ms(want['at'] as String));
      final wallet =
          store.accounts.firstWhere((a) => a.id == fromPaste.accountId);
      expect(wallet.name, want['provider']);
      expect(store.accountBalanceMinor(wallet), want['balanceMinor']);

      // 3. A statement for that wallet. The phone's own file picker is not
      // part of this test: screen 27 opens with the file's text, as it does
      // once a file is chosen. 250.00 out, the day after.
      tester.state<NavigatorState>(find.byType(Navigator).first).push(
            PageRouteBuilder<void>(
              pageBuilder: (_, __, ___) => StatementImportScreen(
                store: store,
                account: wallet,
                fileName: 'statement.csv',
                csvText: 'Date,Details,Out,In,Charge,Balance,Reference\n'
                    '2026-12-21 12:00,Payment BOOK SHOP,250.00,,0.00,'
                    '6617.30,STMT001\n',
              ),
            ),
          );
      await tester.pumpAndSettle();
      expect(find.text('BOOK SHOP'), findsOneWidget);
      await tester.tap(find.text('Add 1 entry'));
      await _until(
        tester,
        () => store.entries.length == 3 && !store.reloading,
      );
      final fromFile =
          store.entries.firstWhere((e) => e.source == EntrySource.statement);
      expect(fromFile.kind, EntryKind.spend);
      expect(fromFile.amountMinor, 25000);
      expect(fromFile.party, 'BOOK SHOP');
      expect(fromFile.accountId, wallet.id);
      // 6,867.30 - 250.00, as the file says.
      expect(store.accountBalanceMinor(wallet), 661730);
      // The inbox was never asked for again, and nothing was read from it:
      // the two messages kept are the pasted one and the statement's row.
      expect(access.asked, 1);
      expect(
        store.messages.map((m) => m.origin).toSet(),
        {MessageOrigin.pasted, MessageOrigin.statement},
      );
      expect(store.messages.length, 2);
    });
  });

  group('Accounts found on 03', () {
    testWidgets('money that moved to or from an unticked account stays, under '
        'that account\'s plain name', (tester) async {
      _phone(tester);
      final store = await newPhone(
        tester,
        access: FakeSmsAccess(SmsAccessState.granted),
        source: FakeInboxSource(inbox),
      );
      await open(tester, store);
      await readTheInbox(tester, store);

      final dbbl = store.accounts.firstWhere((a) => a.name == 'DBBL');
      final bkash = store.accounts.firstWhere((a) => a.name == 'bKash');
      // The month moves money from the bank into the wallet.
      final moved = store.entries
          .where((e) =>
              e.kind == EntryKind.move &&
              e.accountId == dbbl.id &&
              e.toAccountId == bkash.id)
          .toList();
      expect(moved, isNotEmpty);
      final total = moved.fold<int>(0, (sum, e) => sum + e.amountMinor);

      final tick = find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            w.properties.label == 'DBBL' &&
            w.properties.checked == true,
      );
      expect(tick, findsOneWidget);
      await tester.tap(tick);
      await tester.pump();
      await tester.tap(find.text('Open my ledger'));
      await _until(tester, () => store.firstRunDone);

      // The same entries are now money that came into the wallet, from a
      // bank that is named as any other sender is.
      final after = [
        for (final m in moved) store.entries.firstWhere((e) => e.id == m.id),
      ];
      for (final e in after) {
        expect(e.kind, EntryKind.income);
        expect(e.accountId, bkash.id);
        expect(e.toAccountId, isNull);
        expect(e.party, 'DBBL');
        expect(store.partyLabel(e.party), 'DBBL');
      }
      expect(after.fold<int>(0, (sum, e) => sum + e.amountMinor), total);
      expect(
        store.entries.where(
          (e) => e.accountId == dbbl.id || e.toAccountId == dbbl.id,
        ),
        isEmpty,
      );
    });

    testWidgets('an unticked account is not counted, and its later messages '
        'are not kept', (tester) async {
      _phone(tester);
      final source = FakeInboxSource(inbox);
      final store = await newPhone(
        tester,
        access: FakeSmsAccess(SmsAccessState.granted),
        source: source,
      );
      await open(tester, store);
      await readTheInbox(tester, store);

      final nagad = store.accounts.firstWhere((a) => a.name == 'Nagad');
      final nagadMessages = payments.where((m) => m.sender == 'Nagad').length;
      expect(nagadMessages, greaterThan(0));
      expect(
        store.entries.where((e) => e.accountId == nagad.id).length,
        greaterThan(0),
      );

      // The tick at the left of the row.
      final tick = find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            w.properties.label == 'Nagad' &&
            w.properties.checked == true,
      );
      expect(tick, findsOneWidget);
      await tester.tap(tick);
      await tester.pump();
      expect(tick, findsNothing);
      await tester.tap(find.text('Open my ledger'));
      await _until(tester, () => store.firstRunDone);

      final after = store.accounts.firstWhere((a) => a.id == nagad.id);
      expect(after.state, AccountState.notMine);
      expect(
        store.entries.where(
          (e) => e.accountId == nagad.id || e.toAccountId == nagad.id,
        ),
        isEmpty,
      );
      expect(
        store.messages
            .where((m) => m.accountId == nagad.id)
            .map((m) => m.state)
            .toSet(),
        {MessageState.notCounted},
      );
      // The total is what is left: the bank at its latest counted balance,
      // the other wallet at the fixture's, and the cash that the month's ATM
      // withdrawal (5,000.00 on 12 Dec) and cash out (3,000.00 on 4 Dec)
      // put in hand. No cash was typed.
      final dbbl = store.accounts.firstWhere((a) => a.name == 'DBBL');
      final dbblCounted = store.messages
          .lastWhere(
            (m) => m.accountId == dbbl.id && m.state == MessageState.booked,
          )
          .statedBalanceMinor!;
      expect(
        store.totalBalanceMinor,
        dbblCounted + (balances['bKash'] as int) + 500000 + 300000,
      );
      expect(find.text('Nagad'), findsNothing);

      // A later message of that account is read and not kept.
      final stored = store.messages.length;
      final entries = store.entries.length;
      source.add(InboxSms(
        sender: 'Nagad',
        body: 'Payment Successful.\nAmount: Tk 120.00\nMerchant: MEENA BAZAR\n'
            'TxnID: 74ZZZZ09\nBalance: Tk 4,670.00\n23/12/2026 10:00',
        receivedAtMs: nowMs + 60 * 60 * 1000,
      ));
      SyncReport? report;
      await tester.runAsync(() async => report = await store.readInbox());
      await tester.pumpAndSettle();
      expect(report!.readCount, 1);
      expect(report!.ignoredCount, 1);
      expect(store.messages.length, stored);
      expect(store.entries.length, entries);
    });

    testWidgets('a tap on the name renames the account', (tester) async {
      _phone(tester);
      final store = await newPhone(
        tester,
        access: FakeSmsAccess(SmsAccessState.granted),
      );
      await open(tester, store);
      await readTheInbox(tester, store);

      await tap(tester, 'DBBL');
      expect(find.text('Rename'), findsOneWidget);
      await tester.enterText(find.byType(EditableText).last, 'Salary account');
      await tap(tester, 'Save');
      expect(find.text('Salary account'), findsOneWidget);
      expect(find.text('DBBL'), findsNothing);

      await tester.tap(find.text('Open my ledger'));
      await _until(tester, () => store.firstRunDone);
      expect(
        store.accounts.where((a) => a.name == 'Salary account').length,
        1,
      );
    });
  });

  group('After the first run', () {
    /// A ledger that has been through the first run with its inbox read.
    Future<(LedgerStore, FakeInboxSource)> ledger(
      WidgetTester tester, {
      IncomingSource? incoming,
      DateTime Function()? clock,
    }) async {
      final source = FakeInboxSource(inbox);
      final store = await newPhone(
        tester,
        access: FakeSmsAccess(SmsAccessState.granted),
        source: source,
      );
      await tester.runAsync(() async {
        await store.readInbox();
        await store.finishFirstRun();
      });
      await open(tester, store, incoming: incoming, clock: clock);
      expect(find.byType(HomeScreen), findsOneWidget);
      return (store, source);
    }

    InboxSms later(int minutes) => InboxSms(
          sender: 'bKash',
          body: 'Payment Tk 100.00 to CHALDAL successful. Fee Tk 0.00. '
              'Balance Tk 4,302.30. TrxID DLN7QR11ST at 22/12/2026 10:00',
          receivedAtMs: nowMs + minutes * 60 * 1000,
        );

    testWidgets('a ledger that is already there opens on Home, and the inbox '
        'is read on open', (tester) async {
      _phone(tester);
      final source = FakeInboxSource(inbox);
      final store = await newPhone(
        tester,
        access: FakeSmsAccess(SmsAccessState.granted),
        source: source,
      );
      await tester.runAsync(() async {
        await store.readInbox();
        await store.finishFirstRun();
      });
      final stored = store.messages.length;
      source.add(later(30));

      await tester.pumpWidget(BengalLedgerApp(
        store: store,
        incoming: FakeIncomingSource(),
      ));
      await _until(tester, () => store.messages.length == stored + 1);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(FirstRunScreen), findsNothing);
      // 4,402.30 less 100.00, as the message prints.
      final bkash = store.accounts.firstWhere((a) => a.name == 'bKash');
      expect(store.accountBalanceMinor(bkash), 430230);
    });

    testWidgets('coming back to the app reads what arrived meanwhile',
        (tester) async {
      _phone(tester);
      final (store, source) = await ledger(tester);
      final stored = store.messages.length;

      source.add(later(30));
      await away(tester);
      await back(tester);
      await _until(tester, () => store.messages.length == stored + 1);
      final bkash = store.accounts.firstWhere((a) => a.name == 'bKash');
      expect(store.accountBalanceMinor(bkash), 430230);
    });

    testWidgets('pulling Home down reads new messages', (tester) async {
      _phone(tester);
      final (store, source) = await ledger(tester);
      final stored = store.messages.length;

      source.add(later(30));
      await tester.drag(
        find.byType(Scrollable).first,
        const Offset(0, 320),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await _until(tester, () => store.messages.length == stored + 1);
    });

    testWidgets('the lock asks again after one minute away, over any screen',
        (tester) async {
      _phone(tester);
      var now = DateTime(2026, 12, 22, 9, 30);
      final (store, _) = await ledger(tester, clock: () => now);
      await tester.runAsync(() => store.setAppLock(true));
      await tester.pumpAndSettle();
      expect(store.locked, isFalse);

      // A screen opened over Home must be covered too.
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);

      await away(tester);
      now = now.add(const Duration(seconds: 59));
      await back(tester);
      await tester.pumpAndSettle();
      expect(store.locked, isFalse);

      await away(tester);
      now = now.add(const Duration(seconds: 60));
      await back(tester);
      await _until(tester, () => store.locked);
      expect(find.text('Unlock'), findsOneWidget);
      expect(find.byType(SettingsScreen).hitTestable(), findsNothing);
      expect(find.byType(HomeScreen).hitTestable(), findsNothing);

      // Unlocked, the screen that was open is there again.
      await tester.runAsync(store.unlockApp);
      await _until(tester, () => !store.locked && !store.readingInbox);
      expect(find.text('Unlock'), findsNothing);
      expect(find.byType(SettingsScreen).hitTestable(), findsOneWidget);
    });

    testWidgets('with the lock off, a long time away asks for nothing',
        (tester) async {
      _phone(tester);
      var now = DateTime(2026, 12, 22, 9, 30);
      final (store, _) = await ledger(tester, clock: () => now);
      await away(tester);
      now = now.add(const Duration(hours: 5));
      await back(tester);
      await tester.pumpAndSettle();
      expect(store.locked, isFalse);
      expect(find.text('Unlock'), findsNothing);
    });

    testWidgets('text shared from the messages app is read as a message',
        (tester) async {
      _phone(tester);
      final incoming = FakeIncomingSource();
      final (store, _) = await ledger(tester, incoming: incoming);
      final stored = store.messages.length;

      // Shared while the app was away: money out, which the balance follows.
      incoming.sharedText = later(30).body;
      await away(tester);
      await back(tester);
      await _until(tester, () => store.messages.length == stored + 1);

      final shared = store.messages.last;
      expect(shared.origin, MessageOrigin.shared);
      expect(shared.state, MessageState.booked);
      expect(find.text('Added to your ledger'), findsOneWidget);
      expect(incoming.sharedText, isNull);
      final bkash = store.accounts.firstWhere((a) => a.name == 'bKash');
      expect(store.accountBalanceMinor(bkash), 430230);
    });

    testWidgets('shared text that is not a payment adds nothing and says so',
        (tester) async {
      _phone(tester);
      final incoming = FakeIncomingSource();
      final (store, _) = await ledger(tester, incoming: incoming);
      final stored = store.messages.length;
      final entries = store.entries.length;

      incoming.sharedText = noise.first.body;
      await away(tester);
      await back(tester);
      await _until(tester, () => incoming.sharedText == null);
      await tester.pumpAndSettle();
      expect(store.messages.length, stored);
      expect(store.entries.length, entries);
      expect(
        find.text('That does not read as a payment message. Nothing was added'),
        findsOneWidget,
      );
    });

    testWidgets('the "Add an entry" shortcut opens screen 10', (tester) async {
      _phone(tester);
      final source = FakeInboxSource(inbox);
      final store = await newPhone(
        tester,
        access: FakeSmsAccess(SmsAccessState.granted),
        source: source,
      );
      await tester.runAsync(() async {
        await store.readInbox();
        await store.finishFirstRun();
      });
      await tester.pumpWidget(BengalLedgerApp(
        store: store,
        incoming: FakeIncomingSource(shortcut: 'add_entry'),
      ));
      await _until(
        tester,
        () => find.byType(AddEntryScreen).evaluate().isNotEmpty,
      );
      expect(find.byType(AddEntryScreen), findsOneWidget);
    });
  });

  // `03`, "Moving version 1 data": what a person who updates from version 1
  // sees. The file is written as version 1 wrote it and opened by the app.
  group('A ledger kept by version 1, on screen', () {
    late Directory dir;
    final december = [
      ...(demo['messages'] as List).cast<Map<String, dynamic>>(),
      // Version 1 kept these two as spending. See fault 4 in `01`.
      ...(demo['mustBeIgnored'] as List).cast<Map<String, dynamic>>(),
    ];

    setUp(() {
      dir = Directory.systemTemp.createTempSync('bl_v1_screen_');
    });
    tearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    /// The app on a phone that had version 1, with the ledger it kept. The
    /// inbox still holds every message, to the millisecond.
    Future<LedgerStore> updated(
      WidgetTester tester,
      List<Map<String, Object?>> rows, {
      List<Map<String, dynamic>> inInbox = const [],
    }) async {
      final store = LedgerStore();
      await tester.runAsync(() async {
        final path = await writeVersion4File(dir, rows);
        final ldb = await LedgerDatabase.openAtPath(path);
        await LedgerRepositories(ldb).settings.put('demo_now_ms', '$nowMs');
        await store.init(
          demo: false,
          databaseOverride: ldb,
          inboxSource: FakeInboxSource([
            for (final m in inInbox)
              InboxSms(
                sender: m['sender'] as String,
                body: m['body'] as String,
                receivedAtMs: _ms(m['at'] as String) + 437,
              ),
          ]),
          smsAccess: FakeSmsAccess(SmsAccessState.granted),
        );
      });
      addTearDown(() => tester.runAsync(store.disposeStore));
      return store;
    }

    Future<void> show(WidgetTester tester, LedgerStore store) async {
      await tester.pumpWidget(BengalLedgerApp(
        store: store,
        incoming: FakeIncomingSource(),
        proofSource: FakeProofSource.demo,
      ));
      await _until(tester, () => !store.reloading && !store.readingInbox);
    }

    const line = '4 entries are now counted as your own money moving, '
        '1 as a refund, 1 as money going the other way';

    testWidgets(
        'Home says once what the update changed, and the line opens those entries',
        (tester) async {
      tester.view.physicalSize = const Size(412, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final store = await updated(
        tester,
        [for (final m in december) asVersion1Kept(m)],
        inInbox: december,
      );
      final before = store.entries.length;
      final changed = store.updateNotice!.entryIds;
      expect(changed, hasLength(6));

      await show(tester, store);
      // Straight to Home: a ledger that was kept before has had its first run.
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(FirstRunScreen), findsNothing);
      // The inbox was read on the way in, and no message was booked twice.
      expect(store.entries.length, before);
      expect(store.messages.length, december.length);
      expect(store.reviewItems, isEmpty);
      // What moved between the user's own accounts is the fixture's, now
      // that version 1's rows are read as they should be.
      expect(
        store.entries
            .where((e) => e.kind == EntryKind.move)
            .fold<int>(0, (sum, e) => sum + e.amountMinor),
        expected['movedMinor'],
      );

      expect(find.text(line), findsOneWidget);
      await tester.tap(find.text(line));
      await _until(
        tester,
        () => find.byType(LedgerScreen).evaluate().isNotEmpty,
      );
      // The ledger shows those entries and no others, whatever their month.
      expect(find.byType(EntryRow), findsNWidgets(changed.length));
      final titles = {
        for (final row in tester.widgetList<EntryRow>(find.byType(EntryRow)))
          row.title,
      };
      expect(titles, isNot(contains('CHALDAL')));

      // Back on Home the line is gone, and it does not come back.
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.text(line), findsNothing);
      await tester.runAsync(() async {
        expect(
          await store.repos!.settings.get('v4_notice_seen'),
          '1',
        );
      });
    });

    testWidgets('the line is not shown a second time the app opens',
        (tester) async {
      _phone(tester);
      final rows = [for (final m in december) asVersion1Kept(m)];
      late String path;
      final first = LedgerStore();
      await tester.runAsync(() async {
        path = await writeVersion4File(dir, rows);
        final ldb = await LedgerDatabase.openAtPath(path);
        await LedgerRepositories(ldb).settings.put('demo_now_ms', '$nowMs');
        await first.init(
          demo: false,
          databaseOverride: ldb,
          inboxSource: FakeInboxSource(const []),
          smsAccess: FakeSmsAccess(SmsAccessState.granted),
        );
      });
      await show(tester, first);
      expect(find.text(line), findsOneWidget);
      // Shown, and not tapped. The app is closed.
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(first.disposeStore);

      final second = LedgerStore();
      await tester.runAsync(() async {
        final ldb = await LedgerDatabase.openAtPath(path);
        await second.init(
          demo: false,
          databaseOverride: ldb,
          inboxSource: FakeInboxSource(const []),
          smsAccess: FakeSmsAccess(SmsAccessState.granted),
        );
      });
      addTearDown(() => tester.runAsync(second.disposeStore));
      expect(second.updateNotice, isNull);
      await show(tester, second);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.text(line), findsNothing);
    });

    /// One row whose amount version 1 kept as 7,187.30, where the message
    /// says 780.00.
    Map<String, dynamic> pathao() =>
        december.firstWhere((m) => (m['body'] as String).contains('PATHAO'));
    List<Map<String, Object?>> oneRowWithAnotherAmount() =>
        [asVersion1Kept(pathao())..['amount'] = 7187.3];

    testWidgets(
        'an amount the new reader reads differently is asked about with both amounts, and "Yes" keeps the old one',
        (tester) async {
      _phone(tester);
      final store = await updated(tester, oneRowWithAnotherAmount());
      await show(tester, store);
      String money(int minor) =>
          LedgerFormat.money(minor, pack: store.primaryPack);

      expect(store.entries.single.amountMinor, 718730);
      await tester.tap(find.text('1 message needs a quick look'));
      await _until(
        tester,
        () => find.byType(ReviewScreen).evaluate().isNotEmpty,
      );
      expect(find.text('Is this right?'), findsOneWidget);
      expect(
        find.text(
          'Your old ledger has ${money(718730)} for this message. '
          'The app now reads ${money(78000)}. '
          'The old amount is counted until you say.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Yes, count it'));
      await _until(tester, () => store.reviewItems.isEmpty && !store.reloading);
      final entry = store.entries.single;
      expect(entry.amountMinor, 718730);
      expect(entry.source, EntrySource.old);
      expect(store.messages.single.state, MessageState.booked);
    });

    testWidgets(
        '"Change" opens the old amount to be put right, and the answer changes the one entry',
        (tester) async {
      _phone(tester);
      final store = await updated(tester, oneRowWithAnotherAmount());
      await show(tester, store);
      final id = store.entries.single.id;
      String money(int minor) =>
          LedgerFormat.money(minor, pack: store.primaryPack);

      await tester.tap(find.text('1 message needs a quick look'));
      await _until(
        tester,
        () => find.byType(ReviewScreen).evaluate().isNotEmpty,
      );
      await tester.tap(find.text('Change'));
      await tester.pumpAndSettle();

      // The amount is filled in with what the old ledger has. It is the
      // balance the message prints, which is how version 1 came by it, so
      // the balance field under it holds the same figure.
      final sameFigure = find.byWidgetPredicate(
        (w) => w is EditableText && w.controller.text == money(718730),
      );
      expect(sameFigure, findsNWidgets(2));
      final amount = sameFigure.first;
      await tester.enterText(amount, '780.00');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await _until(tester, () => store.reviewItems.isEmpty && !store.reloading);

      final entry = store.entries.single;
      expect(entry.id, id);
      expect(entry.amountMinor, 78000);
      expect(entry.kind, EntryKind.spend);
      expect(entry.source, EntrySource.sms);
    });

    testWidgets(
        'a ledger this version cannot read is said to be safe, is left as it was, and can be exported',
        (tester) async {
      _phone(tester);
      late String path;
      late List<int> fileBefore;
      final store = LedgerStore();
      await tester.runAsync(() async {
        // A file with version 4's number whose rows are not version 4's:
        // the update cannot read it and throws.
        path = await writeVersion4File(
          dir,
          [
            {'amount': 780.0},
          ],
          transactionsTable: 'CREATE TABLE transactions('
              'id INTEGER PRIMARY KEY AUTOINCREMENT, amount REAL)',
        );
        fileBefore = File(path).readAsBytesSync();
        await store.init(demo: false, databasePath: path);
      });
      addTearDown(() => tester.runAsync(store.disposeStore));
      expect(store.ready, isTrue);
      expect(store.oldLedgerUnread, isTrue);

      final saved = <(String, List<int>)>[];
      await tester.pumpWidget(BengalLedgerApp(
        store: store,
        incoming: FakeIncomingSource(),
        proofSource: FakeProofSource.demo,
        saveOldLedger: (name, bytes) async {
          saved.add((name, bytes));
          return true;
        },
      ));
      await tester.pumpAndSettle();
      expect(
        find.text('Your old ledger is safe. This update could not read it.'),
        findsOneWidget,
      );
      expect(find.byType(HomeScreen), findsNothing);
      expect(find.byType(FirstRunScreen), findsNothing);

      await tester.tap(find.text('Export it'));
      await _until(tester, () => saved.isNotEmpty);
      expect(saved.single.$1, endsWith('.db'));
      expect(saved.single.$2, fileBefore);
      expect(find.text('Your old ledger was saved'), findsOneWidget);

      // The file is as it was: still version 4, with its row.
      await tester.runAsync(() async {
        expect(File(path).readAsBytesSync(), fileBefore);
        expect(await storedSchemaVersion(path), 4);
        final db = await databaseFactoryFfi.openDatabase(
          path,
          options: OpenDatabaseOptions(readOnly: true),
        );
        try {
          expect(await db.query('transactions'), hasLength(1));
        } finally {
          await db.close();
        }
      });
    });
  });
}
