import 'package:flutter_sms_inbox/flutter_sms_inbox.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:intl/intl.dart';
import '../models/transaction.dart';
import '../database_helper.dart';

class SmsService {
  final SmsQuery _query = SmsQuery();
  final DatabaseHelper _dbHelper = DatabaseHelper();

  // Target senders removed to allow broad SMS scanning for any transaction pattern

  Future<bool> requestPermission() async {
    var status = await Permission.sms.status;
    if (!status.isGranted) {
      status = await Permission.sms.request();
    }
    return status.isGranted;
  }

  Future<List<String>> getUniqueSmsSenders() async {
    bool hasPermission = await requestPermission();
    if (!hasPermission) return [];

    List<SmsMessage> messages = await _query.querySms(
      kinds: [SmsQueryKind.inbox],
    );

    Set<String> uniqueSenders = {};
    for (var msg in messages) {
      if (msg.sender != null && msg.sender!.isNotEmpty) {
        uniqueSenders.add(msg.sender!);
      }
    }
    return uniqueSenders.toList()..sort();
  }

  Future<int> scanAndSaveSms(String country, String currency) async {
    bool hasPermission = await requestPermission();
    if (!hasPermission) return 0;

    List<SmsMessage> messages = await _query.querySms(
      kinds: [SmsQueryKind.inbox],
    );

    int newRecords = 0;
    List<AppTransaction> existingTx = await _dbHelper.getTransactions();
    Set<String> existingSignatures = existingTx
        .where((t) => t.source == 'sms')
        .map((t) => '${t.date}_${t.amount}_${t.fromSender}')
        .toSet();

    List<String> customSenders = await _dbHelper.getCustomSenders();
    Set<String> customSendersLower = customSenders.map((e) => e.toLowerCase()).toSet();

    for (var msg in messages) {
      if (msg.sender == null || msg.body == null || msg.date == null) continue;
      
      // Removed _targetSenders filter to process all SMS

      AppTransaction? parsedTx = _parseMessage(msg, country, currency, customSendersLower);
      if (parsedTx != null) {
        String sig = '${parsedTx.date}_${parsedTx.amount}_${parsedTx.fromSender}';
        if (!existingSignatures.contains(sig)) {
          await _dbHelper.insertTransaction(parsedTx);
          existingSignatures.add(sig);
          newRecords++;
        }
      }
    }
    return newRecords;
  }

  AppTransaction? _parseMessage(SmsMessage msg, String country, String currency, Set<String> customSendersLower) {
    String body = msg.body!;
    double? amount;
    String type = 'Expense';

    // Broadened Regex for parsing
    final amountRegex = RegExp(r'(?:BDT|Tk|Tk\.|Amount|Total|by|for|with|received|paid|debited|credited|balance|payment|cod|cash on delivery)\s*:?\s*(?:BDT|Tk\.|Tk)?\s*([0-9,]+\.?[0-9]*)', caseSensitive: false);
    final match = amountRegex.firstMatch(body);
    
    if (match != null && match.group(1) != null) {
      String amtStr = match.group(1)!.replaceAll(',', '');
      amount = double.tryParse(amtStr);
    }

    bool isCustomSender = msg.sender != null && customSendersLower.contains(msg.sender!.toLowerCase());

    if (amount == null) {
      if (isCustomSender) {
        // Fallback to first available number or 0.0
        final fallbackRegex = RegExp(r'([0-9,]+\.?[0-9]*)');
        final fallbackMatch = fallbackRegex.firstMatch(body);
        if (fallbackMatch != null && fallbackMatch.group(1) != null) {
          amount = double.tryParse(fallbackMatch.group(1)!.replaceAll(',', '')) ?? 0.0;
        } else {
          amount = 0.0;
        }
      } else {
        return null; // Couldn't parse amount and not a custom sender
      }
    }

    if (body.toLowerCase().contains('received') || 
        body.toLowerCase().contains('cash in') ||
        body.toLowerCase().contains('credited') ||
        body.toLowerCase().contains('remittance')) {
      type = 'Income';
    } else {
      type = 'Expense';
    }

    DateTime dt = msg.date!;
    return AppTransaction(
      date: DateFormat('yyyy-MM-dd').format(dt),
      time: DateFormat('HH:mm:ss').format(dt),
      amount: amount,
      currency: currency,
      country: country,
      type: type,
      source: 'sms',
      description: body,
      fromSender: msg.sender,
    );
  }
}
