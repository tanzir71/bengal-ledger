import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'models/transaction.dart';

class DatabaseHelper {
  static final DatabaseHelper _instance = DatabaseHelper._internal();
  factory DatabaseHelper() => _instance;
  DatabaseHelper._internal();

  Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    String path = join(await getDatabasesPath(), 'bengal_ledger.db');
    return await openDatabase(
      path,
      version: 4,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute('ALTER TABLE transactions ADD COLUMN is_deleted INTEGER DEFAULT 0');
    }
    if (oldVersion < 3) {
      await db.execute('CREATE TABLE IF NOT EXISTS custom_senders (id INTEGER PRIMARY KEY AUTOINCREMENT, sender_name TEXT UNIQUE)');
    }
    if (oldVersion < 4) {
      await db.execute('CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY, value TEXT)');
    }
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE transactions(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        date TEXT,
        time TEXT,
        amount REAL,
        currency TEXT,
        country TEXT,
        type TEXT,
        source TEXT,
        description TEXT,
        from_account TEXT,
        from_sender TEXT,
        vendor_or_website TEXT,
        notes TEXT,
        is_deleted INTEGER DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE custom_senders(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sender_name TEXT UNIQUE
      )
    ''');
    await db.execute('''
      CREATE TABLE settings(
        key TEXT PRIMARY KEY,
        value TEXT
      )
    ''');
  }

  Future<void> saveSetting(String key, String value) async {
    final db = await database;
    await db.insert(
      'settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<String?> getSetting(String key) async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'settings',
      where: 'key = ?',
      whereArgs: [key],
    );
    if (maps.isNotEmpty) {
      return maps.first['value'] as String;
    }
    return null;
  }

  Future<int> insertTransaction(AppTransaction transaction) async {
    final db = await database;
    return await db.insert('transactions', transaction.toMap());
  }

  Future<List<AppTransaction>> getTransactions({String? startDate, String? endDate}) async {
    final db = await database;
    
    String whereStr = 'is_deleted = ?';
    List<dynamic> whereArgs = [0];
    
    if (startDate != null && endDate != null) {
      whereStr += ' AND date >= ? AND date <= ?';
      whereArgs.addAll([startDate, endDate]);
    }

    final List<Map<String, dynamic>> maps = await db.query(
      'transactions',
      where: whereStr,
      whereArgs: whereArgs,
      orderBy: 'date DESC, time DESC',
    );
    return List.generate(maps.length, (i) {
      return AppTransaction.fromMap(maps[i]);
    });
  }

  Future<double> getTotalIncome({String? startDate, String? endDate}) async {
    final db = await database;
    String query = "SELECT SUM(amount) as total FROM transactions WHERE type = 'Income' AND is_deleted = 0";
    List<dynamic> args = [];
    
    if (startDate != null && endDate != null) {
      query += " AND date >= ? AND date <= ?";
      args.addAll([startDate, endDate]);
    }
    
    var result = await db.rawQuery(query, args);
    return result[0]['total'] != null ? (result[0]['total'] as double) : 0.0;
  }

  Future<double> getTotalExpense({String? startDate, String? endDate}) async {
    final db = await database;
    String query = "SELECT SUM(amount) as total FROM transactions WHERE type = 'Expense' AND is_deleted = 0";
    List<dynamic> args = [];
    
    if (startDate != null && endDate != null) {
      query += " AND date >= ? AND date <= ?";
      args.addAll([startDate, endDate]);
    }
    
    var result = await db.rawQuery(query, args);
    return result[0]['total'] != null ? (result[0]['total'] as double) : 0.0;
  }

  Future<List<Map<String, dynamic>>> getMonthlySummary() async {
    final db = await database;
    final String query = '''
      SELECT 
        strftime('%Y-%m', date) as month,
        SUM(CASE WHEN type = 'Income' THEN amount ELSE 0 END) as totalIncome,
        SUM(CASE WHEN type = 'Expense' THEN amount ELSE 0 END) as totalExpense
      FROM transactions 
      WHERE is_deleted = 0 
      GROUP BY month 
      ORDER BY month DESC
    ''';
    return await db.rawQuery(query);
  }

  Future<List<AppTransaction>> searchTransactions(String query) async {
    final db = await database;
    
    // Prioritize exact sender match (1), exact word match in description (2), partial match (3)
    final String sql = '''
      SELECT *,
        CASE 
          WHEN from_sender COLLATE NOCASE = ? THEN 1
          WHEN description COLLATE NOCASE LIKE ? THEN 2
          ELSE 3
        END as match_priority
      FROM transactions
      WHERE is_deleted = 0 AND (
        from_sender COLLATE NOCASE LIKE ? OR
        description COLLATE NOCASE LIKE ? OR
        vendor_or_website COLLATE NOCASE LIKE ? OR
        notes COLLATE NOCASE LIKE ?
      )
      ORDER BY match_priority ASC, date DESC, time DESC
    ''';
    
    final exactSender = query.trim();
    final exactWordDesc = '% ${query.trim()} %';
    final partialQuery = '%${query.trim()}%';
    
    final List<Map<String, dynamic>> maps = await db.rawQuery(
      sql, 
      [exactSender, exactWordDesc, partialQuery, partialQuery, partialQuery, partialQuery]
    );
    
    return List.generate(maps.length, (i) {
      return AppTransaction.fromMap(maps[i]);
    });
  }

  Future<int> updateTransaction(AppTransaction transaction) async {
    final db = await database;
    return await db.update(
      'transactions',
      transaction.toMap(),
      where: 'id = ?',
      whereArgs: [transaction.id],
    );
  }

  Future<int> deleteTransaction(int id) async {
    final db = await database;
    return await db.update(
      'transactions',
      {'is_deleted': 1},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> restoreTransaction(int id) async {
    final db = await database;
    return await db.update(
      'transactions',
      {'is_deleted': 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<List<AppTransaction>> getDeletedTransactions() async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'transactions',
      where: 'is_deleted = ?',
      whereArgs: [1],
      orderBy: 'date DESC, time DESC',
    );
    return List.generate(maps.length, (i) {
      return AppTransaction.fromMap(maps[i]);
    });
  }

  // --- Custom Senders Methods ---
  Future<int> insertCustomSender(String senderName) async {
    final db = await database;
    try {
      return await db.insert('custom_senders', {'sender_name': senderName});
    } catch (e) {
      // Ignore unique constraint exceptions
      return -1;
    }
  }

  Future<List<String>> getCustomSenders() async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query('custom_senders');
    return List.generate(maps.length, (i) => maps[i]['sender_name'] as String);
  }

  Future<int> deleteCustomSender(String senderName) async {
    final db = await database;
    return await db.delete('custom_senders', where: 'sender_name = ?', whereArgs: [senderName]);
  }
}
