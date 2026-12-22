import 'package:sqflite/sqflite.dart';
import 'ledger_database.dart';
import 'models.dart';

class LedgerRepositories {
  final LedgerDatabase ldb;

  /// What every repository here writes through: the database itself, or one
  /// open transaction of it (see [inTransaction]).
  final DatabaseExecutor exec;
  late final AccountRepository accounts;
  late final MessageRepository messages;
  late final EntryRepository entries;
  late final PeopleRepository people;
  late final RuleRepository rules;
  late final CheckRepository checks;
  late final PlanRepository plans;
  late final LayoutRepository layouts;
  late final QuestionRepository questions;
  late final SettingsRepository settings;

  LedgerRepositories(this.ldb) : exec = ldb.db {
    _build();
  }

  LedgerRepositories._within(this.ldb, this.exec) {
    _build();
  }

  void _build() {
    accounts = AccountRepository(exec);
    messages = MessageRepository(exec);
    entries = EntryRepository(exec);
    people = PeopleRepository(exec);
    rules = RuleRepository(exec);
    checks = CheckRepository(exec);
    plans = PlanRepository(exec);
    layouts = LayoutRepository(exec);
    questions = QuestionRepository(exec);
    settings = SettingsRepository(exec);
  }

  /// Runs [body] in one transaction. Inside it, use only the repositories it
  /// is given: a call on the outer ones would wait for the transaction to end.
  Future<T> inTransaction<T>(
    Future<T> Function(LedgerRepositories r) body,
  ) {
    return ldb.db.transaction(
      (txn) => body(LedgerRepositories._within(ldb, txn)),
    );
  }
}

/// A transaction of its own on the database, or inline when [db] is already
/// one.
Future<T> _atomic<T>(
  DatabaseExecutor db,
  Future<T> Function(DatabaseExecutor txn) body,
) {
  if (db is Database) return db.transaction<T>((txn) => body(txn));
  return body(db);
}

class AccountRepository {
  final DatabaseExecutor _db;
  AccountRepository(this._db);

  Future<Account> upsert(Account account) async {
    final existing = await _db.query(
      'accounts',
      where: 'provider = ? AND mask = ?',
      whereArgs: [account.provider, account.mask],
    );
    if (existing.isNotEmpty) {
      final id = existing.first['id'] as int;
      final updated = account.copyWith(id: id);
      await _db.update(
        'accounts',
        updated.toMap()..remove('id'),
        where: 'id = ?',
        whereArgs: [id],
      );
      return updated;
    }
    final id = await _db.insert('accounts', account.toMap());
    return account.copyWith(id: id);
  }

  Future<Account> ensureCashAccount(String currency, {String name = 'Cash'}) async {
    final existing = await _db.query(
      'accounts',
      where: "provider = 'cash' AND mask = 'cash'",
    );
    if (existing.isNotEmpty) {
      return Account.fromMap(existing.first);
    }
    return upsert(Account(
      provider: 'cash',
      mask: 'cash',
      name: name,
      type: AccountType.cash,
      currency: currency,
      state: AccountState.active,
      sort: 100,
    ));
  }

