import 'balance_check.dart';
import 'balance_history.dart';
import 'pairing.dart';
import 'totals.dart';

class CashFlowReport {
  final DateTime from;
  final DateTime to;
  final int openingMinor;
  final int inMinor;
  final int paidBackMinor;
  final int borrowedIntoAccountMinor;
  final int spentMinor;
  final int chargesMinor;
  final int savedMinor;
  final int lentMinor;
  final int repaidMinor;
  final int notExplainedMinor; // negative when money went out unaccounted
  final int closingMinor;
  final double? shareLeftPercent; // null when inMinor == 0
  final Map<String, int> inBySourceMinor;
  final Map<String, int> categoriesMinor;

  const CashFlowReport({
    required this.from,
    required this.to,
    required this.openingMinor,
    required this.inMinor,
    required this.paidBackMinor,
    required this.borrowedIntoAccountMinor,
    required this.spentMinor,
    required this.chargesMinor,
    required this.savedMinor,
    required this.lentMinor,
    required this.repaidMinor,
    required this.notExplainedMinor,
    required this.closingMinor,
    required this.shareLeftPercent,
    required this.inBySourceMinor,
    required this.categoriesMinor,
  });

  /// Statement identity check: opening + in + paidBack + borrowed - spent - saved - lent - repaid + notExplained == closing.
  int get reconciledClosingMinor =>
      openingMinor +
      inMinor +
      paidBackMinor +
      borrowedIntoAccountMinor -
      spentMinor -
      savedMinor -
      lentMinor -
      repaidMinor +
      notExplainedMinor;

  bool get closes => reconciledClosingMinor == closingMinor;
}

class SpendingReport {
  final int spentMinor;
  final int lastMonthSameDaysSpentMinor;
  final Map<String, int> groupsMinor; // Fixed, Everyday, Other
  final Map<String, int> groupChangeMinor;
  final Map<String, int> categoriesMinor;
  final Map<String, int> lastMonthCategoriesMinor;
  final List<int> dailyCumulativeThisMonth;
  final List<int> dailyCumulativeLastMonth;

  /// Last month day by day to its last day, so the line it draws can run on
  /// past today's date. [dailyCumulativeLastMonth] stops at the same day.
  final List<int> dailyCumulativeLastMonthWhole;

  const SpendingReport({
    required this.spentMinor,
    required this.lastMonthSameDaysSpentMinor,
    required this.groupsMinor,
    required this.groupChangeMinor,
    required this.categoriesMinor,
    required this.lastMonthCategoriesMinor,
    required this.dailyCumulativeThisMonth,
    required this.dailyCumulativeLastMonth,
    this.dailyCumulativeLastMonthWhole = const [],
  });
}

class MonthTrendRow {
  final int year;
  final int month;
  final String shortLabel;
  final int inMinor;
  final int spentMinor;
  final double? leftPercent;
  final int closingMinor;
  final bool isComplete;

  const MonthTrendRow({
    required this.year,
    required this.month,
    required this.shortLabel,
    required this.inMinor,
    required this.spentMinor,
    required this.leftPercent,
    required this.closingMinor,
    required this.isComplete,
  });
}

class TrendReport {
  final List<MonthTrendRow> months;
  final int? averageLeftMinor;
  final double? averageLeftPercent;

  /// The complete months the average was worked out from, oldest first.
  /// Empty when there is no average.
  final List<MonthTrendRow> averagedMonths;

  const TrendReport({
    required this.months,
    required this.averageLeftMinor,
    required this.averageLeftPercent,
    this.averagedMonths = const [],
  });
}

class DaysCoveredResult {
  final List<String> months;
  final int spentMinor;
  final int days;
  final int perDayMinor;
  final int daysCovered;

  const DaysCoveredResult({
    required this.months,
    required this.spentMinor,
    required this.days,
    required this.perDayMinor,
    required this.daysCovered,
  });
}

