import 'dart:io';
import 'package:sqflite/sqflite.dart';
import '../ledger/pairing.dart';
import '../parsing/message_reader.dart';
import '../parsing/models.dart';
import '../parsing/packs/packs.dart';
import 'fingerprint.dart';
import 'models.dart';
import 'schema.dart';

/// What the new reader makes of one row of a version 1 ledger.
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
  final String accountPurse;
  final int balanceStepMinor;
  final String? party;
  final String? reference;
  final String? layout;
  final String? category;

  /// The reader is sure of all of it, through a layout that is tested, and
  /// the kind is one the table "Where the new rules differ" in `04` names.
  /// Only then may the update change what version 1 made of the row.
  final bool understood;

  /// Which way the money went, and whether the far side is cash.
  final bool inflow;
  final bool toCash;
  final bool fromCash;

  /// Money a bank says left the account, without saying what for. It may be
  /// the other side of a move into another account of the user's.
  final bool unsureTransferOut;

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
    this.accountPurse = Purse.personal,
    this.balanceStepMinor = 1,
    this.party,
    this.reference,
    this.layout,
    this.category,
    this.understood = true,
    this.inflow = false,
    this.toCash = false,
    this.fromCash = false,
    this.unsureTransferOut = false,
  });
}

typedef V1MessageParser = V1ParsedHint? Function({
  required String sender,
  required String body,
  required int receivedAtMs,
  required String fallbackCurrency,
});

/// A message kept from version 1 whose inbox message has not been seen
/// since. Version 1 kept the time to the second, so the fingerprint `03`
/// gives cannot be worked out until the inbox shows the message again.
const String kV1FingerprintMark = 'v1:';

/// The kinds the update may give a row, each a line of the table in `04`.
const Set<String> _kindsTheUpdateMayGive = {
  EntryKind.income,
  EntryKind.spend,
  EntryKind.refund,
  EntryKind.move,
  EntryKind.saving,
};

bool _layoutIsTested(String? layoutId) {
  if (layoutId == null || layoutId.isEmpty) return false;
  if (layoutId.startsWith('taught:')) return false;
  final cut = layoutId.indexOf('_');
  if (cut <= 0) return false;
  final packId = layoutId.substring(0, cut);
  for (final pack in PackRegistry.all) {
    if (pack.id == packId) return pack.trust == PackTrust.tested;
  }
  return false;
}

/// The pack whose currency is [currency], or null.
CountryPack? _packOfCurrency(String currency) {
  final code = currency.trim().toUpperCase();
  for (final pack in PackRegistry.all) {
    if (pack.currency == code) return pack;
  }
  return null;
}

/// The country a version 1 ledger was set to. Version 1 kept it as
/// "Kenya (KES)". A ledger that never chose one was Bangladesh's.
CountryPack packOfVersion1Country(String? selectedCountry) {
  final value = (selectedCountry ?? '').trim();
  final code = RegExp(r'\(([A-Za-z]{3})\)').firstMatch(value)?.group(1);
  if (code != null) {
    final byCode = _packOfCurrency(code);
    if (byCode != null) return byCode;
  }
  final name = value.replaceAll(RegExp(r'\s*\(.*$'), '').toLowerCase();
  for (final pack in PackRegistry.all) {
    if (name.isNotEmpty && pack.country.toLowerCase() == name) return pack;
  }
  return PackRegistry.bangladesh;
}

