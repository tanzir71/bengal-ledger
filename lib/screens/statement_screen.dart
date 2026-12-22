import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../data/models.dart';
import '../files/statement_export.dart';
import '../ledger/reports.dart';
import '../ledger/totals.dart';
import '../widgets/parts.dart';

enum StatementPeriod { thisMonth, lastMonth, threeMonths, year }

enum StatementFormat { pdf, csv }

/// Screen 16: Statement — period, format, live preview of page one (built from
/// the exact export generator), and switches for hiding numbers & including notes.
class StatementScreen extends StatefulWidget {
  final LedgerStore store;
  final StatementPeriod initialPeriod;

  const StatementScreen({
    super.key,
    required this.store,
    this.initialPeriod = StatementPeriod.thisMonth,
  });

  @override
  State<StatementScreen> createState() => _StatementScreenState();
}

class _StatementScreenState extends State<StatementScreen> {
  late StatementPeriod _period;
  StatementFormat _format = StatementFormat.pdf;
  bool _hideNumbers = true;
  bool _includeNotes = false;
  bool _exporting = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _period = widget.initialPeriod;
  }

  ({DateTime from, DateTime to, String label}) _resolveRange() {
    final now = widget.store.now;
    switch (_period) {
      case StatementPeriod.thisMonth:
        return (
          from: DateTime(now.year, now.month, 1),
          to: DateTime(now.year, now.month, now.day),
          label: LedgerFormat.monthYear(now, bangla: widget.store.strings.isBangla),
        );
      case StatementPeriod.lastMonth:
        final prev = DateTime(now.year, now.month - 1, 1);
        final lastDay = DateTime(prev.year, prev.month + 1, 0);
        return (
          from: prev,
          to: lastDay,
          label: LedgerFormat.monthYear(prev, bangla: widget.store.strings.isBangla),
        );
      case StatementPeriod.threeMonths:
        final start = DateTime(now.year, now.month - 2, 1);
        return (
          from: start,
          to: DateTime(now.year, now.month, now.day),
          label: 'Last 3 months',
        );
      case StatementPeriod.year:
        final fy = ReportsEngine.fiscalYearRange(
          yearStartsMonth: widget.store.primaryPack.yearStartsMonth,
          asOf: now,
        );
        return (
          from: fy.from,
          to: DateTime(now.year, now.month, now.day),
          label: fy.label,
        );
    }
  }

  StatementDocument _buildDoc() {
    final store = widget.store;
    final range = _resolveRange();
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

    return StatementExporter.buildDocument(
      report: report,
      entries: store.entries,
      accountsById: accById,
      pack: store.primaryPack,
      periodLabel: range.label,
      hideNumbers: _hideNumbers,
      includeNotes: _includeNotes,
    );
  }

  Future<void> _export(StatementDocument doc) async {
    setState(() {
      _exporting = true;
      _statusMessage = null;
    });
    try {
      final dir = await getApplicationDocumentsDirectory();
      final safeLabel = doc.periodLabel
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '_');
      if (_format == StatementFormat.csv) {
        final csv = StatementExporter.toCsv(doc, pack: widget.store.primaryPack);
        final file = File('${dir.path}/statement_$safeLabel.csv');
        await file.writeAsString(csv);
        if (mounted) {
          setState(() => _statusMessage = 'Saved ${file.path}');
        }
      } else {
        final outPath = '${dir.path}/statement_$safeLabel.pdf';
        final file = await StatementExporter.writePdfViaKotlin(
          doc: doc,
          pack: widget.store.primaryPack,
          outputPath: outPath,
          banglaDigits: widget.store.strings.isBangla,
        );
        if (mounted) {
          setState(() => _statusMessage =
              file != null ? 'Saved ${file.path}' : 'PDF export unavailable here.');
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _statusMessage = 'Could not save statement: $e');
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = widget.store.strings;
    final doc = _buildDoc();
    final previewLines = StatementExporter.buildPdfLines(
      doc,
      pack: widget.store.primaryPack,
      banglaDigits: s.isBangla,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(s.t('statement'), style: LedgerTokens.title(p.ink)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          LedgerTokens.space20,
          LedgerTokens.space12,
          LedgerTokens.space20,
          LedgerTokens.space28,
        ),
        children: [
          Text('Period', style: LedgerTokens.label(p.ink3)),
          const SizedBox(height: LedgerTokens.space8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              LedgerChip(
                label: s.t('this_month'),
                selected: _period == StatementPeriod.thisMonth,
                onTap: () => setState(() => _period = StatementPeriod.thisMonth),
              ),
              LedgerChip(
                label: 'Last month',
                selected: _period == StatementPeriod.lastMonth,
                onTap: () => setState(() => _period = StatementPeriod.lastMonth),
              ),
              LedgerChip(
                label: s.t('range_3m'),
                selected: _period == StatementPeriod.threeMonths,
                onTap: () =>
                    setState(() => _period = StatementPeriod.threeMonths),
              ),
              LedgerChip(
                label: s.t('year'),
                selected: _period == StatementPeriod.year,
                onTap: () => setState(() => _period = StatementPeriod.year),
              ),
            ],
          ),
          const SizedBox(height: LedgerTokens.space16),
          Text('Format', style: LedgerTokens.label(p.ink3)),
          const SizedBox(height: LedgerTokens.space8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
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
          const SizedBox(height: LedgerTokens.space16),
          Text('Preview', style: LedgerTokens.label(p.ink3)),
          const SizedBox(height: LedgerTokens.space8),
          Container(
            padding: const EdgeInsets.all(LedgerTokens.space16),
            decoration: BoxDecoration(
              color: p.surface,
              border: Border.all(color: p.lineStrong),
              borderRadius: BorderRadius.circular(LedgerTokens.radiusPanel),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final line in previewLines.take(16))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      line,
                      style: line == doc.title
                          ? LedgerTokens.strong(p.ink)
                          : LedgerTokens.small(p.ink2),
                    ),
                  ),
                if (previewLines.length > 16)
                  Text(
                    '… ${previewLines.length - 16} more lines',
                    style: LedgerTokens.label(p.ink3),
                  ),
              ],
            ),
          ),
          const SizedBox(height: LedgerTokens.space16),
          LedgerSwitchRow(
            title: s.t('hide_numbers'),
            value: _hideNumbers,
            onChanged: (v) => setState(() => _hideNumbers = v),
          ),
          LedgerSwitchRow(
            title: s.t('include_notes'),
            value: _includeNotes,
            onChanged: (v) => setState(() => _includeNotes = v),
          ),
          const SizedBox(height: LedgerTokens.space16),
          if (_statusMessage != null) ...[
            Text(_statusMessage!, style: LedgerTokens.small(p.inColor)),
            const SizedBox(height: LedgerTokens.space12),
          ],
          LedgerButton(
            label: _exporting
                ? 'Saving…'
                : _format == StatementFormat.pdf
                    ? 'Save ${s.t('pdf')}'
                    : 'Save ${s.t('spreadsheet')}',
            expand: true,
            onPressed: _exporting ? null : () => _export(doc),
          ),
        ],
      ),
    );
  }
}