  Future<Account?> getById(int id) async {
    final rows = await _db.query('accounts', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Account.fromMap(rows.first);
  }

  Future<Account?> getByProviderMask(String provider, String mask) async {
    final rows = await _db.query(
      'accounts',
      where: 'provider = ? AND mask = ?',
      whereArgs: [provider, mask],
    );
    return rows.isEmpty ? null : Account.fromMap(rows.first);
  }

  Future<List<Account>> listAll({String? state}) async {
    final rows = await _db.query(
      'accounts',
      where: state != null ? 'state = ?' : null,
      whereArgs: state != null ? [state] : null,
      orderBy: 'sort ASC, name ASC',
    );
    return rows.map(Account.fromMap).toList();
  }

  Future<void> updateState(int id, String state) async {
    await _db.update(
      'accounts',
      {'state': state},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> rename(int id, String name) async {
    await _db.update(
      'accounts',
      {'name': name},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> updateOpening(int id, int openingMinor, {int? openingAt}) async {
    await _db.update(
      'accounts',
      {
        'opening_minor': openingMinor,
        if (openingAt != null) 'opening_at': openingAt,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> updatePurse(int id, String purse) async {
    await _db.update(
      'accounts',
      {'purse': purse},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteByProviderMask(String provider, String mask) async {
    await _db.delete(
      'accounts',
      where: 'provider = ? AND mask = ?',
      whereArgs: [provider, mask],
    );
  }
}

class MessageRepository {
  final DatabaseExecutor _db;
  MessageRepository(this._db);

  Future<int> insert(LedgerMessage msg) async {
    return await _db.insert('messages', msg.toMap());
  }

  Future<bool> existsByFingerprint(String fingerprint) async {
    final rows = await _db.query(
      'messages',
      columns: ['id'],
      where: 'fingerprint = ?',
      whereArgs: [fingerprint],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<LedgerMessage?> getByFingerprint(String fingerprint) async {
    final rows = await _db.query(
      'messages',
      where: 'fingerprint = ?',
      whereArgs: [fingerprint],
      limit: 1,
    );
    return rows.isEmpty ? null : LedgerMessage.fromMap(rows.first);
  }

  Future<LedgerMessage?> getById(int id) async {
    final rows = await _db.query('messages', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : LedgerMessage.fromMap(rows.first);
  }

  Future<List<LedgerMessage>> forEntry(int entryId) async {
    final rows = await _db.rawQuery('''
      SELECT m.* FROM messages m
      INNER JOIN entry_messages em ON em.message_id = m.id
      WHERE em.entry_id = ?
      ORDER BY m.received_at ASC
    ''', [entryId]);
    return rows.map(LedgerMessage.fromMap).toList();
  }

  Future<List<LedgerMessage>> listByState(String state) async {
    final rows = await _db.query(
      'messages',
      where: 'state = ?',
      whereArgs: [state],
      orderBy: 'received_at DESC',
    );
    return rows.map(LedgerMessage.fromMap).toList();
  }

  Future<List<LedgerMessage>> listForAccount(int accountId, {bool withBalanceOnly = false}) async {
    final where = withBalanceOnly
        ? 'account_id = ? AND stated_balance_minor IS NOT NULL'
        : 'account_id = ?';
    final rows = await _db.query(
      'messages',
      where: where,
      whereArgs: [accountId],
      orderBy: 'received_at ASC, id ASC',
    );
    return rows.map(LedgerMessage.fromMap).toList();
  }

  Future<void> updateState(int id, String state, {int? accountId}) async {
    await _db.update(
      'messages',
      {
        'state': state,
        if (accountId != null) 'account_id': accountId,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> linkToEntry(int entryId, int messageId) async {
    await _db.insert(
      'entry_messages',
      {'entry_id': entryId, 'message_id': messageId},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }
}

class EntryRepository {
  final DatabaseExecutor _db;
  EntryRepository(this._db);

  /// SQL predicate that keeps non-deleted leaf entries (excludes parents that
  /// have active split children).
  static const String activeLeafWhere =
      'deleted_at IS NULL AND id NOT IN '
      '(SELECT DISTINCT parent_id FROM entries WHERE parent_id IS NOT NULL AND deleted_at IS NULL)';

  Future<int> insert(LedgerEntry entry, {List<int> messageIds = const []}) async {
    if (messageIds.isEmpty) return _db.insert('entries', entry.toMap());
    return await _atomic(_db, (txn) async {
      // The entry and its first message go to the database in one trip.
      // Reading an inbox makes one entry for almost every message, so the
      // number of trips is what a first run waits for.
      final batch = txn.batch();
      batch.insert('entries', entry.toMap());
      batch.rawInsert(
        'INSERT OR IGNORE INTO entry_messages (entry_id, message_id) '
        'VALUES (last_insert_rowid(), ?)',
        [messageIds.first],
      );
      final results = await batch.commit();
      final id = results.first as int;
      for (final msgId in messageIds.skip(1)) {
        await txn.insert(
          'entry_messages',
          {'entry_id': id, 'message_id': msgId},
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
      return id;
    });
  }

  Future<LedgerEntry?> getById(int id) async {
    final rows = await _db.query('entries', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : LedgerEntry.fromMap(rows.first);
  }

  /// Updates mutable fields of an entry without touching its linked messages,
  /// source, or account unless explicitly supplied (fixes Fault 1).
  Future<void> updateFields(
    int id, {
    String? kind,
    int? amountMinor,
    int? feeMinor,
    int? accountId,
    int? toAccountId,
    int? personId,
    String? party,
    String? category,
    int? occurredAt,
    String? reference,
    String? note,
    String? purse,
    required int updatedAt,
  }) async {
    final values = <String, Object?>{'updated_at': updatedAt};
    if (kind != null) values['kind'] = kind;
    if (amountMinor != null) values['amount_minor'] = amountMinor;
    if (feeMinor != null) values['fee_minor'] = feeMinor;
    if (accountId != null) values['account_id'] = accountId;
    if (toAccountId != null) values['to_account_id'] = toAccountId;
    if (personId != null) values['person_id'] = personId;
    if (party != null) values['party'] = party;
    if (category != null) values['category'] = category;
    if (occurredAt != null) values['occurred_at'] = occurredAt;
    if (reference != null) values['reference'] = reference;
    if (note != null) values['note'] = note;
    if (purse != null) values['purse'] = purse;

    await _db.update('entries', values, where: 'id = ?', whereArgs: [id]);
  }

  Future<List<LedgerEntry>> listActive({
    int? startMs,
    int? endMs,
    int? accountId,
    String? kind,
    String? currency,
    String? purse,
  }) async {
    final clauses = <String>[activeLeafWhere];
    final args = <Object?>[];

    if (startMs != null) {
      clauses.add('occurred_at >= ?');
      args.add(startMs);
    }
    if (endMs != null) {
      clauses.add('occurred_at <= ?');
      args.add(endMs);
    }
    if (accountId != null) {
      clauses.add('(account_id = ? OR to_account_id = ?)');
      args.add(accountId);
      args.add(accountId);
    }
    if (kind != null) {
      clauses.add('kind = ?');
      args.add(kind);
    }
    if (currency != null) {
      clauses.add('currency = ?');
      args.add(currency);
    }
    if (purse != null) {
      clauses.add('purse = ?');
      args.add(purse);
    }

    final rows = await _db.query(
      'entries',
      where: clauses.join(' AND '),
      whereArgs: args,
      orderBy: 'occurred_at DESC, id DESC',
    );
    return rows.map(LedgerEntry.fromMap).toList();
  }

  Future<List<LedgerEntry>> listDeleted() async {
    final rows = await _db.query(
      'entries',
      where: 'deleted_at IS NOT NULL',
      orderBy: 'deleted_at DESC, id DESC',
    );
    return rows.map(LedgerEntry.fromMap).toList();
  }

  /// Soft-deletes an entry while keeping its linked message row (and fingerprint).
  Future<void> softDelete(int id, {required int deletedAt}) async {
    await _db.update(
      'entries',
      {'deleted_at': deletedAt, 'updated_at': deletedAt},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> restore(int id, {int? updatedAt}) async {
    final ts = updatedAt ?? DateTime.now().millisecondsSinceEpoch;
    await _db.update(
      'entries',
      {'deleted_at': null, 'updated_at': ts},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Permanently removes deleted entries and clears bodies of orphaned booked
  /// messages while retaining their fingerprints so they are never re-imported.
  Future<void> clearDeleted() async {
    await _atomic(_db, (txn) async {
      await txn.delete('entries', where: 'deleted_at IS NOT NULL');
      await txn.rawUpdate('''
        UPDATE messages
        SET body = ''
        WHERE id NOT IN (SELECT message_id FROM entry_messages)
          AND state = 'booked'
      ''');
    });
  }

  /// Splits [parentId] into [parts]. Children must sum to parent's amountMinor exactly.
  /// The charge stays whole on the first part, and every part keeps the
  /// messages that told of the parent, so the printed balances still follow.
  Future<List<int>> splitEntry(
    int parentId,
    List<EntrySplit> parts, {
    required int nowMs,
  }) async {
    if (parts.length < 2) {
      throw ArgumentError('At least two split parts are required');
    }
    final parent = await getById(parentId);
    if (parent == null) {
      throw ArgumentError('Entry $parentId not found');
    }
    int sum = 0;
    for (final p in parts) {
      if (p.amountMinor <= 0) {
        throw ArgumentError('Each split part must be positive');
      }
      sum += p.amountMinor;
    }
    if (sum != parent.amountMinor) {
      throw ArgumentError(
        'Split parts sum ($sum) does not equal parent amount (${parent.amountMinor})',
      );
    }

    return await _atomic(_db, (txn) async {
      final ids = <int>[];
      final links = await txn.query(
        'entry_messages',
        columns: ['message_id'],
        where: 'entry_id = ?',
        whereArgs: [parentId],
      );
      for (final p in parts) {
        final child = LedgerEntry(
          kind: p.kind ?? parent.kind,
          amountMinor: p.amountMinor,
          feeMinor: ids.isEmpty ? parent.feeMinor : 0,
          currency: parent.currency,
          accountId: parent.accountId,
          toAccountId: parent.toAccountId,
          personId: p.personId ?? parent.personId,
          party: p.party ?? parent.party,
          category: p.category ?? parent.category,
          occurredAt: parent.occurredAt,
          reference: parent.reference,
          note: p.note ?? parent.note,
          source: parent.source,
          purse: p.purse ?? parent.purse,
          parentId: parentId,
          createdAt: nowMs,
          updatedAt: nowMs,
        );
        final childId = await txn.insert('entries', child.toMap());
        ids.add(childId);
        for (final link in links) {
          await txn.rawInsert(
            'INSERT OR IGNORE INTO entry_messages (entry_id, message_id) '
            'VALUES (?, ?)',
            [childId, link['message_id']],
          );
        }
      }
      return ids;
    });
  }

  /// Currency-scoped sum of income entries (minor units).
  Future<int> sumIncomeMinor({
    required String currency,
    int? startMs,
    int? endMs,
    String? purse,
  }) async {
    final clauses = <String>[
      activeLeafWhere,
      "kind = 'income'",
      'currency = ?',
    ];
    final args = <Object?>[currency];
    if (startMs != null) {
      clauses.add('occurred_at >= ?');
      args.add(startMs);
    }
    if (endMs != null) {
      clauses.add('occurred_at <= ?');
      args.add(endMs);
    }
    if (purse != null) {
      clauses.add('purse = ?');
      args.add(purse);
    }
    final res = await _db.rawQuery(
      'SELECT COALESCE(SUM(amount_minor), 0) AS total FROM entries WHERE ${clauses.join(' AND ')}',
      args,
    );
    return (res.first['total'] as int?) ?? 0;
  }

  /// Currency-scoped Spent = sum(spend) + sum(all fees) - sum(refund), in minor units.
  Future<int> sumSpentMinor({
    required String currency,
    int? startMs,
    int? endMs,
    String? purse,
  }) async {
    final clauses = <String>[activeLeafWhere, 'currency = ?'];
    final args = <Object?>[currency];
    if (startMs != null) {
      clauses.add('occurred_at >= ?');
      args.add(startMs);
    }
    if (endMs != null) {
      clauses.add('occurred_at <= ?');
      args.add(endMs);
    }
    if (purse != null) {
      clauses.add('purse = ?');
      args.add(purse);
    }
    final res = await _db.rawQuery('''
      SELECT
        COALESCE(SUM(CASE WHEN kind = 'spend' THEN amount_minor ELSE 0 END), 0)
        + COALESCE(SUM(fee_minor), 0)
        - COALESCE(SUM(CASE WHEN kind = 'refund' THEN amount_minor ELSE 0 END), 0) AS total
      FROM entries
      WHERE ${clauses.join(' AND ')}
    ''', args);
    return (res.first['total'] as int?) ?? 0;
  }

  Future<Map<String, int>> countOtherCurrencies({
    required String primaryCurrency,
    int? startMs,
    int? endMs,
  }) async {
    final clauses = <String>[activeLeafWhere, 'currency != ?'];
    final args = <Object?>[primaryCurrency];
    if (startMs != null) {
      clauses.add('occurred_at >= ?');
      args.add(startMs);
    }
    if (endMs != null) {
      clauses.add('occurred_at <= ?');
      args.add(endMs);
    }
    final rows = await _db.rawQuery('''
      SELECT currency, COUNT(*) AS cnt
      FROM entries
      WHERE ${clauses.join(' AND ')}
      GROUP BY currency
    ''', args);
    return {
      for (final r in rows) r['currency'] as String: r['cnt'] as int,
    };
  }

  Future<List<LedgerEntry>> searchText(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return [];
    final like = '%$trimmed%';
    final rows = await _db.rawQuery('''
      SELECT DISTINCT e.* FROM entries e
      LEFT JOIN entry_messages em ON em.entry_id = e.id
      LEFT JOIN messages m ON m.id = em.message_id
      WHERE e.deleted_at IS NULL
        AND e.id NOT IN (
          SELECT DISTINCT parent_id FROM entries WHERE parent_id IS NOT NULL AND deleted_at IS NULL
        )
        AND (
          e.party COLLATE NOCASE LIKE ? OR
          e.note COLLATE NOCASE LIKE ? OR
          e.category COLLATE NOCASE LIKE ? OR
          e.reference COLLATE NOCASE LIKE ? OR
          m.sender COLLATE NOCASE LIKE ? OR
          m.body COLLATE NOCASE LIKE ?
        )
      ORDER BY e.occurred_at DESC, e.id DESC
    ''', [like, like, like, like, like, like]);
    return rows.map(LedgerEntry.fromMap).toList();
  }
}

class PeopleRepository {
  final DatabaseExecutor _db;
  PeopleRepository(this._db);

  Future<int> insert(Person person) => _db.insert('people', person.toMap());

  Future<Person?> getById(int id) async {
    final rows = await _db.query('people', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Person.fromMap(rows.first);
  }

  Future<Person?> findByNumber(String number) async {
    final rows =
        await _db.query('people', where: 'number = ?', whereArgs: [number]);
    return rows.isEmpty ? null : Person.fromMap(rows.first);
  }

  Future<List<Person>> listAll() async {
    final rows = await _db.query('people', orderBy: 'name ASC');
    return rows.map(Person.fromMap).toList();
  }

  Future<void> update(Person person) async {
    await _db.update(
      'people',
      person.toMap()..remove('id'),
      where: 'id = ?',
      whereArgs: [person.id],
    );
  }
}

class RuleRepository {
  final DatabaseExecutor _db;
  RuleRepository(this._db);

  Future<int> insert(LedgerRule rule) => _db.insert('rules', rule.toMap());

  Future<List<LedgerRule>> listAll() async {
    final rows = await _db.query('rules', orderBy: 'uses DESC, id DESC');
    return rows.map(LedgerRule.fromMap).toList();
  }

  Future<void> delete(int id) async {
    await _db.delete('rules', where: 'id = ?', whereArgs: [id]);
  }
}

class CheckRepository {
  final DatabaseExecutor _db;
  CheckRepository(this._db);

  Future<int> insert(BalanceCheck check) => _db.insert('checks', check.toMap());

  Future<void> replaceForAccount(int accountId, List<BalanceCheck> items) async {
    await _atomic(_db, (txn) async {
      // One trip for the whole account: an account can have thousands.
      final batch = txn.batch();
      batch.delete('checks', where: 'account_id = ?', whereArgs: [accountId]);
      for (final c in items) {
        batch.insert('checks', c.toMap());
      }
      await batch.commit(noResult: true);
    });
  }

  Future<List<BalanceCheck>> listForAccount(int accountId) async {
    final rows = await _db.query(
      'checks',
      where: 'account_id = ?',
      whereArgs: [accountId],
      orderBy: 'id ASC',
    );
    return rows.map(BalanceCheck.fromMap).toList();
  }

  Future<List<BalanceCheck>> listOpen() async {
    final rows = await _db.query('checks', where: "state = 'open'");
    return rows.map(BalanceCheck.fromMap).toList();
  }
}

class PlanRepository {
  final DatabaseExecutor _db;
  PlanRepository(this._db);

  Future<int> insert(Plan plan) => _db.insert('plans', plan.toMap());

  Future<List<Plan>> listAll({String? state}) async {
    final rows = await _db.query(
      'plans',
      where: state != null ? 'state = ?' : null,
      whereArgs: state != null ? [state] : null,
      orderBy: 'next_at ASC',
    );
    return rows.map(Plan.fromMap).toList();
  }

  Future<void> update(Plan plan) async {
    await _db.update(
      'plans',
      plan.toMap()..remove('id'),
      where: 'id = ?',
      whereArgs: [plan.id],
    );
  }

  Future<void> delete(int id) async {
    await _db.delete('plans', where: 'id = ?', whereArgs: [id]);
  }
}

class LayoutRepository {
  final DatabaseExecutor _db;
  LayoutRepository(this._db);

  Future<int> insert(StoredLayout layout) =>
      _db.insert('layouts', layout.toMap());

  Future<List<StoredLayout>> listAll({String? country, String? origin}) async {
    final clauses = <String>[];
    final args = <Object?>[];
    if (country != null) {
      clauses.add('country = ?');
      args.add(country);
    }
    if (origin != null) {
      clauses.add('origin = ?');
      args.add(origin);
    }
    final rows = await _db.query(
      'layouts',
      where: clauses.isEmpty ? null : clauses.join(' AND '),
      whereArgs: args,
      orderBy: 'id ASC',
    );
    return rows.map(StoredLayout.fromMap).toList();
  }

  Future<void> updateState(int id, {required String state, int? agreed}) async {
    await _db.update(
      'layouts',
      {
        'state': state,
        if (agreed != null) 'agreed': agreed,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> delete(int id) async {
    await _db.delete('layouts', where: 'id = ?', whereArgs: [id]);
  }
}

class QuestionRepository {
  final DatabaseExecutor _db;
  QuestionRepository(this._db);

  Future<int> insert(LedgerQuestion q) => _db.insert('questions', q.toMap());

  Future<List<LedgerQuestion>> listOpen() async {
    final rows = await _db.query(
      'questions',
      where: "state = 'open'",
      orderBy: 'created_at DESC',
    );
    return rows.map(LedgerQuestion.fromMap).toList();
  }

  Future<void> updateState(int id, String state) async {
    await _db.update(
      'questions',
      {'state': state},
      where: 'id = ?',
      whereArgs: [id],
    );
  }
}

class SettingsRepository {
  final DatabaseExecutor _db;
  SettingsRepository(this._db);

  Future<void> put(String key, String value) async {
    await _db.insert(
      'settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<String?> get(String key) async {
    final rows = await _db.query(
      'settings',
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<int> getInt(String key, {int defaultValue = 0}) async {
    final raw = await get(key);
    return raw == null ? defaultValue : (int.tryParse(raw) ?? defaultValue);
  }

  Future<void> incrementInt(String key, int delta) async {
    final current = await getInt(key);
    await put(key, (current + delta).toString());
  }

  Future<Map<String, String>> getAll() async {
    final rows = await _db.query('settings');
    return {
      for (final r in rows)
        r['key'] as String: (r['value'] as String?) ?? '',
    };
  }
}
