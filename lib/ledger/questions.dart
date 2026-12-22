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

    final matching = earlierEntries.where((e) {
      if (e.id == entry.id) return false;
      if (e.accountId != entry.accountId) return false;
      if (e.kind != entry.kind) return false;
      if (entry.kind == 'move' && e.toAccountId != entry.toAccountId) return false;
      if (e.feeMinor <= 0 || e.amountMinor <= 0) return false;
      if (e.occurredAtMs > entry.occurredAtMs) return false;
      return true;
    }).toList();

    if (matching.length < 2) return null;
    if (matching.any((e) => e.feeMinor == entry.feeMinor)) return null;

    final hasLargerOrEqualCheaper = matching.any(
      (e) => e.amountMinor >= entry.amountMinor && e.feeMinor < entry.feeMinor,
    );
    if (!hasLargerOrEqualCheaper) return null;

    int sumAmounts = 0;
    int sumFees = 0;
    for (final e in matching) {
      sumAmounts += e.amountMinor;
      sumFees += e.feeMinor;
    }
    if (sumAmounts <= 0) return null;

    final usualFee = ((entry.amountMinor * sumFees) / sumAmounts).round();
    final usualRate = ((sumFees * 10000) / sumAmounts).round();
    final thisRate = ((entry.feeMinor * 10000) / entry.amountMinor).round();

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
      if (_normParty(other.party) != normP) continue;
      final diffMs = (entry.occurredAtMs - other.occurredAtMs).abs();
      if (diffMs > tenMinMs) continue;
      final otherRef = other.reference?.trim() ?? '';
      if (ref.isEmpty || otherRef.isEmpty || ref == otherRef) continue;

      return PaidTwiceFinding(
        entryId: entry.id,
        otherEntryId: other.id,
        party: entry.party!.trim(),
        amountMinor: entry.amountMinor,
        minutesApart: (diffMs / 60000).round(),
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

    final matching = earlierEntries
        .where((e) =>
            e.id != entry.id &&
            e.kind == 'spend' &&
            e.occurredAtMs < entry.occurredAtMs &&
            _normParty(e.party) == normP)
        .toList()
      ..sort((a, b) => a.occurredAtMs.compareTo(b.occurredAtMs));

    if (matching.length < 3) return null;
    final lastThree = matching.sublist(matching.length - 3);
    final wasMinor = lastThree.first.amountMinor;
    if (!lastThree.every((e) => e.amountMinor == wasMinor)) return null;
    if (entry.amountMinor == wasMinor) return null;

    // Count how many consecutive recent entries had `wasMinor`
    int streak = 0;
    for (int i = matching.length - 1; i >= 0; i--) {
      if (matching[i].amountMinor == wasMinor) {
        streak++;
      } else {
        break;
      }
    }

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
