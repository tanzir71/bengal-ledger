import 'totals.dart';

class ComingUpItem {
  final int? planId; // non-null for stored hand/parcel plans
  final DateTime date;
  final String party;
  final String kind; // spend | saving
  final String? category;
  final int amountMinor;
  final bool amountVaries;
  final String source; // 'found' | 'hand'
  final int leftAfterMinor;

  /// How the payment is known, for the screen to put into words:
  /// `monthly`, `every_days`, `hand` (the user added it), `notice`, or
  /// `changed` (found by the app, then given a date or amount by the user).
  final String basis;

  /// The day of the month it falls on, for `monthly`.
  final int? basisDay;

  /// For `monthly`, the months in a row it has been seen. For `every_days`,
  /// the days between two payments.
  final int? basisCount;

  const ComingUpItem({
    this.planId,
    required this.date,
    required this.party,
    required this.kind,
    this.category,
    required this.amountMinor,
    required this.amountVaries,
    required this.source,
    required this.leftAfterMinor,
    this.basis = 'hand',
    this.basisDay,
    this.basisCount,
  });

  String get isoDate =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}

class StoredPlanInput {
  final int id;
  final String party;
  final String? category;
  final String kind;
  final int amountMinor;
  final bool amountVaries;
  final String rhythm;
  final int nextAtMs;
  final String state;
  final String source;

  const StoredPlanInput({
    required this.id,
    required this.party,
    this.category,
    required this.kind,
    required this.amountMinor,
    this.amountVaries = false,
    required this.rhythm,
    required this.nextAtMs,
    required this.state,
    required this.source,
  });
}

/// Pure-Dart repeating bill/rent/recharge/saving detector and Coming up engine.
/// Imports neither Flutter nor sqflite.
class RecurringEngine {
  static const Set<String> _recurringCategories = {
    'Rent',
    'Bills',
    'Phone',
    'School',
  };

  /// The rhythm of a stored plan that holds the user's own date or amount
  /// for a payment the app found.
  static const String changedRhythm = 'changed';

  /// The name top-ups are gathered under, whatever number they went to.
  static const String rechargeGroup = 'Recharge';

  /// The name a payment found in the entries is gathered under: the party,
  /// or "Recharge" for a top-up. Null for a payment that does not repeat.
  static String? groupOf(EntryRecord e) {
    final isSaving = e.kind == 'saving';
    final isFixedSpend =
        e.kind == 'spend' && _recurringCategories.contains(e.category);
    if (!isSaving && !isFixedSpend) return null;
    if (e.category == 'Phone') return rechargeGroup;
    return (e.party?.trim().isNotEmpty ?? false)
        ? e.party!.trim()
        : (e.category ?? 'Bill');
  }

