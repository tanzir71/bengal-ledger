import 'package:csv/csv.dart';
import '../data/fingerprint.dart';
import '../data/models.dart';
import '../data/repositories.dart';
import '../parsing/text_tidy.dart';

class StatementImportException implements Exception {
  final String message;

  /// Why the file was refused, for the screen to say in the user's language:
  /// `no_header`, `no_rows` or `not_read`.
  final String reason;
  const StatementImportException(this.message, {this.reason = 'not_read'});
  @override
  String toString() => message;
}

class StatementColumnMap {
  final String? date;
  final String? details;
  final String? outCol;
  final String? inCol;
  final String? signedAmount;
  final String? charge;
  final String? balance;
  final String? reference;

  const StatementColumnMap({
    this.date,
    this.details,
    this.outCol,
    this.inCol,
    this.signedAmount,
    this.charge,
    this.balance,
    this.reference,
  });

  StatementColumnMap copyWith({
    String? date,
    String? details,
    String? outCol,
    String? inCol,
    String? signedAmount,
    String? charge,
    String? balance,
    String? reference,
  }) =>
      StatementColumnMap(
        date: date ?? this.date,
        details: details ?? this.details,
        outCol: outCol ?? this.outCol,
        inCol: inCol ?? this.inCol,
        signedAmount: signedAmount ?? this.signedAmount,
        charge: charge ?? this.charge,
        balance: balance ?? this.balance,
        reference: reference ?? this.reference,
      );
}

class ParsedStatementRow {
  final int rowIndex;
  final String rawLine;
  final int occurredAtMs;
  final bool hasTime;
  final String kind;
  final int amountMinor;
  final int feeMinor;
  final int? balanceMinor;
  final String party;
  final String? reference;
  final bool isDuplicate;

  const ParsedStatementRow({
    required this.rowIndex,
    required this.rawLine,
    required this.occurredAtMs,
    required this.hasTime,
    required this.kind,
    required this.amountMinor,
    required this.feeMinor,
    this.balanceMinor,
    required this.party,
    this.reference,
    required this.isDuplicate,
  });
}

class StatementImportAnalysis {
  final String fileName;
  final List<String> headers;
  final StatementColumnMap columns;
  final int totalRows;
  final int alreadyInLedger;
  final List<ParsedStatementRow> newRows;
  final List<int> unclearRowNumbers;
  final DateTime? minDate;
  final DateTime? maxDate;

  const StatementImportAnalysis({
    required this.fileName,
    required this.headers,
    required this.columns,
    required this.totalRows,
    required this.alreadyInLedger,
    required this.newRows,
    required this.unclearRowNumbers,
    this.minDate,
    this.maxDate,
  });
}

/// CSV statement import analyzer and committer (04-reading-messages.md Part two).
class StatementImportService {
  static final _leadingPartyPrefixes = RegExp(
    r'^(?:Payment|Purchase|Paid\s+to|Transfer\s+to|Transfer\s+from)\s+',
    caseSensitive: false,
  );