/// Pure-Dart financial reports engine (Cash flow, Spending, Trend, Year, Balance on date, Days covered).
/// Imports neither Flutter nor sqflite.
class ReportsEngine {
  static const _monthNames = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  /// Computes the reconciled Cash Flow statement for [from]..[to] inclusive.
  static CashFlowReport cashFlow({
    required List<AccountInfo> accounts,
    required List<EntryRecord> entries,
    required List<BalanceMessageRecord> printedMessages,
    required Map<int, Set<int>> entryIdsByMessage,
    required List<ComputedCheck> checks,
    required DateTime from,
    required DateTime to,
    required String currency,
    String purseFilter = 'all',
  }) {
    final activePrimary = accounts.where((a) {
      if (!a.countsInTotal) return false;
      if (a.currency != currency) return false;
      if (purseFilter != 'all' && a.purse != purseFilter) return false;
      return true;
    }).toList();

    final stepsByAcc = <int, List<BalanceStep>>{
      for (final a in activePrimary)
        a.id: BalanceHistoryEngine.buildAccountSteps(
          account: a,
          allEntries: entries,
          allMessages: printedMessages,
          entryIdsByMessage: entryIdsByMessage,
        ),
    };

    final fromStartMs = DateTime(from.year, from.month, from.day).millisecondsSinceEpoch;
    final toEndMs = DateTime(to.year, to.month, to.day, 23, 59, 59, 999).millisecondsSinceEpoch;

    int opening = 0;
    int closing = 0;
    for (final a in activePrimary) {
      final steps = stepsByAcc[a.id] ?? const <BalanceStep>[];
      opening += BalanceHistoryEngine.balanceAt(steps, fromStartMs - 1);
      closing += BalanceHistoryEngine.balanceAt(steps, toEndMs);
    }

    final inRange = entries.where((e) {
      if (e.currency != currency) return false;
      if (purseFilter != 'all' && e.purse != purseFilter) return false;
      return e.occurredAtMs >= fromStartMs && e.occurredAtMs <= toEndMs;
    }).toList();

    final summary = summarizeEntries(inRange);

    // Net open gaps in period (negative when money went out unaccounted)
    int notExplained = 0;
    final primaryIds = activePrimary.map((a) => a.id).toSet();
    for (final c in checks) {
      if (c.state != 'open') continue;
      if (!primaryIds.contains(c.accountId)) continue;
      if (c.midAtMs >= fromStartMs && c.midAtMs <= toEndMs) {
        notExplained -= c.gapMinor;
      }
    }

    double? shareLeft;
    if (summary.inMinor > 0) {
      shareLeft =
          divideRounded((summary.inMinor - summary.spentMinor) * 1000, summary.inMinor) / 10.0;
    }

    return CashFlowReport(
      from: DateTime(from.year, from.month, from.day),
      to: DateTime(to.year, to.month, to.day),
      openingMinor: opening,
      inMinor: summary.inMinor,
      paidBackMinor: summary.paidBackMinor,
      borrowedIntoAccountMinor: summary.borrowedIntoAccountMinor,
      spentMinor: summary.spentMinor,
      chargesMinor: summary.chargesMinor,
      savedMinor: summary.savedMinor,
      lentMinor: summary.lentMinor,
      repaidMinor: summary.repaidMinor,
      notExplainedMinor: notExplained,
      closingMinor: closing,
      shareLeftPercent: shareLeft,
      inBySourceMinor: summary.inBySourceMinor,
      categoriesMinor: summary.categoriesMinor,
    );
  }

  /// Computes the same-days range in the previous calendar month (e.g. Oct 31 -> Sep 30).
  static ({DateTime from, DateTime to}) sameDaysLastMonthRange(DateTime monthEnd) {
    final prevYear = monthEnd.month == 1 ? monthEnd.year - 1 : monthEnd.year;
    final prevMonth = monthEnd.month == 1 ? 12 : monthEnd.month - 1;
    final lastDayPrev = DateTime(prevYear, prevMonth + 1, 0).day;
    final clampedDay = monthEnd.day > lastDayPrev ? lastDayPrev : monthEnd.day;
    return (
      from: DateTime(prevYear, prevMonth, 1),
      to: DateTime(prevYear, prevMonth, clampedDay),
    );
  }