  static List<ComingUpItem> buildComingUp({
    required List<EntryRecord> entries,
    required List<StoredPlanInput> storedPlans,
    required String currency,
    required DateTime now,
    required int totalBalanceMinor,
    int horizonDays = 30,
  }) {
    final today = DateTime(now.year, now.month, now.day);
    final limit = today.add(Duration(days: horizonDays));

    final rawItems = <({
      int? planId,
      DateTime date,
      String party,
      String kind,
      String? category,
      int amountMinor,
      bool amountVaries,
      String source,
      String basis,
      int? basisDay,
      int? basisCount,
    })>[];

    // 1. Detect repeating plans from past spend (fixed/bills/phone) and saving entries
    final byGroup = <String, List<EntryRecord>>{};
    for (final e in entries) {
      if (e.currency != currency) continue;
      final groupName = groupOf(e);
      if (groupName == null) continue;
      byGroup.putIfAbsent(groupName, () => <EntryRecord>[]).add(e);
    }

    // A payment the user gave a date or amount stands in for the one found,
    // until an entry of it arrives.
    final changedByParty = <String, StoredPlanInput>{};
    for (final p in storedPlans) {
      if (p.state == 'active' &&
          p.source == 'found' &&
          p.rhythm == changedRhythm) {
        changedByParty[p.party.toLowerCase()] = p;
      }
    }
    final spentPlanIds = <int>{};

    final pausedParties = storedPlans
        .where((p) => p.state == 'paused' || p.state == 'done')
        .map((p) => p.party.toLowerCase())
        .toSet();

    for (final entry in byGroup.entries) {
      final party = entry.key;
      if (pausedParties.contains(party.toLowerCase())) continue;

      final list = entry.value
        ..sort((a, b) => a.occurredAtMs.compareTo(b.occurredAtMs));

      final dates = list
          .map((e) => DateTime.fromMillisecondsSinceEpoch(e.occurredAtMs))
          .map((d) => DateTime(d.year, d.month, d.day))
          .toList();

      final changed = changedByParty[party.toLowerCase()];
      if (changed != null) {
        final at = DateTime.fromMillisecondsSinceEpoch(changed.nextAtMs);
        final from = DateTime(at.year, at.month, at.day)
            .subtract(const Duration(days: 10));
        if (dates.last.isBefore(from)) continue;
        // It has been paid: the next one is found from the entries again.
        spentPlanIds.add(changed.id);
      }
      if (list.length < 3) continue;

      final detected = _detectNextDate(dates, today);
      if (detected == null) continue;

      final nextDate = detected.nextDate;
      // A top-up is bought when the last one runs out, not on a day of the
      // month: it is known by the days between two of them.
      final everyDays = detected.everyDays ??
          (party == rechargeGroup ? _medianGap(dates) : null);
      // Drop if 10+ days late with no entry
      if (today.difference(nextDate).inDays >= 10) continue;
      // Must fall within next horizonDays (from today through limit inclusive)
      if (nextDate.isBefore(today) || nextDate.isAfter(limit)) continue;

      // Amount: fixed if last 3 are equal, else median of last 6 rounded to nearest 100 (10000 minor)
      final last3 = list.sublist(list.length - 3).map((e) => e.amountMinor).toList();
      final isFixed = last3[0] == last3[1] && last3[1] == last3[2];
      final int amountMinor;
      if (isFixed) {
        amountMinor = last3.last;
      } else {
        final take6 = list.length > 6 ? list.sublist(list.length - 6) : list;
        final sortedAmts = take6.map((e) => e.amountMinor).toList()..sort();
        final mid = sortedAmts.length ~/ 2;
        final median = sortedAmts.length.isOdd
            ? sortedAmts[mid]
            : (sortedAmts[mid - 1] + sortedAmts[mid]) ~/ 2;
        // Round to nearest 100 major units = 10,000 minor units
        amountMinor = ((median + 5000) ~/ 10000) * 10000;
      }

      rawItems.add((
        planId: null,
        date: nextDate,
        party: party,
        kind: list.last.kind,
        category: list.last.category,
        amountMinor: amountMinor,
        amountVaries: !isFixed,
        source: 'found',
        basis: everyDays == null ? 'monthly' : 'every_days',
        basisDay: everyDays == null ? nextDate.day : null,
        basisCount: everyDays ?? _monthsInARow(dates),
      ));
    }

    // 2. Include active hand / notice plans due within horizon
    for (final p in storedPlans) {
      if (p.state != 'active') continue;
      if (spentPlanIds.contains(p.id)) continue;
      final dt = DateTime.fromMillisecondsSinceEpoch(p.nextAtMs);
      final day = DateTime(dt.year, dt.month, dt.day);
      if (day.isAfter(limit)) continue;
      if (today.difference(day).inDays >= 10) continue;
      rawItems.add((
        planId: p.id,
        date: day,
        party: p.party,
        kind: p.kind,
        category: p.category,
        amountMinor: p.amountMinor,
        amountVaries: p.amountVaries,
        source: p.source,
        basis: p.source == 'hand'
            ? 'hand'
            : (p.rhythm == changedRhythm ? 'changed' : 'notice'),
        basisDay: null,
        basisCount: null,
      ));
    }

    rawItems.sort((a, b) {
      final c = a.date.compareTo(b.date);
      return c != 0 ? c : a.party.compareTo(b.party);
    });

    // Running balance after each item
    int running = totalBalanceMinor;
    final out = <ComingUpItem>[];
    for (final item in rawItems) {
      running -= item.amountMinor;
      out.add(ComingUpItem(
        planId: item.planId,
        date: item.date,
        party: item.party,
        kind: item.kind,
        category: item.category,
        amountMinor: item.amountMinor,
        amountVaries: item.amountVaries,
        source: item.source,
        leftAfterMinor: running,
        basis: item.basis,
        basisDay: item.basisDay,
        basisCount: item.basisCount,
      ));
    }
    return out;
  }

