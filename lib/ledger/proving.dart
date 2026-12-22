/// Pure-Dart layout proving state machine (04-reading-messages.md Part two).
/// Imports neither Flutter nor sqflite.
library;

class LayoutProvingState {
  final String state; // tested | proving | proved | off
  final int agreedInARow;

  const LayoutProvingState({
    required this.state,
    this.agreedInARow = 0,
  });

  /// Whether a message matched by this layout books immediately or asks "Is this right?" in Review.
  bool get booksAtOnce => state == 'tested' || state == 'proved';
  bool get asksFirst => state == 'proving';

  /// Matches `cases.json` `taught.proving.state` vocabulary: `"asks"` vs `"books"`.
  String get behaviorLabel => booksAtOnce ? 'books' : 'asks';
}

class LayoutProvingEngine {
  static const int requiredAgreedInARow = 3;

  /// Evaluates a layout's proving behavior for a given `agreedInARow` count.
  /// 0, 1, 2 -> `proving` ("asks"); 3+ -> `proved` ("books").
  static LayoutProvingState fromAgreedCount(int agreedInARow) {
    if (agreedInARow >= requiredAgreedInARow) {
      return LayoutProvingState(state: 'proved', agreedInARow: agreedInARow);
    }
    return LayoutProvingState(state: 'proving', agreedInARow: agreedInARow);
  }

  /// Advances proving state after a message whose printed balance agreed (or user confirmed "yes" without edit).
  static LayoutProvingState recordAgreement(LayoutProvingState current) {
    if (current.state == 'tested' || current.state == 'off') return current;
    final next = current.agreedInARow + 1;
    if (next >= requiredAgreedInARow) {
      return LayoutProvingState(state: 'proved', agreedInARow: next);
    }
    return LayoutProvingState(state: 'proving', agreedInARow: next);
  }

  /// Resets proving state when a balance disagrees or the user corrects amount/direction/balance.
  static LayoutProvingState recordDisagreementOrCorrection(
    LayoutProvingState current,
  ) {
    if (current.state == 'tested' || current.state == 'off') return current;
    return const LayoutProvingState(state: 'proving', agreedInARow: 0);
  }
}
