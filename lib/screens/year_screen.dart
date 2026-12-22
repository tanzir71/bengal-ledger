import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../ledger/reports.dart';
import '../ledger/totals.dart';
import '../widgets/parts.dart';
import 'statement_screen.dart';

/// Screen 29: Year — fiscal year summary (with country's yearStartsMonth),
/// single-column reconciled statement, "Balance on any date" link, tax note,
/// and Spreadsheet/PDF buttons.
class YearScreen extends StatefulWidget {
  final LedgerStore store;
  final VoidCallback? onOpenStatementYear;

  const YearScreen({
    super.key,
    required this.store,
    this.onOpenStatementYear,
  });

  @override
  State<YearScreen> createState() => _YearScreenState();
}

class _YearScreenState extends State<YearScreen> {
  int _yearOffset = 0; // 0 = current fiscal year, -1 = previous fiscal year

  List<AccountInfo> _accountInfos() => widget.store.accounts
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

  List<EntryRecord> _entryRecords() => widget.store.entries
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

  List<BalanceMessageRecord> _printedMessages() => widget.store.messages
      .where((m) =>
          m.id != null && m.accountId != null && m.statedBalanceMinor != null)
      .map((m) => BalanceMessageRecord(
            id: m.id!,
            accountId: m.accountId!,
            receivedAtMs: m.receivedAt,
            statedBalanceMinor: m.statedBalanceMinor!,
            state: m.state,
          ))
      .toList();

