import 'dart:io';
import 'package:sqflite/sqflite.dart';
import 'fingerprint.dart';
import 'models.dart';
import 'schema.dart';

/// Optional parser hook injected once M2's message reader is available.
class V1ParsedHint {
  final String kind;
  final int amountMinor;
  final int feeMinor;
  final String? currency;
  final int? statedBalanceMinor;
  final String? provider;
  final String? accountMask;
  final String? accountName;
  final String? accountType;
  final String? party;
  final String? reference;
  final String? layout;
  final bool needsReview;

  const V1ParsedHint({
    required this.kind,
    required this.amountMinor,
    this.feeMinor = 0,
    this.currency,
    this.statedBalanceMinor,
    this.provider,
    this.accountMask,
    this.accountName,
    this.accountType,
    this.party,
    this.reference,
    this.layout,
    this.needsReview = false,
  });
}

typedef V1MessageParser = V1ParsedHint? Function({
  required String sender,
  required String body,
  required int receivedAtMs,
  required String fallbackCurrency,
});

/// Backs up a file-backed v4 database before sqflite runs onUpgrade.
/// Returns the backup path if a backup was made, or null if not needed.
Future<String?> backupV4DatabaseIfNeeded(String dbPath) async {
  if (dbPath == inMemoryDatabasePath) return null;
  final file = File(dbPath);
  if (!file.existsSync() || file.lengthSync() == 0) return null;

  // Peek SQLite user_version header (big-endian int32 at offset 60).
  final raf = await file.open();
  int userVersion = 0;
  try {
    if (file.lengthSync() >= 64) {
      await raf.setPosition(60);
      final bytes = await raf.read(4);
      if (bytes.length == 4) {
        userVersion = (bytes[0] << 24) |
            (bytes[1] << 16) |
            (bytes[2] << 8) |
            bytes[3];
      }
    }
  } finally {
    await raf.close();
  }

  if (userVersion >= kLedgerSchemaVersion) {
    return null;
  }

  final sep = Platform.pathSeparator;
  final lastSep = dbPath.lastIndexOf(sep);
  final dir = lastSep >= 0 ? dbPath.substring(0, lastSep) : '.';
  final backupPath = '$dir${sep}bengal_ledger_v4_backup.db';
  final backupFile = File(backupPath);
  if (!backupFile.existsSync()) {
    await file.copy(backupPath);
  }
  return backupPath;
}

