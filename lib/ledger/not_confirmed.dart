/// Pure-Dart "Not confirmed" evaluation and 4-row auto-settling engine (04-reading-messages.md).
/// Imports neither Flutter nor sqflite.
library;

class NotConfirmedReason {
  static const String senderIsPhoneNumber = 'sender_is_a_phone_number';
  static const String balanceDoesNotFollow = 'balance_does_not_follow';
}

class NotConfirmedEvaluation {
  final String state; // booked | not_confirmed
  final bool booked;
  final List<String> reasons;
  final int? shouldPrintMinor;
  final int? printsMinor;
  final int? differenceMinor;

  const NotConfirmedEvaluation({
    required this.state,
    required this.booked,
    required this.reasons,
    this.shouldPrintMinor,
    this.printsMinor,
    this.differenceMinor,
  });
}

enum SettlementOutcome {
  came,
  didNotCome,
  wasRealWithPriorGap,
  stillHeld,
}

class SettlementDecision {
  final SettlementOutcome outcome;
  final String firstMessageState; // booked | not_counted | not_confirmed
  final int? priorGapMinor;

  const SettlementDecision({
    required this.outcome,
    required this.firstMessageState,
    this.priorGapMinor,
  });
}

class NotConfirmedEngine {
  /// Evaluates an incoming money message for not-confirmed rules.
  static NotConfirmedEvaluation evaluateIncoming({
    required bool senderIsPhoneNumber,
    required int amountMinor,
    int feeMinor = 0,
    int? printsMinor,
    int? lastStatedMinor,
    int countedSinceMinor = 0,
    bool accountHasOpenGap = false,
    int balanceStepMinor = 1,
  }) {
    final reasons = <String>[];
    if (senderIsPhoneNumber) {
      reasons.add(NotConfirmedReason.senderIsPhoneNumber);
    }

    int? shouldPrint;
    int? diff;
    if (printsMinor != null && lastStatedMinor != null) {
      shouldPrint = lastStatedMinor + countedSinceMinor + amountMinor - feeMinor;
      diff = (shouldPrint - printsMinor).abs();
      if (!accountHasOpenGap && diff > balanceStepMinor) {
        reasons.add(NotConfirmedReason.balanceDoesNotFollow);
      }
    }

    if (reasons.isNotEmpty) {
      return NotConfirmedEvaluation(
        state: 'not_confirmed',
        booked: false,
        reasons: reasons,
        shouldPrintMinor: shouldPrint,
        printsMinor: printsMinor,
        differenceMinor: diff,
      );
    }

    return NotConfirmedEvaluation(
      state: 'booked',
      booked: true,
      reasons: const [],
      shouldPrintMinor: shouldPrint,
      printsMinor: printsMinor,
      differenceMinor: 0,
    );
  }

  /// Four-row settling table when the next real-sender message with a printed
  /// balance arrives on the same account (04-reading-messages.md).
  /// [countedSinceMinor] includes the next message's own net delta.
  static SettlementDecision settleWithNextRealMessage({
    required int lastBalanceMinor,
    required int heldAmountMinor,
    int heldFeeMinor = 0,
    int? heldBalanceMinor,
    required int countedSinceMinor,
    required int nextBalanceMinor,
    int balanceStepMinor = 1,
  }) {
    final tol = balanceStepMinor > 1 ? balanceStepMinor : 0;
    bool eq(int a, int b) => (a - b).abs() <= tol;

    final heldNet = heldAmountMinor - heldFeeMinor;

    // Row 1: nextBalance == lastBalance + heldAmount + countedSince -> came!
    if (eq(nextBalanceMinor, lastBalanceMinor + heldNet + countedSinceMinor)) {
      return const SettlementDecision(
        outcome: SettlementOutcome.came,
        firstMessageState: 'booked',
      );
    }

    // Row 2: nextBalance == lastBalance + countedSince -> did not come!
    if (eq(nextBalanceMinor, lastBalanceMinor + countedSinceMinor)) {
      return const SettlementDecision(
        outcome: SettlementOutcome.didNotCome,
        firstMessageState: 'not_counted',
      );
    }

    // Row 3: nextBalance == heldBalance + countedSince -> message was real, prior gap before it!
    if (heldBalanceMinor != null &&
        eq(nextBalanceMinor, heldBalanceMinor + countedSinceMinor)) {
      final priorGap = (lastBalanceMinor + heldNet) - heldBalanceMinor;
      return SettlementDecision(
        outcome: SettlementOutcome.wasRealWithPriorGap,
        firstMessageState: 'booked',
        priorGapMinor: priorGap,
      );
    }

    // Row 4: none of these -> leave held
    return const SettlementDecision(
      outcome: SettlementOutcome.stillHeld,
      firstMessageState: 'not_confirmed',
    );
  }
}
