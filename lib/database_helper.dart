import 'package:intl/intl.dart';
import 'package:sqflite/sqflite.dart';
import 'data/fingerprint.dart';
import 'data/ledger_database.dart';
import 'data/models.dart';
import 'data/repositories.dart';
import 'models/transaction.dart';

/// Compatibility bridge pointing v1 screens at Schema 5 repositories.
/// Replaced progressively in M3–M4 by `LedgerStore`.
class DatabaseHelper {
  static final DatabaseHelper _instance = DatabaseHelper._internal();
  factory DatabaseHelper() => _instance;
  DatabaseHelper._internal();

  LedgerDatabase? _ledgerDb;
  LedgerRepositories? _repos;

  Future<LedgerRepositories> get repos async {
    if (_repos != null) return _repos!;
    _ledgerDb = await LedgerDatabase.openDefault();
    _repos = LedgerRepositories(_ledgerDb!);
    return _repos!;
  }

  Future<Database> get database async {
    final r = await repos;
    return r.ldb.db;
  }

  Future<void> saveSetting(String key, String value) async {
    final r = await repos;
    await r.settings.put(key, value);
  }

  Future<String?> getSetting(String key) async {
    final r = await repos;
    return r.settings.get(key);
  }

  Future<String> _activeCurrency() async {
    final country = await getSetting('selected_country') ?? 'Bangladesh (BDT)';
    final match = RegExp(r'\(([A-Z]{3})\)').firstMatch(country);
    return match?.group(1) ?? 'BDT';
  }

  Future<bool> hasSmsFingerprint({
    required String sender,
    required int receivedAtMs,
    required String body,
  }) async {
    final r = await repos;
    final fp = inboxFingerprint(
      sender: sender,
      receivedAtMs: receivedAtMs,
      body: body,
    );
    return r.messages.existsByFingerprint(fp);
  }

  Future<int> insertTransaction(
    AppTransaction transaction, {
    int? receivedAtMs,
  }) async {
    final r = await repos;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final occurredAt = receivedAtMs ?? _toEpochMs(transaction.date, transaction.time, nowMs);
    final amountMinor = MoneyMinor.parse(transaction.amount.toStringAsFixed(2));
    final kind = transaction.type == 'Income' ? EntryKind.income : EntryKind.spend;
    final currency = transaction.currency.toUpperCase();

    int accountId;
    final messageIds = <int>[];

    if (transaction.source == 'sms') {
      final sender = (transaction.fromSender?.trim().isNotEmpty ?? false)
          ? transaction.fromSender!.trim()
          : 'unknown';
      final mask = (transaction.fromAccount?.trim().isNotEmpty ?? false)
          ? transaction.fromAccount!.trim()
          : sender;
      final account = await r.accounts.upsert(Account(
        provider: sender,
        mask: mask,
        name: mask,
        type: AccountType.bank,
        currency: currency,
      ));
      accountId = account.id!;

      if (transaction.description != null && transaction.description!.isNotEmpty) {
        final fp = inboxFingerprint(
          sender: sender,
          receivedAtMs: occurredAt,
          body: transaction.description!,
        );
        final existing = await r.messages.getByFingerprint(fp);
        if (existing != null) {
          messageIds.add(existing.id!);
        } else {
          final msgId = await r.messages.insert(LedgerMessage(
            fingerprint: fp,
            sender: sender,
            body: transaction.description!,
            receivedAt: occurredAt,
            state: MessageState.booked,
            origin: MessageOrigin.inbox,
            accountId: accountId,
          ));
          messageIds.add(msgId);
        }
      }
    } else {
      final cash = await r.accounts.ensureCashAccount(currency);
      accountId = cash.id!;
    }

    return r.entries.insert(
      LedgerEntry(
        kind: kind,
        amountMinor: amountMinor,
        currency: currency,
        accountId: accountId,
        party: transaction.vendorOrWebsite ?? transaction.fromSender,
        occurredAt: occurredAt,
        note: transaction.notes,
        source: transaction.source == 'sms' ? EntrySource.sms : EntrySource.hand,
        deletedAt: transaction.isDeleted != 0 ? occurredAt : null,
        createdAt: occurredAt,
        updatedAt: nowMs,
      ),
      messageIds: messageIds,
    );
  }

  Future<List<AppTransaction>> getTransactions({
    String? startDate,
    String? endDate,
  }) async {
    final r = await repos;
    final startMs = startDate != null ? _dayStartMs(startDate) : null;
    final endMs = endDate != null ? _dayEndMs(endDate) : null;
    final entries = await r.entries.listActive(startMs: startMs, endMs: endMs);
    return _entriesToTransactions(r, entries);
  }

  Future<double> getTotalIncome({String? startDate, String? endDate}) async {
    final r = await repos;
    final currency = await _activeCurrency();
    final minor = await r.entries.sumIncomeMinor(
      currency: currency,
      startMs: startDate != null ? _dayStartMs(startDate) : null,
      endMs: endDate != null ? _dayEndMs(endDate) : null,
    );
    return minor / 100.0;
  }

  Future<double> getTotalExpense({String? startDate, String? endDate}) async {
    final r = await repos;
    final currency = await _activeCurrency();
    final minor = await r.entries.sumSpentMinor(
      currency: currency,
      startMs: startDate != null ? _dayStartMs(startDate) : null,
      endMs: endDate != null ? _dayEndMs(endDate) : null,
    );
    return minor / 100.0;
  }

