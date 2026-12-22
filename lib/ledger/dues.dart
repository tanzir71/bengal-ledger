import 'totals.dart';

class OpenDue {
  final String party;
  final int? personId;
  final String? number;
  final int amountMinor; // positive
  final bool isOwedToYou; // true = lent open, false = you owe (borrowed / credit)
  final bool isProvider;
  final int sinceAtMs;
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

  const PersonActivity({
    this.personId,
    required this.name,
    this.number,
    required this.youPaidMinor,
    required this.youGotMinor,
    required this.openOwedToYouMinor,
    required this.openYouOweMinor,
  });

  int get totalVolumeMinor => youPaidMinor + youGotMinor;
}

class DuesSummary {
  final int owedToYouMinor;
  final int youOweMinor;
  final int netMinor; // owedToYou - youOwe
  final List<OpenDue> openDues;
  final List<PersonActivity> everyone;

  const DuesSummary({
    required this.owedToYouMinor,
    required this.youOweMinor,
    required this.netMinor,
    required this.openDues,
    required this.everyone,
  });
}

class PersonRecord {
  final int id;
  final String name;
  final String? number;
  const PersonRecord({required this.id, required this.name, this.number});
}

/// Pure-Dart dues and people engine.
/// Imports neither Flutter nor sqflite.
class DuesEngine {
  static final _phoneLike = RegExp(r'^[\+]?[0-9*]{7,}$');

  static bool isPhoneLike(String s) => _phoneLike.hasMatch(s.trim());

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

    final lentByKey = <String, int>{};
    final paidBackByKey = <String, int>{};
    final borrowedByKey = <String, int>{};
    final repaidByKey = <String, int>{};
    final lastLentAt = <String, int>{};
    final lastBorrowedAt = <String, int>{};
    final displayByKey = <String, String>{};
    final personRefByKey = <String, PersonRecord>{};

    final paidSinceJan = <String, int>{};
    final gotSinceJan = <String, int>{};

    final sorted = entries
        .where((e) => e.currency == currency)
        .toList()
      ..sort((a, b) => a.occurredAtMs.compareTo(b.occurredAtMs));

    for (final e in sorted) {
      PersonRecord? person;
      if (e.personId != null) person = personById[e.personId!];
      final rawParty = (e.party ?? '').trim();
      if (person == null && rawParty.isNotEmpty) {
        person = personByNum[rawParty] ?? personByName[rawParty.toLowerCase()];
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

      // People activity since Jan 1 (only named people or phone numbers, not shops)
      final isPersonEntry = person != null || isPhoneLike(rawParty);
      if (isPersonEntry && e.occurredAtMs >= jan1Ms) {
        if (e.kind == 'spend' || e.kind == 'lent' || e.kind == 'repaid') {
          paidSinceJan[key] = (paidSinceJan[key] ?? 0) + e.amountMinor;
        } else if (e.kind == 'income' || e.kind == 'paid_back' || e.kind == 'borrowed') {
          gotSinceJan[key] = (gotSinceJan[key] ?? 0) + e.amountMinor;
        }
      }
    }

    int owedToYou = 0;
    int youOwe = 0;
    final openDues = <OpenDue>[];

    final allKeys = <String>{
      ...lentByKey.keys,
      ...borrowedByKey.keys,
      ...paidSinceJan.keys,
      ...gotSinceJan.keys,
    };

    for (final key in allKeys) {
      final openLent = (lentByKey[key] ?? 0) - (paidBackByKey[key] ?? 0);
      if (openLent > 0) {
        owedToYou += openLent;
        final since = lastLentAt[key] ?? nowMs;
        final age = ((nowMs - since) / (24 * 60 * 60 * 1000)).floor().clamp(0, 99999);
        openDues.add(OpenDue(
          party: displayByKey[key]!,
          personId: personRefByKey[key]?.id,
          number: personRefByKey[key]?.number,
          amountMinor: openLent,
          isOwedToYou: true,
          sinceAtMs: since,
          ageDays: age,
        ));
      }

      final openBorrowed = (borrowedByKey[key] ?? 0) - (repaidByKey[key] ?? 0);
      if (openBorrowed > 0) {
        youOwe += openBorrowed;
        final since = lastBorrowedAt[key] ?? nowMs;
        final age = ((nowMs - since) / (24 * 60 * 60 * 1000)).floor().clamp(0, 99999);
        openDues.add(OpenDue(
          party: displayByKey[key]!,
          personId: personRefByKey[key]?.id,
          number: personRefByKey[key]?.number,
          amountMinor: openBorrowed,
          isOwedToYou: false,
          sinceAtMs: since,
          ageDays: age,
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
    for (final key in allKeys) {
      final p = personRefByKey[key];
      final name = displayByKey[key]!;
      if (p == null && !isPhoneLike(name)) continue;
      final paid = paidSinceJan[key] ?? 0;
      final got = gotSinceJan[key] ?? 0;
      final openL = ((lentByKey[key] ?? 0) - (paidBackByKey[key] ?? 0)).clamp(0, 1 << 62);
      final openB = ((borrowedByKey[key] ?? 0) - (repaidByKey[key] ?? 0)).clamp(0, 1 << 62);
      if (paid == 0 && got == 0 && openL == 0 && openB == 0) continue;
      everyone.add(PersonActivity(
        personId: p?.id,
        name: name,
        number: p?.number ?? (isPhoneLike(name) ? name : null),
        youPaidMinor: paid,
        youGotMinor: got,
        openOwedToYouMinor: openL,
        openYouOweMinor: openB,
      ));
    }
    everyone.sort((a, b) => b.totalVolumeMinor.compareTo(a.totalVolumeMinor));

    return DuesSummary(
      owedToYouMinor: owedToYou,
      youOweMinor: youOwe,
      netMinor: owedToYou - youOwe,
      openDues: openDues,
      everyone: everyone,
    );
  }
}
