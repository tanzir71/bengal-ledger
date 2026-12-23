import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/strings.dart';
import '../app/tokens.dart';
import '../data/models.dart';
import '../ledger/balance_history.dart';
import '../ledger/recurring.dart';
import '../ledger/totals.dart';
import '../parsing/models.dart';
import '../widgets/ledger_chart.dart';
import '../widgets/parts.dart';

/// Screen 04 (Home) and screen 22 (its lower half), one scrolling page.
/// Screen 31 is the same page with savings and credit rows.
class HomeScreen extends StatefulWidget {
  final LedgerStore store;
  final VoidCallback onOpenSearch;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenReview;

  /// The link of the line that says what an update changed.
  final ValueChanged<UpdateNotice>? onOpenUpdated;
  final ValueChanged<Account> onOpenAccount;
  final ValueChanged<BalanceCheck>? onOpenGap;
  final ValueChanged<LedgerMessage>? onOpenNotConfirmed;
  final ValueChanged<LedgerEntry> onOpenEntry;
  final VoidCallback onSeeAllEntries;
  final VoidCallback? onSeeReports;
  final VoidCallback? onOpenComingUp;
  final Future<void> Function()? onRefresh;

  const HomeScreen({
    super.key,
    required this.store,
    required this.onOpenSearch,
    required this.onOpenSettings,
    required this.onOpenReview,
    this.onOpenUpdated,
    required this.onOpenAccount,
    this.onOpenGap,
    this.onOpenNotConfirmed,
    required this.onOpenEntry,
    required this.onSeeAllEntries,
    this.onSeeReports,
    this.onOpenComingUp,
    this.onRefresh,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

/// One step of the total balance: the time, and the total from then on.
typedef _TotalStep = ({int ms, int total, String? note});

class _HomeScreenState extends State<HomeScreen> {
  bool _updateNoticeShown = false;
  int _rangeIndex = 0; // 0 = Month, 1 = 3 months, 2 = Year, 3 = All
  int? _scrubIdx;
  bool _totalInBar = false;
  final ScrollController _scroll = ScrollController();

  /// How far the page scrolls before the total has gone under the top bar.
  static const double _totalScrolledAway = 64;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    final inBar = _scroll.hasClients && _scroll.offset > _totalScrolledAway;
    if (inBar != _totalInBar) setState(() => _totalInBar = inBar);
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
    final nowMs = now.millisecondsSinceEpoch;

    String money(int minor, {bool change = false}) => LedgerFormat.money(
          minor,
          pack: pack,
          signed: change,
          plusForPositive: change,
          banglaDigits: bn,
          hidden: hidden,
        );

    bool inPurse(String purse) =>
        store.purseFilter == 'all' || purse == store.purseFilter;

    final allAccounts = store.activeAccounts;
    final mine = allAccounts
        .where((a) => a.currency == pack.currency && inPurse(a.purse))
        .toList();
    final primaryAccounts = mine
        .where((a) =>
            a.type == AccountType.bank ||
            a.type == AccountType.wallet ||
            a.type == AccountType.cash)
        .toList();
    final savingsAccounts =
        mine.where((a) => a.type == AccountType.savings).toList();
    final creditAccounts =
        mine.where((a) => a.type == AccountType.credit).toList();

    final entryRecords = [
      for (final e in store.entries)
        EntryRecord(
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
        ),
    ];
    final balanceMessages = [
      for (final m in store.messages)
        if (m.accountId != null && m.statedBalanceMinor != null)
          BalanceMessageRecord(
            id: m.id!,
            accountId: m.accountId!,
            receivedAtMs: m.receivedAt,
            statedBalanceMinor: m.statedBalanceMinor!,
            state: m.state,
          ),
    ];
    final stepsByAcc = <int, List<BalanceStep>>{
      for (final a in primaryAccounts)
        a.id!: BalanceHistoryEngine.buildAccountSteps(
          account: AccountInfo(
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
          allEntries: entryRecords,
          allMessages: balanceMessages,
          entryIdsByMessage: store.entryIdsByMessage,
        ),
    };

    // The range begins where the user picked, or where the ledger began.
    final firstDay = _firstDay(primaryAccounts, now);
    final picked = switch (_rangeIndex) {
      0 => DateTime(now.year, now.month, 1),
      1 => DateTime(now.year, now.month - 2, 1),
      2 => DateTime(now.year, 1, 1),
      _ => firstDay,
    };
    final rangeStart = picked.isBefore(firstDay) ? firstDay : picked;
    final startMs = rangeStart.millisecondsSinceEpoch;

    final balanceNow = <int, int>{
      for (final a in mine) a.id!: store.accountBalanceMinor(a),
    };
    final balanceAtStart = <int, int>{
      for (final a in primaryAccounts)
        a.id!: BalanceHistoryEngine.balanceAt(
          stepsByAcc[a.id!] ?? const [],
          startMs - 1,
        ),
    };
    final totalNow = store.totalBalanceMinor;
    final totalAtStart =
        balanceAtStart.values.fold<int>(0, (sum, v) => sum + v);
    final rangeChange = totalNow - totalAtStart;

    final hasEntries = store.entries.isNotEmpty;
    // 05-design.md: with under three days of data, leave the chart out.
    final daysOfData =
        DateTime(now.year, now.month, now.day).difference(firstDay).inDays + 1;
    final line = hasEntries && daysOfData >= 3
        ? _totalLine(
            accounts: primaryAccounts,
            stepsByAcc: stepsByAcc,
            startTotal: totalAtStart,
            startBalances: balanceAtStart,
            startMs: startMs,
            nowMs: nowMs,
            totalNow: totalNow,
            s: s,
          )
        : const <_TotalStep>[];
    final showChart = line.length >= 3 && !hidden;

    final scrubbed =
        _scrubIdx != null && _scrubIdx! < line.length ? line[_scrubIdx!] : null;
    final splitTotal = LedgerFormat.splitMoney(
      scrubbed?.total ?? totalNow,
      pack: pack,
      showSign: true,
      signed: (scrubbed?.total ?? totalNow) < 0,
      banglaDigits: bn,
      hidden: hidden,
    );
    final barTotal = LedgerFormat.splitMoney(
      totalNow,
      pack: pack,
      showSign: true,
      signed: totalNow < 0,
      banglaDigits: bn,
      hidden: hidden,
    );

    primaryAccounts
        .sort((a, b) => balanceNow[b.id!]!.compareTo(balanceNow[a.id!]!));

    final openCheckByAcc = <int, BalanceCheck>{
      for (final c in store.checks)
        if (c.state == CheckState.open) c.accountId: c,
    };
    final heldByAcc = <int, LedgerMessage>{
      for (final m in store.notConfirmedMessages)
        if (m.accountId != null) m.accountId!: m,
    };
    final needLook = primaryAccounts
        .where((a) =>
            openCheckByAcc.containsKey(a.id) || heldByAcc.containsKey(a.id))
        .length;

    // The month's figures.
    final monthStart = DateTime(now.year, now.month, 1);
    final monthStartMs = monthStart.millisecondsSinceEpoch;
    final monthEntries = entryRecords
        .where((e) =>
            e.currency == pack.currency &&
            e.occurredAtMs >= monthStartMs &&
            e.occurredAtMs <= nowMs &&
            inPurse(e.purse))
        .toList();
    final month = summarizeEntries(monthEntries);
    final biggest = [month.inMinor, month.spentMinor, month.savedMinor, 1]
        .reduce((a, b) => a > b ? a : b);
    final monthTitle = firstDay.isAfter(monthStart)
        ? s.format('since_day_head', {
            'date': LedgerFormat.dayMonthFull(firstDay, bangla: bn),
          })
        : s.format('month_so_far', {
            'month': LedgerFormat.monthIn(now.month, bangla: bn),
          });

    // What is coming up, and about what is left after it.
    final comingUp = RecurringEngine.buildComingUp(
      entries: entryRecords,
      storedPlans: [
        for (final pl in store.plans)
          StoredPlanInput(
            id: pl.id!,
            party: pl.party,
            category: pl.category,
            kind: pl.kind,
            amountMinor: pl.amountMinor,
            amountVaries: pl.amountVaries,
            rhythm: pl.rhythm,
            nextAtMs: pl.nextAt,
            state: pl.state,
            source: pl.source,
          ),
      ],
      currency: pack.currency,
      now: now,
      totalBalanceMinor: totalNow,
    );

    final latest = _latest(store.filteredEntries, now);
    final reviewCount = store.reviewCount;
    final updateNotice = store.updateNotice;
    if (updateNotice != null && !_updateNoticeShown) {
      // It has been on screen: the next time the app opens it is gone.
      _updateNoticeShown = true;
      store.updateNoticeShown();
    }

    final children = <Widget>[
      // Part two: one chip group under the top bar, when anything is marked.
      if (store.hasWorkItems) ...[
        ChipGroup(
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
      ],

      const SizedBox(height: LedgerTokens.space4),
      Text(s.t('total_balance'), style: LedgerTokens.small(p.ink2)),
      Semantics(
        label: hidden
            ? s.t('amount_hidden')
            : '${s.t('total_balance')} ${splitTotal.prefix}${splitTotal.whole}${splitTotal.decimal}',
        child: ExcludeSemantics(
          child: SplitMoneyText(
            prefix: splitTotal.prefix,
            whole: splitTotal.whole,
            decimal: splitTotal.decimal,
            style: LedgerTokens.total(p.ink),
          ),
        ),
      ),
      if (scrubbed != null)
        Text(
          '${LedgerFormat.dayDate(DateTime.fromMillisecondsSinceEpoch(scrubbed.ms), bangla: bn)}, '
          '${LedgerFormat.time12h(DateTime.fromMillisecondsSinceEpoch(scrubbed.ms), bangla: bn)}',
          style: LedgerTokens.small(p.ink2),
        )
      else if (hasEntries)
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: money(rangeChange, change: true),
                style: LedgerTokens.small(
                  rangeChange >= 0 ? p.inColor : p.ink,
                ),
              ),
              TextSpan(
                text: ' ${s.format('since_date', {
                      'date': LedgerFormat.dayMonthFull(rangeStart, bangla: bn),
                    })}',
                style: LedgerTokens.small(p.ink2),
              ),
            ],
          ),
        ),

      if (showChart) ...[
        const SizedBox(height: 10),
        LedgerChart.steppedLine(
          height: 138,
          points: [
            for (final step in line)
              ChartPoint(
                label: '',
                value: step.total / 100.0,
                x: step.ms.toDouble(),
                note: step.note,
              ),
          ],
          domainStart: startMs.toDouble(),
          domainEnd: nowMs.toDouble(),
          startLabel: LedgerFormat.axisDate(rangeStart, bangla: bn),
          endLabel: LedgerFormat.axisDate(now, bangla: bn),
          scaleLabel: (v) => LedgerFormat.scale(v, pack: pack, bangla: bn),
          semanticsLabel: s.t('chart_total_label'),
          onScrubIndex: (idx) => setState(() => _scrubIdx = idx),
        ),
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
      ],

      // Accounts, largest first.
      if (primaryAccounts.isNotEmpty ||
          savingsAccounts.isNotEmpty ||
          creditAccounts.isNotEmpty) ...[
        if (!showChart) const SizedBox(height: LedgerTokens.space8),
        SectionHead(
          title: s.t('accounts'),
          actionLabel: needLook == 0
              ? (hasEntries ? s.t('all_match') : null)
              : needLook == 1
                  ? s.t('accounts_need_look_one')
                  : s.format('accounts_need_look', {
                      'count': LedgerFormat.digits('$needLook', bangla: bn),
                    }),
        ),
        for (final acc in primaryAccounts)
          _accountRow(
            acc: acc,
            s: s,
            pack: pack,
            bn: bn,
            hidden: hidden,
            balance: balanceNow[acc.id!]!,
            change: balanceNow[acc.id!]! - (balanceAtStart[acc.id!] ?? 0),
            steps: stepsByAcc[acc.id!] ?? const [],
            startMs: startMs,
            nowMs: nowMs,
            withLine: showChart,
            gap: openCheckByAcc[acc.id!],
            held: heldByAcc[acc.id!],
            money: money,
          ),
        // Money put away and money owed stand apart, outside the total.
        for (final acc in savingsAccounts)
          AccountRow(
            name: store.accountLabel(acc),
            statusLine: s.t('put_away_note'),
            balanceText: money(balanceNow[acc.id!]!),
            quieter: true,
            onTap: () => widget.onOpenAccount(acc),
          ),
        for (final acc in creditAccounts)
          if (balanceNow[acc.id!]! > 0)
            AccountRow(
              name: store.accountLabel(acc),
              statusLine: s.t('you_owe_note'),
              balanceText: money(balanceNow[acc.id!]!),
              quieter: true,
              onTap: () => widget.onOpenAccount(acc),
            ),
      ],

      // Once, after the update of a ledger kept by an earlier version: what
      // is now counted another way, with a link to those entries. Not
      // drawn in `05`: the Review strip's own parts.
      if (updateNotice != null) ...[
        const SizedBox(height: LedgerTokens.space16),
        Material(
          color: p.sunken,
          borderRadius: BorderRadius.circular(LedgerTokens.radiusPanel),
          child: InkWell(
            borderRadius: BorderRadius.circular(LedgerTokens.radiusPanel),
            onTap: widget.onOpenUpdated == null
                ? null
                : () => widget.onOpenUpdated!(updateNotice),
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      updateNotice.text(s),
                      style: LedgerTokens.strong(p.ink),
                    ),
                  ),
                  if (widget.onOpenUpdated != null)
                    Icon(Icons.chevron_right, size: 20, color: p.ink2),
                ],
              ),
            ),
          ),
        ),
      ],

      // The Review strip shows only when something waits.
      if (reviewCount > 0) ...[
        const SizedBox(height: LedgerTokens.space16),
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
                      reviewCount == 1
                          ? s.t('review_strip_one')
                          : s.format('review_strip', {
                              'count': LedgerFormat.digits(
                                '$reviewCount',
                                bangla: bn,
                              ),
                            }),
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

      // The month so far: In, Spent and Saved as size bars.
      if (monthEntries.isNotEmpty) ...[
        if (widget.onSeeReports == null)
          const SizedBox(height: LedgerTokens.space8),
        SectionHead(
          title: monthTitle,
          actionLabel: widget.onSeeReports != null ? s.t('see_reports') : null,
          onAction: widget.onSeeReports,
        ),
        SizeBarRow(
          label: s.t('in_label'),
          fraction: month.inMinor / biggest,
          amountText: money(month.inMinor),
          barColor: p.inColor,
          amountColor: p.inColor,
          labelWidth: 56,
          amountWidth: 100,
          minHeight: 32,
        ),
        SizeBarRow(
          label: s.t('spent_label'),
          fraction: month.spentMinor / biggest,
          amountText: money(month.spentMinor),
          labelWidth: 56,
          amountWidth: 100,
          minHeight: 32,
        ),
        if (month.savedMinor > 0)
          SizeBarRow(
            label: s.t('saved_label'),
            fraction: month.savedMinor / biggest,
            amountText: money(month.savedMinor),
            labelWidth: 56,
            amountWidth: 100,
            minHeight: 32,
          ),
      ],

      // Coming up: the balance ahead, and the next two.
      if (comingUp.isNotEmpty)
        ..._comingUpBlock(
          items: comingUp,
          totalNow: totalNow,
          s: s,
          p: p,
          pack: pack,
          bn: bn,
          hidden: hidden,
          now: now,
          money: money,
        ),

      // The latest entries, or the one line of an empty ledger.
      if (latest.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: LedgerTokens.space20),
          child: Text(s.t('empty_home'), style: LedgerTokens.body(p.ink2)),
        )
      else ...[
        const SizedBox(height: LedgerTokens.space8),
        SectionHead(
          title: s.t('latest'),
          actionLabel: s.t('see_ledger'),
          onAction: widget.onSeeAllEntries,
        ),
        for (final e in latest)
          EntryRow(
            title: _entryTitle(e, s),
            subtitle: _entrySubtitle(e, s, bn, now),
            amountText: _entryAmount(e, pack, bn, hidden),
            type: _entryRowType(e),
            onTap: () => widget.onOpenEntry(e),
          ),
      ],
    ];

    final list = ListView(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        LedgerTokens.sidePadding,
        0,
        LedgerTokens.sidePadding,
        LedgerTokens.space28,
      ),
      children: children,
    );

    return SafeArea(
      child: Column(
        children: [
          _topBar(s: s, p: p, bn: bn, now: now, hidden: hidden, total: barTotal),
          Expanded(
            child: widget.onRefresh != null
                ? RefreshIndicator(onRefresh: widget.onRefresh!, child: list)
                : list,
          ),
        ],
      ),
    );
  }

  /// The top bar: the mark, the date, hide amounts, search and settings.
  /// Once the total has scrolled away it stands here in place of the date.
  Widget _topBar({
    required AppStrings s,
    required LedgerPalette p,
    required bool bn,
    required DateTime now,
    required bool hidden,
    required ({String prefix, String whole, String decimal}) total,
  }) {
    final store = widget.store;
    return Container(
      height: 48,
      padding: const EdgeInsets.only(left: LedgerTokens.sidePadding, right: 6),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: _totalInBar ? p.line : p.line.withValues(alpha: 0),
          ),
        ),
      ),
      child: Row(
        children: [
          const BrandMark(size: 22),
          const SizedBox(width: LedgerTokens.space16),
          Expanded(
            child: _totalInBar
                ? Semantics(
                    label: hidden
                        ? s.t('amount_hidden')
                        : '${s.t('total_balance')} ${total.prefix}${total.whole}${total.decimal}',
                    child: ExcludeSemantics(
                      child: SplitMoneyText(
                        prefix: total.prefix,
                        whole: total.whole,
                        decimal: total.decimal,
                        style: LedgerTokens.strong(p.ink),
                      ),
                    ),
                  )
                : Text(
                    LedgerFormat.barDate(now, bangla: bn),
                    style: LedgerTokens.small(p.ink2),
                  ),
          ),
          IconButton(
            icon: Icon(
              hidden
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              size: 20,
              color: p.ink,
            ),
            tooltip: s.t(hidden ? 'show_amounts' : 'hide_amounts'),
            onPressed: store.toggleHideAmounts,
          ),
          IconButton(
            icon: Icon(Icons.search, size: 20, color: p.ink),
            tooltip: s.t('search'),
            onPressed: widget.onOpenSearch,
          ),
          IconButton(
            icon: Icon(Icons.settings_outlined, size: 20, color: p.ink),
            tooltip: s.t('settings'),
            onPressed: widget.onOpenSettings,
          ),
        ],
      ),
    );
  }

  Widget _accountRow({
    required Account acc,
    required AppStrings s,
    required CountryPack pack,
    required bool bn,
    required bool hidden,
    required int balance,
    required int change,
    required List<BalanceStep> steps,
    required int startMs,
    required int nowMs,
    required bool withLine,
    required BalanceCheck? gap,
    required LedgerMessage? held,
    required String Function(int minor, {bool change}) money,
  }) {
    final store = widget.store;
    final heldAmount = held == null ? null : store.readingFor(held)?.amountMinor;

    final String status;
    if (held != null) {
      // Screen 26: the row asks, and its line leads to the message.
      status = heldAmount == null
          ? s.t('needs_a_look')
          : s.format('account_row_not_confirmed', {
              'amount': money(heldAmount),
            });
    } else if (gap != null) {
      status = s.format('not_explained_short', {
        'amount': money(gap.gapMinor.abs()),
      });
    } else if (acc.type == AccountType.cash) {
      status = s.t('from_entries');
    } else {
      final last = store.lastBalanceMessage(acc.id!);
      status = last == null
          ? s.t('worked_out')
          : s.format('matches_sms', {
              'date': LedgerFormat.shortDate(
                DateTime.fromMillisecondsSinceEpoch(last.receivedAt),
                bangla: bn,
              ),
            });
    }

    // The line of an account row covers the range above, a point for each
    // two points of its 72 across.
    const samples = 36;
    final spark = <double>[
      if (withLine && nowMs > startMs)
        for (int i = 0; i <= samples; i++)
          BalanceHistoryEngine.balanceAt(
                steps,
                i == 0
                    ? startMs - 1
                    : startMs + ((nowMs - startMs) * i) ~/ samples,
              ) /
              100.0,
    ];
    if (spark.isNotEmpty) spark[spark.length - 1] = balance / 100.0;

    final name = store.accountLabel(acc);
    final balanceText = money(balance);
    final VoidCallback? onAlert;
    if (held != null && widget.onOpenNotConfirmed != null) {
      onAlert = () => widget.onOpenNotConfirmed!(held);
    } else if (held == null && gap != null && widget.onOpenGap != null) {
      onAlert = () => widget.onOpenGap!(gap);
    } else {
      onAlert = null;
    }

    return AccountRow(
      name: name,
      statusLine: status,
      isAlert: held != null || gap != null,
      balanceText: balanceText,
      changeText: money(change, change: true),
      sparklineValues: spark.length >= 2 ? spark : null,
      semanticsLabel: hidden
          ? '$name, ${s.t('amount_hidden')}, $status'
          : s.format('account_row_label', {
              'name': name,
              'balance': balanceText,
              'money': bn ? pack.moneyNameBn : pack.moneyName,
              'status': status,
            }),
      onTap: () => widget.onOpenAccount(acc),
      onAlertTap: onAlert,
    );
  }

  List<Widget> _comingUpBlock({
    required List<ComingUpItem> items,
    required int totalNow,
    required AppStrings s,
    required LedgerPalette p,
    required CountryPack pack,
    required bool bn,
    required bool hidden,
    required DateTime now,
    required String Function(int minor, {bool change}) money,
  }) {
    final last = items.last;
    final left = LedgerFormat.splitMoney(
      last.leftAfterMinor,
      pack: pack,
      signed: last.leftAfterMinor < 0,
      banglaDigits: bn,
      hidden: hidden,
    );
    final today = DateTime(now.year, now.month, now.day);
    final canOpen = widget.onOpenComingUp != null;

    return [
      SizedBox(height: canOpen ? LedgerTokens.space4 : LedgerTokens.space12),
      SectionHead(
        title: s.t('coming_up'),
        actionLabel: canOpen ? s.t('see_all') : null,
        onAction: widget.onOpenComingUp,
      ),
      SplitMoneyText(
        prefix: left.prefix,
        whole: left.whole,
        decimal: left.decimal,
        style: LedgerTokens.title(p.ink),
      ),
      Text(
        s.format('left_on_date', {
          'date': LedgerFormat.dayMonthFull(last.date, bangla: bn),
        }),
        style: LedgerTokens.small(p.ink2),
      ),
      if (!hidden && last.date.isAfter(today)) ...[
        const SizedBox(height: LedgerTokens.space8),
        LedgerChart.steppedLine(
          height: 88,
          showScale: false,
          points: [
            ChartPoint(
              label: '',
              value: totalNow / 100.0,
              x: today.millisecondsSinceEpoch.toDouble(),
            ),
            // The line is level until the day a payment falls due.
            ChartPoint(
              label: '',
              value: totalNow / 100.0,
              x: today.millisecondsSinceEpoch.toDouble(),
              isFuture: true,
            ),
            for (final item in items)
              ChartPoint(
                label: '',
                value: item.leftAfterMinor / 100.0,
                x: (item.date.isBefore(today) ? today : item.date)
                    .millisecondsSinceEpoch
                    .toDouble(),
                isFuture: true,
              ),
          ],
          startLabel: s.t('axis_today'),
          endLabel: LedgerFormat.shortDate(last.date, bangla: bn),
          semanticsLabel: s.t('chart_ahead_label'),
        ),
      ],
      for (final item in items.take(2))
        EntryRow(
          title: widget.store.partyLabel(item.party),
          subtitle: _comingUpLine(item, s, bn),
          amountText: money(item.amountMinor),
          onTap: widget.onOpenComingUp,
        ),
    ];
  }

  /// "Thu 24 Dec, keep cash ready", "Sat 2 Jan, same as last 6 months".
  String _comingUpLine(ComingUpItem item, AppStrings s, bool bn) {
    final date = LedgerFormat.dayDate(item.date, bangla: bn);
    final count =
        LedgerFormat.digits('${item.basisCount ?? 0}', bangla: bn);
    switch (item.basis) {
      case 'hand':
        return s.format('coming_keep_cash', {'date': date});
      case 'notice':
        return s.format('coming_from_notice', {'date': date});
      case 'changed':
        return s.format('coming_changed', {'date': date});
      case 'every_days':
        return s.format('coming_every_days', {
          'date': date,
          'count': LedgerFormat.digits(
            '${LedgerFormat.roundDays(item.basisCount ?? 30)}',
            bangla: bn,
          ),
        });
      default:
        return item.amountVaries
            ? s.format('coming_amount_changes', {'date': date})
            : s.format('coming_same_months', {'date': date, 'count': count});
    }
  }

  /// The day the ledger began: its first entry or its first opening balance.
  DateTime _firstDay(List<Account> accounts, DateTime now) {
    int? first;
    for (final e in widget.store.entries) {
      if (first == null || e.occurredAt < first) first = e.occurredAt;
    }
    for (final a in accounts) {
      final at = a.openingAt;
      if (at != null && at > 0 && (first == null || at < first)) first = at;
    }
    final today = DateTime(now.year, now.month, now.day);
    if (first == null) return today;
    final dt = DateTime.fromMillisecondsSinceEpoch(first);
    final day = DateTime(dt.year, dt.month, dt.day);
    return day.isAfter(today) ? today : day;
  }

  /// The total balance as steps over the range, by the time each one fell.
  /// The biggest jump carries the name of what made it.
  List<_TotalStep> _totalLine({
    required List<Account> accounts,
    required Map<int, List<BalanceStep>> stepsByAcc,
    required int startTotal,
    required Map<int, int> startBalances,
    required int startMs,
    required int nowMs,
    required int totalNow,
    required AppStrings s,
  }) {
    if (nowMs <= startMs) return const [];
    final events = <({int ms, int accountId, int balance})>[
      for (final a in accounts)
        for (final st in stepsByAcc[a.id!] ?? const <BalanceStep>[])
          if (st.atMs >= startMs && st.atMs <= nowMs)
            (ms: st.atMs, accountId: a.id!, balance: st.balanceMinor),
    ]..sort((a, b) => a.ms.compareTo(b.ms));

    final current = Map<int, int>.of(startBalances);
    int running = startTotal;
    final raw = <_TotalStep>[(ms: startMs, total: startTotal, note: null)];
    int i = 0;
    while (i < events.length) {
      final ms = events[i].ms;
      while (i < events.length && events[i].ms == ms) {
        final ev = events[i];
        running += ev.balance - (current[ev.accountId] ?? 0);
        current[ev.accountId] = ev.balance;
        i++;
      }
      if (running != raw.last.total) {
        raw.add((ms: ms, total: running, note: null));
      }
    }

    // Name the biggest jump, when it is a big part of the picture.
    if (raw.length >= 2) {
      int low = raw.first.total;
      int high = raw.first.total;
      int at = -1;
      int most = 0;
      for (int k = 0; k < raw.length; k++) {
        if (raw[k].total < low) low = raw[k].total;
        if (raw[k].total > high) high = raw[k].total;
        if (k == 0) continue;
        final jump = (raw[k].total - raw[k - 1].total).abs();
        if (jump > most) {
          most = jump;
          at = k;
        }
      }
      if (at > 0 && most * 10 >= (high - low) * 3) {
        final name = _nameOfJump(raw[at].ms, s);
        if (name != null) {
          raw[at] = (ms: raw[at].ms, total: raw[at].total, note: name);
        }
      }
    }

    // The line ends at the total shown above it.
    raw.add((ms: nowMs, total: totalNow, note: null));

    // A long ledger has more steps than the chart has points across.
    const most = 320;
    if (raw.length <= most) return raw;
    final out = <_TotalStep>[raw.first];
    final span = nowMs - startMs;
    int bucket = -1;
    for (int k = 1; k < raw.length; k++) {
      final b = ((raw[k].ms - startMs) * most) ~/ span;
      if (b == bucket && k != raw.length - 1) {
        final keep = out.last.note ?? raw[k].note;
        out[out.length - 1] = (ms: out.last.ms, total: raw[k].total, note: keep);
      } else {
        out.add(raw[k]);
        bucket = b;
      }
    }
    return out;
  }

  /// What the biggest entry at [ms] is called: its party, or its category.
  String? _nameOfJump(int ms, AppStrings s) {
    LedgerEntry? found;
    for (final e in widget.store.entries) {
      if (e.occurredAt != ms || e.kind == EntryKind.move) continue;
      if (found == null || e.amountMinor > found.amountMinor) found = e;
    }
    if (found == null) return null;
    // A short name is written out. A person's name and number stay off the
    // chart, and the jump is called by what it was.
    final party = widget.store.partyLabel(found.party);
    if (party.isNotEmpty &&
        party.length <= 14 &&
        !RegExp(r'\d').hasMatch(party)) {
      return s.category(party);
    }
    final category = s.category(found.category);
    if (category.isNotEmpty) return category;
    return found.kind == EntryKind.income
        ? s.t('jump_income')
        : s.t('kind_${found.kind}');
  }

  /// Every entry of today, up to five, and never fewer than the latest three.
  List<LedgerEntry> _latest(List<LedgerEntry> entries, DateTime now) {
    final sorted = [...entries]
      ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
    final dayStart =
        DateTime(now.year, now.month, now.day).millisecondsSinceEpoch;
    final today = sorted.where((e) => e.occurredAt >= dayStart).length;
    return sorted.take(today.clamp(3, 5)).toList();
  }

  String _entryTitle(LedgerEntry e, AppStrings s) {
    final party = widget.store.partyLabel(e.party);
    if (party.isNotEmpty) return party;
    final category = s.category(e.category);
    return category.isNotEmpty ? category : s.t('kind_${e.kind}');
  }

  /// "Groceries, bKash, 9:12 am", "Family, bKash, yesterday 7:45 pm",
  /// "Eating out, cash, Sunday".
  String _entrySubtitle(LedgerEntry e, AppStrings s, bool bn, DateTime now) {
    final store = widget.store;
    final at = DateTime.fromMillisecondsSinceEpoch(e.occurredAt);
    final day = DateTime(at.year, at.month, at.day);
    final today = DateTime(now.year, now.month, now.day);
    final daysAgo = today.difference(day).inDays;
    final time = LedgerFormat.time12h(at, bangla: bn);
    final String when;
    if (daysAgo <= 0) {
      when = time;
    } else if (daysAgo == 1) {
      when = s.format('yesterday_time', {'time': time});
    } else if (daysAgo < 7) {
      when = LedgerFormat.weekdayFull(at.weekday, bangla: bn);
    } else {
      when = LedgerFormat.shortDate(at, bangla: bn);
    }

    final account =
        store.accounts.where((a) => a.id == e.accountId).firstOrNull;
    final String? where;
    if (account == null) {
      where = null;
    } else if (account.type == AccountType.cash && account.name == 'Cash') {
      where = s.t('cash_in_line');
    } else {
      where = store.accountLabel(account);
    }

    // With no party the title already says what it was.
    final category = s.category(e.category);
    final named = (e.party ?? '').isNotEmpty;
    final what = category.isNotEmpty ? category : s.t('kind_${e.kind}');
    return [if (named) what, if (where != null) where, when].join(', ');
  }

  String _entryAmount(LedgerEntry e, CountryPack pack, bool bn, bool hidden) {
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
