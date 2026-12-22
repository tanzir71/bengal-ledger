import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/strings.dart';
import '../app/tokens.dart';
import '../data/inbox_sync.dart';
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

  /// Why the file was refused, when it was.
  String _refused = 'not_read';

  StatementImportAnalysis? _analyze() {
    _refused = 'not_read';
    try {
      return StatementImportService.analyzeCsv(
        fileName: widget.fileName,
        csvText: widget.csvText,
        account: widget.account,
        existingEntries: widget.store.entries,
        existingMessages: widget.store.messages,
        columnOverride: _overrideMap,
      );
    } on StatementImportException catch (e) {
      // What the file lacks, the screen says in the user's language.
      _refused = e.reason;
      return null;
    } catch (_) {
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
    final store = widget.store;
    final s = store.strings;
    final pack = store.primaryPack;
    final bn = s.isBangla;
    final accountName = store.accountLabel(widget.account);
    final bar = LedgerCloseBar(
      back: true,
      title: s.t('bring_statement'),
      closeLabel: s.t('back'),
    );

    final analysis = _analyze();
    if (analysis == null) {
      return Scaffold(
        appBar: bar,
        body: Padding(
          padding: const EdgeInsets.all(LedgerTokens.space20),
          child: Text(
            s.t(switch (_refused) {
              'no_header' => 'statement_no_header',
              'no_rows' => 'statement_no_rows',
              _ => 'statement_not_read',
            }),
            style: LedgerTokens.body(p.alert),
          ),
        ),
      );
    }

    String fmt(int m) => LedgerFormat.money(m, pack: pack, banglaDigits: bn);
    String count(int n) => LedgerFormat.digits('$n', bangla: bn);

    // Do the new rows explain a gap that is open on this account?
    final openGaps = store.computedChecks
        .where((c) =>
            c.accountId == widget.account.id && c.state == CheckState.open)
        .toList();
    int? closesGapMinor;
    if (openGaps.isNotEmpty) {
      final sumNewOut = analysis.newRows.fold<int>(
        0,
        (acc, r) =>
            acc + (r.kind == EntryKind.spend ? r.amountMinor + r.feeMinor : 0),
      );
      for (final g in openGaps) {
        if (g.gapMinor == sumNewOut) {
          closesGapMinor = g.gapMinor;
          break;
        }
      }
    }

    // "1 to 22 December" inside one month, both dates in full otherwise.
    String rangeLabel = '';
    final from = analysis.minDate;
    final to = analysis.maxDate;
    if (from != null && to != null) {
      String day(DateTime d) => LedgerFormat.digits('${d.day}', bangla: bn);
      String dayMonth(DateTime d) =>
          '${day(d)} ${LedgerFormat.monthFull(d.month, bangla: bn)}';
      final sameMonth = from.year == to.year && from.month == to.month;
      rangeLabel = s.format('days_range', {
        'from': sameMonth ? day(from) : dayMonth(from),
        'to': dayMonth(to),
      });
    }

    final colMap = analysis.columns;
    Widget column(
      String key,
      String? value,
      StatementColumnMap Function(String) take,
    ) =>
        _ColRow(
          label: s.t(key),
          value: value ?? s.t('statement_col_none'),
          onTap: () => _pickColumn(
            context,
            s.t(key),
            analysis.headers,
            (h) => setState(() => _overrideMap = take(h)),
          ),
        );

    return Scaffold(
      appBar: bar,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          LedgerTokens.sidePadding,
          LedgerTokens.space8,
          LedgerTokens.sidePadding,
          LedgerTokens.space20,
        ),
        children: [
          Text(
            s.format('statement_for_account', {
              'file': analysis.fileName,
              'account': accountName,
            }),
            style: LedgerTokens.label(p.ink2),
          ),
          const SizedBox(height: LedgerTokens.space4),
          Text(
            rangeLabel.isEmpty
                ? s.format('statement_rows', {
                    'count': count(analysis.totalRows),
                  })
                : s.format('statement_rows_range', {
                    'count': count(analysis.totalRows),
                    'range': rangeLabel,
                  }),
            style: LedgerTokens.title(p.ink),
          ),
          const SizedBox(height: LedgerTokens.space16),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: LedgerTokens.space12,
            ),
            decoration: BoxDecoration(
              color: p.surface,
              border: Border.all(color: p.line),
              borderRadius: BorderRadius.circular(LedgerTokens.radiusPanel),
            ),
            child: Column(
              children: [
                _CountRow(
                  s.t('statement_already'),
                  count(analysis.alreadyInLedger),
                ),
                _CountRow(
                  s.t('statement_new'),
                  count(analysis.newRows.length),
                ),
                _CountRow(
                  s.t('statement_unread'),
                  count(analysis.unclearRowNumbers.length),
                  last: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: LedgerTokens.space16),
          Text(s.t('statement_columns'), style: LedgerTokens.label(p.ink2)),
          const SizedBox(height: LedgerTokens.space4),
          column('statement_col_date', colMap.date,
              (h) => colMap.copyWith(date: h)),
          column('statement_col_details', colMap.details,
              (h) => colMap.copyWith(details: h)),
          column('statement_col_out', colMap.outCol,
              (h) => colMap.copyWith(outCol: h)),
          column('statement_col_in', colMap.inCol,
              (h) => colMap.copyWith(inCol: h)),
          column('statement_col_charge', colMap.charge,
              (h) => colMap.copyWith(charge: h)),
          column('statement_col_balance', colMap.balance,
              (h) => colMap.copyWith(balance: h)),
          if (analysis.newRows.isNotEmpty) ...[
            const SizedBox(height: LedgerTokens.space16),
            Text(s.t('statement_new'), style: LedgerTokens.label(p.ink2)),
            for (final r in analysis.newRows)
              EntryRow(
                title: store.partyLabel(r.party),
                subtitle:
                    '${LedgerFormat.dayDate(DateTime.fromMillisecondsSinceEpoch(r.occurredAtMs), bangla: bn)}, '
                    '${LedgerFormat.time12h(DateTime.fromMillisecondsSinceEpoch(r.occurredAtMs), bangla: bn)}'
                    ' \u00B7 $accountName',
                amountText: fmt(r.amountMinor),
                type: r.kind == EntryKind.income || r.kind == EntryKind.refund
                    ? EntryRowType.inFlow
                    : EntryRowType.outFlow,
              ),
          ],
          if (closesGapMinor != null) ...[
            const SizedBox(height: LedgerTokens.space12),
            Row(
              children: [
                Icon(Icons.check, color: p.inColor, size: 18),
                const SizedBox(width: LedgerTokens.space8),
                Expanded(
                  child: Text(
                    s.format('statement_closes_gap', {
                      'amount': fmt(closesGapMinor),
                      'account': accountName,
                    }),
                    style: LedgerTokens.strong(p.inColor),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
      bottomNavigationBar: BottomActions(
        quietLabel: s.t('cancel'),
        onQuiet: () => Navigator.of(context).maybePop(false),
        primaryLabel: analysis.newRows.length == 1
            ? s.t('statement_add_one')
            : s.format('statement_add_many', {
                'count': count(analysis.newRows.length),
              }),
        onPrimary: (_committing || analysis.newRows.isEmpty)
            ? null
            : () => _commit(analysis),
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
      constraints: const BoxConstraints(minHeight: 40),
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
            Expanded(child: Text(label, style: LedgerTokens.body(p.ink2))),
            Text(value, style: LedgerTokens.strong(p.ink)),
            const SizedBox(width: LedgerTokens.space8),
            Icon(Icons.expand_more, color: p.ink3, size: 20),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Other ways in
// ---------------------------------------------------------------------

/// The other ways a payment reaches the ledger when the inbox cannot be
/// read: a pasted message, text shared from the messages app, and a
/// statement file.

/// What became of one message that came in by another way, in one line.
String incomingOutcome(AppStrings s, SyncReport report) {
  if (report.readCount == 0) return s.t('incoming_known');
  if (report.notConfirmedCount > 0) return s.t('incoming_held');
  if (report.reviewCount > 0) return s.t('incoming_review');
  if (report.bookedCount > 0) return s.t('incoming_booked');
  return s.t('incoming_not_payment');
}

/// Reads [text] as one message and says what became of it.
Future<SyncReport> takeIncomingText(
  BuildContext context,
  LedgerStore store,
  String text, {
  required String origin,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final report = await store.ingestText(body: text, origin: origin);
  messenger
    ?..clearSnackBars()
    ..showSnackBar(
      SnackBar(content: Text(incomingOutcome(store.strings, report))),
    );
  return report;
}

/// "Paste a message": a sheet with one field.
Future<void> showPasteMessage(BuildContext context, LedgerStore store) async {
  final s = store.strings;
  final p = LedgerPalette.of(context);
  final field = TextEditingController();
  final text = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: p.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(LedgerTokens.radiusSheet),
      ),
    ),
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(
        left: LedgerTokens.sidePadding,
        right: LedgerTokens.sidePadding,
        top: LedgerTokens.space20,
        bottom: MediaQuery.of(ctx).viewInsets.bottom + LedgerTokens.space12,
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.t('paste_message'), style: LedgerTokens.title(p.ink)),
            const SizedBox(height: LedgerTokens.space12),
            TextField(
              controller: field,
              autofocus: true,
              minLines: 4,
              maxLines: 8,
              style: LedgerTokens.body(p.ink),
              decoration: InputDecoration(hintText: s.t('paste_hint')),
            ),
            const SizedBox(height: LedgerTokens.space12),
            Row(
              children: [
                LedgerButton(
                  label: s.t('cancel'),
                  kind: LedgerButtonKind.quiet,
                  onPressed: () => Navigator.pop(ctx),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: LedgerButton(
                    label: s.t('paste_read'),
                    expand: true,
                    onPressed: () => Navigator.pop(ctx, field.text),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  if (text == null || text.trim().isEmpty || !context.mounted) return;
  await takeIncomingText(context, store, text, origin: MessageOrigin.pasted);
}

/// "Bring in a statement": which account, then the file, then screen 27.
Future<void> bringInStatement(BuildContext context, LedgerStore store) async {
  final s = store.strings;
  final p = LedgerPalette.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final accounts = store.activeAccounts
      .where((a) => a.type != AccountType.cash && a.id != null)
      .toList();
  if (accounts.isEmpty) {
    messenger?.showSnackBar(
      SnackBar(content: Text(s.t('statement_no_accounts'))),
    );
    return;
  }

  Account? account = accounts.length == 1 ? accounts.first : null;
  account ??= await showModalBottomSheet<Account>(
    context: context,
    backgroundColor: p.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(LedgerTokens.radiusSheet),
      ),
    ),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          LedgerTokens.sidePadding,
          LedgerTokens.space20,
          LedgerTokens.sidePadding,
          LedgerTokens.space12,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.t('statement_pick_account'),
              style: LedgerTokens.title(p.ink),
            ),
            const SizedBox(height: LedgerTokens.space8),
            for (final a in accounts)
              InkWell(
                onTap: () => Navigator.pop(ctx, a),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 52),
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: p.line)),
                  ),
                  child: Text(a.name, style: LedgerTokens.strong(p.ink)),
                ),
              ),
          ],
        ),
      ),
    ),
  );
  if (account == null || !context.mounted) return;

  final picked = await FilePicker.pickFile(
    dialogTitle: s.t('bring_statement'),
    type: FileType.any,
  );
  if (picked == null || !context.mounted) return;
  String text;
  try {
    text = await picked.xFile.readAsString();
  } catch (_) {
    messenger?.showSnackBar(
      SnackBar(content: Text(s.t('statement_not_read'))),
    );
    return;
  }
  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => StatementImportScreen(
        store: store,
        account: account!,
        fileName: picked.name,
        csvText: text,
      ),
    ),
  );
}