  Future<List<Map<String, dynamic>>> getMonthlySummary() async {
    final r = await repos;
    final currency = await _activeCurrency();
    final entries = await r.entries.listActive(currency: currency);
    final byMonth = <String, Map<String, int>>{};
    for (final e in entries) {
      final dt = DateTime.fromMillisecondsSinceEpoch(e.occurredAt);
      final key = '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}';
      final bucket = byMonth.putIfAbsent(key, () => {'in': 0, 'out': 0});
      if (e.kind == EntryKind.income) {
        bucket['in'] = bucket['in']! + e.amountMinor;
      } else if (e.kind == EntryKind.spend) {
        bucket['out'] = bucket['out']! + e.amountMinor + e.feeMinor;
      } else if (e.kind == EntryKind.refund) {
        bucket['out'] = bucket['out']! - e.amountMinor + e.feeMinor;
      } else if (e.feeMinor > 0) {
        bucket['out'] = bucket['out']! + e.feeMinor;
      }
    }
    final months = byMonth.keys.toList()..sort((a, b) => b.compareTo(a));
    return months
        .map((m) => {
              'month': m,
              'totalIncome': byMonth[m]!['in']! / 100.0,
              'totalExpense': byMonth[m]!['out']! / 100.0,
            })
        .toList();
  }

  Future<List<AppTransaction>> searchTransactions(String query) async {
    final r = await repos;
    final entries = await r.entries.searchText(query);
    return _entriesToTransactions(r, entries);
  }

  Future<int> updateTransaction(AppTransaction transaction) async {
    if (transaction.id == null) return 0;
    final r = await repos;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final amountMinor = MoneyMinor.parse(transaction.amount.toStringAsFixed(2));
    final kind = transaction.type == 'Income' ? EntryKind.income : EntryKind.spend;
    await r.entries.updateFields(
      transaction.id!,
      kind: kind,
      amountMinor: amountMinor,
      party: transaction.vendorOrWebsite,
      note: transaction.notes,
      updatedAt: nowMs,
    );
    return 1;
  }

  Future<int> deleteTransaction(int id) async {
    final r = await repos;
    await r.entries.softDelete(
      id,
      deletedAt: DateTime.now().millisecondsSinceEpoch,
    );
    return 1;
  }

  Future<int> restoreTransaction(int id) async {
    final r = await repos;
    await r.entries.restore(id);
    return 1;
  }

  Future<List<AppTransaction>> getDeletedTransactions() async {
    final r = await repos;
    final entries = await r.entries.listDeleted();
    return _entriesToTransactions(r, entries);
  }

  Future<int> insertCustomSender(String senderName) async {
    final r = await repos;
    final currency = await _activeCurrency();
    final acc = await r.accounts.upsert(Account(
      provider: senderName,
      mask: senderName,
      name: senderName,
      type: AccountType.bank,
      currency: currency,
      state: AccountState.asked,
    ));
    return acc.id ?? -1;
  }

  Future<List<String>> getCustomSenders() async {
    final r = await repos;
    final asked = await r.accounts.listAll(state: AccountState.asked);
    return asked.map((a) => a.provider).toList();
  }

  Future<int> deleteCustomSender(String senderName) async {
    final r = await repos;
    await r.accounts.deleteByProviderMask(senderName, senderName);
    return 1;
  }

  Future<List<AppTransaction>> _entriesToTransactions(
    LedgerRepositories r,
    List<LedgerEntry> entries,
  ) async {
    final accounts = {
      for (final a in await r.accounts.listAll()) a.id!: a,
    };
    final dateFmt = DateFormat('yyyy-MM-dd');
    final timeFmt = DateFormat('HH:mm:ss');
    final out = <AppTransaction>[];
    for (final e in entries) {
      final dt = DateTime.fromMillisecondsSinceEpoch(e.occurredAt);
      final msgs = e.id != null ? await r.messages.forEntry(e.id!) : const <LedgerMessage>[];
      final acc = e.accountId != null ? accounts[e.accountId] : null;
      final isIncome = e.kind == EntryKind.income || e.kind == EntryKind.refund;
      out.add(AppTransaction(
        id: e.id,
        date: dateFmt.format(dt),
        time: timeFmt.format(dt),
        amount: e.amountMinor / 100.0,
        currency: e.currency,
        country: '',
        type: isIncome ? 'Income' : 'Expense',
        source: e.source == EntrySource.sms ? 'sms' : 'manual_cod',
        description: msgs.isNotEmpty ? msgs.first.body : null,
        fromAccount: acc?.name,
        fromSender: msgs.isNotEmpty ? msgs.first.sender : acc?.provider,
        vendorOrWebsite: e.party,
        notes: e.note,
        isDeleted: e.deletedAt != null ? 1 : 0,
      ));
    }
    return out;
  }

  int _toEpochMs(String dateStr, String timeStr, int fallback) {
    try {
      final d = dateStr.split('-');
      final t = timeStr.split(':');
      return DateTime(
        int.parse(d[0]),
        int.parse(d[1]),
        int.parse(d[2]),
        t.isNotEmpty ? int.tryParse(t[0]) ?? 0 : 0,
        t.length > 1 ? int.tryParse(t[1]) ?? 0 : 0,
        t.length > 2 ? int.tryParse(t[2]) ?? 0 : 0,
      ).millisecondsSinceEpoch;
    } catch (_) {
      return fallback;
    }
  }

  int _dayStartMs(String dateStr) {
    final d = dateStr.split('-');
    return DateTime(int.parse(d[0]), int.parse(d[1]), int.parse(d[2]))
        .millisecondsSinceEpoch;
  }

  int _dayEndMs(String dateStr) {
    final d = dateStr.split('-');
    return DateTime(
      int.parse(d[0]),
      int.parse(d[1]),
      int.parse(d[2]),
      23,
      59,
      59,
      999,
    ).millisecondsSinceEpoch;
  }
}
