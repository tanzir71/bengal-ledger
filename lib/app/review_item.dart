import '../data/models.dart';
import '../ledger/questions.dart';
import '../parsing/models.dart';

/// One thing that waits for the user in Review.
enum ReviewItemType {
  /// A message the app could not finish reading: it needs an answer.
  unsure,

  /// A message read in full that asks "Is this right?" before it is counted.
  isThisRight,

  /// Money in that is held as not confirmed.
  notConfirmed,

  /// A "worth a look" question about an entry that is already counted.
  question,
}

class ReviewItem {
  final ReviewItemType type;
  final LedgerMessage? message;
  final Reading? reading;
  final LedgerQuestion? question;

  /// The row a ledger kept by version 1 has for this message. It stays
  /// counted, with version 1's amount, until the user answers. [reading]
  /// then holds that amount, kind and direction: the answer filled in.
  final LedgerEntry? kept;

  /// The amount the new reader finds in the message of a [kept] row.
  final int? readAmountMinor;

  const ReviewItem.forMessage(
    this.type,
    LedgerMessage this.message,
    this.reading, {
    this.kept,
    this.readAmountMinor,
  }) : question = null;

  const ReviewItem.forQuestion(LedgerQuestion this.question)
      : type = ReviewItemType.question,
        message = null,
        reading = null,
        kept = null,
        readAmountMinor = null;

  /// Stays the same while the item waits, so the screen can keep its place.
  String get key => question != null ? 'q${question!.id}' : 'm${message!.id}';
}

/// The sum that screen 26 shows for a message held as not confirmed.
class HeldMessageView {
  final LedgerMessage message;
  final Account account;
  final String party;
  final int amountMinor;

  /// The balance of the account just before the message, and the day of the
  /// last thing that changed it.
  final int balanceBeforeMinor;
  final DateTime balanceBeforeDate;

  /// Null when the message prints no balance.
  final int? shouldPrintMinor;
  final int? printsMinor;
  final bool senderIsPhoneNumber;
  final bool balanceDoesNotFollow;

  const HeldMessageView({
    required this.message,
    required this.account,
    required this.party,
    required this.amountMinor,
    required this.balanceBeforeMinor,
    required this.balanceBeforeDate,
    required this.shouldPrintMinor,
    required this.printsMinor,
    required this.senderIsPhoneNumber,
    required this.balanceDoesNotFollow,
  });
}

/// What the three "worth a look" screens show for a question.
class QuestionView {
  final LedgerQuestion question;
  final LedgerEntry entry;
  final LedgerEntry? other;
  final Account? account;
  final LedgerMessage? entryMessage;
  final LedgerMessage? otherMessage;
  final ChargeHigherFinding? chargeHigher;
  final PaidTwiceFinding? paidTwice;
  final PriceChangedFinding? priceChanged;

  /// The party's earlier amounts, oldest first, with the entry itself last.
  final List<LedgerEntry> history;

  const QuestionView({
    required this.question,
    required this.entry,
    this.other,
    this.account,
    this.entryMessage,
    this.otherMessage,
    this.chargeHigher,
    this.paidTwice,
    this.priceChanged,
    this.history = const [],
  });
}
