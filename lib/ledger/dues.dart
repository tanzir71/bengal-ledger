import 'totals.dart';

class OpenDue {
  final String party;
  final int? personId;
  final String? number;
  final int amountMinor; // positive
  final bool isOwedToYou; // true = lent open, false = you owe (borrowed / credit)
  final bool isProvider;
  final int sinceAtMs;

  /// Days of the calendar since it opened: lent on the 8th and read on the
  /// 22nd is 14 days, at any hour of either day.
  final int ageDays;

  const OpenDue({
    required this.party,
    this.personId,
    this.number,
    required this.amountMinor,
    required this.isOwedToYou,
    this.isProvider = false,
    required this.sinceAtMs,
    required this.ageDays,
  });
}

class PersonActivity {
  final int? personId;
  final String name;
  final String? number;
  final int youPaidMinor;
  final int youGotMinor;
  final int openOwedToYouMinor;
  final int openYouOweMinor;

  /// How many payments of each kind fall in the time the totals cover.
  final int spendCount;
  final int incomeCount;
  final int lentCount;
  final int paidBackCount;
  final int borrowedCount;
  final int repaidCount;

  /// The last time they paid the user back, and the user paid them back.
  final int? lastPaidBackAtMs;
  final int? lastRepaidAtMs;

  /// The category most of the spending went under, as the ledger keeps it.
  final String? topCategory;

  /// Every entry between the user and this party, oldest first, from the
  /// whole ledger. For a shop these are only what was owed and repaid.
  final List<int> entryIds;

  const PersonActivity({
    this.personId,
    required this.name,
    this.number,
    required this.youPaidMinor,
    required this.youGotMinor,
    required this.openOwedToYouMinor,
    required this.openYouOweMinor,
    this.spendCount = 0,
    this.incomeCount = 0,
    this.lentCount = 0,
    this.paidBackCount = 0,
    this.borrowedCount = 0,
    this.repaidCount = 0,
    this.lastPaidBackAtMs,
    this.lastRepaidAtMs,
    this.topCategory,
    this.entryIds = const [],
  });

  int get totalVolumeMinor => youPaidMinor + youGotMinor;

  int get paymentCount =>
      spendCount +
      incomeCount +
      lentCount +
      paidBackCount +
      borrowedCount +
      repaidCount;

  /// False for a number the user has not given a name yet.
  bool get named => personId != null || !DuesEngine.isPhoneLike(name);
}

class DuesSummary {
  final int owedToYouMinor;
  final int youOweMinor;
  final int netMinor; // owedToYou - youOwe
  final List<OpenDue> openDues;

  /// Named people and phone numbers, largest first. Shops are not people.
  final List<PersonActivity> everyone;

  /// Everyone, and each shop that has something owed or repaid.
  final List<PersonActivity> parties;

  /// The start of the time "You paid" and "You got" cover: the day the
  /// ledger began or 1 January of this year, whichever is later.
  final int sinceMs;

  const DuesSummary({
    required this.owedToYouMinor,
    required this.youOweMinor,
    required this.netMinor,
    required this.openDues,
    required this.everyone,
    this.parties = const [],
    this.sinceMs = 0,
  });

  /// The party a row or a screen stands for: by the person kept, else by
  /// the name or number.
  PersonActivity? find({int? personId, required String name}) {
    if (personId != null) {
      for (final p in parties) {
        if (p.personId == personId) return p;
      }
    }
    final wanted = name.trim().toLowerCase();
    if (wanted.isEmpty) return null;
    for (final p in parties) {
      if (p.name.toLowerCase() == wanted || p.number?.toLowerCase() == wanted) {
        return p;
      }
    }
    return null;
  }
}

class PersonRecord {
  final int id;
  final String name;
  final String? number;

  /// The category kept for this person. A person with no number takes the
  /// payments that name nobody and fall under this category: "Rent" is paid
  /// to the landlord.
  final String? category;

  const PersonRecord({
    required this.id,
    required this.name,
    this.number,
    this.category,
  });
}

/// Pure-Dart dues and people engine.
/// Imports neither Flutter nor sqflite.
class DuesEngine {
  static final _phoneLike = RegExp(r'^[\+]?[0-9*]{7,}$');

  /// A top-up goes to a phone, not to a person.
  static const String _topUpCategory = 'Phone';

  static const Set<String> _dueKinds = {
    'lent',
    'paid_back',
    'borrowed',
    'repaid',
  };

  static bool isPhoneLike(String s) => _phoneLike.hasMatch(s.trim());

  /// Whole days of the calendar from one moment to another, never under 0.
  static int calendarDays(int fromMs, int toMs) {
    final a = DateTime.fromMillisecondsSinceEpoch(fromMs);
    final b = DateTime.fromMillisecondsSinceEpoch(toMs);
    final days = DateTime.utc(b.year, b.month, b.day)
        .difference(DateTime.utc(a.year, a.month, a.day))
        .inDays;
    return days < 0 ? 0 : days;
  }

