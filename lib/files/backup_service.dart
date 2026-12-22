import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import '../data/ledger_database.dart';

class BackupException implements Exception {
  final String message;
  const BackupException(this.message);
  @override
  String toString() => message;
}

class BackupFormatException extends BackupException {
  const BackupFormatException(super.message);
}

class BackupPassphraseException extends BackupException {
  const BackupPassphraseException(super.message);
}

class BackupCorruptedException extends BackupException {
  const BackupCorruptedException(super.message);
}

/// Encrypted `.bledger` backup & atomic restore service (03-architecture.md).
/// Format:
///   [4 bytes magic "BLDG"]
///   [4 bytes big-endian uint32 headerLen]
///   [headerLen bytes UTF-8 JSON header: format, kdf, memory, iterations, parallelism, salt, nonce, mac]
///   [remaining bytes: AES-256-GCM ciphertext of gzipped JSON dump of all Schema 5 tables]
class BackupService {
  static const int currentFormatVersion = 1;
  static const List<int> _magic = [0x42, 0x4C, 0x44, 0x47]; // "BLDG"

  /// Tables in foreign-key-safe insertion order.
  static const List<String> _insertOrder = [
    'accounts',
    'people',
    'messages',
    'entries',
    'entry_messages',
    'rules',
    'checks',
    'plans',
    'layouts',
    'questions',
    'settings',
  ];

  /// Tables in reverse foreign-key deletion order.
  static final List<String> _deleteOrder = _insertOrder.reversed.toList();

  static List<int> _randomBytes(int length) {
    final rng = Random.secure();
    return List<int>.generate(length, (_) => rng.nextInt(256));
  }

  /// Creates an encrypted `.bledger` byte payload from the current database.
  static Future<Uint8List> exportBytes({
    required LedgerDatabase ldb,
    required String passphrase,
    int memoryKiB = 16384,
    int iterations = 2,
    int parallelism = 1,
  }) async {
    if (passphrase.isEmpty) {
      throw const BackupPassphraseException('Passphrase cannot be empty.');
    }

    final tables = <String, List<Map<String, Object?>>>{};
    for (final table in _insertOrder) {
      final rows = await ldb.db.query(table);
      tables[table] = rows;
    }

    final payloadJson = jsonEncode({
      'schemaVersion': 5,
      'exportedAtMs': DateTime.now().millisecondsSinceEpoch,
      'tables': tables,
    });
    final compressed = gzip.encode(utf8.encode(payloadJson));

    final salt = _randomBytes(16);
    final nonce = _randomBytes(12);

    final kdf = Argon2id(
      parallelism: parallelism,
      memory: memoryKiB,
      iterations: iterations,
      hashLength: 32,
    );
    final secretKey = await kdf.deriveKey(
      secretKey: SecretKey(utf8.encode(passphrase)),
      nonce: salt,
    );

    final cipher = AesGcm.with256bits();
    final box = await cipher.encrypt(
      compressed,
      secretKey: secretKey,
      nonce: nonce,
    );

    final headerMap = {
      'format': currentFormatVersion,
      'kdf': 'argon2id',
      'memory': memoryKiB,
      'iterations': iterations,
      'parallelism': parallelism,
      'salt': base64Encode(salt),
      'nonce': base64Encode(nonce),
      'mac': base64Encode(box.mac.bytes),
    };
    final headerBytes = utf8.encode(jsonEncode(headerMap));

    final out = BytesBuilder(copy: false);
    out.add(_magic);
    final lenData = ByteData(4)..setUint32(0, headerBytes.length, Endian.big);
    out.add(lenData.buffer.asUint8List());
    out.add(headerBytes);
    out.add(box.cipherText);
    return out.toBytes();
  }