  void _openExport() {
    if (widget.onOpenStatementYear != null) {
      widget.onOpenStatementYear!();
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => StatementScreen(
            store: widget.store,
            initialPeriod: StatementPeriod.year,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = widget.store.strings;
    final pack = widget.store.primaryPack;
    final bn = s.isBangla;
    final now = widget.store.now;

    final curFy = ReportsEngine.fiscalYearRange(
      yearStartsMonth: pack.yearStartsMonth,
      asOf: now,
      offsetYears: 0,
    );
    final prevFy = ReportsEngine.fiscalYearRange(
      yearStartsMonth: pack.yearStartsMonth,
      asOf: now,
      offsetYears: -1,
    );
    final chosenFy = _yearOffset == 0 ? curFy : prevFy;
    final asOfEnd = _yearOffset == 0 && now.isBefore(chosenFy.to)
        ? DateTime(now.year, now.month, now.day)
        : chosenFy.to;

    final cf = ReportsEngine.cashFlow(
      accounts: _accountInfos(),
      entries: _entryRecords(),
      printedMessages: _printedMessages(),
      entryIdsByMessage: widget.store.entryIdsByMessage,
      checks: widget.store.computedChecks,
      from: chosenFy.from,
      to: asOfEnd,
      currency: pack.currency,
      purseFilter: widget.store.purseFilter,
    );

    String fmt(int m, {bool signed = false, bool showSign = false}) {
      if (widget.store.hideAmounts) return '••••';
      return LedgerFormat.money(
        m,
        pack: pack,
        signed: signed,
        showSign: showSign,
        banglaDigits: bn,
      );
    }

    final sources = cf.inBySourceMinor.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final fromDateShort = LedgerFormat.shortDate(chosenFy.from, bangla: bn);
    final toDateShort = LedgerFormat.shortDate(asOfEnd, bangla: bn);

    return Scaffold(
      appBar: AppBar(
        title: Text(s.t('year'), style: LedgerTokens.title(p.ink)),
        actions: [
          IconButton(
            tooltip: s.t('statement'),
            icon: Icon(Icons.download_outlined, color: p.ink),
            onPressed: _openExport,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          LedgerTokens.space20,
          LedgerTokens.space8,
          LedgerTokens.space20,
          LedgerTokens.space28,
        ),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              LedgerChip(
                label: curFy.label,
                selected: _yearOffset == 0,
                onTap: () => setState(() => _yearOffset = 0),
              ),
              LedgerChip(
                label: prevFy.label,
                selected: _yearOffset == -1,
                onTap: () => setState(() => _yearOffset = -1),
              ),
            ],
          ),
          const SizedBox(height: LedgerTokens.space20),
          Text(
            'Came in, $fromDateShort to $toDateShort',
            style: LedgerTokens.label(p.ink3),
          ),
          const SizedBox(height: 2),
          Text(
            fmt(cf.inMinor, showSign: true),
            style: LedgerTokens.total(p.ink),
          ),
          const SizedBox(height: LedgerTokens.space20),
          LedgerTableRow(
            label: _yearOffset == 0 ? 'This year so far' : chosenFy.label,
            primaryValue: '',
            kind: LedgerTableRowKind.head,
          ),
          LedgerTableRow(
            label: 'Balance on $fromDateShort ${chosenFy.from.year}',
            primaryValue: fmt(cf.openingMinor),
            kind: LedgerTableRowKind.line,
          ),
          LedgerTableRow(
            label: s.t('came_in'),
            primaryValue: fmt(cf.inMinor),
            kind: LedgerTableRowKind.line,
          ),
          for (final src in sources)
            LedgerTableRow(
              label: src.key,
              primaryValue: fmt(src.value),
              kind: LedgerTableRowKind.sub,
            ),
          if (cf.paidBackMinor != 0)
            LedgerTableRow(
              label: 'Paid back to you',
              primaryValue: fmt(cf.paidBackMinor),
              kind: LedgerTableRowKind.line,
            ),
          LedgerTableRow(
            label: s.t('spent_label'),
            primaryValue: fmt(-cf.spentMinor, signed: true),
            kind: LedgerTableRowKind.line,
          ),
          if (cf.chargesMinor != 0)
            LedgerTableRow(
              label: 'of it, charges',
              primaryValue: fmt(cf.chargesMinor),
              kind: LedgerTableRowKind.sub,
            ),
          if (cf.savedMinor != 0)
            LedgerTableRow(
              label: s.t('saved_label'),
              primaryValue: fmt(-cf.savedMinor, signed: true),
              kind: LedgerTableRowKind.line,
            ),
          if (cf.lentMinor != 0)
            LedgerTableRow(
              label: s.t('kind_lent'),
              primaryValue: fmt(-cf.lentMinor, signed: true),
              kind: LedgerTableRowKind.line,
            ),
          if (cf.notExplainedMinor != 0)
            LedgerTableRow(
              label: s.t('not_explained'),
              primaryValue: fmt(cf.notExplainedMinor, signed: true),
              kind: LedgerTableRowKind.line,
            ),
          LedgerTableRow(
            label: 'Balance on $toDateShort ${asOfEnd.year}',
            primaryValue: fmt(cf.closingMinor),
            kind: LedgerTableRowKind.total,
          ),
          const SizedBox(height: LedgerTokens.space20),
          InkWell(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => BalanceOnDateScreen(store: widget.store),
              ),
            ),
            child: Container(
              constraints: const BoxConstraints(minHeight: 52),
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: p.line),
                  bottom: BorderSide(color: p.line),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.t('balance_on_date'),
                            style: LedgerTokens.strong(p.ink)),
                        Text(s.t('balance_on_date_sub'),
                            style: LedgerTokens.small(p.ink2)),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, color: p.ink3),
                ],
              ),
            ),
          ),
          const SizedBox(height: LedgerTokens.space16),
          Text(s.t('year_tax_note'), style: LedgerTokens.small(p.ink2)),
          const SizedBox(height: LedgerTokens.space20),
          Row(
            children: [
              Expanded(
                child: LedgerButton(
                  label: s.t('spreadsheet'),
                  kind: LedgerButtonKind.quiet,
                  expand: true,
                  onPressed: _openExport,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: LedgerButton(
                  label: s.t('pdf'),
                  expand: true,
                  onPressed: _openExport,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Undrawn Part Two screen: Balance on any date (built from shared parts per 05-design.md).
class BalanceOnDateScreen extends StatefulWidget {
  final LedgerStore store;
  final DateTime? initialDate;

  const BalanceOnDateScreen({
    super.key,
    required this.store,
    this.initialDate,
  });

  @override
  State<BalanceOnDateScreen> createState() => _BalanceOnDateScreenState();
}

class _BalanceOnDateScreenState extends State<BalanceOnDateScreen> {
  late DateTime _date;

  @override
  void initState() {
    super.initState();
    _date = widget.initialDate ?? widget.store.now;
  }

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = widget.store.strings;
    final pack = widget.store.primaryPack;
    final bn = s.isBangla;

    final accounts = widget.store.accounts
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
    final entries = widget.store.entries
        .where((e) => e.id != null)
        .map((e) => EntryRecord(
              id: e.id!,
              kind: e.kind,
              amountMinor: e.amountMinor,
              feeMinor: e.feeMinor,
              currency: e.currency,
              accountId: e.accountId,
              toAccountId: e.toAccountId,
              occurredAtMs: e.occurredAt,
              source: e.source,
            ))
        .toList();
    final printed = widget.store.messages
        .where((m) =>
            m.id != null && m.accountId != null && m.statedBalanceMinor != null)
        .map((m) => BalanceMessageRecord(
              id: m.id!,
              accountId: m.accountId!,
              receivedAtMs: m.receivedAt,
              statedBalanceMinor: m.statedBalanceMinor!,
              state: m.state,
            ))
        .toList();

    final res = ReportsEngine.balanceOnDate(
      accounts: accounts,
      entries: entries,
      printedMessages: printed,
      entryIdsByMessage: widget.store.entryIdsByMessage,
      date: _date,
      currency: pack.currency,
    );

    String fmt(int m, {bool showSign = false}) => widget.store.hideAmounts
        ? '••••'
        : LedgerFormat.money(m, pack: pack, showSign: showSign, banglaDigits: bn);

    return Scaffold(
      appBar: AppBar(
        title: Text(s.t('balance_on_date'), style: LedgerTokens.title(p.ink)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(LedgerTokens.space20),
        children: [
          LedgerButton(
            label:
                '${LedgerFormat.shortDate(_date, bangla: bn)} ${_date.year}',
            kind: LedgerButtonKind.quiet,
            onPressed: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: _date,
                firstDate: DateTime(2020),
                lastDate: widget.store.now,
              );
              if (picked != null) setState(() => _date = picked);
            },
          ),
          const SizedBox(height: LedgerTokens.space20),
          for (final e in res.byAccount.entries)
            AccountRow(
              name: e.key,
              statusLine: 'End of ${LedgerFormat.shortDate(_date, bangla: bn)}',
              balanceText: fmt(e.value),
            ),
          const SizedBox(height: LedgerTokens.space12),
          LedgerTableRow(
            label: s.t('total_balance'),
            primaryValue: fmt(res.totalMinor, showSign: true),
            kind: LedgerTableRowKind.total,
          ),
        ],
      ),
    );
  }
}
