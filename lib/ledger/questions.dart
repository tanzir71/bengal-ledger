import 'totals.dart';

class QuestionKind {
  static const String chargeHigher = 'charge_higher';
  static const String paidTwice = 'paid_twice';
  static const String priceChanged = 'price_changed';
}

class ChargeHigherFinding {
  final String question;
  final int entryId;
  final int usualRateHundredthsOfPercent;
  final int thisRateHundredthsOfPercent;
  final int usualFeeMinor;
  final int moreThanUsualMinor;
  final int thisFeeMinor;
  final int amountMinor;

  const ChargeHigherFinding({
    this.question = QuestionKind.chargeHigher,
    required this.entryId,
    required this.usualRateHundredthsOfPercent,
    required this.thisRateHundredthsOfPercent,
    required this.usualFeeMinor,
    required this.moreThanUsualMinor,
    required this.thisFeeMinor,
    required this.amountMinor,
  });
}

class PaidTwiceFinding {
  final String question;
  final int entryId;
  final int otherEntryId;
  final String party;
  final int amountMinor;
  final int minutesApart;

  const PaidTwiceFinding({
    this.question = QuestionKind.paidTwice,
    required this.entryId,
    required this.otherEntryId,
    required this.party,
    required this.amountMinor,
    required this.minutesApart,
  });
}

class PriceChangedFinding {
  final String question;
  final int entryId;
  final String party;
  final int wasMinor;
  final int nowMinor;
  final int differenceMinor;
  final int months;

  const PriceChangedFinding({
    this.question = QuestionKind.priceChanged,
    required this.entryId,
    required this.party,
    required this.wasMinor,
    required this.nowMinor,
    required this.differenceMinor,
    required this.months,
  });
}

/// Pure-Dart "Worth a look" question detector and provider message builder.
/// Imports neither Flutter nor sqflite.
class QuestionEngine {
  /// Whether [other] names the party whose normalised name is [norm]. Most
  /// names are written the same way every time, and those need no work.
  static bool _sameParty(String? other, String? party, String norm) =>
      other == party || _normParty(other) == norm;

  static String _normParty(String? s) =>
      (s ?? '').trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  /// Detects `charge_higher` when ALL 4 conditions from 04-reading-messages.md hold:
  /// 1. Entry has a charge (`feeMinor > 0`).
  /// 2. Account has >= 2 earlier entries of the same kind (and same toAccountId for `move`) with a charge.
  /// 3. None of those earlier entries had this exact same charge.
  /// 4. At least one earlier entry had amount >= this amount AND fee < this fee.
  /// 5. This charge is at least 25% above the usual charge (`entry.amount * sumFees / sumAmounts`).
  static ChargeHigherFinding? checkChargeHigher({
    required EntryRecord entry,
    required List<EntryRecord> earlierEntries,
  }) {
    if (entry.feeMinor <= 0 || entry.amountMinor <= 0 || entry.accountId == null) {
      return null;
    }

    // One pass and nothing set aside: on a first read of a long inbox this
    // runs for every entry, over everything that account has been charged.
    final isMove = entry.kind == 'move';
    var matching = 0;
    var sameFee = false;
    var hasLargerOrEqualCheaper = false;
    int sumAmounts = 0;
    int sumFees = 0;
    for (final e in earlierEntries) {
      if (e.id == entry.id) continue;
      if (e.accountId != entry.accountId) continue;
      if (e.feeMinor <= 0 || e.amountMinor <= 0) continue;
      if (e.occurredAtMs > entry.occurredAtMs) continue;
      if (e.kind != entry.kind) continue;
      if (isMove && e.toAccountId != entry.toAccountId) continue;
      matching++;
      if (e.feeMinor == entry.feeMinor) sameFee = true;
      if (e.amountMinor >= entry.amountMinor && e.feeMinor < entry.feeMinor) {
        hasLargerOrEqualCheaper = true;
      }
      sumAmounts += e.amountMinor;
      sumFees += e.feeMinor;
    }

    if (matching < 2) return null;
    if (sameFee) return null;
    if (!hasLargerOrEqualCheaper) return null;
    if (sumAmounts <= 0) return null;

    final usualFee = divideRounded(entry.amountMinor * sumFees, sumAmounts);
    final usualRate = divideRounded(sumFees * 10000, sumAmounts);
    final thisRate = divideRounded(entry.feeMinor * 10000, entry.amountMinor);

    // At least a quarter above usual: thisFee >= 1.25 * usualFee
    if (entry.feeMinor * 4 < usualFee * 5) return null;

    return ChargeHigherFinding(
      entryId: entry.id,
      usualRateHundredthsOfPercent: usualRate,
      thisRateHundredthsOfPercent: thisRate,
      usualFeeMinor: usualFee,
      moreThanUsualMinor: entry.feeMinor - usualFee,
      thisFeeMinor: entry.feeMinor,
      amountMinor: entry.amountMinor,
    );
  }