/// The new reader, as the update of a version 1 ledger uses it on a row.
/// A row is read with the pack of its own currency.
V1MessageParser v1RowReader({
  required CountryPack pack,
  Set<String> customSendersLower = const {},
}) {
  final readers = <String, MessageReader>{};
  MessageReader readerFor(String currency) =>
      readers.putIfAbsent(currency.toUpperCase(), () {
        final own = _packOfCurrency(currency) ?? pack;
        return MessageReader(primaryPack: own, activePacks: [own]);
      });

  return ({
    required String sender,
    required String body,
    required int receivedAtMs,
    required String fallbackCurrency,
  }) {
    final reader = readerFor(fallbackCurrency);
    final rd = reader.read(
      sender: sender,
      body: body,
      receivedAtMs: receivedAtMs,
      customSendersLower: customSendersLower,
    );
    if (rd.result != ParseResult.money && rd.result != ParseResult.unsure) {
      return null;
    }
    if (rd.amountMinor == null || rd.provider == null) return null;

    final sure = rd.result == ParseResult.money &&
        rd.ask == null &&
        rd.kind != null &&
        rd.direction != null &&
        _kindsTheUpdateMayGive.contains(rd.kind) &&
        rd.secondaryAccountName == null &&
        rd.toProvider == null &&
        rd.fromProvider == null &&
        _layoutIsTested(rd.layoutId);
    final provider = rd.provider!;
    return V1ParsedHint(
      kind: rd.kind ?? EntryKind.spend,
      amountMinor: rd.amountMinor!,
      feeMinor: rd.feeMinor,
      currency: rd.currency,
      statedBalanceMinor: rd.balanceMinor,
      provider: provider,
      // The same account the inbox would give this message.
      accountMask: rd.subAccountName ?? rd.accountMask ?? provider,
      accountName: rd.subAccountName ?? rd.accountName ?? provider,
      accountType: rd.accountType,
      accountPurse: rd.subAccountPurse ?? Purse.personal,
      balanceStepMinor: rd.balanceStepMinor,
      party: rd.party,
      reference: rd.reference,
      layout: rd.layoutId,
      category: rd.categoryHint ??
          (rd.party != null
              ? reader.primaryPack.categoryForParty(rd.party!)
              : null),
      understood: sure,
      inflow: rd.direction == FlowDirection.inflow,
      toCash: rd.isToCash,
      fromCash: rd.isFromCash,
      unsureTransferOut: rd.result == ParseResult.unsure &&
          rd.direction == FlowDirection.outflow &&
          rd.ask == AskReason.whatFor,
    );
  };
}

/// The schema version written in the file at [dbPath], or null where
/// there is no file to read it from.
Future<int?> storedSchemaVersion(String dbPath) async {
  if (dbPath == inMemoryDatabasePath) return null;
  final file = File(dbPath);
  if (!file.existsSync() || file.lengthSync() < 64) return null;

  // Peek SQLite user_version header (big-endian int32 at offset 60).
  final raf = await file.open();
  try {
    await raf.setPosition(60);
    final bytes = await raf.read(4);
    if (bytes.length != 4) return null;
    return (bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3];
  } finally {
    await raf.close();
  }
}