  /// Guesses column roles from the header row. Throws [StatementImportException]
  /// when the file has no header row.
  static StatementColumnMap guessColumns(List<String> headers) {
    if (headers.isEmpty) {
      throw const StatementImportException(
        'This file is empty. Export a CSV statement with column headers.',
        reason: 'no_rows',
      );
    }

    // Refuse headerless files: at least 2 cells must contain alphabetic header words
    // (and must not look like ISO dates or pure numbers).
    int headerLike = 0;
    for (final h in headers) {
      final t = h.trim();
      if (t.isEmpty) continue;
      final isDateOrNum =
          RegExp(r'^[\d\s\-/:.,+\p{Sc}]+$', unicode: true).hasMatch(t);
      if (!isDateOrNum && RegExp(r'[A-Za-z]{2,}').hasMatch(t)) {
        headerLike++;
      }
    }
    if (headerLike < 2) {
      throw const StatementImportException(
        'This file has no header row. Export a CSV with column names first.',
        reason: 'no_header',
      );
    }

    String? findCol(List<RegExp> patterns, {Set<String> exclude = const {}}) {
      for (final p in patterns) {
        for (final h in headers) {
          if (exclude.contains(h)) continue;
          if (p.hasMatch(h.trim().toLowerCase())) return h;
        }
      }
      return null;
    }

    final used = <String>{};
    final date = findCol([
      RegExp(r'^date'),
      RegExp(r'time|posted|txn.*date'),
    ]);
    if (date != null) used.add(date);

    final details = findCol([
      RegExp(r'^details?$|^description$|^narration$|^particulars?$|^memo$|^merchant$'),
      RegExp(r'detail|desc|narr|party|what'),
    ], exclude: used);
    if (details != null) used.add(details);

    final outCol = findCol([
      RegExp(r'^out$|^debit$|^withdrawal$|^money\s*out$|^dr$|^paid\s*out$'),
      RegExp(r'debit|withdraw|out'),
    ], exclude: used);
    if (outCol != null) used.add(outCol);

    final inCol = findCol([
      RegExp(r'^in$|^credit$|^deposit$|^money\s*in$|^cr$|^paid\s*in$'),
      RegExp(r'credit|deposit|\bin\b'),
    ], exclude: used);
    if (inCol != null) used.add(inCol);

    final signedAmount = (outCol == null && inCol == null)
        ? findCol([RegExp(r'^amount$|^value$'), RegExp(r'amount')], exclude: used)
        : null;
    if (signedAmount != null) used.add(signedAmount);

    final charge = findCol([
      RegExp(r'^charge$|^fee$|^commission$'),
      RegExp(r'charge|fee'),
    ], exclude: used);
    if (charge != null) used.add(charge);

    final balance = findCol([
      RegExp(r'^balance$|^bal$|^running\s*bal'),
      RegExp(r'bal'),
    ], exclude: used);
    if (balance != null) used.add(balance);

    final reference = findCol([
      RegExp(r'^reference$|^ref$|^trx\s*id$|^txn\s*id$|^receipt$'),
      RegExp(r'ref|trx|txn'),
    ], exclude: used);

    return StatementColumnMap(
      date: date,
      details: details,
      outCol: outCol,
      inCol: inCol,
      signedAmount: signedAmount,
      charge: charge,
      balance: balance,
      reference: reference,
    );
  }

