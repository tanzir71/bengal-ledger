/// Pure-Dart balance history and ledger totals engine.
/// Imports neither Flutter nor sqflite.
library;

class AccountInfo {
  final int id;
  final String name;
  final String type; // bank | wallet | card | cash | savings | credit
  final String currency;
  final String state;
  final int openingMinor;
  final int? openingAtMs;
  final String purse;
  final int balanceStepMinor;

  const AccountInfo({
    required this.id,
    required this.name,
    required this.type,
    required this.currency,
    required this.state,
    required this.openingMinor,
    this.openingAtMs,
    this.purse = 'personal',
    this.balanceStepMinor = 1,
  });

  bool get countsInTotal =>
      state == 'active' && (type == 'bank' || type == 'wallet' || type == 'cash');
}

class EntryRecord {
  final int id;
  final String kind;
  final int amountMinor;
  final int feeMinor;
  final String currency;
  final int? accountId;
  final int? toAccountId;
  final int? personId;
  final String? party;
  final String? category;
  final int occurredAtMs;
  final String? reference;
  final String source;
  final String purse;

  const EntryRecord({
    required this.id,
    required this.kind,
    required this.amountMinor,
    this.feeMinor = 0,
    required this.currency,
    this.accountId,
    this.toAccountId,
    this.personId,
    this.party,
    this.category,
    required this.occurredAtMs,
    this.reference,
    required this.source,
    this.purse = 'personal',
  });
}

class BalanceMessageRecord {
  final int id;
  final int accountId;
  final int receivedAtMs;
  final int statedBalanceMinor;
  final String state; // booked | review | not_confirmed | not_counted

  const BalanceMessageRecord({
    required this.id,
    required this.accountId,
    required this.receivedAtMs,
    required this.statedBalanceMinor,
    required this.state,
  });
}

class BalanceStep {
  final int atMs;
  final int balanceMinor;
  final bool isPrinted;

  const BalanceStep({
    required this.atMs,
    required this.balanceMinor,
    required this.isPrinted,
  });
}

/// Signed balance delta of [entry] on [accountId].
/// For a `credit` account, balance represents what is owed (borrowed increases it, repaid decreases it).
int entryDeltaForAccount(
  EntryRecord entry,
  int accountId, {
  String accountType = 'bank',
}) {
  if (accountType == 'credit') {
    if (entry.accountId == accountId || entry.toAccountId == accountId) {
      if (entry.kind == 'borrowed') return entry.amountMinor + entry.feeMinor;
      if (entry.kind == 'repaid') return -entry.amountMinor;
    }
    return 0;
  }

  int delta = 0;
  if (entry.accountId == accountId) {
    switch (entry.kind) {
      case 'income':
      case 'refund':
      case 'paid_back':
        delta += entry.amountMinor - entry.feeMinor;
        break;
      case 'borrowed':
        // When borrowed from a credit account (toAccountId set), access fee is
        // added to what is owed on the credit account rather than deducted from the wallet.
        delta += entry.toAccountId != null
            ? entry.amountMinor
            : (entry.amountMinor - entry.feeMinor);
        break;
      case 'spend':
      case 'saving':
      case 'lent':
      case 'repaid':
        delta -= (entry.amountMinor + entry.feeMinor);
        break;
      case 'move':
        // Outgoing side of move (or single-sided incoming if toAccountId == accountId handled below)
        if (entry.toAccountId == accountId) {
          delta += entry.amountMinor - entry.feeMinor;
        } else {
          delta -= (entry.amountMinor + entry.feeMinor);
        }
        break;
    }
  } else if (entry.toAccountId == accountId) {
    switch (entry.kind) {
      case 'move':
      case 'saving':
        delta += entry.amountMinor;
        break;
      case 'repaid':
        delta += entry.amountMinor;
        break;
    }
  }
  return delta;
}

/// Computes an account's latest balance as of [asOfMs] (or latest overall if null).
/// Uses the latest printed balance at or before [asOfMs] plus entries strictly after it,
/// or opening balance plus all entries for cash / accounts without printed balances.
int computeAccountBalance({
  required AccountInfo account,
  required List<EntryRecord> entries,
  required List<BalanceMessageRecord> printedMessages,
  int? asOfMs,
  Map<int, Set<int>> entryIdsByMessage = const {},
}) {
  final eligibleMsgs = printedMessages
      .where((m) =>
          m.accountId == account.id &&
          m.state == 'booked' &&
          (asOfMs == null || m.receivedAtMs <= asOfMs))
      .toList()
    ..sort((a, b) {
      final c = a.receivedAtMs.compareTo(b.receivedAtMs);
      return c != 0 ? c : a.id.compareTo(b.id);
    });

  if (account.type == 'cash' || eligibleMsgs.isEmpty) {
    int bal = account.openingMinor;
    final openAt = account.openingAtMs;
    for (final e in entries) {
      if (openAt != null && e.occurredAtMs < openAt) continue;
      if (asOfMs != null && e.occurredAtMs > asOfMs) continue;
      bal += entryDeltaForAccount(e, account.id, accountType: account.type);
    }
    return bal;
  }

  final latest = eligibleMsgs.last;
  final anchorEntryIds = entryIdsByMessage[latest.id] ?? const <int>{};
  int bal = latest.statedBalanceMinor;
  for (final e in entries) {
    if (asOfMs != null && e.occurredAtMs > asOfMs) continue;
    if (anchorEntryIds.contains(e.id)) continue;
    if (e.occurredAtMs > latest.receivedAtMs) {
      bal += entryDeltaForAccount(e, account.id, accountType: account.type);
    }
  }
  return bal;
}

