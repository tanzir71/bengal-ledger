import 'package:sqflite/sqflite.dart';

const int kLedgerSchemaVersion = 5;

/// Creates all Schema 5 tables and indexes.
/// Includes Part Two tables and columns from the start with sensible defaults.
Future<void> createSchemaV5(DatabaseExecutor db) async {
  await db.execute('''
    CREATE TABLE IF NOT EXISTS accounts (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      provider TEXT NOT NULL,
      mask TEXT NOT NULL,
      name TEXT NOT NULL,
      type TEXT NOT NULL,
      currency TEXT NOT NULL,
      state TEXT NOT NULL DEFAULT 'active',
      opening_minor INTEGER NOT NULL DEFAULT 0,
      opening_at INTEGER,
      sort INTEGER NOT NULL DEFAULT 0,
      purse TEXT NOT NULL DEFAULT 'personal',
      balance_step_minor INTEGER NOT NULL DEFAULT 1,
      UNIQUE(provider, mask)
    )
  ''');

  await db.execute('''
    CREATE TABLE IF NOT EXISTS messages (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      fingerprint TEXT NOT NULL UNIQUE,
      sender TEXT NOT NULL,
      body TEXT NOT NULL,
      received_at INTEGER NOT NULL,
      state TEXT NOT NULL,
      origin TEXT NOT NULL DEFAULT 'inbox',
      layout TEXT,
      stated_balance_minor INTEGER,
      account_id INTEGER REFERENCES accounts(id)
    )
  ''');

  await db.execute('''
    CREATE TABLE IF NOT EXISTS people (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      number TEXT,
      default_kind TEXT,
      default_category TEXT
    )
  ''');

  await db.execute('''
    CREATE TABLE IF NOT EXISTS entries (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      kind TEXT NOT NULL,
      amount_minor INTEGER NOT NULL,
      fee_minor INTEGER NOT NULL DEFAULT 0,
      currency TEXT NOT NULL,
      account_id INTEGER REFERENCES accounts(id),
      to_account_id INTEGER REFERENCES accounts(id),
      person_id INTEGER REFERENCES people(id),
      party TEXT,
      category TEXT,
      occurred_at INTEGER NOT NULL,
      reference TEXT,
      note TEXT,
      source TEXT NOT NULL,
      purse TEXT NOT NULL DEFAULT 'personal',
      parent_id INTEGER REFERENCES entries(id),
      deleted_at INTEGER,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    )
  ''');

  await db.execute('''
    CREATE TABLE IF NOT EXISTS entry_messages (
      entry_id INTEGER NOT NULL REFERENCES entries(id) ON DELETE CASCADE,
      message_id INTEGER NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
      PRIMARY KEY (entry_id, message_id)
    )
  ''');

  await db.execute('''
    CREATE TABLE IF NOT EXISTS rules (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      provider TEXT,
      sender TEXT,
      layout TEXT,
      party TEXT,
      kind TEXT,
      category TEXT,
      person_id INTEGER REFERENCES people(id),
      uses INTEGER NOT NULL DEFAULT 1,
      created_at INTEGER NOT NULL
    )
  ''');

  await db.execute('''
    CREATE TABLE IF NOT EXISTS checks (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      account_id INTEGER NOT NULL REFERENCES accounts(id),
      from_message_id INTEGER REFERENCES messages(id),
      to_message_id INTEGER REFERENCES messages(id),
      gap_minor INTEGER NOT NULL,
      state TEXT NOT NULL,
      entry_id INTEGER REFERENCES entries(id)
    )
  ''');

  await db.execute('''
    CREATE TABLE IF NOT EXISTS plans (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      party TEXT NOT NULL,
      category TEXT,
      kind TEXT NOT NULL,
      amount_minor INTEGER NOT NULL,
      amount_varies INTEGER NOT NULL DEFAULT 0,
      rhythm TEXT NOT NULL,
      next_at INTEGER NOT NULL,
      state TEXT NOT NULL DEFAULT 'active',
      source TEXT NOT NULL DEFAULT 'found'
    )
  ''');

  await db.execute('''
    CREATE TABLE IF NOT EXISTS layouts (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      country TEXT NOT NULL,
      provider TEXT NOT NULL,
      sender TEXT NOT NULL,
      template TEXT NOT NULL,
      kind TEXT NOT NULL,
      direction TEXT NOT NULL,
      origin TEXT NOT NULL,
      state TEXT NOT NULL,
      agreed INTEGER NOT NULL DEFAULT 0,
      safe_copy TEXT,
      created_at INTEGER NOT NULL
    )
  ''');

  await db.execute('''
    CREATE TABLE IF NOT EXISTS questions (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      kind TEXT NOT NULL,
      entry_id INTEGER NOT NULL REFERENCES entries(id),
      other_entry_id INTEGER REFERENCES entries(id),
      state TEXT NOT NULL DEFAULT 'open',
      created_at INTEGER NOT NULL
    )
  ''');

  await db.execute('''
    CREATE TABLE IF NOT EXISTS settings (
      key TEXT PRIMARY KEY,
      value TEXT
    )
  ''');

  await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_entries_occurred_at ON entries(occurred_at)');
  await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_entries_account_occurred ON entries(account_id, occurred_at)');
  await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_entries_person ON entries(person_id)');
  await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_entries_account_ref ON entries(account_id, reference)');
  await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_messages_account_received ON messages(account_id, received_at)');
  await ensureLookupIndexes(db);
}

/// Indexes for two look-ups that are made for every message read: the
/// entries of a message, and the entries that go to an account. Without them
/// each look-up reads its whole table, and a long inbox takes minutes.
/// Made on every open, so that a ledger from 2.0.0 gets them too.
Future<void> ensureLookupIndexes(DatabaseExecutor db) async {
  await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_entry_messages_message ON entry_messages(message_id)');
  await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_entries_to_account_occurred ON entries(to_account_id, occurred_at)');
}
