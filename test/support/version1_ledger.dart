// A ledger as version 1 of the app kept it, for the tests of the update:
// the file, with the tables version 4 of its database had, and the rows as
// version 1's own reader wrote them.
import 'dart:io';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../baseline/v1_reader.dart';

String _two(int n) => n.toString().padLeft(2, '0');

/// A row as version 1's `scanAndSaveSms` wrote it: the day and the time to
/// the second, the amount as a double, the body and the sender.
Map<String, Object?> asVersion1Kept(
  Map<String, dynamic> m, {
  String currency = 'BDT',
  String country = 'Bangladesh',
  Set<String> customSendersLower = const {},
}) {
  final read = v1ParseMessage(
    sender: m['sender'] as String,
    body: m['body'] as String,
    customSendersLower: customSendersLower,
  )!;
  final at = DateTime.parse(m['at'] as String).toLocal();
  return {
    'date': '${at.year}-${_two(at.month)}-${_two(at.day)}',
    'time': '${_two(at.hour)}:${_two(at.minute)}:${_two(at.second)}',
    'amount': read.amount,
    'currency': currency,
    'country': country,
    'type': read.type,
    'source': 'sms',
    'description': m['body'],
    'from_account': null,
    'from_sender': m['sender'],
    'vendor_or_website': null,
    'notes': null,
    'is_deleted': 0,
  };
}

/// The tables of version 4, the last one version 1 of the app used.
const String kVersion4Transactions =
    'CREATE TABLE transactions(id INTEGER PRIMARY KEY AUTOINCREMENT, '
    'date TEXT, time TEXT, amount REAL, currency TEXT, country TEXT, '
    'type TEXT, source TEXT, description TEXT, from_account TEXT, '
    'from_sender TEXT, vendor_or_website TEXT, notes TEXT, '
    'is_deleted INTEGER DEFAULT 0)';

/// Writes a version 4 file into [dir] and returns its path.
/// [transactionsTable] is for a file this version cannot read.
Future<String> writeVersion4File(
  Directory dir,
  List<Map<String, Object?>> rows, {
  String selectedCountry = 'Bangladesh (BDT)',
  List<String> customSenders = const [],
  String transactionsTable = kVersion4Transactions,
}) async {
  final dbPath = '${dir.path}${Platform.pathSeparator}bengal_ledger.db';
  final db = await databaseFactoryFfi.openDatabase(
    dbPath,
    options: OpenDatabaseOptions(
      version: 4,
      onCreate: (db, version) async {
        await db.execute(transactionsTable);
        await db.execute(
          'CREATE TABLE custom_senders(id INTEGER PRIMARY KEY AUTOINCREMENT, '
          'sender_name TEXT UNIQUE)',
        );
        await db.execute(
          'CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT)',
        );
      },
    ),
  );
  await db.insert('settings', {
    'key': 'selected_country',
    'value': selectedCountry,
  });
  for (final sender in customSenders) {
    await db.insert('custom_senders', {'sender_name': sender});
  }
  for (final row in rows) {
    await db.insert('transactions', row);
  }
  await db.close();
  return dbPath;
}
