import 'package:permission_handler/permission_handler.dart';
import '../data/inbox_sync.dart';
import '../database_helper.dart';
import '../parsing/message_reader.dart';
import '../parsing/packs/packs.dart';
import '../platform/inbox_source.dart';

class SmsService {
  final InboxSource _inboxSource;
  final DatabaseHelper _dbHelper;

  SmsService({InboxSource? inboxSource, DatabaseHelper? dbHelper})
      : _inboxSource = inboxSource ?? AndroidInboxSource(),
        _dbHelper = dbHelper ?? DatabaseHelper();

  Future<bool> requestPermission() async {
    var status = await Permission.sms.status;
    if (!status.isGranted) {
      status = await Permission.sms.request();
    }
    return status.isGranted;
  }

  Future<List<String>> getUniqueSmsSenders() async {
    final hasPermission = await requestPermission();
    if (!hasPermission) return [];

    final uniqueSenders = <String>{};
    int start = 0;
    const pageSize = 200;
    while (true) {
      final page = await _inboxSource.fetchPage(start: start, count: pageSize);
      if (page.isEmpty) break;
      for (final msg in page) {
        if (msg.sender.isNotEmpty) {
          uniqueSenders.add(msg.sender);
        }
      }
      if (page.length < pageSize) break;
      start += pageSize;
    }
    return uniqueSenders.toList()..sort();
  }

  Future<int> scanAndSaveSms(String country, String currency) async {
    final hasPermission = await requestPermission();
    if (!hasPermission) return 0;

    final repos = await _dbHelper.repos;
    final pack = PackRegistry.byCurrency(currency);
    final sync = InboxSyncService(
      repos: repos,
      inboxSource: _inboxSource,
      reader: MessageReader(primaryPack: pack),
    );
    final report = await sync.syncInbox();
    return report.bookedCount + report.reviewCount;
  }
}