/// Backs up a file-backed v4 database before sqflite runs onUpgrade.
/// Returns the backup path if a backup was made, or null if not needed.
Future<String?> backupV4DatabaseIfNeeded(String dbPath) async {
  final userVersion = await storedSchemaVersion(dbPath);
  if (userVersion == null || userVersion >= kLedgerSchemaVersion) {
    return null;
  }
  final file = File(dbPath);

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
///
/// With no [parser] the rows are read by the new reader, in the pack of the
/// country the old ledger was set to.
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
  String? selectedCountry;
  final keptSettings = <String>{};
  if (existingTables.contains('settings')) {
    for (final row in await txn.query('settings')) {
      final key = row['key'] as String?;
      if (key == null) continue;
      keptSettings.add(key);
      if (key == 'selected_country') selectedCountry = row['value'] as String?;
    }
  }
  final pack = packOfVersion1Country(selectedCountry);
  final defaultCurrency = pack.currency;

  // The app opens in the country the old ledger was kept for.
  if (!keptSettings.contains('primary_pack')) {
    await _putSetting(txn, 'primary_pack', pack.id);
  }
  if (!keptSettings.contains('active_packs')) {
    await _putSetting(txn, 'active_packs', pack.id);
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
  final customSendersLower = <String>{};
  if (existingTables.contains('custom_senders')) {
    final senders = await txn.query('custom_senders');
    for (final row in senders) {
      final senderName = (row['sender_name'] as String?)?.trim();
      if (senderName == null || senderName.isEmpty) continue;
      customSendersLower.add(senderName.toLowerCase());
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

  final read = parser ??
      v1RowReader(pack: pack, customSendersLower: customSendersLower);

  // What the update changed, for the line shown once afterwards.
  final movedIds = <int>{};
  final refundIds = <int>{};
  final turnedIds = <int>{};
  // Sides of a move that may still find their other side.
  final sides = <TransferCandidate>[];

  // 1-4, 7. Migrate v4 transactions, in the order the money moved.
  if (existingTables.contains('transactions')) {
    final rows = await txn.query(
      'transactions',
      orderBy: 'date ASC, time ASC, id ASC',
    );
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

        final hint = read(
          sender: senderKey,
          body: body,
          receivedAtMs: occurredAt,
          fallbackCurrency: rowCurrency,
        );

        final int accountId;
        var purse = Purse.personal;
        if (hint != null && hint.provider != null) {
          final provider = hint.provider!;
          accountId = await _ensureAccount(
            txn,
            provider: provider,
            mask: hint.accountMask ?? provider,
            name: hint.accountName ?? provider,
            type: hint.accountType ?? AccountType.bank,
            currency: hint.currency ?? rowCurrency,
            state: AccountState.active,
            purse: hint.accountPurse,
            balanceStepMinor: hint.balanceStepMinor,
          );
          purse = hint.accountPurse;
        } else {
          final mask =
              (fromAccount != null && fromAccount.isNotEmpty) ? fromAccount : senderKey;
          accountId = await _ensureAccount(
            txn,
            provider: senderKey,
            mask: mask,
            name: mask,
            type: AccountType.bank,
            currency: rowCurrency,
            state: AccountState.active,
          );
        }

        // Rule 7: version 1's amount is trusted. Where the new reader finds
        // another, the old one stays and the message waits in Review.
        final amountAgrees = hint != null && hint.amountMinor == oldAmountMinor;
        final understood = amountAgrees && hint.understood;
        // A deleted row is not asked about.
        final msgState = hint != null && !amountAgrees && !isDeleted
            ? MessageState.review
            : MessageState.booked;

        // Fingerprint with collision suffix if legacy table had duplicate identical SMS rows.
        String fp = kV1FingerprintMark +
            inboxFingerprint(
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
          fp = kV1FingerprintMark +
              inboxFingerprint(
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
          'layout': hint?.layout,
          // A balance is kept only beside an amount both readers agree on.
          'stated_balance_minor': amountAgrees ? hint.statedBalanceMinor : null,
          'account_id': accountId,
        });

        // Rule 4: what the user changed on the row wins.
        final party = (vendor != null && vendor.isNotEmpty)
            ? vendor
            : (understood ? (hint.party ?? fromSender) : fromSender);

        // The other side of a move that is already in the ledger: the two
        // rows are one entry, as the inbox would have made them.
        final isMoveSide = understood &&
            hint.kind == EntryKind.move &&
            !hint.toCash &&
            !hint.fromCash;
        final isUnsureOut = amountAgrees && !understood && hint.unsureTransferOut;
        if (!isDeleted && (isMoveSide || isUnsureOut)) {
          final isOutflow = isUnsureOut || !hint.inflow;
          final pair = findTransferPair(
            incoming: TransferCandidate(
              id: -1,
              accountId: accountId,
              currency: rowCurrency,
              kind: isMoveSide ? EntryKind.move : EntryKind.spend,
              isOutflow: isOutflow,
              isUnsureBankTransfer: isUnsureOut,
              amountMinor: oldAmountMinor,
              feeMinor: hint.feeMinor,
              occurredAtMs: occurredAt,
            ),
            existing: sides,
          );
          final other = pair.candidate;
          if (pair.decision == PairDecision.autoJoin && other != null) {
            final fee = hint.feeMinor > other.feeMinor ? hint.feeMinor : other.feeMinor;
            await txn.update(
              'entries',
              {
                'kind': EntryKind.move,
                'account_id': isOutflow ? accountId : other.accountId,
                'to_account_id': isOutflow ? other.accountId : accountId,
                'fee_minor': fee,
                'source': EntrySource.sms,
                'updated_at': nowMs,
              },
              where: 'id = ?',
              whereArgs: [other.id],
            );
            await txn.insert('entry_messages', {
              'entry_id': other.id,
              'message_id': messageId,
            });
            sides.removeWhere((c) => c.id == other.id);
            movedIds.add(other.id);
            continue;
          }
        }

        var kind = defaultKind;
        int? fromId = accountId;
        int? toId;
        var feeMinor = 0;
        if (understood) {
          kind = hint.kind;
          feeMinor = hint.feeMinor;
          if (hint.toCash) {
            toId = cashAccountId;
          } else if (hint.fromCash) {
            fromId = cashAccountId;
            toId = accountId;
          } else if (kind == EntryKind.move && hint.inflow) {
            // Money in from the user's own account elsewhere, whose other
            // side is not in the ledger. The account is where it arrived.
            fromId = null;
            toId = accountId;
          }
        }

        final entryId = await txn.insert('entries', {
          'kind': kind,
          'amount_minor': oldAmountMinor,
          'fee_minor': feeMinor,
          'currency': rowCurrency,
          'account_id': fromId,
          'to_account_id': toId,
          'party': party,
          'category': understood ? hint.category : null,
          'occurred_at': occurredAt,
          'reference': understood ? hint.reference : null,
          'note': notes,
          'source': understood ? EntrySource.sms : EntrySource.old,
          'purse': purse,
          'deleted_at': deletedAt,
          'created_at': occurredAt,
          'updated_at': nowMs,
        });

        await txn.insert('entry_messages', {
          'entry_id': entryId,
          'message_id': messageId,
        });

        if (!isDeleted) {
          if (understood && kind != defaultKind) {
            if (kind == EntryKind.move || kind == EntryKind.saving) {
              movedIds.add(entryId);
            } else if (kind == EntryKind.refund) {
              refundIds.add(entryId);
            } else {
              turnedIds.add(entryId);
            }
          }
          if (isMoveSide || isUnsureOut) {
            sides.add(TransferCandidate(
              id: entryId,
              accountId: accountId,
              currency: rowCurrency,
              kind: isMoveSide ? EntryKind.move : EntryKind.spend,
              isOutflow: isUnsureOut || !hint.inflow,
              isUnsureBankTransfer: isUnsureOut,
              amountMinor: oldAmountMinor,
              feeMinor: feeMinor,
              occurredAtMs: occurredAt,
            ));
          }
        }
      } else {
        // Rule 2: Rows without a body (erased by fault 1) and manual_cod rows.
        final isHand = oldSource == 'manual_cod';
        final entrySource = isHand ? EntrySource.hand : EntrySource.old;
        final party = (vendor != null && vendor.isNotEmpty)
            ? vendor
            : (fromSender != null && fromSender.isNotEmpty ? fromSender : null);

        final entryId = await txn.insert('entries', {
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

        // Rule 6: a row that came from an SMS and lost its body keeps who
        // sent it and when, so that the inbox message finds it again.
        if (!isHand && fromSender != null && fromSender.isNotEmpty) {
          final messageId = await txn.insert('messages', {
            'fingerprint': kV1FingerprintMark +
                inboxFingerprint(
                  sender: '$fromSender#${row['id']}',
                  receivedAtMs: occurredAt,
                  body: '',
                ),
            'sender': fromSender,
            'body': '',
            'received_at': occurredAt,
            'state': MessageState.booked,
            'origin': MessageOrigin.inbox,
          });
          await txn.insert('entry_messages', {
            'entry_id': entryId,
            'message_id': messageId,
          });
        }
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
  await _putSetting(txn, 'v4_reclassified_moves', movedIds.length.toString());
  await _putSetting(txn, 'v4_reclassified_refunds', refundIds.length.toString());
  await _putSetting(txn, 'v4_reclassified_direction', turnedIds.length.toString());
  await _putSetting(
    txn,
    'v4_reclassified_ids',
    ([...movedIds, ...refundIds, ...turnedIds]..sort()).join(','),
  );
}

Future<int> _ensureAccount(
  DatabaseExecutor txn, {
  required String provider,
  required String mask,
  required String name,
  required String type,
  required String currency,
  required String state,
  String purse = Purse.personal,
  int balanceStepMinor = 1,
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

  final lowerProvider = provider.toLowerCase();
  final lowerMask = mask.toLowerCase();
  final lowerName = name.toLowerCase();
  if (lowerMask == lowerName && lowerMask != lowerProvider) {
    // An account known by its name alone, such as a sub-account: the one
    // of that name, or a new one. Never its provider's main account.
    final named = await txn.query(
      'accounts',
      columns: ['id'],
      where: 'LOWER(name) = ? AND type != ?',
      whereArgs: [lowerName, AccountType.cash],
      orderBy: 'id ASC',
      limit: 1,
    );
    if (named.isNotEmpty) return named.first['id'] as int;
  }

  // As the inbox does it: an account of the same provider that has no
  // number of its own yet is the same account. Once it has a number, a
  // message that prints another number is another account there.
  final printsNumber = lowerMask != lowerProvider;
  final sameProvider = lowerMask == lowerName && lowerMask != lowerProvider
      ? const <Map<String, Object?>>[]
      : await txn.query(
          'accounts',
          where: 'LOWER(provider) = ? AND type != ?',
          whereArgs: [lowerProvider, AccountType.cash],
          orderBy: 'id ASC',
        );
  for (final row in sameProvider) {
    final rowMask = (row['mask'] as String).toLowerCase();
    final noNumberYet = rowMask == (row['provider'] as String).toLowerCase() ||
        rowMask == (row['name'] as String).toLowerCase();
    if (!printsNumber) return row['id'] as int;
    if (noNumberYet && row['state'] != AccountState.asked) {
      // Keep the number the bank prints for it.
      await txn.update(
        'accounts',
        {'mask': mask, 'name': name, 'type': type},
        where: 'id = ?',
        whereArgs: [row['id']],
      );
      return row['id'] as int;
    }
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
    'purse': purse,
    'balance_step_minor': balanceStepMinor,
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