  static SpendingReport spending({
    required CashFlowReport current,
    required CashFlowReport previousSameDays,
    required List<EntryRecord> entries,
    required String currency,
    String purseFilter = 'all',
  }) {
    Map<String, int> groupTotals(Map<String, int> cats) {
      final g = <String, int>{'Fixed': 0, 'Everyday': 0, 'Other': 0};
      for (final e in cats.entries) {
        final grp = categoryGroup(e.key);
        g[grp] = (g[grp] ?? 0) + e.value;
      }
      return g;
    }

    final curGroups = groupTotals(current.categoriesMinor);
    final prevGroups = groupTotals(previousSameDays.categoriesMinor);
    final groupChange = {
      for (final k in const ['Fixed', 'Everyday', 'Other'])
        k: (curGroups[k] ?? 0) - (prevGroups[k] ?? 0),
    };

    List<int> dailyCum(DateTime from, DateTime to) {
      final days = to.day;
      final buckets = List<int>.filled(days, 0);
      final startMs = DateTime(from.year, from.month, from.day).millisecondsSinceEpoch;
      final endMs = DateTime(to.year, to.month, to.day, 23, 59, 59, 999).millisecondsSinceEpoch;
      for (final e in entries) {
        if (e.currency != currency) continue;
        if (purseFilter != 'all' && e.purse != purseFilter) continue;
        if (e.occurredAtMs < startMs || e.occurredAtMs > endMs) continue;
        final d = DateTime.fromMillisecondsSinceEpoch(e.occurredAtMs).day;
        if (d < 1 || d > days) continue;
        int delta = e.feeMinor;
        if (e.kind == 'spend') delta += e.amountMinor;
        if (e.kind == 'refund') delta -= e.amountMinor;
        buckets[d - 1] += delta;
      }
      final cum = <int>[];
      int running = 0;
      for (final b in buckets) {
        running += b;
        cum.add(running);
      }
      return cum;
    }

    return SpendingReport(
      spentMinor: current.spentMinor,
      lastMonthSameDaysSpentMinor: previousSameDays.spentMinor,
      groupsMinor: curGroups,
      groupChangeMinor: groupChange,
      categoriesMinor: current.categoriesMinor,
      lastMonthCategoriesMinor: previousSameDays.categoriesMinor,
      dailyCumulativeThisMonth: dailyCum(current.from, current.to),
      dailyCumulativeLastMonth: dailyCum(previousSameDays.from, previousSameDays.to),
      dailyCumulativeLastMonthWhole: dailyCum(
        previousSameDays.from,
        DateTime(previousSameDays.from.year, previousSameDays.from.month + 1, 0),
      ),
    );
  }

  static TrendReport trend({
    required List<AccountInfo> accounts,
    required List<EntryRecord> entries,
    required List<BalanceMessageRecord> printedMessages,
    required Map<int, Set<int>> entryIdsByMessage,
    required List<ComputedCheck> checks,
    required DateTime now,
    required String currency,
    int monthCount = 6,
    String purseFilter = 'all',
  }) {
    final rows = <MonthTrendRow>[];
    for (int offset = monthCount - 1; offset >= 0; offset--) {
      final first = DateTime(now.year, now.month - offset, 1);
      final isCurrentMonth = first.year == now.year && first.month == now.month;
      final lastDay = DateTime(first.year, first.month + 1, 0);
      final end = isCurrentMonth ? DateTime(now.year, now.month, now.day) : lastDay;
      final isComplete = !isCurrentMonth || now.day == lastDay.day;

      final cf = cashFlow(
        accounts: accounts,
        entries: entries,
        printedMessages: printedMessages,
        entryIdsByMessage: entryIdsByMessage,
        checks: checks,
        from: first,
        to: end,
        currency: currency,
        purseFilter: purseFilter,
      );

      rows.add(MonthTrendRow(
        year: first.year,
        month: first.month,
        shortLabel: _monthNames[first.month - 1],
        inMinor: cf.inMinor,
        spentMinor: cf.spentMinor,
        leftPercent: cf.shareLeftPercent,
        closingMinor: cf.closingMinor,
        isComplete: isComplete,
      ));
    }

    final complete = rows.where((r) => r.isComplete && (r.inMinor > 0 || r.spentMinor > 0)).toList();
    int? avgLeft;
    double? avgPct;
    if (complete.length >= 2) {
      int sumLeft = 0;
      int sumIn = 0;
      for (final r in complete) {
        sumLeft += (r.inMinor - r.spentMinor);
        sumIn += r.inMinor;
      }
      avgLeft = divideRounded(sumLeft, complete.length);
      if (sumIn > 0) {
        avgPct = divideRounded(sumLeft * 1000, sumIn) / 10.0;
      }
    }

    return TrendReport(
      months: rows,
      averageLeftMinor: avgLeft,
      averageLeftPercent: avgPct,
      averagedMonths: avgLeft == null ? const [] : complete,
    );
  }

