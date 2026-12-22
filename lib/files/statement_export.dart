import 'dart:io';
import 'package:csv/csv.dart';
import 'package:flutter/services.dart';
import '../app/format.dart';
import '../data/models.dart';
import '../ledger/reports.dart';
import '../parsing/models.dart';

class StatementLine {
  final String date;
  final String party;
  final String category;
  final String account;
  final String kind;
  final String amount;
  final String fee;
  final String reference;
  final String note;

  const StatementLine({
    required this.date,
    required this.party,
    required this.category,
    required this.account,
    required this.kind,
    required this.amount,
    required this.fee,
    required this.reference,
    required this.note,
  });
}

class StatementDocument {
  final String title;
  final String periodLabel;
  final String currency;
  final int openingMinor;
  final int inMinor;
  final int spentMinor;
  final int savedMinor;
  final int lentMinor;
  final int paidBackMinor;
  final int notExplainedMinor;
  final int closingMinor;
  final List<StatementLine> lines;

  const StatementDocument({
    required this.title,
    required this.periodLabel,
    required this.currency,
    required this.openingMinor,
    required this.inMinor,
    required this.spentMinor,
    required this.savedMinor,
    required this.lentMinor,
    required this.paidBackMinor,
    required this.notExplainedMinor,
    required this.closingMinor,
    required this.lines,
  });

  int get reconciledClosingMinor =>
      openingMinor +
      inMinor +
      paidBackMinor -
      spentMinor -
      savedMinor -
      lentMinor +
      notExplainedMinor;
}

class StatementExporter {
  static const MethodChannel _pdfChannel = MethodChannel('bengalledger/pdf');

  /// Protects spreadsheet cells against CSV formula injection (=, +, -, @).
  static String safeCsvCell(String value) {
    if (value.isEmpty) return value;
    final first = value[0];
    if (first == '=' || first == '+' || first == '-' || first == '@') {
      return "'$value";
    }
    return value;
  }

  /// Masks account and phone numbers when `hideNumbers` is on.
  static String maskSensitive(String value, {required bool hideNumbers}) {
    if (!hideNumbers || value.isEmpty) return value;
    return value.replaceAllMapped(
      RegExp(r'\b(\d{2,4})[\d*xX]{3,}(\d{2,4})\b'),
      (m) => '****${m.group(2)}',
    );
  }

