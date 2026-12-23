import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:bengal_ledger/app/ledger_store.dart';
import 'package:bengal_ledger/data/fingerprint.dart';
import 'package:bengal_ledger/data/inbox_sync.dart';
import 'package:bengal_ledger/data/ledger_database.dart';
import 'package:bengal_ledger/data/models.dart';
import 'package:bengal_ledger/data/repositories.dart';
import 'package:bengal_ledger/parsing/message_reader.dart';
import 'package:bengal_ledger/parsing/packs/packs.dart';
import 'package:bengal_ledger/platform/inbox_source.dart';

import 'baseline/v1_reader.dart';
import 'support/version1_ledger.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('Schema 5 in-memory database and repositories', () {
    late LedgerDatabase ldb;
    late LedgerRepositories repos;

    setUp(() async {
      ldb = await LedgerDatabase.openInMemory();
      repos = LedgerRepositories(ldb);
    });

    tearDown(() async {
      await ldb.close();
    });

    test('creates all Schema 5 tables, columns, and foreign keys', () async {
      final tables = await ldb.db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table'",
      );
      final names = tables.map((r) => r['name'] as String).toSet();
      expect(
        names,
        containsAll([
          'accounts',
          'messages',
          'entries',
          'entry_messages',
          'people',
          'rules',
          'checks',
          'plans',
          'layouts',
          'questions',
          'settings',
        ]),
      );

      final fk = await ldb.db.rawQuery('PRAGMA foreign_keys');
      expect(fk.first.values.first, 1);
    });

    test('Fault 10: money is stored and summed as integer minor units without double drift', () async {
      final cash = await repos.accounts.ensureCashAccount('BDT');

      // Classic IEEE-754 trap: 0.10 + 0.20 = 0.30000000000000004 in double.
      // In minor units: 10 + 20 = 30 exact.
      expect(MoneyMinor.parse('0.10'), 10);
      expect(MoneyMinor.parse('0.20'), 20);
      expect(MoneyMinor.parse('1,03,200.55'), 10320055);
      expect(MoneyMinor.parse('500'), 50000);
      expect(MoneyMinor.formatPlain(10320055), '103200.55');

      final now = DateTime.utc(2026, 12, 22, 10, 0).millisecondsSinceEpoch;
      await repos.entries.insert(LedgerEntry(
        kind: EntryKind.spend,
        amountMinor: MoneyMinor.parse('0.10'),
        currency: 'BDT',
        accountId: cash.id,
        party: 'Shop A',
        occurredAt: now,
        source: EntrySource.hand,
        createdAt: now,
        updatedAt: now,
      ));
      await repos.entries.insert(LedgerEntry(
        kind: EntryKind.spend,
        amountMinor: MoneyMinor.parse('0.20'),
        currency: 'BDT',
        accountId: cash.id,
        party: 'Shop B',
        occurredAt: now + 1000,
        source: EntrySource.hand,
        createdAt: now + 1000,
        updatedAt: now + 1000,
      ));

      final spent = await repos.entries.sumSpentMinor(currency: 'BDT');
      expect(spent, 30);
      expect(spent, isA<int>());
    });

    test('Fault 1: editing an SMS entry preserves its linked message and account', () async {
      final wallet = await repos.accounts.upsert(const Account(
        provider: 'bkash',
        mask: 'wallet',
        name: 'bKash',
        type: AccountType.wallet,
        currency: 'BDT',
      ));

      final ts = DateTime.utc(2026, 12, 10, 12, 0).millisecondsSinceEpoch;
      const body = 'Payment Tk 300.00 to SHOPNO successful. Balance Tk 1,234.56.';
      final msgId = await repos.messages.insert(LedgerMessage(
        fingerprint: inboxFingerprint(sender: 'bKash', receivedAtMs: ts, body: body),
        sender: 'bKash',
        body: body,
        receivedAt: ts,
        state: MessageState.booked,
        origin: MessageOrigin.inbox,
        statedBalanceMinor: 123456,
        accountId: wallet.id,
      ));

      final entryId = await repos.entries.insert(
        LedgerEntry(
          kind: EntryKind.spend,
          amountMinor: 30000,
          currency: 'BDT',
          accountId: wallet.id,
          party: 'SHOPNO',
          occurredAt: ts,
          source: EntrySource.sms,
          createdAt: ts,
          updatedAt: ts,
        ),
        messageIds: [msgId],
      );

      // Edit party, category, and note.
      await repos.entries.updateFields(
        entryId,
        party: 'Shwapno',
        category: 'Groceries',
        note: 'Weekly vegetables',
        updatedAt: ts + 60000,
      );

      final updated = await repos.entries.getById(entryId);
      expect(updated, isNotNull);
      expect(updated!.accountId, wallet.id);
      expect(updated.source, EntrySource.sms);
      expect(updated.party, 'Shwapno');
      expect(updated.category, 'Groceries');
      expect(updated.note, 'Weekly vegetables');

      final linkedMessages = await repos.messages.forEntry(entryId);
      expect(linkedMessages, hasLength(1));
      expect(linkedMessages.first.body, body);
      expect(linkedMessages.first.sender, 'bKash');
    });

    test('Fault 2: deleted entries stay deleted and block re-import by fingerprint; clearDeleted keeps fingerprint', () async {
      final wallet = await repos.accounts.upsert(const Account(
        provider: 'bkash',
        mask: 'wallet',
        name: 'bKash',
        type: AccountType.wallet,
        currency: 'BDT',
      ));

      final ts = DateTime.utc(2026, 12, 11, 9, 15).millisecondsSinceEpoch;
      const body = 'Payment Tk 250.00 to CAFE successful. Balance Tk 984.56.';
      final fp = inboxFingerprint(sender: 'bKash', receivedAtMs: ts, body: body);

      final msgId = await repos.messages.insert(LedgerMessage(
        fingerprint: fp,
        sender: 'bKash',
        body: body,
        receivedAt: ts,
        state: MessageState.booked,
        origin: MessageOrigin.inbox,
        accountId: wallet.id,
      ));
      final entryId = await repos.entries.insert(
        LedgerEntry(
          kind: EntryKind.spend,
          amountMinor: 25000,
          currency: 'BDT',
          accountId: wallet.id,
          party: 'CAFE',
          occurredAt: ts,
          source: EntrySource.sms,
          createdAt: ts,
          updatedAt: ts,
        ),
        messageIds: [msgId],
      );

      // Soft delete
      await repos.entries.softDelete(entryId, deletedAt: ts + 5000);
      expect(await repos.entries.listActive(), isEmpty);
      expect(await repos.entries.listDeleted(), hasLength(1));

      // Fingerprint still exists -> prevents re-import!
      expect(await repos.messages.existsByFingerprint(fp), isTrue);

      // Restore works
      await repos.entries.restore(entryId);
      expect(await repos.entries.listActive(), hasLength(1));
      expect(await repos.entries.listDeleted(), isEmpty);

      // Delete again and clear deleted -> entry removed, body cleared, fingerprint kept!
      await repos.entries.softDelete(entryId, deletedAt: ts + 10000);
      await repos.entries.clearDeleted();
      expect(await repos.entries.listDeleted(), isEmpty);
      expect(await repos.messages.existsByFingerprint(fp), isTrue);
      final storedMsg = await repos.messages.getByFingerprint(fp);
      expect(storedMsg, isNotNull);
      expect(storedMsg!.body, isEmpty);
    });

    test('Fault 3: two same-day same-amount payments from the same sender are both kept', () async {
      final wallet = await repos.accounts.upsert(const Account(
        provider: 'bkash',
        mask: 'wallet',
        name: 'bKash',
        type: AccountType.wallet,
        currency: 'BDT',
      ));

      final ts1 = DateTime.utc(2026, 12, 12, 10, 0).millisecondsSinceEpoch;
      final ts2 = DateTime.utc(2026, 12, 12, 14, 30).millisecondsSinceEpoch;
      const body1 = 'Received Recharge request of Tk 50.00 for 01700****01. TrxID AAA111.';
      const body2 = 'Received Recharge request of Tk 50.00 for 01700****01. TrxID BBB222.';

      final fp1 = inboxFingerprint(sender: 'bKash', receivedAtMs: ts1, body: body1);
      final fp2 = inboxFingerprint(sender: 'bKash', receivedAtMs: ts2, body: body2);
      expect(fp1, isNot(fp2));

      final m1 = await repos.messages.insert(LedgerMessage(
        fingerprint: fp1,
        sender: 'bKash',
        body: body1,
        receivedAt: ts1,
        state: MessageState.booked,
        origin: MessageOrigin.inbox,
        accountId: wallet.id,
      ));
      final m2 = await repos.messages.insert(LedgerMessage(
        fingerprint: fp2,
        sender: 'bKash',
        body: body2,
        receivedAt: ts2,
        state: MessageState.booked,
        origin: MessageOrigin.inbox,
        accountId: wallet.id,
      ));

      await repos.entries.insert(
        LedgerEntry(
          kind: EntryKind.spend,
          amountMinor: 5000,
          currency: 'BDT',
          accountId: wallet.id,
          party: '01700****01',
          occurredAt: ts1,
          source: EntrySource.sms,
          createdAt: ts1,
          updatedAt: ts1,
        ),
        messageIds: [m1],
      );
      await repos.entries.insert(
        LedgerEntry(
          kind: EntryKind.spend,
          amountMinor: 5000,
          currency: 'BDT',
          accountId: wallet.id,
          party: '01700****01',
          occurredAt: ts2,
          source: EntrySource.sms,
          createdAt: ts2,
          updatedAt: ts2,
        ),
        messageIds: [m2],
      );

      final entries = await repos.entries.listActive();
      expect(entries, hasLength(2));
      expect(await repos.entries.sumSpentMinor(currency: 'BDT'), 10000);
    });

    test('Fault 9: sums filter by currency so changing country does not relabel other currencies', () async {
      final cashBdt = await repos.accounts.ensureCashAccount('BDT');
      final cardUsd = await repos.accounts.upsert(const Account(
        provider: 'card',
        mask: '4111',
        name: 'Card 4111',
        type: AccountType.card,
        currency: 'USD',
      ));

      final ts = DateTime.utc(2026, 12, 15, 11, 0).millisecondsSinceEpoch;
      await repos.entries.insert(LedgerEntry(
        kind: EntryKind.spend,
        amountMinor: 50000, // BDT 500.00
        currency: 'BDT',
        accountId: cashBdt.id,
        party: 'Groceries',
        occurredAt: ts,
        source: EntrySource.hand,
        createdAt: ts,
        updatedAt: ts,
      ));
      await repos.entries.insert(LedgerEntry(
        kind: EntryKind.spend,
        amountMinor: 1599, // USD 15.99
        currency: 'USD',
        accountId: cardUsd.id,
        party: 'NETFLIX.COM',
        occurredAt: ts + 1000,
        source: EntrySource.sms,
        createdAt: ts + 1000,
        updatedAt: ts + 1000,
      ));

      expect(await repos.entries.sumSpentMinor(currency: 'BDT'), 50000);
      expect(await repos.entries.sumSpentMinor(currency: 'USD'), 1599);
      expect(await repos.entries.sumSpentMinor(currency: 'INR'), 0);
      final otherCounts = await repos.entries.countOtherCurrencies(primaryCurrency: 'BDT');
      expect(otherCounts, {'USD': 1});
    });

    test('splitting an entry replaces parent in active totals and enforces exact sum', () async {
      final cash = await repos.accounts.ensureCashAccount('BDT');
      final ts = DateTime.utc(2026, 12, 18, 16, 0).millisecondsSinceEpoch;

      final parentId = await repos.entries.insert(LedgerEntry(
        kind: EntryKind.spend,
        amountMinor: 100000, // 1,000.00
        currency: 'BDT',
        accountId: cash.id,
        party: 'Superstore',
        category: 'Shopping',
        occurredAt: ts,
        source: EntrySource.hand,
        createdAt: ts,
        updatedAt: ts,
      ));

      // Mismatched split sum must fail
      await expectLater(
        () => repos.entries.splitEntry(
          parentId,
          const [
            EntrySplit(amountMinor: 60000, category: 'Groceries'),
            EntrySplit(amountMinor: 30000, category: 'Health'),
          ],
          nowMs: ts + 1000,
        ),
        throwsArgumentError,
      );

      // Exact split succeeds
      final childIds = await repos.entries.splitEntry(
        parentId,
        const [
          EntrySplit(amountMinor: 65000, category: 'Groceries', party: 'Superstore'),
          EntrySplit(amountMinor: 35000, category: 'Health', party: 'Superstore'),
        ],
        nowMs: ts + 2000,
      );
      expect(childIds, hasLength(2));

      final active = await repos.entries.listActive();
      expect(active, hasLength(2));
      expect(active.every((e) => e.parentId == parentId), isTrue);
      expect(await repos.entries.sumSpentMinor(currency: 'BDT'), 100000);
    });
  });

  group('Version 4 to Version 5 migration', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bl_v4_mig_');
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    Future<String> createSeededV4Db() async {
      final dbPath = '${tempDir.path}${Platform.pathSeparator}bengal_ledger.db';
      final db = await databaseFactoryFfi.openDatabase(
        dbPath,
        options: OpenDatabaseOptions(
          version: 4,
          onCreate: (db, version) async {
            await db.execute('''
              CREATE TABLE transactions(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                date TEXT,
                time TEXT,
                amount REAL,
                currency TEXT,
                country TEXT,
                type TEXT,
                source TEXT,
                description TEXT,
                from_account TEXT,
                from_sender TEXT,
                vendor_or_website TEXT,
                notes TEXT,
                is_deleted INTEGER DEFAULT 0
              )
            ''');
            await db.execute('''
              CREATE TABLE custom_senders(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                sender_name TEXT UNIQUE
              )
            ''');
            await db.execute('''
              CREATE TABLE settings(
                key TEXT PRIMARY KEY,
                value TEXT
              )
            ''');
          },
        ),
      );

      await db.insert('settings', {'key': 'selected_country', 'value': 'Bangladesh (BDT)'});
      await db.insert('custom_senders', {'sender_name': 'MYBANK'});

      // 1. SMS row with full body
      await db.insert('transactions', {
        'date': '2026-12-01',
        'time': '10:00:00',
        'amount': 300.50,
        'currency': 'BDT',
        'country': 'Bangladesh',
        'type': 'Expense',
        'source': 'sms',
        'description': 'Payment Tk 300.50 to SHOPNO successful.',
        'from_account': 'bKash',
        'from_sender': 'bKash',
        'vendor_or_website': 'Shwapno',
        'notes': 'Milk and bread',
        'is_deleted': 0,
      });

      // 2. Edited SMS row with erased body (fault 1)
      await db.insert('transactions', {
        'date': '2026-12-02',
        'time': '11:30:00',
        'amount': 450.00,
        'currency': 'BDT',
        'country': 'Bangladesh',
        'type': 'Expense',
        'source': 'sms',
        'description': null,
        'from_account': null,
        'from_sender': 'Nagad',
        'vendor_or_website': 'Pharmacy',
        'notes': 'Medicine',
        'is_deleted': 0,
      });

      // 3. Deleted SMS row
      await db.insert('transactions', {
        'date': '2026-12-03',
        'time': '12:00:00',
        'amount': 99.00,
        'currency': 'BDT',
        'country': 'Bangladesh',
        'type': 'Expense',
        'source': 'sms',
        'description': 'Buy 5GB for Tk 99, valid 7 days.',
        'from_account': null,
        'from_sender': 'GP',
        'vendor_or_website': null,
        'notes': null,
        'is_deleted': 1,
      });

      // 4. Hand / manual_cod row
      await db.insert('transactions', {
        'date': '2026-12-04',
        'time': '15:20:00',
        'amount': 850.00,
        'currency': 'BDT',
        'country': 'Bangladesh',
        'type': 'Expense',
        'source': 'manual_cod',
        'description': null,
        'from_account': null,
        'from_sender': null,
        'vendor_or_website': 'Daraz Parcel',
        'notes': 'Paid cash',
        'is_deleted': 0,
      });

      // 5. Second currency (USD) row
      await db.insert('transactions', {
        'date': '2026-12-05',
        'time': '18:00:00',
        'amount': 15.99,
        'currency': 'USD',
        'country': 'Bangladesh',
        'type': 'Expense',
        'source': 'sms',
        'description': 'Purchase txn USD 15.99 from NETFLIX.COM.',
        'from_account': 'Card 4111',
        'from_sender': 'EBL',
        'vendor_or_website': 'NETFLIX.COM',
        'notes': null,
        'is_deleted': 0,
      });

      await db.close();
      return dbPath;
    }

    test('migrates seeded v4 file with backup, zero row loss, deleted intact, custom sender as asked, two currencies', () async {
      final dbPath = await createSeededV4Db();

      final ldb = await LedgerDatabase.openAtPath(dbPath);
      try {
        final repos = LedgerRepositories(ldb);

        // Backup file was created beside bengal_ledger.db
        final backupFile = File('${tempDir.path}${Platform.pathSeparator}bengal_ledger_v4_backup.db');
        expect(backupFile.existsSync(), isTrue);
        expect(backupFile.lengthSync(), greaterThan(0));

        // 4 active rows + 1 deleted row = 5 rows total
        final active = await repos.entries.listActive();
        final deleted = await repos.entries.listDeleted();
        expect(active, hasLength(4));
        expect(deleted, hasLength(1));

        // Deleted row kept its fingerprint so it will not be re-imported
        final deletedMsgs = await repos.messages.forEntry(deleted.first.id!);
        expect(deletedMsgs, hasLength(1));
        expect(deletedMsgs.first.sender, 'GP');
        expect(await repos.messages.existsByFingerprint(deletedMsgs.first.fingerprint), isTrue);

        // Edited row without body became source = 'old' and kept vendor + notes
        final editedOld = active.firstWhere((e) => e.party == 'Pharmacy');
        expect(editedOld.source, EntrySource.old);
        expect(editedOld.amountMinor, 45000);
        expect(editedOld.note, 'Medicine');

        // Hand / manual_cod row became source = 'hand'
        final handRow = active.firstWhere((e) => e.party == 'Daraz Parcel');
        expect(handRow.source, EntrySource.hand);
        expect(handRow.amountMinor, 85000);

        // Two currencies preserved independently
        expect(await repos.entries.sumSpentMinor(currency: 'BDT'), 30050 + 45000 + 85000);
        expect(await repos.entries.sumSpentMinor(currency: 'USD'), 1599);

        // Custom sender became an account in state 'asked'
        final accounts = await repos.accounts.listAll();
        final customAcc = accounts.firstWhere((a) => a.provider == 'MYBANK');
        expect(customAcc.state, AccountState.asked);

        // Settings preserved
        expect(await repos.settings.get('selected_country'), 'Bangladesh (BDT)');
      } finally {
        await ldb.close();
      }
    });

    test('a thrown error during migration rolls back and leaves v4 database untouched', () async {
      final dbPath = await createSeededV4Db();

      await expectLater(
        () => LedgerDatabase.openAtPath(
          dbPath,
          simulateMigrationFailure: true,
        ),
        throwsA(isA<Exception>()),
      );

      // Re-open raw v4 database without upgrading and confirm version is still 4 and all 5 rows remain!
      final raw = await databaseFactoryFfi.openDatabase(
        dbPath,
        options: OpenDatabaseOptions(readOnly: true),
      );
      try {
        expect(await raw.getVersion(), 4);
        final rows = await raw.query('transactions');
        expect(rows, hasLength(5));
        final senders = await raw.query('custom_senders');
        expect(senders, hasLength(1));
      } finally {
        await raw.close();
      }
    });
  });

  // `03`, "Moving version 1 data". The ledger here is the December of
  // `handover/data/demo-month.json` as version 1 kept it: every message is
  // read by version 1's own reader, copied unchanged in `test/baseline/`,
  // and written as version 1 wrote a row.
  group('A version 1 ledger, updated', () {
    late Directory tempDir;
    late Map<String, dynamic> demo;
    late List<Map<String, dynamic>> december;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bl_v1_update_');
      demo = jsonDecode(
        File('handover/data/demo-month.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      december = [
        ...(demo['messages'] as List).cast<Map<String, dynamic>>(),
        // Version 1 kept these two as spending. See fault 4 in `01`.
        ...(demo['mustBeIgnored'] as List).cast<Map<String, dynamic>>(),
      ];
    });

    tearDown(() async {
      if (tempDir.existsSync()) await tempDir.delete(recursive: true);
    });

    int atMs(Map<String, dynamic> m) =>
        DateTime.parse(m['at'] as String).millisecondsSinceEpoch;

    // The rows and the file are as version 1 wrote them: see
    // test/support/version1_ledger.dart.
    Future<String> version4File(
      List<Map<String, Object?>> rows, {
      String selectedCountry = 'Bangladesh (BDT)',
      List<String> customSenders = const [],
    }) =>
        writeVersion4File(
          tempDir,
          rows,
          selectedCountry: selectedCountry,
          customSenders: customSenders,
        );

    /// The entry a message is linked to, whatever its state.
    Future<LedgerEntry> entryOf(LedgerDatabase ldb, Map<String, dynamic> m) async {
      final rows = await ldb.db.rawQuery(
        'SELECT e.* FROM entries e '
        'INNER JOIN entry_messages em ON em.entry_id = e.id '
        'INNER JOIN messages msg ON msg.id = em.message_id '
        'WHERE msg.sender = ? AND msg.body = ?',
        [m['sender'], m['body']],
      );
      expect(rows, hasLength(1), reason: '${m['sender']} ${m['at']}');
      return LedgerEntry.fromMap(rows.first);
    }

    InboxSyncService scanOf(LedgerDatabase ldb, List<InboxSms> inbox) =>
        InboxSyncService(
          repos: LedgerRepositories(ldb),
          inboxSource: FakeInboxSource(inbox),
          reader: MessageReader(
            primaryPack: PackRegistry.bangladesh,
            activePacks: [PackRegistry.bangladesh],
          ),
        );

    // The phone's inbox gives the time to the millisecond. Version 1 kept
    // it to the second.
    InboxSms inInbox(Map<String, dynamic> m) => InboxSms(
          sender: m['sender'] as String,
          body: m['body'] as String,
          receivedAtMs: atMs(m) + 437,
        );

    test('each row goes through the new reader: own money, refunds and direction are put right, and nothing is lost', () async {
      final dbPath = await version4File([
        for (final m in december) asVersion1Kept(m),
      ]);
      final ldb = await LedgerDatabase.openAtPath(dbPath);
      try {
        final repos = LedgerRepositories(ldb);
        final accounts = await repos.accounts.listAll();
        Account account(String name) =>
            accounts.firstWhere((a) => a.name == name);
        final dbbl = account('DBBL');
        final bkash = account('bKash');
        final cash = accounts.firstWhere((a) => a.type == AccountType.cash);

        // Every message version 1 kept is still there, on an entry that is
        // not deleted, and every amount version 1 found is still the amount.
        expect(await ldb.db.query('messages'), hasLength(december.length));
        for (final m in december) {
          final v1 = v1ParseMessage(
            sender: m['sender'] as String,
            body: m['body'] as String,
          )!;
          final entry = await entryOf(ldb, m);
          expect(entry.deletedAt, isNull);
          expect(
            entry.amountMinor,
            MoneyMinor.parse(v1.amount.toString()),
            reason: '${m['sender']} ${m['at']}',
          );
        }

        final byAt = {for (final m in december) m['at'] as String: m};
        Future<LedgerEntry> at(String when) => entryOf(ldb, byAt[when]!);

        // `04`, "Bank to wallet, cash in, cash out, ATM: own money". The
        // bank's message and the wallet's are one move, as fault 6 asks.
        for (final pair in [
          ['2026-12-01T18:20:00+06:00', '2026-12-01T18:21:00+06:00', 1000000],
          ['2026-12-13T10:20:00+06:00', '2026-12-13T10:21:00+06:00', 600000],
        ]) {
          final out = await at(pair[0] as String);
          final into = await at(pair[1] as String);
          expect(into.id, out.id, reason: 'one entry for both messages');
          expect(out.kind, EntryKind.move);
          expect(out.accountId, dbbl.id);
          expect(out.toAccountId, bkash.id);
          expect(out.amountMinor, pair[2]);
        }
        final cashOut = await at('2026-12-04T17:40:00+06:00');
        expect(cashOut.kind, EntryKind.move);
        expect(cashOut.accountId, bkash.id);
        expect(cashOut.toAccountId, cash.id);
        final atm = await at('2026-12-12T12:48:00+06:00');
        expect(atm.kind, EntryKind.move);
        expect(atm.accountId, dbbl.id);
        expect(atm.toAccountId, cash.id);

        final live = await repos.entries.listActive();
        // Two pairs of rows became one entry each.
        expect(live, hasLength(december.length - 2));
        final expectMonth = demo['expect'] as Map<String, dynamic>;
        final moves = live.where((e) => e.kind == EntryKind.move).toList();
        expect(moves, hasLength(4));
        expect(
          moves.fold<int>(0, (sum, e) => sum + e.amountMinor),
          expectMonth['movedMinor'],
        );
        // The charges the messages print, which version 1 never kept.
        expect(
          live.fold<int>(0, (sum, e) => sum + e.feeMinor),
          expectMonth['chargesMinor'],
        );

        // "Cashback: in, then refund, in. It lowers spending."
        final cashback = await at('2026-12-18T14:26:00+06:00');
        expect(cashback.kind, EntryKind.refund);
        expect(
          -cashback.amountMinor,
          (expectMonth['categoriesMinor'] as Map)['Cashback'],
        );
        expect(live.where((e) => e.kind == EntryKind.refund), hasLength(1));

        // "bKash Received Recharge request: in, then out."
        final recharge = await at('2026-12-09T08:55:00+06:00');
        expect(recharge.kind, EntryKind.spend);
        expect(recharge.accountId, bkash.id);

        // What the new reader would ask about stays as version 1 had it.
        for (final kept in [
          ['2026-12-02T09:30:00+06:00', EntryKind.spend],
          ['2026-12-05T19:22:00+06:00', EntryKind.spend],
          ['2026-12-15T09:00:00+06:00', EntryKind.spend],
          ['2026-12-17T16:12:00+06:00', EntryKind.income],
          // An offer and a code. The new reader keeps neither, and the
          // update takes nothing out of the user's ledger by itself.
          ['2026-12-19T09:00:00+06:00', EntryKind.spend],
          ['2026-12-21T19:44:00+06:00', EntryKind.spend],
        ]) {
          final entry = await at(kept[0]);
          expect(entry.kind, kept[1], reason: kept[0]);
          expect(entry.source, EntrySource.old, reason: kept[0]);
        }

        // What was changed is counted, for the line shown once.
        expect(await repos.settings.get('v4_reclassified_moves'), '4');
        expect(await repos.settings.get('v4_reclassified_refunds'), '1');
        expect(await repos.settings.get('v4_reclassified_direction'), '1');
        final changedIds = (await repos.settings.get('v4_reclassified_ids'))!
            .split(',')
            .map(int.parse)
            .toSet();
        expect(changedIds, {
          ...moves.map((e) => e.id!),
          cashback.id!,
          recharge.id!,
        });

        // Nothing waits in Review: every amount agreed.
        expect(await repos.messages.listByState(MessageState.review), isEmpty);
      } finally {
        await ldb.close();
      }
    });

    test('the next scan attaches inbox messages to the old rows and books none of them twice', () async {
      final dbPath = await version4File([
        for (final m in december) asVersion1Kept(m),
      ]);
      final ldb = await LedgerDatabase.openAtPath(dbPath);
      try {
        final repos = LedgerRepositories(ldb);
        final before = await repos.entries.listActive();

        // One message more than version 1 had: it came after the update.
        final later = {
          'sender': 'bKash',
          'at': '2026-12-22T13:10:00+06:00',
          'body': 'Payment Tk 120.00 to FOODPANDA successful. Fee Tk 0.00. '
              'Balance Tk 4,282.30. TrxID DLM7AA11BB at 22/12/2026 13:10',
        };
        final inbox = [
          for (final m in december) inInbox(m),
          inInbox(later),
        ];
        final nowMs = DateTime.parse(demo['now'] as String).millisecondsSinceEpoch;
        final scan = scanOf(ldb, inbox);
        await scan.syncInbox(nowMs: nowMs);

        final after = await repos.entries.listActive();
        expect(after, hasLength(before.length + 1));
        expect(
          after.map((e) => e.id).toSet().containsAll(before.map((e) => e.id)),
          isTrue,
        );
        final added = after.firstWhere(
          (e) => !before.any((b) => b.id == e.id),
        );
        expect(added.amountMinor, 12000);
        expect(added.party, 'FOODPANDA');

        // Each old row now holds its message as the inbox has it: the time
        // to the millisecond, and the fingerprint `03` gives.
        expect(await ldb.db.query('messages'), hasLength(december.length + 1));
        for (final m in december) {
          final sms = inInbox(m);
          final stored = await repos.messages.getByFingerprint(
            inboxFingerprint(
              sender: sms.sender,
              receivedAtMs: sms.receivedAtMs,
              body: sms.body,
            ),
          );
          expect(stored, isNotNull, reason: '${m['sender']} ${m['at']}');
          expect(stored!.receivedAt, sms.receivedAtMs);
        }
        expect(await repos.messages.listByState(MessageState.review), isEmpty);
        expect(
          await repos.messages.listByState(MessageState.notConfirmed),
          isEmpty,
        );

        // And a second scan finds nothing new.
        await scanOf(ldb, inbox).syncInbox(nowMs: nowMs);
        expect(await repos.entries.listActive(), hasLength(before.length + 1));
        expect(await ldb.db.query('messages'), hasLength(december.length + 1));
      } finally {
        await ldb.close();
      }
    });

    test('a deleted row stays deleted after the scan, and an edited row gets its message back', () async {
      final deleted = december.firstWhere(
        (m) => m['at'] == '2026-12-19T20:40:00+06:00', // PATHAO, 780.00
      );
      final edited = december.firstWhere(
        (m) => m['at'] == '2026-12-22T09:12:00+06:00', // CHALDAL, 460.00
      );
      // Fault 1: an edit in version 1 kept the day, the time, the sender
      // and the source, and lost the body and the account.
      final editedRow = asVersion1Kept(edited)
        ..['description'] = null
        ..['vendor_or_website'] = 'Chaldal, weekly'
        ..['notes'] = 'Split with flatmate';
      final dbPath = await version4File([
        asVersion1Kept(deleted)..['is_deleted'] = 1,
        editedRow,
      ]);
      final ldb = await LedgerDatabase.openAtPath(dbPath);
      try {
        final repos = LedgerRepositories(ldb);
        expect(await repos.entries.listActive(), hasLength(1));
        expect(await repos.entries.listDeleted(), hasLength(1));
        final cash = (await repos.accounts.listAll())
            .firstWhere((a) => a.type == AccountType.cash);
        // `03`: a row without a body is on the cash account.
        expect((await repos.entries.listActive()).single.accountId, cash.id);

        final nowMs = DateTime.parse(demo['now'] as String).millisecondsSinceEpoch;
        await scanOf(ldb, [inInbox(deleted), inInbox(edited)])
            .syncInbox(nowMs: nowMs);

        // Fault 2 does not come back: nothing new, and it is still deleted.
        final live = await repos.entries.listActive();
        expect(live, hasLength(1));
        final gone = await repos.entries.listDeleted();
        expect(gone, hasLength(1));
        expect(gone.single.amountMinor, 78000);

        // The edited row has its message again, and what the user wrote on
        // it is still there. The amount agrees with the message, so the
        // entry is on the account the message speaks of.
        final row = live.single;
        expect(row.party, 'Chaldal, weekly');
        expect(row.note, 'Split with flatmate');
        expect(row.amountMinor, 46000);
        final messages = await repos.messages.forEntry(row.id!);
        expect(messages, hasLength(1));
        expect(messages.single.body, edited['body']);
        expect(messages.single.receivedAt, atMs(edited) + 437);
        final bkash = (await repos.accounts.listAll())
            .firstWhere((a) => a.name == 'bKash');
        expect(row.accountId, bkash.id);
        expect(messages.single.accountId, bkash.id);
        expect(messages.single.statedBalanceMinor, 440230);
      } finally {
        await ldb.close();
      }
    });

    test('an amount the new reader reads differently is kept, asked about, and changed in place by the answer', () async {
      final payment = december.firstWhere(
        (m) => m['at'] == '2026-12-19T20:40:00+06:00', // PATHAO, 780.00
      );
      // As if version 1 had taken the balance for the amount.
      final dbPath = await version4File([
        asVersion1Kept(payment)..['amount'] = 7187.3,
      ]);
      final ldb = await LedgerDatabase.openAtPath(dbPath);
      try {
        final repos = LedgerRepositories(ldb);
        final kept = (await repos.entries.listActive()).single;
        expect(kept.amountMinor, 718730);
        expect(kept.kind, EntryKind.spend);
        expect(kept.source, EntrySource.old);
        final waiting = await repos.messages.listByState(MessageState.review);
        expect(waiting, hasLength(1));
        expect(waiting.single.body, payment['body']);

        final nowMs = DateTime.parse(demo['now'] as String).millisecondsSinceEpoch;
        final sync = scanOf(ldb, const []);
        await sync.answerReviewMessage(
          messageId: waiting.single.id!,
          kind: EntryKind.spend,
          amountMinor: 78000,
          currency: 'BDT',
          accountId: kept.accountId,
          party: 'PATHAO',
          nowMs: nowMs,
        );

        final after = await repos.entries.listActive();
        expect(after, hasLength(1));
        expect(after.single.id, kept.id);
        expect(after.single.amountMinor, 78000);
        expect(after.single.source, EntrySource.sms);
        expect(await repos.messages.listByState(MessageState.review), isEmpty);
      } finally {
        await ldb.close();
      }
    });

    test('a ledger kept for another country opens in that country', () async {
      final kenya = PackRegistry.kenya;
      final dbPath = await version4File(
        [
          {
            'date': '2026-12-10',
            'time': '09:00:00',
            'amount': 250.0,
            'currency': kenya.currency,
            'country': kenya.country,
            'type': 'Expense',
            'source': 'manual_cod',
            'description': null,
            'from_account': null,
            'from_sender': null,
            'vendor_or_website': 'Mama Mboga',
            'notes': null,
            'is_deleted': 0,
          },
        ],
        selectedCountry: '${kenya.country} (${kenya.currency})',
      );
      final ldb = await LedgerDatabase.openAtPath(dbPath);
      final store = LedgerStore();
      try {
        final repos = LedgerRepositories(ldb);
        expect(await repos.settings.get('primary_pack'), kenya.id);
        final cash = (await repos.accounts.listAll())
            .firstWhere((a) => a.type == AccountType.cash);
        expect(cash.currency, kenya.currency);

        await store.init(demo: false, databaseOverride: ldb);
        expect(store.primaryPack.id, kenya.id);
        expect(store.firstRunDone, isTrue);
        expect(store.entries.single.currency, kenya.currency);
        expect(store.entries.single.amountMinor, 25000);
      } finally {
        await store.disposeStore();
      }
    });
  });
}
