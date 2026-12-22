import 'package:csv/csv.dart';
import 'package:flutter/services.dart';
import '../app/format.dart';
import '../app/strings.dart';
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

  /// The text of the message behind the entry, when the statement includes
  /// the original messages.
  final String message;

  /// The amount with its direction: more than zero came in, less went out,
  /// and null is money that moved between the user's own accounts.
  final int? signedMinor;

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
    this.message = '',
    this.signedMinor,
  });
}

class StatementDocument {
  final String title;
  final String periodLabel;

  /// Whose money the statement covers: "All accounts", or a part of them.
  final String scopeLabel;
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
    this.scopeLabel = '',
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

/// One line of page one: a name, its amount, and whether it is the closing
/// line.
class StatementRow {
  final String label;
  final String value;

  /// The amount as a spreadsheet takes it: no grouping, a plain minus.
  final String plainValue;
  final bool strong;

  const StatementRow({
    required this.label,
    required this.value,
    required this.plainValue,
    this.strong = false,
  });
}

/// Page one of a statement. The preview on screen 16 draws exactly this, and
/// both files open with exactly this, so the two cannot differ.
class StatementPageOne {
  final String title;
  final String period;
  final String scope;
  final List<StatementRow> rows;
  final String follow;

  const StatementPageOne({
    required this.title,
    required this.period,
    required this.scope,
    required this.rows,
    required this.follow,
  });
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

