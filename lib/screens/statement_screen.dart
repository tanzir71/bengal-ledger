import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../data/models.dart';
import '../files/statement_export.dart';
import '../ledger/reports.dart';
import '../ledger/totals.dart';
import '../widgets/parts.dart';

enum StatementPeriod { thisMonth, threeMonths, year, custom }

enum StatementFormat { pdf, csv }

/// Hands a finished file to the phone: its name, its bytes and what it is.
typedef StatementFileSink = Future<bool> Function(
  String name,
  Uint8List bytes,
  String mimeType,
);

/// Screen 16: Statement. The dates, the format, page one as the file will
/// open, two switches, and the two ways out: save to the phone, or share.
class StatementScreen extends StatefulWidget {
  final LedgerStore store;
  final StatementPeriod initialPeriod;

  /// Where "Save to phone" sends the file. Left out, it is the phone's own
  /// save dialog. It answers false when the user backs out.
  final StatementFileSink? saveFile;

  /// Where "Share" sends the file. Left out, it is the phone's share sheet.
  final StatementFileSink? shareFile;

  const StatementScreen({
    super.key,
    required this.store,
    this.initialPeriod = StatementPeriod.thisMonth,
    this.saveFile,
    this.shareFile,
  });

  @override
  State<StatementScreen> createState() => _StatementScreenState();
}

class _StatementScreenState extends State<StatementScreen> {
  late StatementPeriod _period;
  StatementFormat _format = StatementFormat.pdf;
  bool _hideNumbers = true;
  bool _includeMessages = false;
  bool _busy = false;
  DateTimeRange? _custom;

  @override
  void initState() {
    super.initState();
    _period = widget.initialPeriod;
  }

  DateTime get _today {
    final now = widget.store.now;
    return DateTime(now.year, now.month, now.day);
  }

  ({DateTime from, DateTime to}) _range() {
    final today = _today;
    switch (_period) {
      case StatementPeriod.thisMonth:
        return (from: DateTime(today.year, today.month, 1), to: today);
      case StatementPeriod.threeMonths:
        return (from: DateTime(today.year, today.month - 2, 1), to: today);
      case StatementPeriod.year:
        final fy = ReportsEngine.fiscalYearRange(
          yearStartsMonth: widget.store.primaryPack.yearStartsMonth,
          asOf: today,
        );
        return (from: fy.from, to: today);
      case StatementPeriod.custom:
        final c = _custom;
        if (c == null) {
          return (from: DateTime(today.year, today.month, 1), to: today);
        }
        return (
          from: DateTime(c.start.year, c.start.month, c.start.day),
          to: DateTime(c.end.year, c.end.month, c.end.day),
        );
    }
  }

  /// "1 to 22 December 2026", and longer forms when the months or the years
  /// differ.
  String _rangeWords(DateTime from, DateTime to) {
    final s = widget.store.strings;
    final bn = s.isBangla;
    String n(int v) => LedgerFormat.digits('$v', bangla: bn);
    String month(DateTime d) => LedgerFormat.monthFull(d.month, bangla: bn);
    if (from.year == to.year && from.month == to.month) {
      return s.format('stm_range_month', {
        'from': n(from.day),
        'to': n(to.day),
        'month': month(to),
        'year': n(to.year),
      });
    }
    if (from.year == to.year) {
      return s.format('stm_range_year', {
        'from': '${n(from.day)} ${month(from)}',
        'to': '${n(to.day)} ${month(to)}',
        'year': n(to.year),
      });
    }
    return s.format('stm_range_years', {
      'from': '${n(from.day)} ${month(from)} ${n(from.year)}',
      'to': '${n(to.day)} ${month(to)} ${n(to.year)}',
    });
  }

