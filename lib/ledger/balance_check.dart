import 'totals.dart';

/// Result of checking one consecutive pair of printed-balance messages.
class ComputedCheck {
  final int accountId;
  final int fromMessageId;
  final int toMessageId;
  final int fromAtMs;
  final int toAtMs;
  final int previousBalanceMinor;
  final int entriesDeltaMinor;
  final int expectedMinor;
  final int statedMinor;
  final int gapMinor; // expected - stated (>0 means money left unaccounted; <0 means arrived)
  final String state; // 'ok' | 'open' | 'left'
  final bool feeInsideAmount;
  final bool waitingForReview;

  const ComputedCheck({
    required this.accountId,
    required this.fromMessageId,
    required this.toMessageId,
    required this.fromAtMs,
    required this.toAtMs,
    required this.previousBalanceMinor,
    required this.entriesDeltaMinor,
    required this.expectedMinor,
    required this.statedMinor,
    required this.gapMinor,
    required this.state,
    this.feeInsideAmount = false,
    this.waitingForReview = false,
  });

  /// Midpoint timestamp where a gap sits on the ledger timeline.
  int get midAtMs => fromAtMs + ((toAtMs - fromAtMs) ~/ 2);
}

/// Pure-Dart balance check engine ("Does it add up?").
/// Imports neither Flutter nor sqflite.
class BalanceCheckEngine {
  /// What the entries give at the first message of an account that prints a
  /// balance: the balance the account began with, the entries before that
  /// message, and the entry the message itself tells of. Null when the
  /// ledger was not told what the account began with, so there is nothing to
  /// check the first balance against.
  ///
  /// [printedLinkedEntryIds] are the entries told by a message that prints a
  /// balance on this account. Each has its own step, as in [checkAccount].
  static int? expectedAtFirstMessage({
    required AccountInfo account,
    required BalanceMessageRecord first,
    required List<EntryRecord> allEntries,
    Map<int, Set<int>> entryIdsByMessage = const {},
    Set<int> printedLinkedEntryIds = const {},
  }) {
    final openAt = account.openingAtMs;
    if (openAt == null) return null;
    final own = entryIdsByMessage[first.id] ?? const <int>{};
    int expected = account.openingMinor;
    for (final e in allEntries) {
      if (e.accountId != account.id && e.toAccountId != account.id) continue;
      final told = own.contains(e.id);
      final before = e.occurredAtMs >= openAt &&
          e.occurredAtMs <= first.receivedAtMs &&
          (!printedLinkedEntryIds.contains(e.id) ||
              e.toAccountId == account.id);
      if (told || before) {
        expected +=
            entryDeltaForAccount(e, account.id, accountType: account.type);
      }
    }
    return expected;
  }

  static List<ComputedCheck> checkAccount({
    required AccountInfo account,
    required List<EntryRecord> allEntries,
    required List<BalanceMessageRecord> allMessages,
    Map<int, Set<int>> entryIdsByMessage = const {},
    Set<String> leftPairKeys = const {},
  }) {
    // Skip cash and credit cards.
    if (account.type == 'cash' || account.type == 'card') {
      return const [];
    }

    final bookedMsgs = allMessages
        .where((m) => m.accountId == account.id && m.state == 'booked')
        .toList()
      ..sort((a, b) {
        final c = a.receivedAtMs.compareTo(b.receivedAtMs);
        return c != 0 ? c : a.id.compareTo(b.id);
      });

    if (bookedMsgs.length < 2) return const [];

    final reviewMsgs = allMessages
        .where((m) => m.accountId == account.id && m.state == 'review')
        .toList();

    // In time order, so that each pair of balances looks only at the entries
    // between its two messages. A long inbox has thousands of pairs.
    final accEntries = allEntries
        .where((e) => e.accountId == account.id || e.toAccountId == account.id)
        .toList()
      ..sort((a, b) => a.occurredAtMs.compareTo(b.occurredAtMs));

    final entryById = {for (final e in accEntries) e.id: e};

    // Reorder same-minute pairs if swapping them eliminates a gap.
    final ordered = _resolveSameMinuteOrdering(
      account: account,
      bookedMsgs: bookedMsgs,
      accEntries: accEntries,
      entryById: entryById,
      entryIdsByMessage: entryIdsByMessage,
    );

    final printedMsgIds = {for (final m in ordered) m.id};
    // Entries told by a message that prints a balance on this account.
    final printedLinkedEntryIds = <int>{};
    for (final id in printedMsgIds) {
      printedLinkedEntryIds.addAll(entryIdsByMessage[id] ?? const <int>{});
    }

    final checks = <ComputedCheck>[];
    for (int i = 1; i < ordered.length; i++) {
      final prev = ordered[i - 1];
      final curr = ordered[i];
      final c = _evaluatePair(
        account: account,
        prev: prev,
        curr: curr,
        accEntries: accEntries,
        entryById: entryById,
        entryIdsByMessage: entryIdsByMessage,
        printedLinkedEntryIds: printedLinkedEntryIds,
        reviewMsgs: reviewMsgs,
        leftPairKeys: leftPairKeys,
      );
      checks.add(c);
    }

    return checks;
  }

