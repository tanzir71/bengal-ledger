/// Pure-Dart transfer pairing logic and starting category lists.
/// Imports neither Flutter nor sqflite.
library;

const List<String> kStartingCategories = [
  'Rent',
  'Groceries',
  'Bills',
  'Transport',
  'Shopping',
  'Eating out',
  'Phone',
  'Family',
  'Health',
  'School',
  'Charges',
  'Other',
];

const Set<String> kFixedCategories = {'Rent', 'Bills', 'Phone', 'School'};
const Set<String> kEverydayCategories = {
  'Groceries',
  'Eating out',
  'Shopping',
  'Transport',
  'Health',
};

String categoryGroup(String? category) {
  if (category != null && kFixedCategories.contains(category)) return 'Fixed';
  if (category != null && kEverydayCategories.contains(category)) return 'Everyday';
  return 'Other';
}

class TransferCandidate {
  final int id;
  final int accountId;
  final String currency;
  final String kind;
  final bool isOutflow;
  final bool isUnsureBankTransfer;
  final int amountMinor;
  final int feeMinor;
  final int occurredAtMs;

  const TransferCandidate({
    required this.id,
    required this.accountId,
    required this.currency,
    required this.kind,
    required this.isOutflow,
    this.isUnsureBankTransfer = false,
    required this.amountMinor,
    this.feeMinor = 0,
    required this.occurredAtMs,
  });
}

enum PairDecision { autoJoin, askSameMoney, none }

class PairMatch {
  final PairDecision decision;
  final TransferCandidate? candidate;

  const PairMatch(this.decision, [this.candidate]);
  const PairMatch.none()
      : decision = PairDecision.none,
        candidate = null;
}

/// Matches an incoming or outgoing transfer side against existing candidates.
///
/// Auto-joins when:
/// - different accounts, same currency
/// - amounts equal, or differ by exact fee of the out side
/// - within 30 minutes and only one candidate
/// - out side is `move` or an unsure bank transfer, and in side is `move`
///
/// Asks "Is this the same money?" when within 24 hours or multiple candidates.
PairMatch findTransferPair({
  required TransferCandidate incoming,
  required List<TransferCandidate> existing,
}) {
  const thirtyMinMs = 30 * 60 * 1000;
  const twentyFourHoursMs = 24 * 60 * 60 * 1000;

  final autoCandidates = <TransferCandidate>[];
  final askCandidates = <TransferCandidate>[];

  for (final other in existing) {
    if (other.id == incoming.id) continue;
    if (other.accountId == incoming.accountId) continue;
    if (other.currency != incoming.currency) continue;
    if (other.isOutflow == incoming.isOutflow) continue;

    final outSide = incoming.isOutflow ? incoming : other;
    final inSide = incoming.isOutflow ? other : incoming;

    // Out side must be move or unsure bank transfer; in side must be move.
    final outEligible = outSide.kind == 'move' || outSide.isUnsureBankTransfer;
    final inEligible = inSide.kind == 'move';
    if (!outEligible || !inEligible) continue;

    // Amount matches exactly, or differs by exact fee of out side.
    final diff = outSide.amountMinor - inSide.amountMinor;
    final amountMatches = diff == 0 || (outSide.feeMinor > 0 && diff == outSide.feeMinor);
    if (!amountMatches) continue;

    final dt = (outSide.occurredAtMs - inSide.occurredAtMs).abs();
    if (dt <= thirtyMinMs) {
      autoCandidates.add(other);
    } else if (dt <= twentyFourHoursMs) {
      askCandidates.add(other);
    }
  }

  if (autoCandidates.length == 1) {
    return PairMatch(PairDecision.autoJoin, autoCandidates.first);
  }
  if (autoCandidates.length > 1) {
    return PairMatch(PairDecision.askSameMoney, autoCandidates.first);
  }
  if (askCandidates.isNotEmpty) {
    return PairMatch(PairDecision.askSameMoney, askCandidates.first);
  }
  return const PairMatch.none();
}