  /// Detects `paid_twice`: two `spend` entries of the same amount to the same
  /// party from the same account within 10 minutes with different references.
  static PaidTwiceFinding? checkPaidTwice({
    required EntryRecord entry,
    required List<EntryRecord> earlierEntries,
  }) {
    if (entry.kind != 'spend' || entry.accountId == null) return null;
    final normP = _normParty(entry.party);
    if (normP.isEmpty) return null;
    final ref = entry.reference?.trim() ?? '';

    const tenMinMs = 10 * 60 * 1000;
    for (final other in earlierEntries.reversed) {
      if (other.id == entry.id) continue;
      if (other.kind != 'spend') continue;
      if (other.accountId != entry.accountId) continue;
      if (other.amountMinor != entry.amountMinor) continue;
      // The time is looked at before the name: it is the cheaper of the two
      // and rules out nearly every other entry.
      final diffMs = (entry.occurredAtMs - other.occurredAtMs).abs();
      if (diffMs > tenMinMs) continue;
      if (!_sameParty(other.party, entry.party, normP)) continue;
      final otherRef = other.reference?.trim() ?? '';
      if (ref.isEmpty || otherRef.isEmpty || ref == otherRef) continue;

      return PaidTwiceFinding(
        entryId: entry.id,
        otherEntryId: other.id,
        party: entry.party!.trim(),
        amountMinor: entry.amountMinor,
        minutesApart: divideRounded(diffMs, 60000),
      );
    }
    return null;
  }

  /// Detects `price_changed`: a `spend` party whose last 3+ amounts were all
  /// equal receives a different amount.
  static PriceChangedFinding? checkPriceChanged({
    required EntryRecord entry,
    required List<EntryRecord> earlierEntries,
  }) {
    if (entry.kind != 'spend') return null;
    final normP = _normParty(entry.party);
    if (normP.isEmpty) return null;

    bool matches(EntryRecord e) =>
        e.id != entry.id &&
        e.occurredAtMs < entry.occurredAtMs &&
        e.kind == 'spend' &&
        _sameParty(e.party, entry.party, normP);

    // What is needed is how many earlier payments there are and how the
    // latest of them run: the amount of the last one, and how many in a row
    // had it. Entries are nearly always handed over oldest first, and then
    // one pass answers that with nothing set aside or sorted.
    var count = 0;
    var inOrder = true;
    var lastMs = 0;
    var wasMinor = 0;
    var streak = 0;
    for (final e in earlierEntries) {
      if (!matches(e)) continue;
      if (count > 0 && e.occurredAtMs < lastMs) {
        inOrder = false;
        break;
      }
      lastMs = e.occurredAtMs;
      count++;
      if (streak > 0 && e.amountMinor == wasMinor) {
        streak++;
      } else {
        wasMinor = e.amountMinor;
        streak = 1;
      }
    }

    if (!inOrder) {
      final matching = earlierEntries.where(matches).toList()
        ..sort((a, b) => a.occurredAtMs.compareTo(b.occurredAtMs));
      count = matching.length;
      streak = 0;
      if (count > 0) {
        wasMinor = matching.last.amountMinor;
        for (int i = count - 1; i >= 0; i--) {
          if (matching[i].amountMinor != wasMinor) break;
          streak++;
        }
      }
    }

    // The last three, at least, were all the same, and this one is not.
    if (count < 3 || streak < 3) return null;
    if (entry.amountMinor == wasMinor) return null;

    return PriceChangedFinding(
      entryId: entry.id,
      party: entry.party!.trim(),
      wasMinor: wasMinor,
      nowMinor: entry.amountMinor,
      differenceMinor: entry.amountMinor - wasMinor,
      months: streak,
    );
  }

  /// Plain text to share with the provider for a duplicate payment.
  /// Contains ONLY provider, party, amount, both references, and both times —
  /// no balances or other ledger numbers.
  static String buildPaidTwiceProviderMessage({
    required String providerName,
    required String party,
    required String formattedAmount,
    required String firstReference,
    required String firstTime,
    required String secondReference,
    required String secondTime,
  }) {
    return 'Hello $providerName, I appear to have been charged twice for $formattedAmount to $party.\n'
        'First payment: Ref $firstReference at $firstTime.\n'
        'Second payment: Ref $secondReference at $secondTime.\n'
        'Please check and advise on reversing the duplicate payment.';
  }

  /// Plain text to share with the provider for an unusually high charge.
  /// Contains ONLY provider, amount, charge, reference, and time — no balances.
  static String buildChargeHigherProviderMessage({
    required String providerName,
    required String formattedAmount,
    required String formattedCharge,
    required String reference,
    required String time,
  }) {
    return 'Hello $providerName, please review the charge of $formattedCharge on my transaction of $formattedAmount.\n'
        'Reference: $reference at $time.';
  }
}