/// Runs inside sqflite's onUpgrade transaction (oldVersion < 5 -> 5).
Future<void> migrateV4ToV5(
  DatabaseExecutor txn, {
  V1MessageParser? parser,
  String? backupPath,
  bool simulateFailure = false,
}) async {
  // Ensure old v4 tables exist before reading them (supports upgrades from v1-v3 too).
  final existingTables = (await txn.rawQuery(
    "SELECT name FROM sqlite_master WHERE type = 'table'",
  ))
      .map((r) => r['name'] as String)
      .toSet();

  await createSchemaV5(txn);

  final nowMs = DateTime.now().millisecondsSinceEpoch;
  String defaultCurrency = 'BDT';
  if (existingTables.contains('settings')) {
    final settingRows = await txn.query(
      'settings',
      where: 'key = ?',
      whereArgs: ['selected_country'],
    );
    if (settingRows.isNotEmpty) {
      final val = (settingRows.first['value'] as String?) ?? '';
      final codeMatch = RegExp(r'\(([A-Z]{3})\)').firstMatch(val);
      if (codeMatch != null) {
        defaultCurrency = codeMatch.group(1)!;
      }
    }
  }

  // Ensure default cash account.
  final cashAccountId = await _ensureAccount(
    txn,
    provider: 'cash',
    mask: 'cash',
    name: 'Cash',
    type: AccountType.cash,
    currency: defaultCurrency,
    state: AccountState.active,
  );

  // 5. Migrate custom_senders -> accounts in state 'asked'.
  if (existingTables.contains('custom_senders')) {
    final senders = await txn.query('custom_senders');
    for (final row in senders) {
      final senderName = (row['sender_name'] as String?)?.trim();
      if (senderName == null || senderName.isEmpty) continue;
      await _ensureAccount(
        txn,
        provider: senderName,
        mask: senderName,
        name: senderName,
        type: AccountType.bank,
        currency: defaultCurrency,
        state: AccountState.asked,
      );
    }
  }

  int movedCount = 0;
  int refundCount = 0;

  // 1-4, 7. Migrate v4 transactions.
  if (existingTables.contains('transactions')) {
    final rows = await txn.query('transactions', orderBy: 'id ASC');
    for (final row in rows) {
      final rawDate = (row['date'] as String?) ?? '';
      final rawTime = (row['time'] as String?) ?? '00:00:00';
      final occurredAt = _parseDateTimeMs(rawDate, rawTime, fallbackMs: nowMs);

      final rawAmount = row['amount'];
      final oldAmountMinor = _numToMinor(rawAmount);
      final rowCurrency = ((row['currency'] as String?)?.trim().isNotEmpty ?? false)
          ? (row['currency'] as String).trim().toUpperCase()
          : defaultCurrency;
      final oldType = (row['type'] as String?) ?? 'Expense';
      final oldSource = (row['source'] as String?) ?? 'manual_cod';
      final body = row['description'] as String?;
      final fromAccount = (row['from_account'] as String?)?.trim();
      final fromSender = (row['from_sender'] as String?)?.trim();
      final vendor = (row['vendor_or_website'] as String?)?.trim();
      final notes = (row['notes'] as String?)?.trim();
      final isDeleted = ((row['is_deleted'] as int?) ?? 0) != 0;
      final deletedAt = isDeleted ? occurredAt : null;

      final defaultKind =
          oldType.toLowerCase() == 'income' ? EntryKind.income : EntryKind.spend;

      if (oldSource == 'sms' && body != null && body.trim().isNotEmpty) {
        final senderKey = (fromSender != null && fromSender.isNotEmpty)
            ? fromSender
            : (fromAccount != null && fromAccount.isNotEmpty ? fromAccount : 'unknown');

        final hint = parser?.call(
          sender: senderKey,
          body: body,
          receivedAtMs: occurredAt,
          fallbackCurrency: rowCurrency,
        );

        int accountId;
        String kind = defaultKind;
        int amountMinor = oldAmountMinor;
        int feeMinor = 0;
        String entrySource = EntrySource.old;
        String msgState = MessageState.booked;
        String? party = (vendor != null && vendor.isNotEmpty) ? vendor : fromSender;
        String? reference;
        String? layout;
        int? statedBalanceMinor;

        if (hint != null) {
          accountId = await _ensureAccount(
            txn,
            provider: hint.provider ?? senderKey,
            mask: hint.accountMask ?? (fromAccount?.isNotEmpty == true ? fromAccount! : senderKey),
            name: hint.accountName ?? (fromAccount?.isNotEmpty == true ? fromAccount! : senderKey),
            type: hint.accountType ?? AccountType.bank,
            currency: hint.currency ?? rowCurrency,
            state: AccountState.active,
          );
          feeMinor = hint.feeMinor;
          reference = hint.reference;
          layout = hint.layout;
          statedBalanceMinor = hint.statedBalanceMinor;

          // Rule 4: User's changed vendor_or_website wins over parser party.
          party = (vendor != null && vendor.isNotEmpty)
              ? vendor
              : (hint.party ?? fromSender);

          // Rule 7: Trust v1 amount if parser disagrees; send to Review.
          if (hint.amountMinor != oldAmountMinor) {
            amountMinor = oldAmountMinor;
            msgState = MessageState.review;
            entrySource = EntrySource.old;
          } else {
            amountMinor = hint.amountMinor;
            kind = hint.kind;
            entrySource = EntrySource.sms;
            msgState = hint.needsReview ? MessageState.review : MessageState.booked;
            if (kind == EntryKind.move && defaultKind != EntryKind.move) {
              movedCount++;
            } else if (kind == EntryKind.refund && defaultKind != EntryKind.refund) {
              refundCount++;
            }
          }
        } else {
          accountId = await _ensureAccount(
            txn,
            provider: senderKey,
            mask: (fromAccount != null && fromAccount.isNotEmpty) ? fromAccount : senderKey,
            name: (fromAccount != null && fromAccount.isNotEmpty) ? fromAccount : senderKey,
            type: AccountType.bank,
            currency: rowCurrency,
            state: AccountState.active,
          );
        }

        // Fingerprint with collision suffix if legacy table had duplicate identical SMS rows.
        String fp = inboxFingerprint(
          sender: senderKey,
          receivedAtMs: occurredAt,
          body: body,
        );
        final existingMsg = await txn.query(
          'messages',
          columns: ['id'],
          where: 'fingerprint = ?',
          whereArgs: [fp],
        );
        if (existingMsg.isNotEmpty) {
          fp = inboxFingerprint(
            sender: '$senderKey#${row['id']}',
            receivedAtMs: occurredAt,
            body: body,
          );
        }

        final messageId = await txn.insert('messages', {
          'fingerprint': fp,
          'sender': senderKey,
          'body': body,
          'received_at': occurredAt,
          'state': msgState,
          'origin': MessageOrigin.inbox,
          'layout': layout,
          'stated_balance_minor': statedBalanceMinor,
          'account_id': accountId,
        });

        final entryId = await txn.insert('entries', {
          'kind': kind,
          'amount_minor': amountMinor,
          'fee_minor': feeMinor,
          'currency': rowCurrency,
          'account_id': accountId,
          'party': party,
          'occurred_at': occurredAt,
          'reference': reference,
          'note': notes,
          'source': entrySource,
          'purse': Purse.personal,
          'deleted_at': deletedAt,
          'created_at': occurredAt,
          'updated_at': nowMs,
        });

        await txn.insert('entry_messages', {
          'entry_id': entryId,
          'message_id': messageId,
        });
      } else {
        // Rule 2: Rows without a body (erased by fault 1) and manual_cod rows.
        final isHand = oldSource == 'manual_cod';
        final entrySource = isHand ? EntrySource.hand : EntrySource.old;
        final party = (vendor != null && vendor.isNotEmpty)
            ? vendor
            : (fromSender != null && fromSender.isNotEmpty ? fromSender : null);

        await txn.insert('entries', {
          'kind': defaultKind,
          'amount_minor': oldAmountMinor,
          'fee_minor': 0,
          'currency': rowCurrency,
          'account_id': cashAccountId,
          'party': party,
          'occurred_at': occurredAt,
          'note': notes,
          'source': entrySource,
          'purse': Purse.personal,
          'deleted_at': deletedAt,
          'created_at': occurredAt,
          'updated_at': nowMs,
        });
      }
    }
  }

  if (simulateFailure) {
    throw Exception('Simulated migration failure to verify rollback');
  }

  // Drop legacy v4 tables after successful migration.
  if (existingTables.contains('transactions')) {
    await txn.execute('DROP TABLE transactions');
  }
  if (existingTables.contains('custom_senders')) {
    await txn.execute('DROP TABLE custom_senders');
  }

  // Record migration metadata in settings.
  await _putSetting(txn, 'v4_migrated_at', nowMs.toString());
  if (backupPath != null) {
    await _putSetting(txn, 'v4_backup_path', backupPath);
  }
  await _putSetting(txn, 'v4_reclassified_moves', movedCount.toString());
  await _putSetting(txn, 'v4_reclassified_refunds', refundCount.toString());
}

