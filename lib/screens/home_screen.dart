import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../data/models.dart';
import '../ledger/balance_history.dart';
import '../ledger/totals.dart';
import '../widgets/ledger_chart.dart';
import '../widgets/parts.dart';

/// Screen 04 (Home) + Screen 22 (its lower half) + Screen 31 (savings/credit/purse rows).
class HomeScreen extends StatefulWidget {
  final LedgerStore store;
  final VoidCallback onOpenSearch;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenReview;
  final ValueChanged<Account> onOpenAccount;
  final ValueChanged<BalanceCheck>? onOpenGap;
  final ValueChanged<LedgerEntry> onOpenEntry;
  final VoidCallback onSeeAllEntries;
  final VoidCallback? onOpenComingUp;
  final Future<void> Function()? onRefresh;

  const HomeScreen({
    super.key,
    required this.store,
    required this.onOpenSearch,
    required this.onOpenSettings,
    required this.onOpenReview,
    required this.onOpenAccount,
    this.onOpenGap,
    required this.onOpenEntry,
    required this.onSeeAllEntries,
    this.onOpenComingUp,
    this.onRefresh,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _rangeIndex = 0; // 0=Month, 1=3 months, 2=Year, 3=All
  int? _scrubIdx;

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final store = widget.store;
    final s = store.strings;
    final pack = store.primaryPack;
    final bn = s.isBangla;
    final hidden = store.hideAmounts;
    final now = store.now;

    final allAccounts = store.activeAccounts;
    final primaryAccounts = allAccounts
        .where((a) =>
            a.currency == pack.currency &&
            (store.purseFilter == 'all' || a.purse == store.purseFilter) &&
            (a.type == AccountType.bank ||
                a.type == AccountType.wallet ||
                a.type == AccountType.cash))
        .toList();

    final savingsAccounts = allAccounts
        .where((a) =>
            a.type == AccountType.savings &&
            a.currency == pack.currency &&
            (store.purseFilter == 'all' || a.purse == store.purseFilter))
        .toList();
    final creditAccounts = allAccounts
        .where((a) =>
            a.type == AccountType.credit &&
            a.currency == pack.currency &&
            (store.purseFilter == 'all' || a.purse == store.purseFilter))
        .toList();

    final entryRecords = store.entries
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

    final balMsgRecords = store.messages
        .where((m) => m.accountId != null && m.statedBalanceMinor != null)
        .map((m) => BalanceMessageRecord(
              id: m.id!,
              accountId: m.accountId!,
              receivedAtMs: m.receivedAt,
              statedBalanceMinor: m.statedBalanceMinor!,
              state: m.state,
            ))
        .toList();

    final accountInfos = [
      for (final a in allAccounts)
        AccountInfo(
          id: a.id!,
          name: a.name,
          type: a.type,
          currency: a.currency,
          state: a.state,
          openingMinor: a.openingMinor,
          openingAtMs: a.openingAt,
          purse: a.purse,
          balanceStepMinor: a.balanceStepMinor,
        ),
    ];

    final stepsByAcc = <int, List<BalanceStep>>{};
    for (final info in accountInfos) {
      stepsByAcc[info.id] = BalanceHistoryEngine.buildAccountSteps(
        account: info,
        allEntries: entryRecords,
        allMessages: balMsgRecords,
        entryIdsByMessage: store.entryIdsByMessage,
      );
    }

    // Determine chart date range
    final rangeStart = switch (_rangeIndex) {
      0 => DateTime(now.year, now.month, 1),
      1 => DateTime(now.year, now.month - 2, 1),
      2 => DateTime(now.year, 1, 1),
      _ => _earliestDate(entryRecords, now),
    };

    final series = BalanceHistoryEngine.dailyTotalSeries(
      accounts: accountInfos,
      stepsByAccount: stepsByAcc,
      startDay: rangeStart,
      endDay: now,
      currency: pack.currency,
      purseFilter: store.purseFilter,
    );

    final chartPoints = series
        .map((pt) => ChartPoint(
              label: LedgerFormat.shortDate(pt.day, bangla: bn),
              value: pt.totalMinor / 100.0,
            ))
        .toList();

    final totalNow = store.totalBalanceMinor;
    final rangeStartMs =
        DateTime(rangeStart.year, rangeStart.month, rangeStart.day)
            .millisecondsSinceEpoch;
    int totalAtStart = 0;
    for (final a in primaryAccounts) {
      totalAtStart += BalanceHistoryEngine.balanceAt(
        stepsByAcc[a.id!] ?? const [],
        rangeStartMs - 1,
      );
    }
    final rangeChange = totalNow - totalAtStart;

    final displayedTotal = (_scrubIdx != null && _scrubIdx! < series.length)
        ? series[_scrubIdx!].totalMinor
        : totalNow;
    final splitTotal = LedgerFormat.splitMoney(
      displayedTotal,
      pack: pack,
      showSign: true,
      signed: displayedTotal < 0,
      banglaDigits: bn,
      hidden: hidden,
    );

    // Sort primary accounts largest balance first
    primaryAccounts.sort((a, b) =>
        store.accountBalanceMinor(b).compareTo(store.accountBalanceMinor(a)));

    // Open checks by account
    final openCheckByAcc = <int, BalanceCheck>{};
    for (final c in store.checks) {
      if (c.state == CheckState.open) {
        openCheckByAcc[c.accountId] = c;
      }
    }

    // Current month figures
    final monthStartMs = DateTime(now.year, now.month, 1).millisecondsSinceEpoch;
    final monthEndMs =
        DateTime(now.year, now.month, now.day, 23, 59, 59, 999).millisecondsSinceEpoch;
    final monthEntries = entryRecords
        .where((e) =>
            e.currency == pack.currency &&
            e.occurredAtMs >= monthStartMs &&
            e.occurredAtMs <= monthEndMs &&
            (store.purseFilter == 'all' || e.purse == store.purseFilter))
        .toList();
    final monthSummary = summarizeEntries(monthEntries);
    final maxBarVal = [
      monthSummary.inMinor,
      monthSummary.spentMinor,
      monthSummary.savedMinor,
      1,
    ].reduce((a, b) => a > b ? a : b);

    // Latest entries (up to 4)
    final latestEntries = store.filteredEntries.take(4).toList();
    final reviewCount = store.reviewMessages.length + store.questions.length;

    // Active coming up plans
    final activePlans = store.plans
        .where((pl) => pl.state == PlanState.active)
        .toList();

    final body = ListView(
      padding: const EdgeInsets.fromLTRB(
        LedgerTokens.sidePadding,
        8,
        LedgerTokens.sidePadding,
        28,
      ),
      children: [
        // Top utility bar: Date, eye, search, settings
        Row(
          children: [
            Expanded(
              child: Text(
                LedgerFormat.dayDate(now, bangla: bn),
                style: LedgerTokens.smallStrong(p.ink2),
              ),
            ),
            IconButton(
              icon: Icon(
                hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                size: 20,
                color: p.ink,
              ),
              tooltip: s.t('hide_amounts'),
              onPressed: store.toggleHideAmounts,
            ),
            IconButton(
              icon: Icon(Icons.search, size: 20, color: p.ink),
              tooltip: 'Search',
              onPressed: widget.onOpenSearch,
            ),
            IconButton(
              icon: Icon(Icons.settings_outlined, size: 20, color: p.ink),
              tooltip: s.t('settings'),
              onPressed: widget.onOpenSettings,
            ),
          ],
        ),

        // Part two: Work / Personal chips when anything is marked work
        if (store.hasWorkItems) ...[
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            children: [
              LedgerChip(
                label: s.t('purse_all'),
                selected: store.purseFilter == 'all',
                onTap: () => store.setPurseFilter('all'),
              ),
              LedgerChip(
                label: s.t('purse_personal'),
                selected: store.purseFilter == Purse.personal,
                onTap: () => store.setPurseFilter(Purse.personal),
              ),
              LedgerChip(
                label: s.t('purse_work'),
                selected: store.purseFilter == Purse.work,
                onTap: () => store.setPurseFilter(Purse.work),
              ),
            ],
          ),
          const SizedBox(height: 8),
        ],

        // Main figure (Total balance)
        Semantics(
          label: hidden ? s.t('amount_hidden') : '${s.t('total_balance')} ${splitTotal.prefix}${splitTotal.whole}${splitTotal.decimal}',
          child: SplitMoneyText(
            prefix: splitTotal.prefix,
            whole: splitTotal.whole,
            decimal: splitTotal.decimal,
            style: LedgerTokens.total(p.ink),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          _scrubIdx != null && _scrubIdx! < series.length
              ? LedgerFormat.dayDate(series[_scrubIdx!].day, bangla: bn)
              : '${LedgerFormat.money(rangeChange, pack: pack, signed: true, plusForPositive: true, banglaDigits: bn, hidden: hidden)} since ${LedgerFormat.shortDate(rangeStart, bangla: bn)}',
          style: LedgerTokens.small(rangeChange >= 0 ? p.inColor : p.ink2),
        ),
        const SizedBox(height: LedgerTokens.space12),

        // Stepped balance chart
        LedgerChart.steppedLine(
          points: chartPoints,
          semanticsLabel: 'Total balance over time',
          onScrubIndex: (idx) => setState(() => _scrubIdx = idx),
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
          onChanged: (i) => setState(() {
            _rangeIndex = i;
            _scrubIdx = null;
          }),
        ),

        // Review strip (shown only when something waits)
        if (reviewCount > 0) ...[
          const SizedBox(height: LedgerTokens.space12),
          Material(
            color: p.sunken,
            borderRadius: BorderRadius.circular(LedgerTokens.radiusPanel),
            child: InkWell(
              borderRadius: BorderRadius.circular(LedgerTokens.radiusPanel),
              onTap: widget.onOpenReview,
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        s.format('review_waiting', {'count': '$reviewCount'}),
                        style: LedgerTokens.strong(p.ink),
                      ),
                    ),
                    Icon(Icons.chevron_right, size: 20, color: p.ink2),
                  ],
                ),
              ),
            ),
          ),
        ],

        // Accounts section
        if (primaryAccounts.isNotEmpty) ...[
          const SizedBox(height: LedgerTokens.space12),
          SectionHead(
            title: s.t('accounts'),
            actionLabel: openCheckByAcc.isEmpty ? s.t('all_match') : null,
          ),
          for (final acc in primaryAccounts) ...[
            Builder(builder: (context) {
              final bal = store.accountBalanceMinor(acc);
              final openBal = BalanceHistoryEngine.balanceAt(
                stepsByAcc[acc.id!] ?? const [],
                monthStartMs - 1,
              );
              final accChange = bal - openBal;
              final openGap = openCheckByAcc[acc.id!];
              final accMsgs = store.messages
                  .where((m) =>
                      m.accountId == acc.id &&
                      m.statedBalanceMinor != null &&
                      m.state == MessageState.booked)
                  .toList();
              final lastDate = accMsgs.isNotEmpty
                  ? LedgerFormat.shortDate(
                      DateTime.fromMillisecondsSinceEpoch(accMsgs.last.receivedAt),
                      bangla: bn,
                    )
                  : null;
              final displayName =
                  acc.type == AccountType.cash ? s.t('cash_name') : acc.name;
              final status = openGap != null
                  ? s.format('not_explained_short', {
                      'amount': LedgerFormat.money(
                        openGap.gapMinor.abs(),
                        pack: pack,
                        banglaDigits: bn,
                        hidden: hidden,
                      ),
                    })
                  : (acc.type == AccountType.cash
                      ? s.t('from_entries')
                      : (lastDate != null
                          ? s.format('matches_sms', {'date': lastDate})
                          : s.t('worked_out')));

              final spark = (stepsByAcc[acc.id!] ?? const <BalanceStep>[])
                  .map((st) => st.balanceMinor / 100.0)
                  .toList();

              return AccountRow(
                name: displayName,
                statusLine: status,
                isAlert: openGap != null,
                balanceText: LedgerFormat.money(
                  bal,
                  pack: pack,
                  banglaDigits: bn,
                  hidden: hidden,
                ),
                changeText: LedgerFormat.money(
                  accChange,
                  pack: pack,
                  signed: true,
                  plusForPositive: true,
                  banglaDigits: bn,
                  hidden: hidden,
                ),
                sparklineValues: spark.length >= 2 ? spark : null,
                onTap: () => widget.onOpenAccount(acc),
                onAlertTap: openGap != null && widget.onOpenGap != null
                    ? () => widget.onOpenGap!(openGap)
                    : null,
              );
            }),
          ],
          // Quieter savings ("Put away") & credit ("You owe") rows
          for (final acc in savingsAccounts)
            AccountRow(
              name: acc.name,
              statusLine: s.t('put_away_note'),
              balanceText: LedgerFormat.money(
                store.accountBalanceMinor(acc),
                pack: pack,
                banglaDigits: bn,
                hidden: hidden,
              ),
              quieter: true,
              onTap: () => widget.onOpenAccount(acc),
            ),
          for (final acc in creditAccounts)
            if (store.accountBalanceMinor(acc) > 0)
              AccountRow(
                name: acc.name,
                statusLine: s.t('you_owe_note'),
                balanceText: LedgerFormat.money(
                  store.accountBalanceMinor(acc),
                  pack: pack,
                  banglaDigits: bn,
                  hidden: hidden,
                ),
                quieter: true,
                onTap: () => widget.onOpenAccount(acc),
              ),
        ],

        // This month: In, Spent, Saved as size bars (Screen 22 upper block)
        if (monthEntries.isNotEmpty) ...[
          const SizedBox(height: LedgerTokens.space16),
          SectionHead(title: s.t('this_month')),
          SizeBarRow(
            label: s.t('in_label'),
            fraction: monthSummary.inMinor / maxBarVal,
            amountText: LedgerFormat.money(
              monthSummary.inMinor,
              pack: pack,
              banglaDigits: bn,
              hidden: hidden,
            ),
            barColor: p.inColor,
          ),
          SizeBarRow(
            label: s.t('spent_label'),
            fraction: monthSummary.spentMinor / maxBarVal,
            amountText: LedgerFormat.money(
              monthSummary.spentMinor,
              pack: pack,
              banglaDigits: bn,
              hidden: hidden,
            ),
            barColor: p.ink,
          ),
          if (monthSummary.savedMinor > 0)
            SizeBarRow(
              label: s.t('saved_label'),
              fraction: monthSummary.savedMinor / maxBarVal,
              amountText: LedgerFormat.money(
                monthSummary.savedMinor,
                pack: pack,
                banglaDigits: bn,
                hidden: hidden,
              ),
              barColor: p.barMuted,
            ),
        ],

        // Coming up preview
        if (activePlans.isNotEmpty) ...[
          const SizedBox(height: LedgerTokens.space16),
          SectionHead(
            title: s.t('coming_up'),
            actionLabel: widget.onOpenComingUp != null ? s.t('see_all') : null,
            onAction: widget.onOpenComingUp,
          ),
          for (final plan in activePlans.take(2))
            EntryRow(
              title: plan.party,
              subtitle: LedgerFormat.dayDate(
                DateTime.fromMillisecondsSinceEpoch(plan.nextAt),
                bangla: bn,
              ),
              amountText: LedgerFormat.money(
                plan.amountMinor,
                pack: pack,
                banglaDigits: bn,
                hidden: hidden,
              ),
              onTap: widget.onOpenComingUp,
            ),
        ],

        // Latest entries or empty state
        const SizedBox(height: LedgerTokens.space16),
        if (latestEntries.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text(s.t('empty_home'), style: LedgerTokens.body(p.ink2)),
          )
        else ...[
          SectionHead(
            title: s.t('latest'),
            actionLabel: s.t('see_all'),
            onAction: widget.onSeeAllEntries,
          ),
          for (final e in latestEntries)
            EntryRow(
              title: (e.party?.isNotEmpty ?? false) ? e.party! : e.kind,
              subtitle: [
                if (e.category != null) e.category!,
                LedgerFormat.shortDate(
                  DateTime.fromMillisecondsSinceEpoch(e.occurredAt),
                  bangla: bn,
                ),
              ].join(' · '),
              amountText: _entryAmount(e, pack, bn, hidden),
              type: _entryRowType(e),
              onTap: () => widget.onOpenEntry(e),
            ),
        ],
      ],
    );

    if (widget.onRefresh != null) {
      return SafeArea(
        child: RefreshIndicator(onRefresh: widget.onRefresh!, child: body),
      );
    }
    return SafeArea(child: body);
  }

  DateTime _earliestDate(List<EntryRecord> entries, DateTime fallback) {
    if (entries.isEmpty) return DateTime(fallback.year, fallback.month, 1);
    int minMs = entries.first.occurredAtMs;
    for (final e in entries) {
      if (e.occurredAtMs < minMs) minMs = e.occurredAtMs;
    }
    final dt = DateTime.fromMillisecondsSinceEpoch(minMs);
    return DateTime(dt.year, dt.month, dt.day);
  }

  String _entryAmount(
    LedgerEntry e,
    dynamic pack,
    bool bn,
    bool hidden,
  ) {
    final isIn = e.kind == EntryKind.income ||
        e.kind == EntryKind.refund ||
        e.kind == EntryKind.paidBack;
    return LedgerFormat.money(
      e.amountMinor,
      pack: pack,
      plusForPositive: isIn,
      banglaDigits: bn,
      hidden: hidden,
    );
  }

  EntryRowType _entryRowType(LedgerEntry e) {
    if (e.kind == EntryKind.income ||
        e.kind == EntryKind.refund ||
        e.kind == EntryKind.paidBack) {
      return EntryRowType.inFlow;
    }
    if (e.kind == EntryKind.move || e.kind == EntryKind.saving) {
      return EntryRowType.moved;
    }
    return EntryRowType.outFlow;
  }
}
