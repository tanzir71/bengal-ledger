// The joins of the message pipeline, run the way the app runs them: every
// message goes through InboxSyncService into a real database, and the figures
// are read back through LedgerStore. The expected values come from
// handover/data, or are worked out by hand from the rules in
// handover/04-reading-messages.md and written next to the check.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:bengal_ledger/app/ledger_store.dart';
import 'package:bengal_ledger/data/inbox_sync.dart';
import 'package:bengal_ledger/data/ledger_database.dart';
import 'package:bengal_ledger/data/models.dart';
import 'package:bengal_ledger/data/repositories.dart';
import 'package:bengal_ledger/parsing/message_reader.dart';
import 'package:bengal_ledger/parsing/models.dart';
import 'package:bengal_ledger/parsing/packs/packs.dart';
import 'package:bengal_ledger/platform/inbox_source.dart';

import 'support/review_answers.dart';

Map<String, dynamic> _json(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

int _ms(String iso) => DateTime.parse(iso).millisecondsSinceEpoch;

Future<LedgerStore> _demoStore() async {
  final store = LedgerStore();
  await store.init(
    demo: true,
    demoJsonOverride: File('handover/data/demo-month.json').readAsStringSync(),
  );
  return store;
}

InboxSyncService _sync(LedgerRepositories repos, {CountryPack? pack}) {
  final primary = pack ?? PackRegistry.bangladesh;
  return InboxSyncService(
    repos: repos,
    inboxSource: FakeInboxSource(const []),
    reader: MessageReader(primaryPack: primary, activePacks: [primary]),
  );
}

Future<({LedgerDatabase ldb, LedgerRepositories repos})> _emptyLedger() async {
  final ldb = await LedgerDatabase.openInMemory();
  return (ldb: ldb, repos: LedgerRepositories(ldb));
}

Future<LedgerStore> _open(LedgerDatabase ldb, {String pack = 'bd'}) async {
  final repos = LedgerRepositories(ldb);
  await repos.settings.put('primary_pack', pack);
  await repos.settings.put('active_packs', pack);
  final store = LedgerStore();
  await store.init(demo: false, databaseOverride: ldb);
  return store;
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final cases = _json('handover/data/cases.json');
  final markets = _json('handover/data/markets.json');
  final demo = _json('handover/data/demo-month.json');

  group('Proving, through the pipeline', () {
    final taught = cases['taught'] as Map<String, dynamic>;
    final sender = taught['sender'] as String;
    final proving = taught['proving'] as Map<String, dynamic>;

    // The fixture's first two messages, then two made-up ones in the same
    // layout whose balances follow: 7,930.00 - 430.00 = 7,500.00 and
    // 7,500.00 - 250.00 = 7,250.00.
    final bodies = <String>[
      taught['first'] as String,
      (taught['then'] as List).first['body'] as String,
      'Your A/C 5512***88 debited Tk 430.00 at BOOK HOUSE on 23-Dec-26. '
          'Avl Bal Tk 7,500.00. Ref 884402',
      'Your A/C 5512***88 debited Tk 250.00 at TEA STALL on 24-Dec-26. '
          'Avl Bal Tk 7,250.00. Ref 884518',
    ];
    final base = _ms('2026-12-21T10:00:00+06:00');

    Future<int> teach(LedgerRepositories repos, int nowMs) =>
        repos.layouts.insert(StoredLayout(
          country: 'bd',
          provider: sender,
          sender: sender,
          template: taught['template'] as String,
          kind: taught['kind'] as String,
          direction: 'out',
          origin: LayoutOrigin.taught,
          state: LayoutState.proving,
          safeCopy: taught['safeCopy'] as String,
          createdAt: nowMs,
        ));

    test('a taught layout asks, asks, asks, then books (taught.proving)',
        () async {
      final l = await _emptyLedger();
      final layoutId = await teach(l.repos, base);
      final sync = _sync(l.repos);

      final agreed = <int>[];
      final states = <String>[];
      for (var i = 0; i < bodies.length; i++) {
        final at = base + i * 24 * 60 * 60 * 1000;
        await sync.ingestMessages(
          [InboxSms(sender: sender, body: bodies[i], receivedAtMs: at)],
          nowMs: at,
        );
        final row = (await l.repos.layouts.listAll())
            .firstWhere((r) => r.id == layoutId);
        agreed.add(row.agreed);
        final stored = (await l.repos.exec.query(
          'messages',
          where: 'received_at = ?',
          whereArgs: [at],
        ))
            .single;
        states.add(stored['state'] == MessageState.booked ? 'books' : 'asks');
      }

      expect(agreed, List<int>.from(proving['agreedInARow'] as List));
      expect(states, List<String>.from(proving['state'] as List));

      final row = (await l.repos.layouts.listAll())
          .firstWhere((r) => r.id == layoutId);
      expect(row.state, LayoutState.proved);

      // The second and third agreed with the balance before them, so they
      // are counted the moment the layout proves itself. The first had no
      // earlier balance to agree with: it still asks.
      final store = await _open(l.ldb);
      expect(store.entries.length, 3);
      expect(store.reviewMessages.length, 1);
      expect(store.reviewMessages.single.body, bodies.first);

      final entryId = await sync.confirmWaitingMessage(
        store.reviewMessages.single.id!,
        nowMs: base,
      );
      expect(entryId, isNotNull);
      await store.reload();
      expect(store.entries.length, 4);
      expect(store.reviewMessages, isEmpty);
      // The account now says what the last message printed: 7,250.00.
      expect(store.accountBalanceMinor(store.accounts.firstWhere(
        (a) => a.provider == sender,
      )), 725000);
      expect(
        store.computedChecks.where((c) => c.state == CheckState.open),
        isEmpty,
      );
      await store.disposeStore();
    });

    test('a balance that does not follow starts the count again', () async {
      final l = await _emptyLedger();
      final layoutId = await teach(l.repos, base);
      final sync = _sync(l.repos);
      // The third message prints 7,400.00 where 7,500.00 would follow.
      final broken = [
        bodies[0],
        bodies[1],
        bodies[2].replaceFirst('7,500.00', '7,400.00'),
      ];
      for (var i = 0; i < broken.length; i++) {
        final at = base + i * 24 * 60 * 60 * 1000;
        await sync.ingestMessages(
          [InboxSms(sender: sender, body: broken[i], receivedAtMs: at)],
          nowMs: at,
        );
      }
      final row = (await l.repos.layouts.listAll())
          .firstWhere((r) => r.id == layoutId);
      expect(row.state, LayoutState.proving);
      expect(row.agreed, 0);
      expect(await l.repos.entries.listActive(), isEmpty);
      await l.ldb.close();
    });

    test('a correction sends a proved layout back to asking', () async {
      final l = await _emptyLedger();
      final layoutId = await teach(l.repos, base);
      final sync = _sync(l.repos);
      for (var i = 0; i < bodies.length; i++) {
        final at = base + i * 24 * 60 * 60 * 1000;
        await sync.ingestMessages(
          [InboxSms(sender: sender, body: bodies[i], receivedAtMs: at)],
          nowMs: at,
        );
      }
      await sync.noteCorrection('taught:$sender:$layoutId');
      var row = (await l.repos.layouts.listAll())
          .firstWhere((r) => r.id == layoutId);
      expect(row.state, LayoutState.proving);
      expect(row.agreed, 0);

      // 7,250.00 - 100.00 = 7,150.00. It follows, and it asks all the same.
      final at = base + 5 * 24 * 60 * 60 * 1000;
      final report = await sync.ingestMessages([
        InboxSms(
          sender: sender,
          body: 'Your A/C 5512***88 debited Tk 100.00 at CORNER SHOP on '
              '26-Dec-26. Avl Bal Tk 7,150.00. Ref 884777',
          receivedAtMs: at,
        ),
      ], nowMs: at);
      expect(report.waitingCount, 1);
      expect(report.bookedCount, 0);
      row = (await l.repos.layouts.listAll())
          .firstWhere((r) => r.id == layoutId);
      expect(row.agreed, 1);
      await l.ldb.close();
    });

    test('a tested pack counts at once and a pack layout keeps its own row',
        () async {
      final l = await _emptyLedger();
      final sync = _sync(l.repos);
      final first = (demo['messages'] as List).cast<Map<String, dynamic>>()
          .firstWhere((m) => m['sender'] == 'Nagad');
      final report = await sync.ingestMessages([
        InboxSms(
          sender: first['sender'] as String,
          body: first['body'] as String,
          receivedAtMs: _ms(first['at'] as String),
        ),
      ], nowMs: _ms(first['at'] as String));
      expect(report.bookedCount, 1);
      expect(report.waitingCount, 0);
      final rows = await l.repos.layouts.listAll();
      expect(rows.single.origin, LayoutOrigin.pack);
      expect(rows.single.country, 'bd');
      expect(rows.single.state, LayoutState.tested);
      await l.ldb.close();
    });

    test('teaching reads the earlier messages from that sender again',
        () async {
      final l = await _emptyLedger();
      final sync = _sync(l.repos);
      final then = (taught['then'] as List).cast<Map<String, dynamic>>();
      final early = <String>[
        taught['first'] as String,
        then[0]['body'] as String, // fits the layout
        then[1]['body'] as String, // a credit: does not fit
        then[2]['body'] as String, // a code: never kept
      ];
      final report = await sync.ingestMessages([
        for (var i = 0; i < early.length; i++)
          InboxSms(
            sender: sender,
            body: early[i],
            receivedAtMs: base + i * 60 * 60 * 1000,
          ),
      ], nowMs: base + 5 * 60 * 60 * 1000);
      // No layout knows the sender yet: nothing is counted.
      expect(report.bookedCount, 0);
      expect(report.ignoredCount, 1);
      expect(await l.repos.entries.listActive(), isEmpty);

      final layoutId = await teach(l.repos, base);
      final again = await sync.readWaitingAgain(sender: sender, nowMs: base);
      expect(again.ignoredCount, 0);

      final stored = (await l.repos.messages.listByState(MessageState.review))
        ..sort((a, b) => a.receivedAt.compareTo(b.receivedAt));
      expect(stored.length, 3);
      final key = 'taught:$sender:$layoutId';
      expect(stored[0].layout, key);
      expect(stored[1].layout, key);
      expect(stored[2].layout, isNot(key));

      // The two that fit now come with every answer filled in.
      final expectThen = then[0]['expect'] as Map<String, dynamic>;
      final reading = (await sync.readStored(stored[1]))!;
      expect(reading.kind, expectThen['kind']);
      expect(reading.amountMinor, expectThen['amountMinor']);
      expect(reading.balanceMinor, expectThen['balanceMinor']);
      expect(reading.party, expectThen['party']);
      expect(reading.reference, expectThen['reference']);
      expect(await sync.readStored(stored[2]), isNull);

      // One balance has followed another, so the count stands at one, and
      // the counters of screen 28 are as they were.
      final row = (await l.repos.layouts.listAll())
          .firstWhere((r) => r.id == layoutId);
      expect(row.agreed, 1);
      expect(await l.repos.settings.getInt('messages_read'), 4);
      expect(await l.repos.settings.getInt('messages_kept'), 3);
      await l.ldb.close();
    });
  });

  group('Worth a look, through the pipeline', () {
    Future<List<LedgerQuestion>> open(LedgerStore store) =>
        store.repos!.questions.listOpen();

    test('the demo month raises no question and leaves 3 in Review', () async {
      final store = await _demoStore();
      expect(await open(store), isEmpty);
      expect(store.reviewMessages.length,
          (demo['expect'] as Map<String, dynamic>)['reviewCount']);
      expect(store.reviewCount,
          (demo['expect'] as Map<String, dynamic>)['reviewCount']);
      await store.disposeStore();
    });

    test('the Kenya week raises no question', () async {
      final kw = markets['kenyaWeek'] as Map<String, dynamic>;
      final opening = kw['opening'] as Map<String, dynamic>;
      final l = await _emptyLedger();
      var sort = 1;
      for (final e in (kw['accounts'] as Map<String, dynamic>).entries) {
        final isCash = e.value == AccountType.cash;
        await l.repos.accounts.upsert(Account(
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
      final sync = _sync(l.repos, pack: PackRegistry.kenya);
      final now = _ms(kw['now'] as String);
      await sync.ingestMessages([
        for (final m in (kw['messages'] as List).cast<Map<String, dynamic>>())
          InboxSms(
            sender: m['sender'] as String,
            body: m['body'] as String,
            receivedAtMs: _ms(m['at'] as String),
          ),
      ], nowMs: now);
      await answerEveryIsThisRight(sync, l.repos, nowMs: now);
      expect((await l.repos.entries.listActive()).length,
          (kw['expect'] as Map<String, dynamic>)['entries']);
      expect(await l.repos.questions.listOpen(), isEmpty);
      await l.ldb.close();
    });

    test('paidTwice: both are counted and one question sits in Review',
        () async {
      final c = cases['paidTwice'] as Map<String, dynamic>;
      final exp = c['expect'] as Map<String, dynamic>;
      final store = await _demoStore();
      final before = store.entries.length;
      final sync = _sync(store.repos!);
      for (final m in (c['messages'] as List).cast<Map<String, dynamic>>()) {
        final at = _ms(m['at'] as String);
        await sync.ingestMessages([
          InboxSms(
            sender: m['sender'] as String,
            body: m['body'] as String,
            receivedAtMs: at,
          ),
        ], nowMs: at);
      }
      await store.reload();

      expect(store.entries.length - before, exp['entries']);
      final questions = await open(store);
      expect(questions.single.kind, exp['question']);
      final first = store.entries
          .firstWhere((e) => e.id == questions.single.otherEntryId);
      final second =
          store.entries.firstWhere((e) => e.id == questions.single.entryId);
      expect(first.party, exp['party']);
      expect(second.party, exp['party']);
      expect(first.amountMinor, exp['amountMinor']);
      expect(second.amountMinor, exp['amountMinor']);
      expect((second.occurredAt - first.occurredAt) ~/ 60000,
          exp['minutesApart']);
      final bkash = store.accounts.firstWhere((a) => a.name == 'bKash');
      expect(store.accountBalanceMinor(bkash), exp['balanceMinor']);
      // A Review item, on top of the three messages that already wait.
      expect(store.reviewCount,
          ((demo['expect'] as Map<String, dynamic>)['reviewCount'] as int) + 1);

      // Reading the same two again asks nothing new.
      await sync.ingestMessages([
        for (final m in (c['messages'] as List).cast<Map<String, dynamic>>())
          InboxSms(
            sender: m['sender'] as String,
            body: m['body'] as String,
            receivedAtMs: _ms(m['at'] as String),
          ),
      ], nowMs: store.now.millisecondsSinceEpoch);
      expect((await open(store)).length, 1);
      await store.disposeStore();
    });

    test('chargeCheck: a charge above the usual one is asked about', () async {
      final c = cases['chargeCheck'] as Map<String, dynamic>;
      final m = c['message'] as Map<String, dynamic>;
      final store = await _demoStore();
      final total = store.totalBalanceMinor;
      final at = _ms(m['at'] as String);
      await _sync(store.repos!).ingestMessages([
        InboxSms(
          sender: m['sender'] as String,
          body: m['body'] as String,
          receivedAtMs: at,
        ),
      ], nowMs: at);
      await store.reload();
      final questions = await open(store);
      expect(questions.single.kind,
          (c['expect'] as Map<String, dynamic>)['question']);
      // The question changes no total: only the cash-out's own charge of
      // 50.00 left the money the user has (the 2,000.00 became cash).
      expect(store.totalBalanceMinor, total - 5000);
      await store.disposeStore();
    });

    test('priceChange: a bill that was 1,050.00 six times comes as 1,200.00',
        () async {
      final c = cases['priceChange'] as Map<String, dynamic>;
      final m = c['message'] as Map<String, dynamic>;
      final exp = c['expect'] as Map<String, dynamic>;
      final store = await _demoStore();
      final at = _ms(m['at'] as String);
      await _sync(store.repos!).ingestMessages([
        InboxSms(
          sender: m['sender'] as String,
          body: m['body'] as String,
          receivedAtMs: at,
        ),
      ], nowMs: at);
      await store.reload();
      final questions = await open(store);
      expect(questions.single.kind, exp['question']);
      final entry =
          store.entries.firstWhere((e) => e.id == questions.single.entryId);
      expect(entry.party, c['party']);
      expect(entry.amountMinor, exp['nowMinor']);
      final earlier = store.entries
          .where((e) =>
              e.kind == EntryKind.spend &&
              e.party == c['party'] &&
              e.id != entry.id)
          .map((e) => e.amountMinor)
          .toList();
      expect(earlier, List<int>.from(c['earlierMinor'] as List));
      await store.disposeStore();
    });

    test('a year-old message is history and asks nothing', () async {
      final c = cases['paidTwice'] as Map<String, dynamic>;
      final store = await _demoStore();
      // The same two payments, read a year after they happened.
      final yearLater = _ms('2027-12-22T13:14:00+06:00');
      await _sync(store.repos!).ingestMessages([
        for (final m in (c['messages'] as List).cast<Map<String, dynamic>>())
          InboxSms(
            sender: m['sender'] as String,
            body: m['body'] as String,
            receivedAtMs: _ms(m['at'] as String),
          ),
      ], nowMs: yearLater);
      expect(await open(store), isEmpty);
      await store.disposeStore();
    });
  });

  group('A charge that comes as its own message (Nigeria)', () {
    final samples = (markets['samples'] as List).cast<Map<String, dynamic>>();
    final transfer = samples.firstWhere(
      (s) => (s['body'] as String).contains('OUTWARD TRANSFER'),
    );
    final charge = samples.firstWhere(
      (s) => (s['expect'] as Map<String, dynamic>)['kind'] == 'charge',
    );
    final at = _ms('2026-08-23T09:36:00+01:00');

    test('becomes the charge of the transfer just before it', () async {
      final l = await _emptyLedger();
      final sync = _sync(l.repos, pack: PackRegistry.nigeria);
      await sync.ingestMessages([
        InboxSms(
          sender: transfer['sender'] as String,
          body: transfer['body'] as String,
          receivedAtMs: at,
        ),
        InboxSms(
          sender: charge['sender'] as String,
          body: charge['body'] as String,
          receivedAtMs: at + 20 * 1000,
        ),
      ], nowMs: at + 60 * 1000);

      // The transfer asks what it was for. The charge is read in full and,
      // Nigeria being a proving pack, asks "Is this right?".
      final waiting = (await l.repos.messages.listByState(MessageState.review))
        ..sort((a, b) => a.receivedAt.compareTo(b.receivedAt));
      expect(waiting.length, 2);
      final texp = transfer['expect'] as Map<String, dynamic>;
      await sync.answerReviewMessage(
        messageId: waiting[0].id!,
        kind: EntryKind.spend,
        amountMinor: texp['amountMinor'] as int,
        currency: 'NGN',
        accountId: waiting[0].accountId,
        party: texp['party'] as String,
        category: 'Family',
        nowMs: at + 60 * 1000,
      );
      expect(await sync.confirmWaitingMessage(waiting[1].id!, nowMs: at),
          isNotNull);

      final store = await _open(l.ldb, pack: 'ng');
      final cexp = charge['expect'] as Map<String, dynamic>;
      expect(store.entries.length, 1);
      expect(store.entries.single.amountMinor, texp['amountMinor']);
      expect(store.entries.single.feeMinor, cexp['amountMinor']);
      expect(store.entries.single.category, 'Family');
      final account = store.accounts.firstWhere((a) => a.type == AccountType.bank);
      expect(store.accountBalanceMinor(account), cexp['balanceMinor']);
      expect(
        store.computedChecks.where((c) => c.state == CheckState.open),
        isEmpty,
      );
      await store.disposeStore();
    });

    test('with no transfer before it, it is spending under Charges', () async {
      final l = await _emptyLedger();
      final sync = _sync(l.repos, pack: PackRegistry.nigeria);
      await sync.ingestMessages([
        InboxSms(
          sender: charge['sender'] as String,
          body: charge['body'] as String,
          receivedAtMs: at,
        ),
      ], nowMs: at);
      await answerEveryIsThisRight(sync, l.repos, nowMs: at);
      final entries = await l.repos.entries.listActive();
      expect(entries.single.kind, EntryKind.spend);
      expect(entries.single.category, 'Charges');
      expect(entries.single.amountMinor,
          (charge['expect'] as Map<String, dynamic>)['amountMinor']);
      await l.ldb.close();
    });
  });

  group('Money that comes in from the user\'s own bank', () {
    final messages = (demo['messages'] as List).cast<Map<String, dynamic>>();
    final deposit = messages.firstWhere(
      (m) => (m['body'] as String).contains('deposit from iBanking'),
    );
    final depositAt = _ms(deposit['at'] as String);

    // The deposit prints 11,820.50 after 10,000.00 came in, so the wallet
    // stood at 1,820.50 before it.
    InboxSms earlier(int at) => InboxSms(
          sender: 'bKash',
          body: 'Payment Tk 100.00 to TEA STALL successful. Fee Tk 0.00. '
              'Balance Tk 1,820.50. TrxID DL00AA00AA at 01/12/2026 08:00',
          receivedAtMs: at,
        );

    test('with the bank side never seen, it opens no gap', () async {
      final l = await _emptyLedger();
      final sync = _sync(l.repos);
      await sync.ingestMessages([
        earlier(depositAt - 60 * 60 * 1000),
        InboxSms(
          sender: deposit['sender'] as String,
          body: deposit['body'] as String,
          receivedAtMs: depositAt,
        ),
      ], nowMs: depositAt);
      final store = await _open(l.ldb);
      final bkash = store.accounts.firstWhere((a) => a.name == 'bKash');
      expect(store.accountBalanceMinor(bkash), 1182050);
      expect(
        store.computedChecks.where((c) => c.state == CheckState.open),
        isEmpty,
      );
      final move = store.entries.firstWhere((e) => e.kind == EntryKind.move);
      expect(move.toAccountId, bkash.id);
      expect(move.accountId, isNull);
      await store.disposeStore();
    });

    test('the bank message joins it, in the same reading or the next one',
        () async {
      final bank = messages.firstWhere(
        (m) =>
            m['sender'] == 'DBBL' &&
            (_ms(m['at'] as String) - depositAt).abs() <= 30 * 60 * 1000 &&
            (m['body'] as String).contains('debited'),
      );
      final bankAt = _ms(bank['at'] as String);
      for (final bankFirst in [true, false]) {
        final l = await _emptyLedger();
        final bankSms = InboxSms(
          sender: bank['sender'] as String,
          body: bank['body'] as String,
          receivedAtMs: bankAt,
        );
        final walletSms = InboxSms(
          sender: deposit['sender'] as String,
          body: deposit['body'] as String,
          receivedAtMs: depositAt,
        );
        // Two readings by two services, as when the app is closed between
        // the two messages.
        await _sync(l.repos).ingestMessages(
          [bankFirst ? bankSms : walletSms],
          nowMs: depositAt,
        );
        final second = await _sync(l.repos).ingestMessages(
          [bankFirst ? walletSms : bankSms],
          nowMs: depositAt,
        );
        expect(second.joinedTransfers, 1, reason: 'bank first: $bankFirst');

        final store = await _open(l.ldb);
        expect(store.entries.length, 1, reason: 'bank first: $bankFirst');
        final move = store.entries.single;
        expect(move.kind, EntryKind.move);
        expect(move.amountMinor, 1000000);
        final from = store.accounts.firstWhere((a) => a.id == move.accountId);
        final to = store.accounts.firstWhere((a) => a.id == move.toAccountId);
        expect(from.type, AccountType.bank);
        expect(to.name, 'bKash');
        expect(store.reviewMessages, isEmpty);
        await store.disposeStore();
      }
    });

    test('the same deposit told twice makes one entry', () async {
      final l = await _emptyLedger();
      final sync = _sync(l.repos);
      await sync.ingestMessages([
        InboxSms(
          sender: deposit['sender'] as String,
          body: deposit['body'] as String,
          receivedAtMs: depositAt,
        ),
      ], nowMs: depositAt);
      // The provider sends it again an hour later.
      await _sync(l.repos).ingestMessages([
        InboxSms(
          sender: deposit['sender'] as String,
          body: deposit['body'] as String,
          receivedAtMs: depositAt + 60 * 60 * 1000,
        ),
      ], nowMs: depositAt + 60 * 60 * 1000);
      expect((await l.repos.entries.listActive()).length, 1);
      await l.ldb.close();
    });
  });

  group('A message held as not confirmed, answered by the user', () {
    final nc = cases['notConfirmed'] as Map<String, dynamic>;
    final ncCases = (nc['cases'] as List).cast<Map<String, dynamic>>();

    Future<({LedgerStore store, InboxSyncService sync, LedgerMessage held})>
        hold(Map<String, dynamic> c) async {
      final store = await _demoStore();
      final sync = _sync(store.repos!);
      final at = _ms(c['at'] as String);
      await sync.ingestMessages([
        InboxSms(
          sender: c['sender'] as String,
          body: c['body'] as String,
          receivedAtMs: at,
        ),
      ], nowMs: at);
      await store.reload();
      return (
        store: store,
        sync: sync,
        held: store.notConfirmedMessages.single,
      );
    }

    test('"It never came": nothing is counted and no balance is kept',
        () async {
      final h = await hold(ncCases[0]);
      final total = h.store.totalBalanceMinor;
      final entries = h.store.entries.length;
      await h.sync.heldMessageNeverCame(h.held.id!);
      await h.store.reload();
      expect(h.store.notConfirmedMessages, isEmpty);
      expect(h.store.messages.firstWhere((m) => m.id == h.held.id).state,
          MessageState.notCounted);
      expect(h.store.totalBalanceMinor, total);
      expect(h.store.entries.length, entries);
      await h.store.disposeStore();
    });

    test('"It is in my balance", from a phone number: counted, no gap',
        () async {
      final c = ncCases[0];
      final exp = c['expect'] as Map<String, dynamic>;
      final h = await hold(c);
      final total = h.store.totalBalanceMinor;
      final gaps = h.store.computedChecks
          .where((k) => k.state == CheckState.open)
          .length;
      expect(await h.sync.heldMessageCame(h.held.id!, nowMs: h.held.receivedAt),
          isNotNull);
      await h.store.reload();
      expect(h.store.notConfirmedMessages, isEmpty);
      // 4,790.00 + 5,000.00: what the message should have printed.
      final nagad = h.store.accounts.firstWhere((a) => a.name == 'Nagad');
      expect(h.store.accountBalanceMinor(nagad), exp['shouldPrintMinor']);
      expect(h.store.totalBalanceMinor, total + 500000);
      // Nobody vouches for the balance a phone number printed, so it is not
      // used as a check and opens no gap.
      expect(
        h.store.computedChecks.where((k) => k.state == CheckState.open).length,
        gaps,
      );
      await h.store.disposeStore();
    });

    test('"It is in my balance", from the real sender: counted, one gap opens',
        () async {
      final c = ncCases[1];
      final exp = c['expect'] as Map<String, dynamic>;
      final h = await hold(c);
      final gaps = h.store.computedChecks
          .where((k) => k.state == CheckState.open)
          .length;
      expect(await h.sync.heldMessageCame(h.held.id!, nowMs: h.held.receivedAt),
          isNotNull);
      await h.store.reload();
      final nagad = h.store.accounts.firstWhere((a) => a.name == 'Nagad');
      // The real sender's balance stands: the account says what it printed,
      // and the difference shows as a gap before it.
      expect(h.store.accountBalanceMinor(nagad), exp['printsMinor']);
      final open = h.store.computedChecks
          .where((k) => k.state == CheckState.open)
          .toList();
      expect(open.length, gaps + 1);
      expect(
        open.where((k) => k.accountId == nagad.id).single.gapMinor.abs(),
        exp['differenceMinor'],
      );
      await h.store.disposeStore();
    });
  });

  group('Pasted text, which nobody vouches for', () {
    final demoExpect = demo['expect'] as Map<String, dynamic>;
    final at = _ms('2026-12-22T12:00:00+06:00');

    Future<SyncReport> paste(LedgerStore store, String body) =>
        _sync(store.repos!).ingestMessages(
          [InboxSms(sender: 'bKash', body: body, receivedAtMs: at)],
          nowMs: at,
          origin: MessageOrigin.pasted,
        );

    test('money in is counted when its balance follows', () async {
      final store = await _demoStore();
      // bKash stands at 4,402.30. 4,402.30 + 500.00 = 4,902.30.
      final bkash = (demoExpect['balancesMinor'] as Map)['bKash'] as int;
      expect(bkash, 440230);
      final report = await paste(
        store,
        'You have received Tk 500.00 from 01712****55. Ref N/A. Fee Tk 0.00. '
        'Balance Tk 4,902.30. TrxID DLP1AA11BB at 22/12/2026 12:00',
      );
      expect(report.bookedCount, 1);
      expect(report.notConfirmedCount, 0);
      await store.disposeStore();
    });

    test('money in whose balance does not follow is held', () async {
      final store = await _demoStore();
      final total = store.totalBalanceMinor;
      final report = await paste(
        store,
        'You have received Tk 500.00 from 01712****55. Ref N/A. Fee Tk 0.00. '
        'Balance Tk 9,999.00. TrxID DLP1AA11BB at 22/12/2026 12:00',
      );
      expect(report.bookedCount, 0);
      expect(report.notConfirmedCount, 1);
      await store.reload();
      expect(store.notConfirmedMessages.single.origin, MessageOrigin.pasted);
      expect(store.totalBalanceMinor, total);
      await store.disposeStore();
    });

    test('money out that does not fit the balance goes to Review, filled in',
        () async {
      final store = await _demoStore();
      final total = store.totalBalanceMinor;
      final report = await paste(
        store,
        'Payment Tk 300.00 to FOOD COURT successful. Fee Tk 0.00. '
        'Balance Tk 1,000.00. TrxID DLP2CC22DD at 22/12/2026 12:00',
      );
      expect(report.bookedCount, 0);
      expect(report.waitingCount, 1);
      await store.reload();
      expect(store.totalBalanceMinor, total);
      final waiting = store.reviewMessages
          .firstWhere((m) => m.origin == MessageOrigin.pasted);
      final reading = (await _sync(store.repos!).readStored(waiting))!;
      expect(reading.amountMinor, 30000);
      expect(reading.party, 'FOOD COURT');
      await store.disposeStore();
    });

    test('the pasted fixture closes the gap of the demo month', () async {
      final c = cases['pasted'] as Map<String, dynamic>;
      final exp = c['expect'] as Map<String, dynamic>;
      final store = await _demoStore();
      final gap = demoExpect['gap'] as Map<String, dynamic>;
      expect(
        store.computedChecks
            .where((k) => k.state == CheckState.open)
            .single
            .gapMinor
            .abs(),
        gap['amountMinor'],
      );
      final report = await _sync(store.repos!).ingestMessages(
        [
          InboxSms(
            sender: exp['provider'] as String,
            body: c['text'] as String,
            receivedAtMs: _ms(exp['at'] as String),
          ),
        ],
        nowMs: store.now.millisecondsSinceEpoch,
        origin: MessageOrigin.pasted,
      );
      expect(report.bookedCount, 1);
      await store.reload();
      expect(
        store.computedChecks.where((k) => k.state == CheckState.open).length,
        exp['gapAfterMinor'],
      );
      await store.disposeStore();
    });
  });
}
