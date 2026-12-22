import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../data/models.dart';
import '../ledger/balance_check.dart';
import '../ledger/balance_history.dart';
import '../ledger/totals.dart';
import '../widgets/ledger_chart.dart';
import '../widgets/parts.dart';

/// Screen 08: Account detail (balance, stepped line with gap shading, range,
/// Came in / Went out / Charges, tabs: Checks | Entries | Charges, and menu).
class AccountScreen extends StatefulWidget {
  final LedgerStore store;
  final int accountId;
  final ValueChanged<LedgerEntry> onOpenEntry;
  final ValueChanged<ComputedCheck> onOpenGap;

  const AccountScreen({
    super.key,
    required this.store,
    required this.accountId,
    required this.onOpenEntry,
    required this.onOpenGap,
  });

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  int _tabIndex = 0;
  int _rangeIndex = 0;

  Future<void> _renameAccount(Account acc) async {
    final ctrl = TextEditingController(text: acc.name);
    final s = widget.store.strings;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('rename')),
        content: TextField(controller: ctrl),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('cancel'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('save'))),
        ],
      ),
    );
    if (ok == true && ctrl.text.trim().isNotEmpty) {
      await widget.store.repos?.accounts.rename(acc.id!, ctrl.text.trim());
      await widget.store.reload();
      if (mounted) setState(() {});
    }
  }

  Future<void> _setCashBalance(Account acc) async {
    final ctrl = TextEditingController(
      text: MoneyMinor.formatPlain(widget.store.accountBalanceMinor(acc)),
    );
    final s = widget.store.strings;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('set_balance')),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('cancel'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('save'))),
        ],
      ),
    );
    if (ok == true) {
      final target = MoneyMinor.tryParse(ctrl.text);
      if (target != null) {
        final current = widget.store.accountBalanceMinor(acc);
        final diff = target - current;
        await widget.store.repos?.accounts.updateOpening(
          acc.id!,
          acc.openingMinor + diff,
        );
        await widget.store.reload();
        if (mounted) setState(() {});
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final store = widget.store;
    final s = store.strings;
    final pack = store.primaryPack;
    final bn = s.isBangla;
    final hidden = store.hideAmounts;
    final now = store.now;

    final acc = store.accounts.cast<Account?>().firstWhere(
          (a) => a?.id == widget.accountId,
          orElse: () => null,
        );
    if (acc == null) {
      return Scaffold(appBar: AppBar());
    }

    final isCash = acc.type == AccountType.cash;
    final displayName = isCash ? s.t('cash_name') : acc.name;
    final tabs = isCash
        ? [s.t('tab_entries'), s.t('tab_charges')]
        : [s.t('tab_checks'), s.t('tab_entries'), s.t('tab_charges')];
    if (_tabIndex >= tabs.length) _tabIndex = 0;

    final bal = store.accountBalanceMinor(acc);
    final rangeStart = switch (_rangeIndex) {
      0 => DateTime(now.year, now.month, 1),
      1 => DateTime(now.year, now.month - 2, 1),
      2 => DateTime(now.year, 1, 1),
      _ => DateTime(now.year, 7, 1),
    };
    final rangeStartMs =
        DateTime(rangeStart.year, rangeStart.month, rangeStart.day)
            .millisecondsSinceEpoch;

    final accEntries = store.entries
        .where((e) => e.accountId == acc.id || e.toAccountId == acc.id)
        .toList();
    final rangeEntries =
        accEntries.where((e) => e.occurredAt >= rangeStartMs).toList();

    int cameIn = 0;
    int wentOut = 0;
    int charges = 0;
    for (final e in rangeEntries) {
      final delta = entryDeltaForAccount(
        EntryRecord(
          id: e.id!,
          kind: e.kind,
          amountMinor: e.amountMinor,
          feeMinor: e.feeMinor,
          currency: e.currency,
          accountId: e.accountId,
          toAccountId: e.toAccountId,
          occurredAtMs: e.occurredAt,
          source: e.source,
        ),
        acc.id!,
        accountType: acc.type,
      );
      if (delta > 0) cameIn += delta;
      if (delta < 0) wentOut += -delta;
      if (e.accountId == acc.id) charges += e.feeMinor;
    }

    final accInfo = AccountInfo(
      id: acc.id!,
      name: acc.name,
      type: acc.type,
      currency: acc.currency,
      state: acc.state,
      openingMinor: acc.openingMinor,
      openingAtMs: acc.openingAt,
      purse: acc.purse,
      balanceStepMinor: acc.balanceStepMinor,
    );
    final steps = BalanceHistoryEngine.buildAccountSteps(
      account: accInfo,
      allEntries: store.entries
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
          .toList(),
      allMessages: store.messages
          .where((m) => m.accountId == acc.id && m.statedBalanceMinor != null)
          .map((m) => BalanceMessageRecord(
                id: m.id!,
                accountId: m.accountId!,
                receivedAtMs: m.receivedAt,
                statedBalanceMinor: m.statedBalanceMinor!,
                state: m.state,
              ))
          .toList(),
      entryIdsByMessage: store.entryIdsByMessage,
    );

    final dailySeries = BalanceHistoryEngine.dailyTotalSeries(
      accounts: [accInfo],
      stepsByAccount: {acc.id!: steps},
      startDay: rangeStart,
      endDay: now,
      currency: acc.currency,
    );
    final chartPoints = dailySeries
        .map((pt) => ChartPoint(
              label: LedgerFormat.shortDate(pt.day, bangla: bn),
              value: pt.totalMinor / 100.0,
            ))
        .toList();

    final accChecks = store.computedChecks
        .where((c) => c.accountId == acc.id)
        .toList()
        .reversed
        .toList();

    final alertBands = <ChartBand>[];
    for (final c in accChecks) {
      if (c.state != CheckState.open) continue;
      final startDay = DateTime.fromMillisecondsSinceEpoch(c.fromAtMs);
      final endDay = DateTime.fromMillisecondsSinceEpoch(c.toAtMs);
      final sIdx = dailySeries.indexWhere((pt) => !pt.day.isBefore(DateTime(startDay.year, startDay.month, startDay.day)));
      final eIdx = dailySeries.indexWhere((pt) => !pt.day.isBefore(DateTime(endDay.year, endDay.month, endDay.day)));
      if (sIdx >= 0 && eIdx >= sIdx) {
        alertBands.add(ChartBand(sIdx, eIdx));
      }
    }

    final splitBal = LedgerFormat.splitMoney(
      bal,
      pack: pack,
      showSign: true,
      banglaDigits: bn,
      hidden: hidden,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(displayName),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'rename') await _renameAccount(acc);
              if (v == 'set_balance') await _setCashBalance(acc);
              if (v == 'close') {
                await store.repos?.accounts.updateState(acc.id!, AccountState.closed);
                await store.reload();
                if (context.mounted) Navigator.of(context).maybePop();
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'rename', child: Text(s.t('rename'))),
              if (isCash) PopupMenuItem(value: 'set_balance', child: Text(s.t('set_balance'))),
              PopupMenuItem(value: 'close', child: Text(s.t('close_account'))),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(LedgerTokens.sidePadding),
        children: [
          SplitMoneyText(
            prefix: splitBal.prefix,
            whole: splitBal.whole,
            decimal: splitBal.decimal,
            style: LedgerTokens.total(p.ink),
          ),
          const SizedBox(height: LedgerTokens.space12),
          LedgerChart.steppedLine(
            points: chartPoints,
            alertBands: alertBands,
            semanticsLabel: '$displayName balance over time',
          ),
          const SizedBox(height: LedgerTokens.space8),
          RangeSelector(
            labels: [
              s.t('range_month'),
              s.t('range_3m'),
              s.t('range_year'),
              s.t('range_all'),
            ],
            index: _rangeIndex,
            onChanged: (i) => setState(() => _rangeIndex = i),
          ),
          const SizedBox(height: LedgerTokens.space12),
          Row(
            children: [
              Expanded(
                child: _miniStat(
                  p,
                  s.t('came_in'),
                  LedgerFormat.money(cameIn, pack: pack, banglaDigits: bn, hidden: hidden),
                  p.inColor,
                ),
              ),
              Expanded(
                child: _miniStat(
                  p,
                  s.t('went_out'),
                  LedgerFormat.money(wentOut, pack: pack, banglaDigits: bn, hidden: hidden),
                  p.ink,
                ),
              ),
              Expanded(
                child: _miniStat(
                  p,
                  s.t('charges_label'),
                  LedgerFormat.money(charges, pack: pack, banglaDigits: bn, hidden: hidden),
                  p.ink2,
                ),
              ),
            ],
          ),
          const SizedBox(height: LedgerTokens.space16),
          PageTabs(
            tabs: tabs,
            index: _tabIndex,
            onChanged: (i) => setState(() => _tabIndex = i),
          ),
          const SizedBox(height: LedgerTokens.space8),
          if (!isCash && _tabIndex == 0) ...[
            if (accChecks.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(s.t('worked_out'), style: LedgerTokens.body(p.ink2)),
              )
            else
              for (final c in accChecks)
                _checkRow(p, c, pack, bn, hidden, s),
          ] else if ((isCash && _tabIndex == 0) || (!isCash && _tabIndex == 1)) ...[
            for (final e in rangeEntries)
              EntryRow(
                title: (e.party?.isNotEmpty ?? false) ? e.party! : e.kind,
                subtitle: LedgerFormat.dayDate(
                  DateTime.fromMillisecondsSinceEpoch(e.occurredAt),
                  bangla: bn,
                ),
                amountText: LedgerFormat.money(
                  e.amountMinor,
                  pack: pack,
                  plusForPositive: e.kind == EntryKind.income || e.kind == EntryKind.refund,
                  banglaDigits: bn,
                  hidden: hidden,
                ),
                type: e.kind == EntryKind.income || e.kind == EntryKind.refund
                    ? EntryRowType.inFlow
                    : (e.kind == EntryKind.move ? EntryRowType.moved : EntryRowType.outFlow),
                onTap: () => widget.onOpenEntry(e),
              ),
          ] else ...[
            // Charges by month
            ..._buildChargesByMonth(p, accEntries, acc.id!, pack, bn, hidden),
          ],
        ],
      ),
    );
  }

  Widget _miniStat(LedgerPalette p, String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: LedgerTokens.label(p.ink3)),
        const SizedBox(height: 2),
        Text(value, style: LedgerTokens.strong(color)),
      ],
    );
  }

  Widget _checkRow(
    LedgerPalette p,
    ComputedCheck c,
    dynamic pack,
    bool bn,
    bool hidden,
    dynamic s,
  ) {
    final dt = DateTime.fromMillisecondsSinceEpoch(c.toAtMs);
    final isOpen = c.state == CheckState.open;
    return InkWell(
      onTap: isOpen ? () => widget.onOpenGap(c) : null,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${LedgerFormat.dayDate(dt, bangla: bn)}, ${LedgerFormat.time12h(dt, bangla: bn)}',
                    style: LedgerTokens.strong(isOpen ? p.alert : p.ink),
                  ),
                  Text(
                    isOpen
                        ? (c.waitingForReview
                            ? s.t('waiting_for_answer')
                            : s.format('not_explained_short', {
                                'amount': LedgerFormat.money(
                                  c.gapMinor.abs(),
                                  pack: pack,
                                  banglaDigits: bn,
                                  hidden: hidden,
                                ),
                              }))
                        : 'Entries ${LedgerFormat.money(c.expectedMinor, pack: pack, banglaDigits: bn, hidden: hidden)} · Bank ${LedgerFormat.money(c.statedMinor, pack: pack, banglaDigits: bn, hidden: hidden)}',
                    style: LedgerTokens.small(isOpen ? p.alert : p.ink2),
                  ),
                ],
              ),
            ),
            Icon(
              isOpen ? Icons.arrow_forward : Icons.check,
              size: 18,
              color: isOpen ? p.alert : p.inColor,
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildChargesByMonth(
    LedgerPalette p,
    List<LedgerEntry> entries,
    int accId,
    dynamic pack,
    bool bn,
    bool hidden,
  ) {
    final byMonth = <String, int>{};
    for (final e in entries) {
      if (e.accountId != accId || e.feeMinor <= 0) continue;
      final dt = DateTime.fromMillisecondsSinceEpoch(e.occurredAt);
      final k = '${LedgerFormat.monthFull(dt.month, bangla: bn)} ${dt.year}';
      byMonth[k] = (byMonth[k] ?? 0) + e.feeMinor;
    }
    if (byMonth.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text('0.00', style: LedgerTokens.body(p.ink2)),
        ),
      ];
    }
    return [
      for (final e in byMonth.entries)
        LedgerTableRow(
          label: e.key,
          primaryValue: LedgerFormat.money(e.value, pack: pack, banglaDigits: bn, hidden: hidden),
        ),
    ];
  }
}