  StatementDocument _buildDoc() {
    final store = widget.store;
    final s = store.strings;
    final range = _range();
    final accounts = store.accounts
        .where((a) => a.id != null)
        .map((a) => AccountInfo(
              id: a.id!,
              name: a.name,
              type: a.type,
              currency: a.currency,
              state: a.state,
              openingMinor: a.openingMinor,
              openingAtMs: a.openingAt,
              purse: a.purse,
              balanceStepMinor: a.balanceStepMinor,
            ))
        .toList();
    final entries = store.entries
        .where((e) => e.id != null)
        .map((e) => EntryRecord(
              id: e.id!,
              kind: e.kind,
              amountMinor: e.amountMinor,
              feeMinor: e.feeMinor,
              currency: e.currency,
              accountId: e.accountId,
              toAccountId: e.toAccountId,
              personId: e.personId,
              party: e.party,
              category: e.category,
              occurredAtMs: e.occurredAt,
              reference: e.reference,
              source: e.source,
              purse: e.purse,
            ))
        .toList();
    final printed = store.messages
        .where((m) =>
            m.id != null &&
            m.accountId != null &&
            m.statedBalanceMinor != null)
        .map((m) => BalanceMessageRecord(
              id: m.id!,
              accountId: m.accountId!,
              receivedAtMs: m.receivedAt,
              statedBalanceMinor: m.statedBalanceMinor!,
              state: m.state,
            ))
        .toList();

    final report = ReportsEngine.cashFlow(
      accounts: accounts,
      entries: entries,
      printedMessages: printed,
      entryIdsByMessage: store.entryIdsByMessage,
      checks: store.computedChecks,
      from: range.from,
      to: range.to,
      currency: store.primaryPack.currency,
      purseFilter: store.purseFilter,
    );

    final accById = <int, Account>{
      for (final a in store.accounts)
        if (a.id != null) a.id!: a,
    };
    final bodies = <int, String>{};
    if (_includeMessages) {
      for (final e in store.filteredEntries) {
        if (e.id == null) continue;
        final msgs = store.messagesForEntry(e.id!);
        if (msgs.isNotEmpty) {
          bodies[e.id!] = msgs.map((m) => m.body).join(' / ');
        }
      }
    }

    return StatementExporter.buildDocument(
      report: report,
      entries: store.filteredEntries,
      accountsById: accById,
      pack: store.primaryPack,
      periodLabel: _rangeWords(range.from, range.to),
      hideNumbers: _hideNumbers,
      strings: s,
      scopeLabel: store.purseFilter == 'all'
          ? s.t('all_accounts')
          : s.t('purse_${store.purseFilter}'),
      partyLabel: store.partyLabel,
      accountLabel: store.accountLabel,
      messagesByEntry: bodies,
      includeMessages: _includeMessages,
    );
  }

  String _fileName() {
    final range = _range();
    String iso(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
    final ext = _format == StatementFormat.pdf ? 'pdf' : 'csv';
    return 'bengal-ledger-statement-${iso(range.from)}-to-${iso(range.to)}.$ext';
  }

  /// The file as bytes. The PDF is drawn by Android. Nothing is written to
  /// storage until the user picks where it goes.
  Future<Uint8List?> _fileBytes(StatementDocument doc) async {
    final store = widget.store;
    if (_format == StatementFormat.csv) {
      return Uint8List.fromList(utf8.encode(StatementExporter.toCsv(
        doc,
        pack: store.primaryPack,
        strings: store.strings,
      )));
    }
    return StatementExporter.pdfBytes(
      doc: doc,
      pack: store.primaryPack,
      banglaDigits: store.strings.isBangla,
      strings: store.strings,
    );
  }

  Future<void> _send(StatementDocument doc, {required bool share}) async {
    if (_busy) return;
    final s = widget.store.strings;
    final messenger = ScaffoldMessenger.of(context);
    void say(String line) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(line)));