  /// Writes an encrypted `.bledger` backup to [outputPath].
  static Future<File> exportToFile({
    required LedgerDatabase ldb,
    required String passphrase,
    required String outputPath,
    int memoryKiB = 16384,
    int iterations = 2,
    int parallelism = 1,
  }) async {
    final bytes = await exportBytes(
      ldb: ldb,
      passphrase: passphrase,
      memoryKiB: memoryKiB,
      iterations: iterations,
      parallelism: parallelism,
    );
    final file = File(outputPath);
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  /// Decrypts and validates a `.bledger` payload fully in memory WITHOUT touching
  /// the database. Throws typed [BackupException] on any problem.
  static Future<Map<String, List<Map<String, Object?>>>> decryptAndValidate({
    required Uint8List bytes,
    required String passphrase,
  }) async {
    if (bytes.length < 12) {
      throw const BackupCorruptedException(
        'This backup file is incomplete or damaged.',
      );
    }
    for (int i = 0; i < 4; i++) {
      if (bytes[i] != _magic[i]) {
        throw const BackupCorruptedException(
          'This file is not a Bengal Ledger backup.',
        );
      }
    }

    final headerLen = ByteData.sublistView(bytes, 4, 8).getUint32(0, Endian.big);
    if (headerLen == 0 || 8 + headerLen >= bytes.length) {
      throw const BackupCorruptedException(
        'This backup file is incomplete or damaged.',
      );
    }

    Map<String, dynamic> header;
    try {
      header = jsonDecode(utf8.decode(bytes.sublist(8, 8 + headerLen)))
          as Map<String, dynamic>;
    } catch (_) {
      throw const BackupCorruptedException(
        'This backup header could not be read.',
      );
    }

    final format = header['format'];
    if (format is! int) {
      throw const BackupCorruptedException(
        'This backup header is missing its format version.',
      );
    }
    if (format > currentFormatVersion) {
      throw BackupFormatException(
        'This backup was made by a newer version of Bengal Ledger (format $format). Update the app to restore it.',
      );
    }
    if (format < 1) {
      throw const BackupFormatException('Unsupported backup format version.');
    }

    final memory = header['memory'] as int? ?? 16384;
    final iterations = header['iterations'] as int? ?? 2;
    final parallelism = header['parallelism'] as int? ?? 1;
    List<int> salt;
    List<int> nonce;
    List<int> macBytes;
    try {
      salt = base64Decode(header['salt'] as String);
      nonce = base64Decode(header['nonce'] as String);
      macBytes = base64Decode(header['mac'] as String);
    } catch (_) {
      throw const BackupCorruptedException('This backup header is damaged.');
    }

    final cipherText = bytes.sublist(8 + headerLen);
    if (cipherText.isEmpty) {
      throw const BackupCorruptedException(
        'This backup file is incomplete or damaged.',
      );
    }

    final kdf = Argon2id(
      parallelism: parallelism,
      memory: memory,
      iterations: iterations,
      hashLength: 32,
    );
    final secretKey = await kdf.deriveKey(
      secretKey: SecretKey(utf8.encode(passphrase)),
      nonce: salt,
    );

    final cipher = AesGcm.with256bits();
    List<int> compressed;
    try {
      compressed = await cipher.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes)),
        secretKey: secretKey,
      );
    } on SecretBoxAuthenticationError {
      throw const BackupPassphraseException(
        'Wrong passphrase or damaged backup.',
      );
    } catch (_) {
      throw const BackupCorruptedException(
        'This backup file could not be decrypted.',
      );
    }

    Map<String, dynamic> decoded;
    try {
      final jsonText = utf8.decode(gzip.decode(compressed));
      decoded = jsonDecode(jsonText) as Map<String, dynamic>;
    } catch (_) {
      throw const BackupCorruptedException(
        'This backup data is damaged.',
      );
    }

    final rawTables = decoded['tables'];
    if (rawTables is! Map<String, dynamic>) {
      throw const BackupCorruptedException('This backup has no table data.');
    }

    for (final requiredTable in const ['accounts', 'entries', 'messages', 'settings']) {
      if (rawTables[requiredTable] is! List) {
        throw const BackupCorruptedException(
          'This backup is missing required ledger tables.',
        );
      }
    }

    final parsed = <String, List<Map<String, Object?>>>{};
    for (final table in _insertOrder) {
      final rawList = rawTables[table] as List<dynamic>? ?? const [];
      parsed[table] = rawList
          .map((row) => Map<String, Object?>.from(row as Map))
          .toList();
    }
    return parsed;
  }

  /// Atomically restores [ldb] from [bytes].
  /// 1. Decrypts and validates everything in memory first.
  /// 2. Copies the present on-disk DB file (if any) before modifying anything.
  /// 3. Replaces all tables inside one transaction.
  static Future<void> restoreFromBytes({
    required LedgerDatabase ldb,
    required Uint8List bytes,
    required String passphrase,
  }) async {
    final tables = await decryptAndValidate(
      bytes: bytes,
      passphrase: passphrase,
    );

    // Copy present on-disk database file before touching it
    final dbPath = ldb.db.path;
    if (dbPath.isNotEmpty && dbPath != ':memory:' && File(dbPath).existsSync()) {
      await File(dbPath).copy('$dbPath.pre_restore_bak');
    }

    await ldb.db.transaction((txn) async {
      for (final table in _deleteOrder) {
        await txn.delete(table);
      }
      for (final table in _insertOrder) {
        final rows = tables[table] ?? const [];
        for (final row in rows) {
          await txn.insert(table, row);
        }
      }
    });
  }

  static Future<void> restoreFromFile({
    required LedgerDatabase ldb,
    required String inputPath,
    required String passphrase,
  }) async {
    final file = File(inputPath);
    if (!file.existsSync()) {
      throw const BackupCorruptedException('Backup file not found.');
    }
    final bytes = await file.readAsBytes();
    await restoreFromBytes(ldb: ldb, bytes: bytes, passphrase: passphrase);
  }
}
