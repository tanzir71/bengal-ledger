import 'dart:io';
import 'dart:typed_data';
import 'package:sqflite/sqflite.dart';
import 'migration.dart';
import 'schema.dart';

/// Opens and manages the Schema 5 SQLite database (`bengal_ledger.db`).
class LedgerDatabase {
  final Database db;
  final String path;
  final String? v4BackupPath;

  LedgerDatabase._(this.db, this.path, this.v4BackupPath);

  /// Where the ledger is kept on this phone.
  static Future<String> defaultPath() async {
    final baseDir = await getDatabasesPath();
    return '$baseDir${Platform.pathSeparator}bengal_ledger.db';
  }

  static Future<LedgerDatabase> openDefault({
    V1MessageParser? migrationParser,
  }) async {
    return openAtPath(await defaultPath(), migrationParser: migrationParser);
  }

  /// The file at [dbPath] as it is, or null where there is none.
  static Future<Uint8List?> fileBytes(String dbPath) async {
    final file = File(dbPath);
    if (!file.existsSync()) return null;
    return file.readAsBytes();
  }

  /// Whether the file at [dbPath] is a ledger an earlier version kept and
  /// this one has not taken over.
  static Future<bool> holdsOlderLedger(String dbPath) async {
    final version = await storedSchemaVersion(dbPath);
    return version != null && version < kLedgerSchemaVersion;
  }

  static Future<LedgerDatabase> openAtPath(
    String dbPath, {
    V1MessageParser? migrationParser,
    bool simulateMigrationFailure = false,
  }) async {
    final backupPath = await backupV4DatabaseIfNeeded(dbPath);
    final db = await openDatabase(
      dbPath,
      version: kLedgerSchemaVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await createSchemaV5(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 5) {
          await migrateV4ToV5(
            db,
            parser: migrationParser,
            backupPath: backupPath,
            simulateFailure: simulateMigrationFailure,
          );
        }
      },
      onOpen: (db) => ensureLookupIndexes(db),
    );
    return LedgerDatabase._(db, dbPath, backupPath);
  }

  static Future<LedgerDatabase> openInMemory() async {
    final db = await openDatabase(
      inMemoryDatabasePath,
      version: kLedgerSchemaVersion,
      singleInstance: false,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await createSchemaV5(db);
      },
    );
    return LedgerDatabase._(db, inMemoryDatabasePath, null);
  }

  Future<void> close() async {
    await db.close();
  }
}