    setState(() => _busy = true);
    try {
      final bytes = await _fileBytes(doc);
      if (bytes == null) {
        say(s.t('stm_not_saved'));
        return;
      }
      final name = _fileName();
      final mime =
          _format == StatementFormat.pdf ? 'application/pdf' : 'text/csv';
      if (share) {
        final sink = widget.shareFile ?? _shareWithPhone;
        await sink(name, bytes, mime);
      } else {
        final sink = widget.saveFile ?? _saveWithPhone;
        final saved = await sink(name, bytes, mime);
        if (saved) say(s.t('stm_saved_said'));
      }
    } catch (_) {
      say(s.t('stm_not_saved'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static Future<bool> _saveWithPhone(
    String name,
    Uint8List bytes,
    String mimeType,
  ) async {
    final saved = await FilePicker.saveFile(
      fileName: name,
      bytes: bytes,
      mimeType: mimeType,
    );
    return saved != null;
  }

  static Future<bool> _shareWithPhone(
    String name,
    Uint8List bytes,
    String mimeType,
  ) async {
    await SharePlus.instance.share(ShareParams(
      files: [XFile.fromData(bytes, mimeType: mimeType)],
      fileNameOverrides: [name],
    ));
    return true;
  }

  Future<void> _pickDates() async {
    final today = _today;
    var first = DateTime(today.year - 1, today.month, 1);
    for (final e in widget.store.entries) {
      final d = DateTime.fromMillisecondsSinceEpoch(e.occurredAt);
      if (d.isBefore(first)) first = DateTime(d.year, d.month, d.day);
    }
    final picked = await showDateRangePicker(
      context: context,
      firstDate: first,
      lastDate: today,
      initialDateRange: _custom ??
          DateTimeRange(
            start: DateTime(today.year, today.month, 1),
            end: today,
          ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _custom = picked;
      _period = StatementPeriod.custom;
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final s = store.strings;
    final bn = s.isBangla;
    final pack = store.primaryPack;

    final doc = _buildDoc();
    final page = StatementExporter.pageOne(
      doc,
      pack: pack,
      strings: s,
      banglaDigits: bn,
    );

    // The country's own year, by its first and last month: "July to June".
    final yearStart = pack.yearStartsMonth;
    final yearEnd = yearStart == 1 ? 12 : yearStart - 1;

    return Scaffold(
      appBar: LedgerCloseBar(
        back: true,
        title: s.t('statement'),
        closeLabel: s.t('back'),
      ),
      bottomNavigationBar: BottomActions(
        even: true,
        quietLabel: s.t('stm_save_to_phone'),
        onQuiet: _busy ? null : () => _send(doc, share: false),
        primaryLabel: s.t('stm_share'),
        onPrimary: _busy ? null : () => _send(doc, share: true),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          LedgerTokens.sidePadding,
          0,
          LedgerTokens.sidePadding,
          LedgerTokens.space20,
        ),
        children: [
          ChipGroup(
            children: [
              LedgerChip(
                label: LedgerFormat.monthFull(_today.month, bangla: bn),
                selected: _period == StatementPeriod.thisMonth,
                onTap: () =>
                    setState(() => _period = StatementPeriod.thisMonth),
              ),
              LedgerChip(
                label: s.t('stm_last_3_months'),
                selected: _period == StatementPeriod.threeMonths,
                onTap: () =>
                    setState(() => _period = StatementPeriod.threeMonths),
              ),
              LedgerChip(
                label: s.format('stm_year_chip', {
                  'from': LedgerFormat.monthFull(yearStart, bangla: bn),
                  'to': LedgerFormat.monthFull(yearEnd, bangla: bn),
                }),
                selected: _period == StatementPeriod.year,
                onTap: () => setState(() => _period = StatementPeriod.year),
              ),
              LedgerChip(
                label: s.t('stm_other_dates'),
                selected: _period == StatementPeriod.custom,
                onTap: _pickDates,
              ),
            ],
          ),
          ChipGroup(
            children: [
              LedgerChip(
                label: s.t('pdf'),
                selected: _format == StatementFormat.pdf,
                onTap: () => setState(() => _format = StatementFormat.pdf),
              ),
              LedgerChip(
                label: s.t('spreadsheet'),
                selected: _format == StatementFormat.csv,
                onTap: () => setState(() => _format = StatementFormat.csv),
              ),
            ],
          ),
          const SizedBox(height: LedgerTokens.space8),
          Semantics(
            container: true,
            label: s.t('stm_preview'),
            child: _PageOne(page: page),
          ),
          const SizedBox(height: LedgerTokens.space20),
          LedgerSwitchRow(
            title: s.t('hide_numbers'),
            value: _hideNumbers,
            onChanged: (v) => setState(() => _hideNumbers = v),
          ),
          LedgerSwitchRow(
            title: s.t('stm_include_messages'),
            value: _includeMessages,
            onChanged: (v) => setState(() => _includeMessages = v),
          ),
        ],
      ),
    );
  }
}

/// Page one of the statement, drawn from the same description the file is
/// written from.
class _PageOne extends StatelessWidget {
  final StatementPageOne page;

  const _PageOne({required this.page});

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: p.surface,
        border: Border.all(color: p.line),
        borderRadius: BorderRadius.circular(LedgerTokens.radiusPanel),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const BrandMark(size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  page.period,
                  style: LedgerTokens.smallStrong(p.ink),
                ),
              ),
              const SizedBox(width: LedgerTokens.space8),
              Text(page.scope, style: LedgerTokens.small(p.ink2)),
            ],
          ),
          const SizedBox(height: LedgerTokens.space12),
          for (final row in page.rows)
            Container(
              constraints: const BoxConstraints(minHeight: 29),
              decoration: BoxDecoration(
                border: row.strong
                    ? null
                    : Border(bottom: BorderSide(color: p.line)),
              ),
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      row.label,
                      style: row.strong
                          ? LedgerTokens.smallStrong(p.ink)
                          : LedgerTokens.small(p.ink),
                    ),
                  ),
                  const SizedBox(width: LedgerTokens.space12),
                  Text(
                    row.value,
                    style: row.strong
                        ? LedgerTokens.smallStrong(p.ink)
                        : LedgerTokens.small(p.ink),
                  ),
                ],
              ),
            ),
          const SizedBox(height: LedgerTokens.space8),
          Text(page.follow, style: LedgerTokens.label(p.ink2)),
        ],
      ),
    );
  }
}
