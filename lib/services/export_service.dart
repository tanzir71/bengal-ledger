import 'dart:io';
import 'package:csv/csv.dart';
import 'package:path_provider/path_provider.dart';
import '../models/transaction.dart';
import '../database_helper.dart';

class ExportService {
  final DatabaseHelper _dbHelper = DatabaseHelper();

  Future<String?> exportToCsv({String? startDate, String? endDate}) async {
    try {
      List<AppTransaction> transactions = await _dbHelper.getTransactions(startDate: startDate, endDate: endDate);
      
      List<List<dynamic>> rows = [];
      // Header
      rows.add([
        'date',
        'time',
        'amount',
        'currency',
        'country',
        'type',
        'source',
        'description',
        'from_account',
        'from_sender',
        'vendor_or_website',
        'notes'
      ]);

      for (var t in transactions) {
        rows.add([
          t.date,
          t.time,
          t.amount,
          t.currency,
          t.country,
          t.type,
          t.source,
          t.description ?? '',
          t.fromAccount ?? '',
          t.fromSender ?? '',
          t.vendorOrWebsite ?? '',
          t.notes ?? ''
        ]);
      }

      String csvData = const ListToCsvConverter().convert(rows);

      final directory = await getExternalStorageDirectory();
      if (directory == null) return null;

      String path = '${directory.path}/bengal_ledger_export_${DateTime.now().millisecondsSinceEpoch}.csv';
      File file = File(path);
      await file.writeAsString(csvData);
      
      return path;
    } catch (e) {
      return null;
    }
  }
}
