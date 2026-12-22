import 'package:flutter_sms_inbox/flutter_sms_inbox.dart';

/// A single raw SMS read from the device inbox or a fake source.
class InboxSms {
  final String sender;
  final String body;
  final int receivedAtMs;

  const InboxSms({
    required this.sender,
    required this.body,
    required this.receivedAtMs,
  });
}

/// The sole boundary for reading SMS from the inbox.
/// Only this file may import `flutter_sms_inbox`.
abstract class InboxSource {
  /// Returns a page of inbox messages, newest first, starting at [start].
  Future<List<InboxSms>> fetchPage({required int start, required int count});
}

/// Real Android inbox source backed by `flutter_sms_inbox`.
class AndroidInboxSource implements InboxSource {
  final SmsQuery _query = SmsQuery();

  @override
  Future<List<InboxSms>> fetchPage({required int start, required int count}) async {
    final msgs = await _query.querySms(
      kinds: [SmsQueryKind.inbox],
      start: start,
      count: count,
      sort: true,
    );
    final out = <InboxSms>[];
    for (final m in msgs) {
      if (m.sender == null || m.body == null || m.date == null) continue;
      out.add(InboxSms(
        sender: m.sender!,
        body: m.body!,
        receivedAtMs: m.date!.millisecondsSinceEpoch,
      ));
    }
    return out;
  }
}

/// In-memory inbox source for tests and demo mode.
class FakeInboxSource implements InboxSource {
  final List<InboxSms> _sortedNewestFirst;

  FakeInboxSource(List<InboxSms> messages)
      : _sortedNewestFirst = [...messages]
          ..sort((a, b) => b.receivedAtMs.compareTo(a.receivedAtMs));

  /// A message that arrives later.
  void add(InboxSms message) {
    _sortedNewestFirst
      ..add(message)
      ..sort((a, b) => b.receivedAtMs.compareTo(a.receivedAtMs));
  }

  @override
  Future<List<InboxSms>> fetchPage({required int start, required int count}) async {
    if (start >= _sortedNewestFirst.length) return const [];
    final end = (start + count).clamp(0, _sortedNewestFirst.length);
    return _sortedNewestFirst.sublist(start, end);
  }
}
