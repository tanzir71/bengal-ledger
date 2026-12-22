import 'totals.dart';

/// Pure-Dart balance history engine for Home, Account, and Ledger screens.
/// Imports neither Flutter nor sqflite.
class BalanceHistoryEngine {
  /// Builds chronological balance steps for one account, anchoring to every
  /// booked printed balance message and applying entries in between.
  static List<BalanceStep> buildAccountSteps({
    required AccountInfo account,
    required List<EntryRecord> allEntries,
    required List<BalanceMessageRecord> allMessages,
    Map<int, Set<int>> entryIdsByMessage = const {},
  }) {
    final steps = <BalanceStep>[];
    final openAt = account.openingAtMs ?? 0;
    steps.add(BalanceStep(
      atMs: openAt,
      balanceMinor: account.openingMinor,
      isPrinted: false,
    ));

    final accEntries = allEntries
        .where((e) =>
            (e.accountId == account.id || e.toAccountId == account.id) &&
            e.occurredAtMs >= openAt)
        .toList()
      ..sort((a, b) {
        final c = a.occurredAtMs.compareTo(b.occurredAtMs);
        return c != 0 ? c : a.id.compareTo(b.id);
      });

    final accMsgs = account.type == 'cash'
        ? const <BalanceMessageRecord>[]
        : (allMessages
            .where((m) =>
                m.accountId == account.id &&
                m.state == 'booked' &&
                m.receivedAtMs >= openAt)
            .toList()
          ..sort((a, b) {
            final c = a.receivedAtMs.compareTo(b.receivedAtMs);
            return c != 0 ? c : a.id.compareTo(b.id);
          }));

    final msgByEntryId = <int, BalanceMessageRecord>{};
    for (final m in accMsgs) {
      final eids = entryIdsByMessage[m.id];
      if (eids != null) {
        for (final eid in eids) {
          msgByEntryId[eid] = m;
        }
      }
    }

    int running = account.openingMinor;
    final usedMsgIds = <int>{};

    for (final e in accEntries) {
      final printed = msgByEntryId[e.id];
      if (printed != null) {
        running = printed.statedBalanceMinor;
        usedMsgIds.add(printed.id);
        steps.add(BalanceStep(
          atMs: e.occurredAtMs,
          balanceMinor: running,
          isPrinted: true,
        ));
      } else {
        running += entryDeltaForAccount(e, account.id, accountType: account.type);
        steps.add(BalanceStep(
          atMs: e.occurredAtMs,
          balanceMinor: running,
          isPrinted: false,
        ));
      }
    }

    for (final m in accMsgs) {
      if (!usedMsgIds.contains(m.id)) {
        steps.add(BalanceStep(
          atMs: m.receivedAtMs,
          balanceMinor: m.statedBalanceMinor,
          isPrinted: true,
        ));
      }
    }

    steps.sort((a, b) => a.atMs.compareTo(b.atMs));
    return steps;
  }

  /// Returns the account's balance at or just before [atMs].
  static int balanceAt(List<BalanceStep> steps, int atMs) {
    if (steps.isEmpty) return 0;
    int bal = steps.first.balanceMinor;
    for (final s in steps) {
      if (s.atMs <= atMs) {
        bal = s.balanceMinor;
      } else {
        break;
      }
    }
    return bal;
  }

  /// Computes the balance of each entry's primary account right after that entry.
  static Map<int, int> balanceAfterEachEntry({
    required List<AccountInfo> accounts,
    required List<EntryRecord> allEntries,
    required List<BalanceMessageRecord> allMessages,
    Map<int, Set<int>> entryIdsByMessage = const {},
  }) {
    final result = <int, int>{};
    final accById = {for (final a in accounts) a.id: a};

    for (final account in accounts) {
      final openAt = account.openingAtMs ?? 0;
      final accEntries = allEntries
          .where((e) =>
              (e.accountId == account.id || e.toAccountId == account.id) &&
              e.occurredAtMs >= openAt)
          .toList()
        ..sort((a, b) {
          final c = a.occurredAtMs.compareTo(b.occurredAtMs);
          return c != 0 ? c : a.id.compareTo(b.id);
        });

      final msgByEntryId = <int, BalanceMessageRecord>{};
      if (account.type != 'cash') {
        for (final m in allMessages) {
          if (m.accountId != account.id || m.state != 'booked') continue;
          final eids = entryIdsByMessage[m.id];
          if (eids != null) {
            for (final eid in eids) {
              msgByEntryId[eid] = m;
            }
          }
        }
      }

      int running = account.openingMinor;
      for (final e in accEntries) {
        final printed = msgByEntryId[e.id];
        if (printed != null) {
          running = printed.statedBalanceMinor;
        } else {
          running += entryDeltaForAccount(e, account.id, accountType: account.type);
        }
        // Record balance after on the entry's primary account (or toAccount if primary is null)
        if (e.accountId == account.id ||
            (e.accountId == null && e.toAccountId == account.id)) {
          result[e.id] = running;
        } else if (e.accountId != null && !accById.containsKey(e.accountId)) {
          result[e.id] = running;
        }
      }
    }
    return result;
  }

  /// Daily end-of-day total balance points between [startDay] and [endDay] inclusive.
  static List<({DateTime day, int totalMinor})> dailyTotalSeries({
    required List<AccountInfo> accounts,
    required Map<int, List<BalanceStep>> stepsByAccount,
    required DateTime startDay,
    required DateTime endDay,
    required String currency,
    String purseFilter = 'all',
  }) {
    final included = accounts.where((a) {
      if (!a.countsInTotal) return false;
      if (a.currency != currency) return false;
      if (purseFilter != 'all' && a.purse != purseFilter) return false;
      return true;
    }).toList();

    final points = <({DateTime day, int totalMinor})>[];
    var cursor = DateTime(startDay.year, startDay.month, startDay.day);
    final limit = DateTime(endDay.year, endDay.month, endDay.day);

    while (!cursor.isAfter(limit)) {
      final endOfDayMs = DateTime(
        cursor.year,
        cursor.month,
        cursor.day,
        23,
        59,
        59,
        999,
      ).millisecondsSinceEpoch;
      int sum = 0;
      for (final a in included) {
        final steps = stepsByAccount[a.id] ?? const <BalanceStep>[];
        sum += balanceAt(steps, endOfDayMs);
      }
      points.add((day: cursor, totalMinor: sum));
      cursor = cursor.add(const Duration(days: 1));
    }
    return points;
  }
}