  static StatementDocument buildDocument({
    required CashFlowReport report,
    required List<LedgerEntry> entries,
    required Map<int, Account> accountsById,
    required CountryPack pack,
    required String periodLabel,
    bool hideNumbers = true,
    bool includeNotes = false,
  }) {
    final fromMs =
        DateTime(report.from.year, report.from.month, report.from.day)
            .millisecondsSinceEpoch;
    final toMs = DateTime(
      report.to.year,
      report.to.month,
      report.to.day,
      23,
      59,
      59,
      999,
    ).millisecondsSinceEpoch;

    final inRange = entries
        .where((e) =>
            e.currency == pack.currency &&
            e.occurredAt >= fromMs &&
            e.occurredAt <= toMs)
        .toList()
      ..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));

    final lines = <StatementLine>[];
    for (final e in inRange) {
      final dt = DateTime.fromMillisecondsSinceEpoch(e.occurredAt);
      final dateStr =
          '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
      final acc = e.accountId != null ? accountsById[e.accountId!] : null;
      lines.add(StatementLine(
        date: dateStr,
        party: maskSensitive(e.party ?? '', hideNumbers: hideNumbers),
        category: e.category ?? '',
        account: maskSensitive(acc?.name ?? '', hideNumbers: hideNumbers),
        kind: e.kind,
        amount: MoneyMinor.formatPlain(e.amountMinor),
        fee: MoneyMinor.formatPlain(e.feeMinor),
        reference: maskSensitive(e.reference ?? '', hideNumbers: hideNumbers),
        note: includeNotes ? (e.note ?? '') : '',
      ));
    }

    return StatementDocument(
      title: 'Bengal Ledger statement',
      periodLabel: periodLabel,
      currency: pack.currency,
      openingMinor: report.openingMinor,
      inMinor: report.inMinor,
      spentMinor: report.spentMinor,
      savedMinor: report.savedMinor,
      lentMinor: report.lentMinor,
      paidBackMinor: report.paidBackMinor,
      notExplainedMinor: report.notExplainedMinor,
      closingMinor: report.closingMinor,
      lines: lines,
    );
  }

  /// Generates UTF-8 BOM CSV with formula-injection protection.
  static String toCsv(StatementDocument doc, {required CountryPack pack}) {
    final rows = <List<String>>[
      ['Statement', doc.periodLabel, doc.currency],
      ['Opening balance', MoneyMinor.formatPlain(doc.openingMinor)],
      ['In', MoneyMinor.formatPlain(doc.inMinor)],
      ['Spent', MoneyMinor.formatPlain(doc.spentMinor)],
      ['Saved', MoneyMinor.formatPlain(doc.savedMinor)],
      ['Closing balance', MoneyMinor.formatPlain(doc.closingMinor)],
      [],
      ['Date', 'Party', 'Category', 'Account', 'Kind', 'Amount', 'Charge', 'Reference', 'Note'],
      for (final l in doc.lines)
        [
          l.date,
          safeCsvCell(l.party),
          safeCsvCell(l.category),
          safeCsvCell(l.account),
          l.kind,
          l.amount,
          l.fee,
          safeCsvCell(l.reference),
          safeCsvCell(l.note),
        ],
    ];
    final csvBody = const ListToCsvConverter().convert(rows);
    return '\uFEFF$csvBody';
  }

  /// Builds the structured plain-text lines passed to Android's `PdfDocument` + `StaticLayout`
  /// channel (and shown in Screen 16 live preview so preview == PDF file!).
  static List<String> buildPdfLines(
    StatementDocument doc, {
    required CountryPack pack,
    bool banglaDigits = false,
  }) {
    String fmt(int m, {bool signed = false}) => LedgerFormat.money(
          m,
          pack: pack,
          signed: signed,
          banglaDigits: banglaDigits,
        );

    final out = <String>[
      doc.title,
      '${doc.periodLabel} (${doc.currency})',
      'Opening balance: ${fmt(doc.openingMinor)}',
      'In: ${fmt(doc.inMinor)}',
      'Spent: ${fmt(-doc.spentMinor, signed: true)}',
      if (doc.savedMinor != 0) 'Saved: ${fmt(-doc.savedMinor, signed: true)}',
      if (doc.lentMinor != 0) 'Lent: ${fmt(-doc.lentMinor, signed: true)}',
      if (doc.paidBackMinor != 0) 'Paid back: ${fmt(doc.paidBackMinor)}',
      if (doc.notExplainedMinor != 0)
        'Not explained: ${fmt(doc.notExplainedMinor, signed: true)}',
      'Closing balance: ${fmt(doc.closingMinor)}',
      '---',
      for (final l in doc.lines)
        '${l.date}  ${l.party}  ${l.account}  ${l.kind}  ${l.amount}${l.note.isNotEmpty ? '  (${l.note})' : ''}',
    ];
    return out;
  }

  /// Invokes the Kotlin `bengalledger/pdf` channel to write an A4 PDF using
  /// Android's `PdfDocument` + `StaticLayout` with the bundled Bangla font.
  static Future<File?> writePdfViaKotlin({
    required StatementDocument doc,
    required CountryPack pack,
    required String outputPath,
    bool banglaDigits = false,
  }) async {
    final lines = buildPdfLines(doc, pack: pack, banglaDigits: banglaDigits);
    final res = await _pdfChannel.invokeMethod<String>('renderPdf', {
      'title': doc.title,
      'outputPath': outputPath,
      'lines': lines,
    });
    if (res == null || res.isEmpty) return null;
    return File(res);
  }
}