  static DuesSummary compute({
    required List<EntryRecord> entries,
    required List<PersonRecord> people,
    required String currency,
    required DateTime now,
    Map<String, int> creditProviderOwedMinor = const {},
  }) {
    final nowMs = now.millisecondsSinceEpoch;
    final jan1Ms = DateTime(now.year, 1, 1).millisecondsSinceEpoch;
    final personById = {for (final p in people) p.id: p};
    final personByName = {for (final p in people) p.name.toLowerCase(): p};
    final personByNum = {
      for (final p in people)
        if (p.number != null) p.number!: p,
    };
    // A category leads to a person only when one person alone, kept with no
    // number, has it.
    final personByCategory = <String, PersonRecord?>{};
    for (final p in people) {
      final cat = p.category?.trim().toLowerCase() ?? '';
      if (cat.isEmpty || (p.number ?? '').trim().isNotEmpty) continue;
      personByCategory[cat] = personByCategory.containsKey(cat) ? null : p;
    }

    final lentByKey = <String, int>{};
    final paidBackByKey = <String, int>{};
    final borrowedByKey = <String, int>{};
    final repaidByKey = <String, int>{};
    final lastLentAt = <String, int>{};
    final lastBorrowedAt = <String, int>{};
    final displayByKey = <String, String>{};
    final personRefByKey = <String, PersonRecord>{};

    final paidSince = <String, int>{};
    final gotSince = <String, int>{};
    final countsByKey = <String, Map<String, int>>{};
    final lastPaidBackAt = <String, int>{};
    final lastRepaidAt = <String, int>{};
    final spendByCategory = <String, Map<String, int>>{};
    final entryIdsByKey = <String, List<int>>{};

    final sorted = entries
        .where((e) => e.currency == currency)
        .toList()
      ..sort((a, b) => a.occurredAtMs.compareTo(b.occurredAtMs));

    final firstMs = sorted.isEmpty ? jan1Ms : sorted.first.occurredAtMs;
    final sinceMs = firstMs > jan1Ms ? firstMs : jan1Ms;

    for (final e in sorted) {
      PersonRecord? person;
      if (e.personId != null) person = personById[e.personId!];
      final rawParty = (e.party ?? '').trim();
      if (person == null && rawParty.isNotEmpty) {
        person = personByNum[rawParty] ?? personByName[rawParty.toLowerCase()];
      }
      // A payment that names nobody, only what it is for.
      final category = (e.category ?? '').trim();
      if (person == null &&
          category.isNotEmpty &&
          (rawParty.isEmpty ||
              rawParty.toLowerCase() == category.toLowerCase())) {
        person = personByCategory[category.toLowerCase()];
      }

      final key = person != null
          ? 'p:${person.id}'
          : (rawParty.isNotEmpty ? 'n:${rawParty.toLowerCase()}' : '');
      if (key.isEmpty) continue;

      final label = person?.name ?? rawParty;
      displayByKey[key] = label;
      if (person != null) personRefByKey[key] = person;

      switch (e.kind) {
        case 'lent':
          lentByKey[key] = (lentByKey[key] ?? 0) + e.amountMinor;
          lastLentAt[key] = e.occurredAtMs;
          break;
        case 'paid_back':
          paidBackByKey[key] = (paidBackByKey[key] ?? 0) + e.amountMinor;
          break;
        case 'borrowed':
          borrowedByKey[key] = (borrowedByKey[key] ?? 0) + e.amountMinor;
          lastBorrowedAt[key] = e.occurredAtMs;
          break;
        case 'repaid':
          repaidByKey[key] = (repaidByKey[key] ?? 0) + e.amountMinor;
          break;
      }

      // Only named people and phone numbers are people. A shop is not, and
      // neither is the number a top-up went to.
      final isTopUp = person == null &&
          e.kind == 'spend' &&
          category == _topUpCategory &&
          isPhoneLike(rawParty);
      final isPersonEntry = (person != null || isPhoneLike(rawParty)) && !isTopUp;
      final isDue = _dueKinds.contains(e.kind);
      final counted =
          isDue || ((e.kind == 'spend' || e.kind == 'income') && isPersonEntry);
      if (counted) {
        entryIdsByKey.putIfAbsent(key, () => <int>[]).add(e.id);
      }

      if (isPersonEntry && e.occurredAtMs >= sinceMs) {
        final paid =
            e.kind == 'spend' || e.kind == 'lent' || e.kind == 'repaid';
        final got = e.kind == 'income' ||
            e.kind == 'paid_back' ||
            e.kind == 'borrowed';
        if (paid) {
          paidSince[key] = (paidSince[key] ?? 0) + e.amountMinor;
        } else if (got) {
          gotSince[key] = (gotSince[key] ?? 0) + e.amountMinor;
        }
        if (paid || got) {
          final counts = countsByKey.putIfAbsent(key, () => <String, int>{});
          counts[e.kind] = (counts[e.kind] ?? 0) + 1;
        }
        if (e.kind == 'paid_back') lastPaidBackAt[key] = e.occurredAtMs;
        if (e.kind == 'repaid') lastRepaidAt[key] = e.occurredAtMs;
        if (e.kind == 'spend' && category.isNotEmpty) {
          final byCat =
              spendByCategory.putIfAbsent(key, () => <String, int>{});
          byCat[category] = (byCat[category] ?? 0) + e.amountMinor;
        }
      }
    }

    int owedToYou = 0;
    int youOwe = 0;
    final openDues = <OpenDue>[];

    final allKeys = <String>{
      ...lentByKey.keys,
      ...borrowedByKey.keys,
      ...paidSince.keys,
      ...gotSince.keys,
    };

    for (final key in allKeys) {
      final openLent = (lentByKey[key] ?? 0) - (paidBackByKey[key] ?? 0);
      if (openLent > 0) {
        owedToYou += openLent;
        final since = lastLentAt[key] ?? nowMs;
        openDues.add(OpenDue(
          party: displayByKey[key]!,
          personId: personRefByKey[key]?.id,
          number: personRefByKey[key]?.number,
          amountMinor: openLent,
          isOwedToYou: true,
          sinceAtMs: since,
          ageDays: calendarDays(since, nowMs),
        ));
      }

      final openBorrowed = (borrowedByKey[key] ?? 0) - (repaidByKey[key] ?? 0);
      if (openBorrowed > 0) {
        youOwe += openBorrowed;
        final since = lastBorrowedAt[key] ?? nowMs;
        openDues.add(OpenDue(
          party: displayByKey[key]!,
          personId: personRefByKey[key]?.id,
          number: personRefByKey[key]?.number,
          amountMinor: openBorrowed,
          isOwedToYou: false,
          sinceAtMs: since,
          ageDays: calendarDays(since, nowMs),
        ));
      }
    }

    // Add credit providers (Part two: Fuliza, overdraft, wallet loan) to You owe
    for (final e in creditProviderOwedMinor.entries) {
      if (e.value <= 0) continue;
      youOwe += e.value;
      openDues.add(OpenDue(
        party: e.key,
        amountMinor: e.value,
        isOwedToYou: false,
        isProvider: true,
        sinceAtMs: nowMs,
        ageDays: 0,
      ));
    }

    openDues.sort((a, b) => b.amountMinor.compareTo(a.amountMinor));

    final everyone = <PersonActivity>[];
    final parties = <PersonActivity>[];
    for (final key in allKeys) {
      final p = personRefByKey[key];
      final name = displayByKey[key]!;
      final isPerson = p != null || isPhoneLike(name);
      final paid = paidSince[key] ?? 0;
      final got = gotSince[key] ?? 0;
      final openL = ((lentByKey[key] ?? 0) - (paidBackByKey[key] ?? 0)).clamp(0, 1 << 62);
      final openB = ((borrowedByKey[key] ?? 0) - (repaidByKey[key] ?? 0)).clamp(0, 1 << 62);
      if (paid == 0 && got == 0 && openL == 0 && openB == 0) continue;

      String? topCategory;
      int topMinor = 0;
      (spendByCategory[key] ?? const <String, int>{}).forEach((cat, minor) {
        if (minor > topMinor) {
          topMinor = minor;
          topCategory = cat;
        }
      });
      final counts = countsByKey[key] ?? const <String, int>{};
      final activity = PersonActivity(
        personId: p?.id,
        name: name,
        number: p?.number ?? (isPhoneLike(name) ? name : null),
        youPaidMinor: paid,
        youGotMinor: got,
        openOwedToYouMinor: openL,
        openYouOweMinor: openB,
        spendCount: counts['spend'] ?? 0,
        incomeCount: counts['income'] ?? 0,
        lentCount: counts['lent'] ?? 0,
        paidBackCount: counts['paid_back'] ?? 0,
        borrowedCount: counts['borrowed'] ?? 0,
        repaidCount: counts['repaid'] ?? 0,
        lastPaidBackAtMs: lastPaidBackAt[key],
        lastRepaidAtMs: lastRepaidAt[key],
        topCategory: topCategory,
        entryIds: List<int>.unmodifiable(entryIdsByKey[key] ?? const <int>[]),
      );
      parties.add(activity);
      if (isPerson) everyone.add(activity);
    }
    everyone.sort((a, b) => b.totalVolumeMinor.compareTo(a.totalVolumeMinor));

    return DuesSummary(
      owedToYouMinor: owedToYou,
      youOweMinor: youOwe,
      netMinor: owedToYou - youOwe,
      openDues: openDues,
      everyone: everyone,
      parties: parties,
      sinceMs: sinceMs,
    );
  }
}