  /// How many months in a row, ending with the last one, hold a payment.
  static int _monthsInARow(List<DateTime> dates) {
    int count = 1;
    for (int i = dates.length - 1; i > 0; i--) {
      final gap = (dates[i].year - dates[i - 1].year) * 12 +
          (dates[i].month - dates[i - 1].month);
      if (gap == 1) {
        count++;
      } else if (gap != 0) {
        break;
      }
    }
    return count;
  }

  /// The middle one of the gaps, in days, between payments on different
  /// days. Null with fewer than two gaps.
  static int? _medianGap(List<DateTime> dates) {
    final gaps = <int>[];
    for (int i = 1; i < dates.length; i++) {
      final diff = DateTime.utc(dates[i].year, dates[i].month, dates[i].day)
          .difference(DateTime.utc(
              dates[i - 1].year, dates[i - 1].month, dates[i - 1].day))
          .inDays;
      if (diff > 0) gaps.add(diff);
    }
    if (gaps.length < 2) return null;
    gaps.sort();
    return gaps[gaps.length ~/ 2];
  }

  static ({DateTime nextDate, int? everyDays})? _detectNextDate(
    List<DateTime> dates,
    DateTime today,
  ) {
    // Check monthly over the last 3 entries: distinct months, day-of-month varies by <= 3
    final last3 = dates.sublist(dates.length - 3);
    final monthSpan1 =
        (last3[1].year - last3[0].year) * 12 + (last3[1].month - last3[0].month);
    final monthSpan2 =
        (last3[2].year - last3[1].year) * 12 + (last3[2].month - last3[1].month);
    if (monthSpan1 == 1 && monthSpan2 == 1) {
      final days = last3.map((d) => d.day).toList();
      final minD = days.reduce((a, b) => a < b ? a : b);
      final maxD = days.reduce((a, b) => a > b ? a : b);
      if (maxD - minD <= 3) {
        final sortedDays = [...days]..sort();
        final anchorDay = sortedDays[1]; // median day (e.g. 3, 4, 3 -> 3)
        final last = last3.last;
        var nextMonth = last.month + 1;
        var nextYear = last.year;
        if (nextMonth > 12) {
          nextMonth = 1;
          nextYear += 1;
        }
        final daysInNextMonth = DateTime(nextYear, nextMonth + 1, 0).day;
        final clampedDay = anchorDay.clamp(1, daysInNextMonth);
        return (
          nextDate: DateTime(nextYear, nextMonth, clampedDay),
          everyDays: null,
        );
      }
    }

    // Fallback: every n days (median gap, most gaps within 20% of it)
    final gaps = <int>[];
    for (int i = 1; i < dates.length; i++) {
      final diff = dates[i].difference(dates[i - 1]).inDays;
      if (diff > 0) gaps.add(diff);
    }
    if (gaps.length < 2) return null;
    final sortedGaps = [...gaps]..sort();
    final medianGap = sortedGaps[sortedGaps.length ~/ 2];
    if (medianGap <= 0) return null;
    final within20 = gaps.where((g) => (g - medianGap).abs() <= medianGap * 0.2).length;
    if (within20 * 2 >= gaps.length) {
      return (
        nextDate: dates.last.add(Duration(days: medianGap)),
        everyDays: medianGap,
      );
    }

    return null;
  }
}