  /// Parses [csvText] against existing entries on [account] without modifying DB.
  static StatementImportAnalysis analyzeCsv({
    required String fileName,
    required String csvText,
    required Account account,
    required List<LedgerEntry> existingEntries,
    required List<LedgerMessage> existingMessages,
    StatementColumnMap? columnOverride,
  }) {
    final cleanedCsv = csvText.startsWith('\uFEFF') ? csvText.substring(1) : csvText;
    final table = const CsvToListConverter(
      eol: '\n',
      shouldParseNumbers: false,
    ).convert(cleanedCsv.replaceAll('\r\n', '\n').replaceAll('\r', '\n'));

    final nonEmpty = table
        .where((row) => row.any((cell) => cell.toString().trim().isNotEmpty))
        .toList();
    if (nonEmpty.length < 2) {
      throw const StatementImportException(
        'This file has no header row or no data rows.',
        reason: 'no_rows',
      );
    }

    final headers = nonEmpty.first.map((e) => e.toString().trim()).toList();
    final colMap = columnOverride ?? guessColumns(headers);

    int colIdx(String? name) => name == null ? -1 : headers.indexOf(name);
    final iDate = colIdx(colMap.date);
    final iDetails = colIdx(colMap.details);
    final iOut = colIdx(colMap.outCol);
    final iIn = colIdx(colMap.inCol);
    final iSigned = colIdx(colMap.signedAmount);
    final iCharge = colIdx(colMap.charge);
    final iBal = colIdx(colMap.balance);
    final iRef = colIdx(colMap.reference);

    final accEntries = existingEntries
        .where((e) => e.accountId == account.id || e.toAccountId == account.id)
        .toList();
    final accRefs = <String>{
      for (final e in accEntries)
        if (e.reference != null && e.reference!.trim().isNotEmpty)
          e.reference!.trim().toUpperCase(),
    };
    final accMsgBalByDay = <String, Set<int>>{};
    for (final m in existingMessages) {
      if (m.accountId == account.id && m.statedBalanceMinor != null) {
        final dt = DateTime.fromMillisecondsSinceEpoch(m.receivedAt);
        final key = '${dt.year}-${dt.month}-${dt.day}';
        accMsgBalByDay.putIfAbsent(key, () => <int>{}).add(m.statedBalanceMinor!);
      }
    }

    final newRows = <ParsedStatementRow>[];
    final unclear = <int>[];
    int already = 0;
    DateTime? minD;
    DateTime? maxD;

    String cell(List<dynamic> row, int idx) =>
        (idx >= 0 && idx < row.length) ? row[idx].toString().trim() : '';

    for (int r = 1; r < nonEmpty.length; r++) {
      final row = nonEmpty[r];
      final dateStr = cell(row, iDate);
      final detailsStr = cell(row, iDetails);
      final outStr = cell(row, iOut);
      final inStr = cell(row, iIn);
      final signedStr = cell(row, iSigned);
      final chargeStr = cell(row, iCharge);
      final balStr = cell(row, iBal);
      final refStr = cell(row, iRef);

      final parsedDate = _parseDate(dateStr);
      if (parsedDate == null) {
        unclear.add(r);
        continue;
      }

      int? amountMinor;
      bool isOut = true;

      final outAmt = outStr.isNotEmpty ? parseAmountMinor(outStr) : null;
      final inAmt = inStr.isNotEmpty ? parseAmountMinor(inStr) : null;
      if (outAmt != null && outAmt > 0) {
        amountMinor = outAmt;
        isOut = true;
      } else if (inAmt != null && inAmt > 0) {
        amountMinor = inAmt;
        isOut = false;
      } else if (signedStr.isNotEmpty) {
        final neg = signedStr.startsWith('-') || signedStr.startsWith('\u2212');
        final abs = parseAmountMinor(signedStr.replaceFirst(RegExp(r'^[-+\u2212]'), ''));
        if (abs != null && abs > 0) {
          amountMinor = abs;
          isOut = neg;
        }
      }

      if (amountMinor == null) {
        unclear.add(r);
        continue;
      }

      final feeMinor = chargeStr.isNotEmpty ? (parseAmountMinor(chargeStr) ?? 0) : 0;
      final balMinor = balStr.isNotEmpty ? parseAmountMinor(balStr) : null;
      final ref = refStr.isNotEmpty ? refStr : null;

      final dt = parsedDate.dateTime;
      if (minD == null || dt.isBefore(minD)) minD = dt;
      if (maxD == null || dt.isAfter(maxD)) maxD = dt;

      // Duplicate check:
      // 1. Same reference on account
      bool isDup = false;
      if (ref != null && accRefs.contains(ref.toUpperCase())) {
        isDup = true;
      }
      // 2. No reference: same amount & direction within 2 minutes
      if (!isDup && parsedDate.hasTime) {
        final ts = dt.millisecondsSinceEpoch;
        for (final e in accEntries) {
          final eOut = e.kind == EntryKind.spend ||
              e.kind == EntryKind.saving ||
              e.kind == EntryKind.lent ||
              e.kind == EntryKind.repaid ||
              (e.kind == EntryKind.move && e.accountId == account.id);
          if (e.amountMinor == amountMinor &&
              eOut == isOut &&
              (e.occurredAt - ts).abs() <= 2 * 60 * 1000) {
            isDup = true;
            break;
          }
        }
      }
      // 3. Date-only: same day & same balance after
      if (!isDup && !parsedDate.hasTime && balMinor != null) {
        final key = '${dt.year}-${dt.month}-${dt.day}';
        if (accMsgBalByDay[key]?.contains(balMinor) == true) {
          isDup = true;
        }
      }

      if (isDup) {
        already++;
        continue;
      }

      final kind = _inferKind(detailsStr, isOut: isOut);
      final party = _cleanParty(detailsStr);
      final rawLine = row.map((e) => e.toString()).join(',');

      newRows.add(ParsedStatementRow(
        rowIndex: r,
        rawLine: rawLine,
        occurredAtMs: dt.millisecondsSinceEpoch,
        hasTime: parsedDate.hasTime,
        kind: kind,
        amountMinor: amountMinor,
        feeMinor: feeMinor,
        balanceMinor: balMinor,
        party: party,
        reference: ref,
        isDuplicate: false,
      ));
    }

    return StatementImportAnalysis(
      fileName: fileName,
      headers: headers,
      columns: colMap,
      totalRows: nonEmpty.length - 1,
      alreadyInLedger: already,
      newRows: newRows,
      unclearRowNumbers: unclear,
      minDate: minD,
      maxDate: maxD,
    );
  }