  /// Fiscal year bounds for [yearStartsMonth] (1..12) containing [asOf].
  static ({DateTime from, DateTime to, String label}) fiscalYearRange({
    required int yearStartsMonth,
    required DateTime asOf,
    int offsetYears = 0,
  }) {
    int startYear = asOf.month >= yearStartsMonth ? asOf.year : asOf.year - 1;
    startYear += offsetYears;
    final from = DateTime(startYear, yearStartsMonth, 1);
    final endYear = yearStartsMonth == 1 ? startYear : startYear + 1;
    final endMonth = yearStartsMonth == 1 ? 12 : yearStartsMonth - 1;
    final to = DateTime(endYear, endMonth + 1, 0);
    final label = yearStartsMonth == 1
        ? '$startYear'
        : '${_monthNames[from.month - 1]} ${from.year} to ${_monthNames[to.month - 1]} ${to.year}';
    return (from: from, to: to, label: label);
  }

  /// Balance of every active bank/wallet/cash account at the end of [date].
  static ({Map<String, int> byAccount, int totalMinor}) balanceOnDate({
    required List<AccountInfo> accounts,
    required List<EntryRecord> entries,
    required List<BalanceMessageRecord> printedMessages,
    required Map<int, Set<int>> entryIdsByMessage,
    required DateTime date,
    required String currency,
  }) {
    final endMs =
        DateTime(date.year, date.month, date.day, 23, 59, 59, 999).millisecondsSinceEpoch;
    final map = <String, int>{};
    int total = 0;
    for (final a in accounts) {
      if (!a.countsInTotal || a.currency != currency) continue;
      final steps = BalanceHistoryEngine.buildAccountSteps(
        account: a,
        allEntries: entries,
        allMessages: printedMessages,
        entryIdsByMessage: entryIdsByMessage,
      );
      final bal = BalanceHistoryEngine.balanceAt(steps, endMs);
      map[a.name] = bal;
      total += bal;
    }
    return (byAccount: map, totalMinor: total);
  }

  /// Days covered = totalBalance / (spent in last 3 complete months / days in those months),
  /// rounded down. Returns null with fewer than 3 complete months of entries.
  static DaysCoveredResult? daysCovered({
    required List<EntryRecord> entries,
    required DateTime now,
    required String currency,
    required int totalBalanceMinor,
    String purseFilter = 'all',
  }) {
    final currencyEntries = entries
        .where((e) =>
            e.currency == currency &&
            (purseFilter == 'all' || e.purse == purseFilter))
        .toList();
    if (currencyEntries.isEmpty) return null;

    int earliestMs = currencyEntries.first.occurredAtMs;
    for (final e in currencyEntries) {
      if (e.occurredAtMs < earliestMs) earliestMs = e.occurredAtMs;
    }
    final earliestDt = DateTime.fromMillisecondsSinceEpoch(earliestMs);

    // Last 3 complete calendar months before `now`'s month
    final months = <DateTime>[
      DateTime(now.year, now.month - 3, 1),
      DateTime(now.year, now.month - 2, 1),
      DateTime(now.year, now.month - 1, 1),
    ];

    // Must have entries covering at least the start of the earliest of the 3 complete months
    if (earliestDt.isAfter(DateTime(months.first.year, months.first.month, 28))) {
      return null;
    }

    int totalDays = 0;
    int totalSpent = 0;
    final labels = <String>[];

    for (final m in months) {
      final lastDay = DateTime(m.year, m.month + 1, 0);
      totalDays += lastDay.day;
      labels.add(_monthNames[m.month - 1]);
      final startMs = DateTime(m.year, m.month, 1).millisecondsSinceEpoch;
      final endMs =
          DateTime(lastDay.year, lastDay.month, lastDay.day, 23, 59, 59, 999)
              .millisecondsSinceEpoch;
      final mEntries = currencyEntries
          .where((e) => e.occurredAtMs >= startMs && e.occurredAtMs <= endMs)
          .toList();
      if (mEntries.isEmpty) return null;
      totalSpent += summarizeEntries(mEntries).spentMinor;
    }

    if (totalSpent <= 0 || totalDays <= 0) return null;
    final perDayMinor = divideRounded(totalSpent, totalDays);
    if (perDayMinor <= 0) return null;
    final covered = (totalBalanceMinor * totalDays) ~/ totalSpent;

    return DaysCoveredResult(
      months: labels,
      spentMinor: totalSpent,
      days: totalDays,
      perDayMinor: perDayMinor,
      daysCovered: covered,
    );
  }
}