class PeriodSummary {
  final int inMinor;
  final int spentMinor;
  final int savedMinor;
  final int lentMinor;
  final int paidBackMinor;
  final int borrowedIntoAccountMinor;
  final int repaidMinor;
  final int movedMinor;
  final int chargesMinor;
  final Map<String, int> categoriesMinor;
  final Map<String, int> inBySourceMinor;

  const PeriodSummary({
    required this.inMinor,
    required this.spentMinor,
    required this.savedMinor,
    required this.lentMinor,
    required this.paidBackMinor,
    required this.borrowedIntoAccountMinor,
    required this.repaidMinor,
    required this.movedMinor,
    required this.chargesMinor,
    required this.categoriesMinor,
    required this.inBySourceMinor,
  });
}

/// Computes exact Part 1 & Part 2 figures for a list of currency-filtered entries.
PeriodSummary summarizeEntries(List<EntryRecord> entries) {
  int inMinor = 0;
  int spendSum = 0;
  int refundSum = 0;
  int feeSum = 0;
  int savedMinor = 0;
  int lentMinor = 0;
  int paidBackMinor = 0;
  int borrowedIntoAccountMinor = 0;
  int repaidMinor = 0;
  int movedMinor = 0;
  final categories = <String, int>{};
  final inBySource = <String, int>{};

  for (final e in entries) {
    feeSum += e.feeMinor;
    if (e.feeMinor > 0) {
      categories['Charges'] = (categories['Charges'] ?? 0) + e.feeMinor;
    }

    switch (e.kind) {
      case 'income':
        inMinor += e.amountMinor;
        final src = (e.party?.trim().isNotEmpty ?? false) ? e.party!.trim() : 'Other';
        inBySource[src] = (inBySource[src] ?? 0) + e.amountMinor;
        break;
      case 'spend':
        spendSum += e.amountMinor;
        final cat = (e.category?.trim().isNotEmpty ?? false) ? e.category!.trim() : 'Other';
        categories[cat] = (categories[cat] ?? 0) + e.amountMinor;
        break;
      case 'refund':
        refundSum += e.amountMinor;
        final cat = (e.category?.trim().isNotEmpty ?? false) ? e.category!.trim() : 'Cashback';
        categories[cat] = (categories[cat] ?? 0) - e.amountMinor;
        break;
      case 'saving':
        savedMinor += e.amountMinor;
        break;
      case 'lent':
        lentMinor += e.amountMinor;
        break;
      case 'paid_back':
        paidBackMinor += e.amountMinor;
        break;
      case 'borrowed':
        if (e.accountId != null) {
          borrowedIntoAccountMinor += e.amountMinor;
        }
        break;
      case 'repaid':
        repaidMinor += e.amountMinor;
        break;
      case 'move':
        movedMinor += e.amountMinor;
        break;
    }
  }

  return PeriodSummary(
    inMinor: inMinor,
    spentMinor: spendSum + feeSum - refundSum,
    savedMinor: savedMinor,
    lentMinor: lentMinor,
    paidBackMinor: paidBackMinor,
    borrowedIntoAccountMinor: borrowedIntoAccountMinor,
    repaidMinor: repaidMinor,
    movedMinor: movedMinor,
    chargesMinor: feeSum,
    categoriesMinor: categories,
    inBySourceMinor: inBySource,
  );
}

/// [numerator] / [denominator] rounded to the nearest whole number, halves
/// away from zero, in whole numbers only. Amounts never pass through a
/// double.
int divideRounded(int numerator, int denominator) {
  if (denominator == 0) {
    throw ArgumentError.value(denominator, 'denominator', 'must not be zero');
  }
  final negative = (numerator < 0) != (denominator < 0);
  final n = numerator.abs();
  final d = denominator.abs();
  final q = (2 * n + d) ~/ (2 * d);
  return negative ? -q : q;
}