  /// Builds the statement. With [strings] the kinds, the categories and the
  /// title are written in the user's language. [partyLabel] and
  /// [accountLabel] word a name the way the screens do. [messagesByEntry]
  /// holds the text of the messages behind each entry, used only when
  /// [includeMessages] is on.
  static StatementDocument buildDocument({
    required CashFlowReport report,
    required List<LedgerEntry> entries,
    required Map<int, Account> accountsById,
    required CountryPack pack,
    required String periodLabel,
    bool hideNumbers = true,
    bool includeNotes = false,
    AppStrings? strings,
    String? scopeLabel,
    String Function(String? party)? partyLabel,
    String Function(Account account)? accountLabel,
    Map<int, String> messagesByEntry = const {},
    bool includeMessages = false,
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
      final party = partyLabel == null ? (e.party ?? '') : partyLabel(e.party);
      final account = acc == null
          ? ''
          : (accountLabel == null ? acc.name : accountLabel(acc));
      final int? signed = switch (e.kind) {
        EntryKind.income ||
        EntryKind.refund ||
        EntryKind.paidBack ||
        EntryKind.borrowed =>
          e.amountMinor,
        EntryKind.move => null,
        _ => -e.amountMinor,
      };
      lines.add(StatementLine(
        date: dateStr,
        party: maskSensitive(party, hideNumbers: hideNumbers),
        category:
            strings == null ? (e.category ?? '') : strings.category(e.category),
        account: maskSensitive(account, hideNumbers: hideNumbers),
        kind: strings == null ? e.kind : strings.t('kind_${e.kind}'),
        amount: MoneyMinor.formatPlain(e.amountMinor),
        fee: MoneyMinor.formatPlain(e.feeMinor),
        reference: maskSensitive(e.reference ?? '', hideNumbers: hideNumbers),
        note: includeNotes ? (e.note ?? '') : '',
        message: includeMessages && e.id != null
            ? maskSensitive(
                messagesByEntry[e.id!] ?? '',
                hideNumbers: hideNumbers,
              )
            : '',
        signedMinor: signed,
      ));
    }

    return StatementDocument(
      title: strings?.t('stm_file_title') ?? 'Bengal Ledger statement',
      periodLabel: periodLabel,
      scopeLabel: scopeLabel ?? strings?.t('all_accounts') ?? 'All accounts',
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

  /// Page one: the dates, whose money, and the sum from the opening balance
  /// to the closing one. A line that is zero is left out, except the two
  /// balances, money in and spending.
  static StatementPageOne pageOne(
    StatementDocument doc, {
    required CountryPack pack,
    AppStrings strings = const AppStrings('en'),
    bool banglaDigits = false,
  }) {
    StatementRow row(
      String key,
      int minor, {
      bool signed = false,
      bool strong = false,
    }) =>
        StatementRow(
          label: strings.t(key),
          value: LedgerFormat.money(
            minor,
            pack: pack,
            signed: signed,
            banglaDigits: banglaDigits,
          ),
          plainValue: MoneyMinor.formatPlain(minor),
          strong: strong,
        );

    final count = doc.lines.length;
    return StatementPageOne(
      title: doc.title,
      period: doc.periodLabel,
      scope: doc.scopeLabel,
      rows: [
        row('opening_balance', doc.openingMinor),
        row('stm_money_in', doc.inMinor),
        if (doc.paidBackMinor != 0) row('stm_paid_back', doc.paidBackMinor),
        row('stm_spent', -doc.spentMinor, signed: true),
        if (doc.savedMinor != 0)
          row('stm_saved', -doc.savedMinor, signed: true),
        if (doc.lentMinor != 0) row('stm_lent', -doc.lentMinor, signed: true),
        if (doc.notExplainedMinor != 0)
          row('not_explained', doc.notExplainedMinor, signed: true),
        row('closing_balance', doc.closingMinor, strong: true),
      ],
      follow: count == 0
          ? strings.t('stm_follow_none')
          : count == 1
              ? strings.t('stm_follow_one')
              : strings.format('stm_follow_many', {
                  'count': LedgerFormat.digits('$count', bangla: banglaDigits),
                }),
    );
  }

  /// The spreadsheet: page one, then a row for each entry. UTF-8 with a byte
  /// order mark, and no cell that a spreadsheet would run as a formula.
  static String toCsv(
    StatementDocument doc, {
    required CountryPack pack,
    AppStrings strings = const AppStrings('en'),
  }) {
    final page = pageOne(doc, pack: pack, strings: strings);
    final withNotes = doc.lines.any((l) => l.note.isNotEmpty);
    final withMessages = doc.lines.any((l) => l.message.isNotEmpty);
    final rows = <List<String>>[
      [safeCsvCell(page.title)],
      [safeCsvCell(page.period), safeCsvCell(page.scope), doc.currency],
      for (final r in page.rows) [safeCsvCell(r.label), r.plainValue],
      [safeCsvCell(page.follow)],
      [],
      [
        strings.t('stm_col_date'),
        strings.t('stm_col_who'),
        strings.t('stm_col_for'),
        strings.t('stm_col_account'),
        strings.t('stm_col_kind'),
        strings.t('stm_col_amount'),
        strings.t('stm_col_charge'),
        strings.t('stm_col_reference'),
        if (withNotes) strings.t('stm_col_note'),
        if (withMessages) strings.t('stm_col_message'),
      ],
      for (final l in doc.lines)
        [
          l.date,
          safeCsvCell(l.party),
          safeCsvCell(l.category),
          safeCsvCell(l.account),
          safeCsvCell(l.kind),
          l.amount,
          l.fee,
          safeCsvCell(l.reference),
          if (withNotes) safeCsvCell(l.note),
          if (withMessages) safeCsvCell(l.message),
        ],
    ];
    final csvBody = const ListToCsvConverter().convert(rows);
    return '\uFEFF$csvBody';
  }

  /// The lines of the PDF, in order. A tab splits a line into a left part and
  /// a part set against the right edge. Page one comes first.
  static List<String> buildPdfLines(
    StatementDocument doc, {
    required CountryPack pack,
    bool banglaDigits = false,
    AppStrings strings = const AppStrings('en'),
  }) {
    final page = pageOne(
      doc,
      pack: pack,
      strings: strings,
      banglaDigits: banglaDigits,
    );
    String amount(StatementLine l) {
      final signed = l.signedMinor;
      if (signed == null) {
        return LedgerFormat.money(
          MoneyMinor.parse(l.amount),
          pack: pack,
          banglaDigits: banglaDigits,
        );
      }
      return LedgerFormat.money(
        signed,
        pack: pack,
        signed: true,
        plusForPositive: true,
        banglaDigits: banglaDigits,
      );
    }

    return <String>[
      page.title,
      '${page.period}\t${page.scope}',
      for (final r in page.rows) '${r.label}\t${r.value}',
      page.follow,
      if (doc.lines.isNotEmpty) '',
      for (final l in doc.lines) ...[
        '${[
          LedgerFormat.digits(l.date, bangla: banglaDigits),
          if (l.party.isNotEmpty) l.party,
          if (l.category.isNotEmpty) l.category,
          if (l.account.isNotEmpty) l.account,
          l.kind,
          if (l.note.isNotEmpty) '(${l.note})',
        ].join('  ')}\t${amount(l)}',
        if (l.message.isNotEmpty) '    ${l.message}',
      ],
    ];
  }

  /// The numbers of the lines the PDF draws in the heavier weight: the
  /// closing balance.
  static List<int> strongPdfLines(StatementPageOne page) => [
        for (var i = 0; i < page.rows.length; i++)
          if (page.rows[i].strong) i + 2,
      ];

  /// The PDF as bytes, drawn by Android. Nothing is written to storage: the
  /// screen hands the bytes to the save dialog or the share sheet.
  static Future<Uint8List?> pdfBytes({
    required StatementDocument doc,
    required CountryPack pack,
    bool banglaDigits = false,
    AppStrings strings = const AppStrings('en'),
  }) {
    return _pdfChannel.invokeMethod<Uint8List>('renderPdfBytes', {
      'title': doc.title,
      'lines': buildPdfLines(
        doc,
        pack: pack,
        banglaDigits: banglaDigits,
        strings: strings,
      ),
      'strong': strongPdfLines(
        pageOne(doc, pack: pack, strings: strings, banglaDigits: banglaDigits),
      ),
      'pageLabel': strings.t('stm_page'),
      'banglaDigits': banglaDigits,
    });
  }
}
