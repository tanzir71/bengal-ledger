import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../data/models.dart';
import '../files/statement_import.dart';
import '../widgets/parts.dart';

/// Screen 27: Bring in a statement — column picker, duplicate/new/unclear counts,
/// list of new entries, gap-closing indicator, and commit button.
class StatementImportScreen extends StatefulWidget {
  final LedgerStore store;
  final Account account;
  final String fileName;
  final String csvText;

  const StatementImportScreen({
    super.key,
    required this.store,
    required this.account,
    required this.fileName,
    required this.csvText,
  });

  @override
  State<StatementImportScreen> createState() => _StatementImportScreenState();
}

class _StatementImportScreenState extends State<StatementImportScreen> {
  StatementColumnMap? _overrideMap;
  bool _committing = false;
  String? _error;

  StatementImportAnalysis? _analyze() {
    try {
      return StatementImportService.analyzeCsv(
        fileName: widget.fileName,
        csvText: widget.csvText,
        account: widget.account,
        existingEntries: widget.store.entries,
        existingMessages: widget.store.messages,
        columnOverride: _overrideMap,
      );
    } catch (e) {
      _error = '$e';
      return null;
    }
  }

  void _pickColumn(
    BuildContext context,
    String title,
    List<String> headers,
    void Function(String) onPicked,
  ) {
    final p = LedgerPalette.of(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.surface,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(LedgerTokens.space20),
          children: [
            Text(title, style: LedgerTokens.title(p.ink)),
            const SizedBox(height: LedgerTokens.space12),
            for (final h in headers)
              ListTile(
                title: Text(h, style: LedgerTokens.body(p.ink)),
                onTap: () {
                  onPicked(h);
                  Navigator.pop(ctx);
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _commit(StatementImportAnalysis analysis) async {
    if (widget.store.repos == null) return;
    setState(() => _committing = true);
    try {
      await StatementImportService.commitImport(
        repos: widget.store.repos!,
        account: widget.account,
        analysis: analysis,
        nowMs: widget.store.now.millisecondsSinceEpoch,
      );
      await widget.store.reload();
      if (mounted) Navigator.of(context).maybePop(true);
    } finally {
      if (mounted) setState(() => _committing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = widget.store.strings;
    final pack = widget.store.primaryPack;
    final bn = s.isBangla;

    final analysis = _analyze();
    if (analysis == null) {
      return Scaffold(
        appBar: AppBar(title: Text(s.t('bring_statement'))),
        body: Padding(
          padding: const EdgeInsets.all(LedgerTokens.space20),
          child: Text(_error ?? 'Could not read statement.', style: LedgerTokens.body(p.alert)),
        ),
      );
    }

    String fmt(int m) => LedgerFormat.money(m, pack: pack, banglaDigits: bn);

    // Check if new rows match an open gap on this account
    final openGaps = widget.store.computedChecks
        .where((c) => c.accountId == widget.account.id && c.state == CheckState.open)
        .toList();
    int? closesGapMinor;
    if (openGaps.isNotEmpty) {
      final sumNewOut = analysis.newRows.fold<int>(
        0,
        (acc, r) => acc + (r.kind == EntryKind.spend ? r.amountMinor + r.feeMinor : 0),
      );
      for (final g in openGaps) {
        if (g.gapMinor == sumNewOut) {
          closesGapMinor = g.gapMinor;
          break;
        }
      }
    }

    final rangeLabel = (analysis.minDate != null && analysis.maxDate != null)
        ? '${analysis.minDate!.day} to ${LedgerFormat.shortDate(analysis.maxDate!, bangla: bn)}'
        : '';

    final colMap = analysis.columns;

    return Scaffold(
      appBar: AppBar(
        title: Text(s.t('bring_statement'), style: LedgerTokens.title(p.ink)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          LedgerTokens.space20,
          LedgerTokens.space8,
          LedgerTokens.space20,
          LedgerTokens.space28,
        ),
        children: [
          Text(
            '${analysis.fileName}, for ${widget.account.name}',
            style: LedgerTokens.label(p.ink3),
          ),
          const SizedBox(height: 4),
          Text(
            '${analysis.totalRows} rows${rangeLabel.isNotEmpty ? ', $rangeLabel' : ''}',
            style: LedgerTokens.title(p.ink),
          ),
          const SizedBox(height: LedgerTokens.space16),
          // Summary panel
          Container(
            padding: const EdgeInsets.all(LedgerTokens.space16),
            decoration: BoxDecoration(
              color: p.surface,
              border: Border.all(color: p.line),
              borderRadius: BorderRadius.circular(LedgerTokens.radiusPanel),
            ),
            child: Column(
              children: [
                _CountRow('Already in your ledger', '${analysis.alreadyInLedger}'),
                _CountRow('New', '${analysis.newRows.length}'),
                _CountRow(
                  'Could not read',
                  '${analysis.unclearRowNumbers.length}',
                  last: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: LedgerTokens.space16),
          Text('Columns in the file', style: LedgerTokens.label(p.ink3)),
          const SizedBox(height: 4),
          _ColRow(
            label: 'Date and time',
            value: colMap.date ?? 'None',
            onTap: () => _pickColumn(
              context,
              'Date and time',
              analysis.headers,
              (h) => setState(() => _overrideMap = colMap.copyWith(date: h)),
            ),
          ),
          _ColRow(
            label: 'What it was',
            value: colMap.details ?? 'None',
            onTap: () => _pickColumn(
              context,
              'What it was',
              analysis.headers,
              (h) => setState(() => _overrideMap = colMap.copyWith(details: h)),
            ),
          ),
          _ColRow(
            label: 'Money out',
            value: colMap.outCol ?? 'None',
            onTap: () => _pickColumn(
              context,
              'Money out',
              analysis.headers,
              (h) => setState(() => _overrideMap = colMap.copyWith(outCol: h)),
            ),
          ),
          _ColRow(
            label: 'Money in',
            value: colMap.inCol ?? 'None',
            onTap: () => _pickColumn(
              context,
              'Money in',
              analysis.headers,
              (h) => setState(() => _overrideMap = colMap.copyWith(inCol: h)),
            ),
          ),
          _ColRow(
            label: 'Charge',
            value: colMap.charge ?? 'None',
            onTap: () => _pickColumn(
              context,
              'Charge',
              analysis.headers,
              (h) => setState(() => _overrideMap = colMap.copyWith(charge: h)),
            ),
          ),
          _ColRow(
            label: 'Balance after',
            value: colMap.balance ?? 'None',
            onTap: () => _pickColumn(
              context,
              'Balance after',
              analysis.headers,
              (h) => setState(() => _overrideMap = colMap.copyWith(balance: h)),
            ),
          ),
          if (analysis.newRows.isNotEmpty) ...[
            const SizedBox(height: LedgerTokens.space16),
            Text('New', style: LedgerTokens.label(p.ink3)),
            for (final r in analysis.newRows)
              EntryRow(
                title: r.party,
                subtitle:
                    '${LedgerFormat.dayDate(DateTime.fromMillisecondsSinceEpoch(r.occurredAtMs), bangla: bn)}, ${LedgerFormat.time12h(DateTime.fromMillisecondsSinceEpoch(r.occurredAtMs), bangla: bn)} · ${widget.account.name}',
                amountText: fmt(r.amountMinor),
                type: r.kind == EntryKind.income || r.kind == EntryKind.refund
                    ? EntryRowType.inFlow
                    : EntryRowType.outFlow,
              ),
          ],
          if (closesGapMinor != null) ...[
            const SizedBox(height: LedgerTokens.space16),
            Row(
              children: [
                Icon(Icons.check_circle_outline, color: p.inColor, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'This closes the ${fmt(closesGapMinor)} gap in ${widget.account.name}',
                    style: LedgerTokens.smallStrong(p.inColor),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: LedgerTokens.space20),
          Row(
            children: [
              Expanded(
                child: LedgerButton(
                  label: s.t('cancel'),
                  kind: LedgerButtonKind.quiet,
                  expand: true,
                  onPressed: () => Navigator.of(context).maybePop(false),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: LedgerButton(
                  label: analysis.newRows.length == 1
                      ? 'Add 1 entry'
                      : 'Add ${analysis.newRows.length} entries',
                  expand: true,
                  onPressed: (_committing || analysis.newRows.isEmpty)
                      ? null
                      : () => _commit(analysis),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CountRow extends StatelessWidget {
  final String label;
  final String value;
  final bool last;
  const _CountRow(this.label, this.value, {this.last = false});

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        border: last ? null : Border(bottom: BorderSide(color: p.line)),
      ),
      child: Row(
        children: [
          Expanded(child: Text(label, style: LedgerTokens.body(p.ink2))),
          Text(value, style: LedgerTokens.strong(p.ink)),
        ],
      ),
    );
  }
}

class _ColRow extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback onTap;
  const _ColRow({required this.label, required this.value, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p.line)),
        ),
        child: Row(
          children: [
            Expanded(child: Text(label, style: LedgerTokens.body(p.ink))),
            Text(value, style: LedgerTokens.small(p.ink2)),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right, color: p.ink3, size: 18),
          ],
        ),
      ),
    );
  }
}