  static List<BalanceMessageRecord> _resolveSameMinuteOrdering({
    required AccountInfo account,
    required List<BalanceMessageRecord> bookedMsgs,
    required List<EntryRecord> accEntries,
    required Map<int, EntryRecord> entryById,
    required Map<int, Set<int>> entryIdsByMessage,
  }) {
    final list = [...bookedMsgs];
    for (int i = 1; i < list.length - 1; i++) {
      final a = list[i];
      final b = list[i + 1];
      if ((b.receivedAtMs - a.receivedAtMs).abs() <= 60 * 1000) {
        final scoreAsIs = _tripleGapScore(
          account: account,
          m0: list[i - 1],
          m1: a,
          m2: b,
          accEntries: accEntries,
          entryById: entryById,
          entryIdsByMessage: entryIdsByMessage,
        );
        if (scoreAsIs > 0) {
          final scoreSwapped = _tripleGapScore(
            account: account,
            m0: list[i - 1],
            m1: b,
            m2: a,
            accEntries: accEntries,
            entryById: entryById,
            entryIdsByMessage: entryIdsByMessage,
          );
          if (scoreSwapped < scoreAsIs) {
            list[i] = b;
            list[i + 1] = a;
          }
        }
      }
    }
    return list;
  }

  static int _tripleGapScore({
    required AccountInfo account,
    required BalanceMessageRecord m0,
    required BalanceMessageRecord m1,
    required BalanceMessageRecord m2,
    required List<EntryRecord> accEntries,
    required Map<int, EntryRecord> entryById,
    required Map<int, Set<int>> entryIdsByMessage,
  }) {
    final c1 = _evaluatePair(
      account: account,
      prev: m0,
      curr: m1,
      accEntries: accEntries,
      entryById: entryById,
      entryIdsByMessage: entryIdsByMessage,
      reviewMsgs: const [],
      leftPairKeys: const {},
      strictTimestampWindow: false,
    );
    final c2 = _evaluatePair(
      account: account,
      prev: m1,
      curr: m2,
      accEntries: accEntries,
      entryById: entryById,
      entryIdsByMessage: entryIdsByMessage,
      reviewMsgs: const [],
      leftPairKeys: const {},
      strictTimestampWindow: false,
    );
    return (c1.state == 'ok' ? 0 : c1.gapMinor.abs()) +
        (c2.state == 'ok' ? 0 : c2.gapMinor.abs());
  }

  static ComputedCheck _evaluatePair({
    required AccountInfo account,
    required BalanceMessageRecord prev,
    required BalanceMessageRecord curr,
    required List<EntryRecord> accEntries,
    required Map<int, EntryRecord> entryById,
    required Map<int, Set<int>> entryIdsByMessage,
    Set<int> printedLinkedEntryIds = const {},
    required List<BalanceMessageRecord> reviewMsgs,
    required Set<String> leftPairKeys,
    bool strictTimestampWindow = true,
  }) {
    final prevIds = entryIdsByMessage[prev.id] ?? const <int>{};
    final currIds = entryIdsByMessage[curr.id] ?? const <int>{};

    // Only entries linked to another *printed-balance* message on this account have their own
    // printed-balance step ([printedLinkedEntryIds]). Entries from messages without a printed
    // balance MUST be included here!

    int delta = 0;
    int currFee = 0;
    int sharedFee = 0;
    final counted = <int>{};

    // Always include curr's own linked entries
    for (final eid in currIds) {
      final e = entryById[eid];
      if (e != null && counted.add(e.id)) {
        if (prevIds.contains(eid)) {
          // Both messages tell of this one entry, so it is already in the
          // earlier balance. The later message is either the same message
          // sent again, which changes nothing, or the entry's charge coming
          // as a message of its own, which takes the charge and no more.
          if (e.accountId == account.id) sharedFee += e.feeMinor;
          continue;
        }
        delta += entryDeltaForAccount(e, account.id, accountType: account.type);
        currFee += e.feeMinor;
      }
    }

    // Include unlinked entries (hand entries, gap entries, moves whose other side was linked elsewhere)
    // that occurred strictly after prev and up to curr.
    final minT = prev.receivedAtMs;
    final maxT = curr.receivedAtMs;
    if (strictTimestampWindow) {
      // [accEntries] is in time order: start at the first entry after prev.
      int lo = 0;
      int hi = accEntries.length;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        if (accEntries[mid].occurredAtMs > minT) {
          hi = mid;
        } else {
          lo = mid + 1;
        }
      }
      for (int i = lo; i < accEntries.length; i++) {
        final e = accEntries[i];
        if (e.occurredAtMs > maxT) break;
        if (counted.contains(e.id) || prevIds.contains(e.id)) continue;
        // If this entry is linked to a DIFFERENT printed-balance message, skip
        if (!printedLinkedEntryIds.contains(e.id) || e.toAccountId == account.id) {
          counted.add(e.id);
          delta += entryDeltaForAccount(e, account.id, accountType: account.type);
        }
      }
    }