  /// Commits [analysis.newRows] into [repos] as `origin = statement` messages
  /// and `source = statement` entries. Returns number of entries inserted.
  static Future<int> commitImport({
    required LedgerRepositories repos,
    required Account account,
    required StatementImportAnalysis analysis,
    required int nowMs,
  }) async {
    int inserted = 0;
    for (final row in analysis.newRows) {
      final fp = nonInboxFingerprint(
        origin: MessageOrigin.statement,
        body: '${account.id}|${row.rawLine}',
      );
      if (await repos.messages.existsByFingerprint(fp)) continue;

      final msgId = await repos.messages.insert(LedgerMessage(
        fingerprint: fp,
        sender: account.name,
        body: row.rawLine,
        receivedAt: row.occurredAtMs,
        state: MessageState.booked,
        origin: MessageOrigin.statement,
        layout: 'statement_csv',
        statedBalanceMinor: row.balanceMinor,
        accountId: account.id,
      ));

      await repos.entries.insert(
        LedgerEntry(
          kind: row.kind,
          amountMinor: row.amountMinor,
          feeMinor: row.feeMinor,
          currency: account.currency,
          accountId: account.id,
          party: row.party,
          occurredAt: row.occurredAtMs,
          reference: row.reference,
          source: EntrySource.statement,
          purse: account.purse,
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
        messageIds: [msgId],
      );
      inserted++;
    }
    return inserted;
  }

  static String _inferKind(String details, {required bool isOut}) {
    final lower = details.toLowerCase();
    if (lower.contains('cashback') || lower.contains('refund') || lower.contains('reversal')) {
      return EntryKind.refund;
    }
    if (lower.contains('cash out') ||
        lower.contains('cash in') ||
        lower.contains('deposit from') ||
        lower.contains('own account')) {
      return EntryKind.move;
    }
    if (lower.contains('dps') || lower.contains('saving')) {
      return EntryKind.saving;
    }
    return isOut ? EntryKind.spend : EntryKind.income;
  }

  static String _cleanParty(String details) {
    final stripped = details.trim().replaceFirst(_leadingPartyPrefixes, '').trim();
    return stripped.isEmpty ? details.trim() : stripped;
  }

  static ({DateTime dateTime, bool hasTime})? _parseDate(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return null;

    // 1. YYYY-MM-DD HH:mm(:ss)?
    var m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})[T\s](\d{2}):(\d{2})(?::(\d{2}))?$')
        .firstMatch(t);
    if (m != null) {
      return (
        dateTime: DateTime(
          int.parse(m.group(1)!),
          int.parse(m.group(2)!),
          int.parse(m.group(3)!),
          int.parse(m.group(4)!),
          int.parse(m.group(5)!),
          int.tryParse(m.group(6) ?? '0') ?? 0,
        ),
        hasTime: true,
      );
    }

    // 2. YYYY-MM-DD
    m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(t);
    if (m != null) {
      return (
        dateTime: DateTime(
          int.parse(m.group(1)!),
          int.parse(m.group(2)!),
          int.parse(m.group(3)!),
        ),
        hasTime: false,
      );
    }

    // 3. DD/MM/YYYY HH:mm
    m = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})\s+(\d{1,2}):(\d{2})$').firstMatch(t);
    if (m != null) {
      return (
        dateTime: DateTime(
          int.parse(m.group(3)!),
          int.parse(m.group(2)!),
          int.parse(m.group(1)!),
          int.parse(m.group(4)!),
          int.parse(m.group(5)!),
        ),
        hasTime: true,
      );
    }

    // 4. DD/MM/YYYY
    m = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(t);
    if (m != null) {
      return (
        dateTime: DateTime(
          int.parse(m.group(3)!),
          int.parse(m.group(2)!),
          int.parse(m.group(1)!),
        ),
        hasTime: false,
      );
    }

    return null;
  }
}
