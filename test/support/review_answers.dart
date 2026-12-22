import 'package:bengal_ledger/data/inbox_sync.dart';
import 'package:bengal_ledger/data/models.dart';
import 'package:bengal_ledger/data/repositories.dart';

/// Answers every "Is this right?" with yes, oldest first, the way a person
/// working down Review would. Returns how many it answered.
///
/// A message that has a question of its own (who, what for) is left alone:
/// there is nothing to say yes to.
Future<int> answerEveryIsThisRight(
  InboxSyncService sync,
  LedgerRepositories repos, {
  required int nowMs,
}) async {
  final waiting = await repos.messages.listByState(MessageState.review);
  waiting.sort((a, b) {
    final c = a.receivedAt.compareTo(b.receivedAt);
    return c != 0 ? c : a.id!.compareTo(b.id!);
  });
  var answered = 0;
  for (final m in waiting) {
    final entryId = await sync.confirmWaitingMessage(m.id!, nowMs: nowMs);
    if (entryId != null) answered++;
  }
  return answered;
}