    final expected = prev.statedBalanceMinor + delta;
    final rawGap = expected - curr.statedBalanceMinor;

    // 1. Exact match or within balance step (e.g. South Africa whole-rand rounding)
    if (rawGap.abs() < account.balanceStepMinor) {
      return ComputedCheck(
        accountId: account.id,
        fromMessageId: prev.id,
        toMessageId: curr.id,
        fromAtMs: prev.receivedAtMs,
        toAtMs: curr.receivedAtMs,
        previousBalanceMinor: prev.statedBalanceMinor,
        entriesDeltaMinor: delta,
        expectedMinor: expected,
        statedMinor: curr.statedBalanceMinor,
        gapMinor: 0,
        state: 'ok',
      );
    }

    // 1b. The charge of an entry the earlier message already told of.
    if (sharedFee > 0 && (rawGap - sharedFee).abs() < account.balanceStepMinor) {
      return ComputedCheck(
        accountId: account.id,
        fromMessageId: prev.id,
        toMessageId: curr.id,
        fromAtMs: prev.receivedAtMs,
        toAtMs: curr.receivedAtMs,
        previousBalanceMinor: prev.statedBalanceMinor,
        entriesDeltaMinor: delta - sharedFee,
        expectedMinor: curr.statedBalanceMinor,
        statedMinor: curr.statedBalanceMinor,
        gapMinor: 0,
        state: 'ok',
      );
    }

    // 2. Fee already inside the amount (bank printed fee separately, but already included it in amount)
    if (currFee > 0 && rawGap == -currFee) {
      return ComputedCheck(
        accountId: account.id,
        fromMessageId: prev.id,
        toMessageId: curr.id,
        fromAtMs: prev.receivedAtMs,
        toAtMs: curr.receivedAtMs,
        previousBalanceMinor: prev.statedBalanceMinor,
        entriesDeltaMinor: delta + currFee,
        expectedMinor: curr.statedBalanceMinor,
        statedMinor: curr.statedBalanceMinor,
        gapMinor: 0,
        state: 'ok',
        feeInsideAmount: true,
      );
    }

    // 3. Check if a review-held message in (prev, curr] explains this gap
    bool waiting = false;
    for (final rm in reviewMsgs) {
      if (rm.receivedAtMs >= prev.receivedAtMs &&
          rm.receivedAtMs <= curr.receivedAtMs) {
        // Review message's stated balance drop matches or falls between prev and curr
        final impliedDrop = prev.statedBalanceMinor - rm.statedBalanceMinor;
        if (impliedDrop == rawGap ||
            (rm.statedBalanceMinor + delta) == curr.statedBalanceMinor) {
          waiting = true;
          break;
        }
      }
    }

    final pairKey = '${account.id}:${prev.id}:${curr.id}';
    final state = leftPairKeys.contains(pairKey) ? 'left' : 'open';

    return ComputedCheck(
      accountId: account.id,
      fromMessageId: prev.id,
      toMessageId: curr.id,
      fromAtMs: prev.receivedAtMs,
      toAtMs: curr.receivedAtMs,
      previousBalanceMinor: prev.statedBalanceMinor,
      entriesDeltaMinor: delta,
      expectedMinor: expected,
      statedMinor: curr.statedBalanceMinor,
      gapMinor: rawGap,
      state: state,
      waitingForReview: waiting,
    );
  }
}