Future<int> _ensureAccount(
  DatabaseExecutor txn, {
  required String provider,
  required String mask,
  required String name,
  required String type,
  required String currency,
  required String state,
}) async {
  final existing = await txn.query(
    'accounts',
    columns: ['id'],
    where: 'provider = ? AND mask = ?',
    whereArgs: [provider, mask],
  );
  if (existing.isNotEmpty) {
    return existing.first['id'] as int;
  }
  return await txn.insert('accounts', {
    'provider': provider,
    'mask': mask,
    'name': name,
    'type': type,
    'currency': currency,
    'state': state,
    'opening_minor': 0,
    'sort': type == AccountType.cash ? 100 : 0,
    'purse': Purse.personal,
    'balance_step_minor': 1,
  });
}

Future<void> _putSetting(DatabaseExecutor txn, String key, String value) async {
  await txn.insert(
    'settings',
    {'key': key, 'value': value},
    conflictAlgorithm: ConflictAlgorithm.replace,
  );
}

int _numToMinor(Object? value) {
  if (value == null) return 0;
  if (value is int) return value * 100;
  // Convert legacy SQLite REAL string representation via exact decimal parsing.
  return MoneyMinor.parse(value.toString());
}

int _parseDateTimeMs(String dateStr, String timeStr, {required int fallbackMs}) {
  try {
    final dParts = dateStr.trim().split('-');
    if (dParts.length != 3) return fallbackMs;
    final y = int.parse(dParts[0]);
    final m = int.parse(dParts[1]);
    final d = int.parse(dParts[2]);
    final tParts = timeStr.trim().split(':');
    final hh = tParts.isNotEmpty ? int.tryParse(tParts[0]) ?? 0 : 0;
    final mm = tParts.length > 1 ? int.tryParse(tParts[1]) ?? 0 : 0;
    final ss = tParts.length > 2 ? int.tryParse(tParts[2]) ?? 0 : 0;
    return DateTime(y, m, d, hh, mm, ss).millisecondsSinceEpoch;
  } catch (_) {
    return fallbackMs;
  }
}
