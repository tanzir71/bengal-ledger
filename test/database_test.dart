import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:bengal_ledger/data/fingerprint.dart';
import 'package:bengal_ledger/data/ledger_database.dart';
import 'package:bengal_ledger/data/models.dart';
import 'package:bengal_ledger/data/repositories.dart';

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
}
