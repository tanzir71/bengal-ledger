import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../ledger/reports.dart';
import '../ledger/totals.dart';
import '../widgets/ledger_chart.dart';
import '../widgets/parts.dart';

/// Reports page with month picker, Statement action (16), and three tabs:
/// Cash flow (14 / 23 dark), Spending (20), and Trend (21).
class ReportsScreen extends StatefulWidget {
  final LedgerStore store;
  final int initialTab;
  final VoidCallback? onOpenStatement;
  final void Function({String? kind, String? category})? onFilterLedger;
  final VoidCallback? onOpenYear;

  const ReportsScreen({
    super.key,
    required this.store,
    this.initialTab = 0,
    this.onOpenStatement,
    this.onFilterLedger,
    this.onOpenYear,
  });

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  late int _tabIndex;
  late DateTime _selectedMonth;

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTab;
    final n = widget.store.now;
    _selectedMonth = DateTime(n.year, n.month, 1);
  }

  List<AccountInfo> _accountInfos() {
    return widget.store.accounts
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
  }

  List<EntryRecord> _entryRecords() {
    return widget.store.entries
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
  }

  List<BalanceMessageRecord> _printedMessages() {
    return widget.store.messages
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
  }

  DateTime _periodEndForMonth(DateTime monthStart) {
    final now = widget.store.now;
    if (monthStart.year == now.year && monthStart.month == now.month) {
      return DateTime(now.year, now.month, now.day);
    }
    return DateTime(monthStart.year, monthStart.month + 1, 0);
  }

  void _stepMonth(int delta) {
    final next = DateTime(_selectedMonth.year, _selectedMonth.month + delta, 1);
    final now = widget.store.now;
    final currentMonthStart = DateTime(now.year, now.month, 1);
    if (next.isAfter(currentMonthStart)) return;
    setState(() => _selectedMonth = next);
  }

  String _fmt(int minor, {bool signed = false, bool withSymbol = false}) {
    if (widget.store.hideAmounts) return '••••';
    return LedgerFormat.money(
      minor,
      pack: widget.store.primaryPack,
      signed: signed,
      showSign: withSymbol,
      banglaDigits: widget.store.strings.isBangla,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = widget.store.strings;
    final pack = widget.store.primaryPack;
    final now = widget.store.now;
    final accounts = _accountInfos();
    final entries = _entryRecords();
    final printed = _printedMessages();
    final checks = widget.store.computedChecks;
    final entryIdsByMsg = widget.store.entryIdsByMessage;
    final purse = widget.store.purseFilter;

    final from = _selectedMonth;
    final to = _periodEndForMonth(_selectedMonth);
    final prevRange = ReportsEngine.sameDaysLastMonthRange(to);

    final currentCf = ReportsEngine.cashFlow(
      accounts: accounts,
      entries: entries,
      printedMessages: printed,
      entryIdsByMessage: entryIdsByMsg,
      checks: checks,
      from: from,
      to: to,
      currency: pack.currency,
      purseFilter: purse,
    );

    final prevCf = ReportsEngine.cashFlow(
      accounts: accounts,
      entries: entries,
      printedMessages: printed,
      entryIdsByMessage: entryIdsByMsg,
      checks: checks,
      from: prevRange.from,
      to: prevRange.to,
      currency: pack.currency,
      purseFilter: purse,
    );

    final spending = ReportsEngine.spending(
      current: currentCf,
      previousSameDays: prevCf,
      entries: entries,
      currency: pack.currency,
      purseFilter: purse,
    );

    final trend = ReportsEngine.trend(
      accounts: accounts,
      entries: entries,
      printedMessages: printed,
      entryIdsByMessage: entryIdsByMsg,
      checks: checks,
      now: now,
      currency: pack.currency,
      purseFilter: purse,
    );

    final monthLabel = LedgerFormat.monthYear(
      _selectedMonth,
      bangla: s.isBangla,
    );
    final isCurrentMonth =
        _selectedMonth.year == now.year && _selectedMonth.month == now.month;

    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              LedgerTokens.space20,
              LedgerTokens.space8,
              LedgerTokens.space8,
              0,
            ),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Previous month',
                  onPressed: () => _stepMonth(-1),
                  icon: Icon(Icons.chevron_left, color: p.ink),
                ),
                Expanded(
                  child: Text(
                    monthLabel,
                    textAlign: TextAlign.center,
                    style: LedgerTokens.title(p.ink),
                  ),
                ),
                IconButton(
                  tooltip: 'Next month',
                  onPressed: isCurrentMonth ? null : () => _stepMonth(1),
                  icon: Icon(
                    Icons.chevron_right,
                    color: isCurrentMonth ? p.ink3 : p.ink,
                  ),
                ),
                IconButton(
                  tooltip: s.t('statement'),
                  onPressed: widget.onOpenStatement,
                  icon: Icon(Icons.download_outlined, color: p.ink),
                ),
              ],
            ),
          ),
          if (widget.store.hasWorkItems)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                LedgerTokens.space20,
                LedgerTokens.space4,
                LedgerTokens.space20,
                LedgerTokens.space4,
              ),
              child: Wrap(
                spacing: 8,
                children: [
                  LedgerChip(
                    label: s.t('purse_all'),
                    selected: purse == 'all',
                    onTap: () => widget.store.setPurseFilter('all'),
                  ),
                  LedgerChip(
                    label: s.t('purse_personal'),
                    selected: purse == 'personal',
                    onTap: () => widget.store.setPurseFilter('personal'),
                  ),
                  LedgerChip(
                    label: s.t('purse_work'),
                    selected: purse == 'work',
                    onTap: () => widget.store.setPurseFilter('work'),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: LedgerTokens.space20),
            child: PageTabs(
              tabs: [
                s.t('tab_cash_flow'),
                s.t('tab_spending'),
                s.t('tab_trend'),
              ],
              index: _tabIndex,
              onChanged: (i) => setState(() => _tabIndex = i),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                LedgerTokens.space20,
                LedgerTokens.space16,
                LedgerTokens.space20,
                LedgerTokens.space28,
              ),
              children: [
                if (_tabIndex == 0)
                  _buildCashFlowTab(context, currentCf, prevCf),
                if (_tabIndex == 1)
                  _buildSpendingTab(context, spending),
                if (_tabIndex == 2)
                  _buildTrendTab(context, trend, entries),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCashFlowTab(
    BuildContext context,
    CashFlowReport cur,
    CashFlowReport prev,
  ) {
    final p = LedgerPalette.of(context);
    final s = widget.store.strings;

    final shareText = cur.shareLeftPercent == null
        ? '—'
        : '${LedgerFormat.digits(cur.shareLeftPercent!.toStringAsFixed(1), bangla: s.isBangla)}%';

    // Bridge: Opening -> In -> Spent -> Saved -> Other -> Closing
    final openV = cur.openingMinor / 100.0;
    final afterIn = (cur.openingMinor + cur.inMinor) / 100.0;
    final afterSpent = (cur.openingMinor + cur.inMinor - cur.spentMinor) / 100.0;
    final afterSaved =
        (cur.openingMinor + cur.inMinor - cur.spentMinor - cur.savedMinor) / 100.0;
    final closeV = cur.closingMinor / 100.0;
    final otherDelta = closeV - afterSaved;

    final bridgeBars = <BridgeBar>[
      BridgeBar(label: 'Open', start: 0, end: openV, isTotal: true),
      BridgeBar(
        label: s.t('in_label'),
        start: openV,
        end: afterIn,
        isPositive: true,
      ),
      BridgeBar(
        label: s.t('spent_label'),
        start: afterIn,
        end: afterSpent,
        isPositive: false,
      ),
      if (cur.savedMinor != 0)
        BridgeBar(
          label: s.t('saved_label'),
          start: afterSpent,
          end: afterSaved,
          isPositive: false,
        ),
      if (otherDelta.abs() >= 0.01)
        BridgeBar(
          label: s.t('group_other'),
          start: afterSaved,
          end: closeV,
          isPositive: otherDelta >= 0,
        ),
      BridgeBar(label: 'Close', start: 0, end: closeV, isTotal: true),
    ];

    // Up to 4 income sources
    final incomeSources = cur.inBySourceMinor.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final topSources = incomeSources.take(4).toList();

    final curMonthCol = LedgerFormat.shortMonthDay(cur.to, bangla: s.isBangla);
    final prevMonthCol = LedgerFormat.shortMonthDay(prev.to, bangla: s.isBangla);

    bool showRow(int a, int b) => a != 0 || b != 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(s.t('closing_balance'), style: LedgerTokens.label(p.ink3)),
        const SizedBox(height: 2),
        Text(
          _fmt(cur.closingMinor, withSymbol: true),
          style: LedgerTokens.total(p.ink),
        ),
        const SizedBox(height: 4),
        Text(
          '${s.t('share_left')}: $shareText',
          style: LedgerTokens.small(p.ink2),
        ),
        const SizedBox(height: LedgerTokens.space16),
        LedgerChart.bridge(
          bridgeBars: bridgeBars,
          semanticsLabel:
              'Bridge from opening balance ${_fmt(cur.openingMinor)} to closing balance ${_fmt(cur.closingMinor)}',
        ),
        const SizedBox(height: LedgerTokens.space16),
        LedgerTableRow(
          label: s.t('statement'),
          primaryValue: curMonthCol,
          compareValue: prevMonthCol,
          kind: LedgerTableRowKind.head,
        ),
        LedgerTableRow(
          label: s.t('opening_balance'),
          primaryValue: _fmt(cur.openingMinor),
          compareValue: _fmt(prev.openingMinor),
          kind: LedgerTableRowKind.line,
        ),
        if (showRow(cur.inMinor, prev.inMinor)) ...[
          LedgerTableRow(
            label: s.t('came_in'),
            primaryValue: _fmt(cur.inMinor),
            compareValue: _fmt(prev.inMinor),
            kind: LedgerTableRowKind.line,
            onTap: () => widget.onFilterLedger?.call(kind: 'income'),
          ),
          for (final src in topSources)
            LedgerTableRow(
              label: src.key,
              primaryValue: _fmt(src.value),
              compareValue: _fmt(prev.inBySourceMinor[src.key] ?? 0),
              kind: LedgerTableRowKind.sub,
            ),
        ],
        if (showRow(cur.paidBackMinor, prev.paidBackMinor))
          LedgerTableRow(
            label: s.t('kind_paid_back'),
            primaryValue: _fmt(cur.paidBackMinor),
            compareValue: _fmt(prev.paidBackMinor),
            kind: LedgerTableRowKind.line,
            onTap: () => widget.onFilterLedger?.call(kind: 'paid_back'),
          ),
        if (showRow(cur.borrowedIntoAccountMinor, prev.borrowedIntoAccountMinor))
          LedgerTableRow(
            label: s.t('kind_borrowed'),
            primaryValue: _fmt(cur.borrowedIntoAccountMinor),
            compareValue: _fmt(prev.borrowedIntoAccountMinor),
            kind: LedgerTableRowKind.line,
            onTap: () => widget.onFilterLedger?.call(kind: 'borrowed'),
          ),
        if (showRow(cur.spentMinor, prev.spentMinor)) ...[
          LedgerTableRow(
            label: s.t('spent_label'),
            primaryValue: _fmt(-cur.spentMinor, signed: true),
            compareValue: _fmt(-prev.spentMinor, signed: true),
            kind: LedgerTableRowKind.line,
            onTap: () => widget.onFilterLedger?.call(kind: 'spend'),
          ),
          if (showRow(cur.chargesMinor, prev.chargesMinor))
            LedgerTableRow(
              label: s.t('charges_label'),
              primaryValue: _fmt(cur.chargesMinor),
              compareValue: _fmt(prev.chargesMinor),
              kind: LedgerTableRowKind.sub,
            ),
        ],
        if (showRow(cur.savedMinor, prev.savedMinor))
          LedgerTableRow(
            label: s.t('saved_label'),
            primaryValue: _fmt(-cur.savedMinor, signed: true),
            compareValue: _fmt(-prev.savedMinor, signed: true),
            kind: LedgerTableRowKind.line,
            onTap: () => widget.onFilterLedger?.call(kind: 'saving'),
          ),
        if (showRow(cur.lentMinor, prev.lentMinor))
          LedgerTableRow(
            label: s.t('kind_lent'),
            primaryValue: _fmt(-cur.lentMinor, signed: true),
            compareValue: _fmt(-prev.lentMinor, signed: true),
            kind: LedgerTableRowKind.line,
            onTap: () => widget.onFilterLedger?.call(kind: 'lent'),
          ),
        if (showRow(cur.repaidMinor, prev.repaidMinor))
          LedgerTableRow(
            label: s.t('kind_repaid'),
            primaryValue: _fmt(-cur.repaidMinor, signed: true),
            compareValue: _fmt(-prev.repaidMinor, signed: true),
            kind: LedgerTableRowKind.line,
            onTap: () => widget.onFilterLedger?.call(kind: 'repaid'),
          ),
        if (showRow(cur.notExplainedMinor, prev.notExplainedMinor))
          LedgerTableRow(
            label: s.t('not_explained'),
            primaryValue: _fmt(cur.notExplainedMinor, signed: true),
            compareValue: _fmt(prev.notExplainedMinor, signed: true),
            kind: LedgerTableRowKind.line,
          ),
        LedgerTableRow(
          label: s.t('closing_balance'),
          primaryValue: _fmt(cur.closingMinor),
          compareValue: _fmt(prev.closingMinor),
          kind: LedgerTableRowKind.total,
        ),
      ],
    );
  }

  Widget _buildSpendingTab(BuildContext context, SpendingReport sp) {
    final p = LedgerPalette.of(context);
    final s = widget.store.strings;
    final diff = sp.spentMinor - sp.lastMonthSameDaysSpentMinor;

    final thisPoints = <ChartPoint>[
      for (int i = 0; i < sp.dailyCumulativeThisMonth.length; i++)
        ChartPoint(
          label: '${i + 1}',
          value: sp.dailyCumulativeThisMonth[i] / 100.0,
        ),
    ];
    final lastPoints = <ChartPoint>[
      for (int i = 0; i < sp.dailyCumulativeLastMonth.length; i++)
        ChartPoint(
          label: '${i + 1}',
          value: sp.dailyCumulativeLastMonth[i] / 100.0,
        ),
    ];

    final maxGroup = sp.groupsMinor.values.fold<int>(
      1,
      (m, v) => math.max(m, v.abs()),
    );

    final groupKeys = const [
      ('Fixed', 'group_fixed'),
      ('Everyday', 'group_everyday'),
      ('Other', 'group_other'),
    ];

    final sortedCats = sp.categoriesMinor.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(s.t('spent_label'), style: LedgerTokens.label(p.ink3)),
        const SizedBox(height: 2),
        Text(
          _fmt(sp.spentMinor, withSymbol: true),
          style: LedgerTokens.total(p.ink),
        ),
        const SizedBox(height: 4),
        Text(
          '${_fmt(diff, signed: true)} vs ${s.t('same_days_last_month').toLowerCase()}',
          style: LedgerTokens.small(p.ink2),
        ),
        const SizedBox(height: LedgerTokens.space16),
        LedgerChart.steppedLine(
          points: thisPoints,
          comparePoints: lastPoints,
          semanticsLabel:
              'Daily cumulative spending this month compared with last month',
        ),
        const SizedBox(height: LedgerTokens.space16),
        SectionHead(title: s.t('tab_spending')),
        for (final (key, strKey) in groupKeys)
          SizeBarRow(
            label: s.t(strKey),
            fraction: (sp.groupsMinor[key] ?? 0) / maxGroup,
            amountText: _fmt(sp.groupsMinor[key] ?? 0),
            changeText: _fmt(sp.groupChangeMinor[key] ?? 0, signed: true),
          ),
        if (sortedCats.isNotEmpty) ...[
          const SizedBox(height: LedgerTokens.space16),
          SectionHead(title: s.t('category_label')),
          for (final c in sortedCats)
            SizeBarRow(
              label: c.key,
              fraction: c.value <= 0 ? 0 : c.value / maxGroup,
              amountText: _fmt(c.value),
              barHeight: 6,
              barColor: p.ink2,
              onTap: () => widget.onFilterLedger?.call(category: c.key),
            ),
        ],
      ],
    );
  }

  Widget _buildTrendTab(
    BuildContext context,
    TrendReport tr,
    List<EntryRecord> entries,
  ) {
    final p = LedgerPalette.of(context);
    final s = widget.store.strings;
    final nonEmptyMonths =
        tr.months.where((m) => m.inMinor > 0 || m.spentMinor > 0).toList();

    final avgText = tr.averageLeftMinor == null
        ? '—'
        : _fmt(tr.averageLeftMinor!, withSymbol: true);
    final pctText = tr.averageLeftPercent == null
        ? ''
        : '${LedgerFormat.digits(tr.averageLeftPercent!.toStringAsFixed(1), bangla: s.isBangla)}%';

    final paired = <PairedBar>[
      for (final m in tr.months)
        PairedBar(
          label: m.shortLabel,
          inValue: m.inMinor / 100.0,
          outValue: m.spentMinor / 100.0,
        ),
    ];

    final daysCovered = ReportsEngine.daysCovered(
      entries: entries,
      now: widget.store.now,
      currency: widget.store.primaryPack.currency,
      totalBalanceMinor: widget.store.totalBalanceMinor,
      purseFilter: widget.store.purseFilter,
    );

    final newestFirst = tr.months.reversed.toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(s.t('average_left'), style: LedgerTokens.label(p.ink3)),
        const SizedBox(height: 2),
        Text(avgText, style: LedgerTokens.total(p.ink)),
        if (pctText.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text('$pctText of income', style: LedgerTokens.small(p.ink2)),
        ],
        if (daysCovered != null) ...[
          const SizedBox(height: 4),
          Text(
            s.format('days_covered', {
              'days': LedgerFormat.digits(
                '${daysCovered.daysCovered}',
                bangla: s.isBangla,
              ),
            }),
            style: LedgerTokens.small(p.ink2),
          ),
        ],
        if (nonEmptyMonths.length > 1) ...[
          const SizedBox(height: LedgerTokens.space16),
          LedgerChart.pairedBars(
            pairedBars: paired,
            semanticsLabel: 'Monthly income and spending bars',
          ),
        ],
        const SizedBox(height: LedgerTokens.space16),
        LedgerTableRow(
          label: s.t('range_month'),
          primaryValue: s.t('in_label'),
          compareValue: s.t('spent_label'),
          kind: LedgerTableRowKind.head,
        ),
        for (final m in newestFirst)
          LedgerTableRow(
            label:
                '${m.shortLabel} ${m.leftPercent == null ? '' : '(${m.leftPercent!.toStringAsFixed(1)}%)'}',
            primaryValue: _fmt(m.inMinor),
            compareValue: _fmt(m.spentMinor),
            kind: LedgerTableRowKind.line,
            onTap: () {
              setState(() {
                _selectedMonth = DateTime(m.year, m.month, 1);
                _tabIndex = 0;
              });
            },
          ),
        if (widget.onOpenYear != null) ...[
          const SizedBox(height: LedgerTokens.space16),
          InkWell(
            onTap: widget.onOpenYear,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(vertical: 12),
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
                        Text(s.t('year'), style: LedgerTokens.strong(p.ink)),
                        Text(
                          ReportsEngine.fiscalYearRange(
                            yearStartsMonth:
                                widget.store.primaryPack.yearStartsMonth,
                            asOf: widget.store.now,
                          ).label,
                          style: LedgerTokens.small(p.ink2),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, color: p.ink3),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
