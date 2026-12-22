import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/strings.dart';
import '../app/tokens.dart';
import '../data/models.dart' show Purse;
import '../ledger/pairing.dart' show categoryGroup;
import '../ledger/reports.dart';
import '../ledger/totals.dart';
import '../widgets/ledger_chart.dart';
import '../widgets/parts.dart';

/// Reports: one page with a month to choose and three tabs, Cash flow (14,
/// and 23 in the dark), Spending (20) and Trend (21). The icon at top right
/// opens the statement (16).
class ReportsScreen extends StatefulWidget {
  final LedgerStore store;
  final int initialTab;
  final VoidCallback? onOpenStatement;
  final void Function({String? kind, String? category, String? monthKey})?
      onFilterLedger;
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

  /// The range on Trend: 6 months, 12 months, or every month there is.
  int _rangeIndex = 0;

  LedgerStore get _store => widget.store;
  AppStrings get _s => widget.store.strings;
  bool get _bn => _s.isBangla;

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

  /// "Tapping any row opens 06 with that filter", for the month on screen.
  void _openLedger({String? kind, String? category}) {
    final m = _selectedMonth;
    widget.onFilterLedger?.call(
      kind: kind,
      category: category,
      monthKey:
          '${m.year.toString().padLeft(4, '0')}-${m.month.toString().padLeft(2, '0')}',
    );
  }

  /// How many months there are from the first one with an entry to this
  /// one, both counted. One when nothing has been entered yet.
  int _monthsOfEntries() {
    final now = _store.now;
    var first = DateTime(now.year, now.month, 1);
    for (final e in _store.entries) {
      final d = DateTime.fromMillisecondsSinceEpoch(e.occurredAt);
      final m = DateTime(d.year, d.month, 1);
      if (m.isBefore(first)) first = m;
    }
    return (now.year - first.year) * 12 + now.month - first.month + 1;
  }

  /// The month in the top bar opens the months there are, newest first.
  void _chooseMonth() {
    final now = _store.now;
    final count = math.min(_monthsOfEntries(), 120);
    final months = [
      for (int i = 0; i < count; i++) DateTime(now.year, now.month - i, 1),
    ];
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final p = LedgerPalette.of(ctx);
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.7,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    LedgerTokens.sidePadding,
                    LedgerTokens.space20,
                    LedgerTokens.sidePadding,
                    LedgerTokens.space4,
                  ),
                  child: Text(
                    _s.t('rep_choose_month'),
                    style: LedgerTokens.smallStrong(p.ink2),
                  ),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.only(bottom: LedgerTokens.space12),
                    children: [
                      for (final m in months)
                        InkWell(
                          onTap: () {
                            Navigator.pop(ctx);
                            setState(() => _selectedMonth = m);
                          },
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 48),
                            padding: const EdgeInsets.symmetric(
                              horizontal: LedgerTokens.sidePadding,
                            ),
                            alignment: Alignment.centerLeft,
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    LedgerFormat.monthYear(m, bangla: _bn),
                                    style: m == _selectedMonth
                                        ? LedgerTokens.strong(p.ink)
                                        : LedgerTokens.body(p.ink),
                                  ),
                                ),
                                if (m == _selectedMonth)
                                  Icon(Icons.check, size: 20, color: p.ink),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// An amount for a table: two decimals, a true minus, no currency sign.
  String _money(int minor, {bool plus = false, bool whole = false}) =>
      LedgerFormat.money(
        minor,
        pack: _store.primaryPack,
        signed: true,
        plusForPositive: plus,
        banglaDigits: _bn,
        wholeOnly: whole,
        hidden: _store.hideAmounts,
      );

  String _percent(double value) => LedgerFormat.digits(
        '${value < 0 ? LedgerFormat.trueMinus : ''}'
        '${value.abs().toStringAsFixed(1)}%',
        bangla: _bn,
      );

  String _scale(double value) =>
      LedgerFormat.scale(value, pack: _store.primaryPack, bangla: _bn);

  /// The cash flow of the month on screen, and of the same days of the month
  /// before it.
  ({CashFlowReport current, CashFlowReport previous}) _cashFlows(
    List<EntryRecord> entries,
  ) {
    final accounts = _accountInfos();
    final printed = _printedMessages();
    final to = _periodEndForMonth(_selectedMonth);
    final last = ReportsEngine.sameDaysLastMonthRange(to);
    CashFlowReport of(DateTime from, DateTime to) => ReportsEngine.cashFlow(
          accounts: accounts,
          entries: entries,
          printedMessages: printed,
          entryIdsByMessage: _store.entryIdsByMessage,
          checks: _store.computedChecks,
          from: from,
          to: to,
          currency: _store.primaryPack.currency,
          purseFilter: _store.purseFilter,
        );
    return (current: of(_selectedMonth, to), previous: of(last.from, last.to));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) => _page(context),
    );
  }

  Widget _page(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = _s;
    final purse = _store.purseFilter;
    final List<Widget> body = switch (_tabIndex) {
      0 => _cashFlowTab(context),
      1 => _spendingTab(context),
      _ => _trendTab(context),
    };

    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The top bar: the month, which opens the choice of months, and
          // the statement.
          SizedBox(
            height: 48,
            child: Row(
              children: [
                const SizedBox(width: LedgerTokens.sidePadding - 8),
                Tooltip(
                  message: s.t('rep_choose_month'),
                  child: InkWell(
                    onTap: _chooseMonth,
                    borderRadius:
                        BorderRadius.circular(LedgerTokens.radiusControl),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 48),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            LedgerFormat.monthYear(_selectedMonth, bangla: _bn),
                            style: LedgerTokens.strong(p.ink),
                          ),
                          const SizedBox(width: 4),
                          Icon(Icons.expand_more, size: 20, color: p.ink),
                        ],
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: s.t('statement'),
                  onPressed: widget.onOpenStatement,
                  icon: Icon(Icons.description_outlined, size: 20, color: p.ink),
                ),
                const SizedBox(width: 6),
              ],
            ),
          ),
          if (_store.hasWorkItems)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: LedgerTokens.sidePadding,
              ),
              child: ChipGroup(
                children: [
                  LedgerChip(
                    label: s.t('purse_all'),
                    selected: purse == 'all',
                    onTap: () => _store.setPurseFilter('all'),
                  ),
                  LedgerChip(
                    label: s.t('purse_personal'),
                    selected: purse == Purse.personal,
                    onTap: () => _store.setPurseFilter(Purse.personal),
                  ),
                  LedgerChip(
                    label: s.t('purse_work'),
                    selected: purse == Purse.work,
                    onTap: () => _store.setPurseFilter(Purse.work),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: LedgerTokens.sidePadding,
            ),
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
              // Each tab starts at its top.
              key: ValueKey<int>(_tabIndex),
              padding: EdgeInsets.fromLTRB(
                LedgerTokens.sidePadding,
                // The range control of Trend brings its own space above.
                _tabIndex == 2 ? LedgerTokens.space4 : LedgerTokens.space16,
                LedgerTokens.sidePadding,
                LedgerTokens.space28,
              ),
              children: body,
            ),
          ),
        ],
      ),
    );
  }

  /// The small words, the main figure with its decimals in grey, and under
  /// it one line the tab gives.
  List<Widget> _mainFigure(
    BuildContext context, {
    required String label,
    required int minor,
    Widget? under,
  }) {
    final p = LedgerPalette.of(context);
    final hidden = _store.hideAmounts;
    final parts = LedgerFormat.splitMoney(
      minor,
      pack: _store.primaryPack,
      showSign: true,
      signed: true,
      banglaDigits: _bn,
      hidden: hidden,
    );
    return [
      Text(label, style: LedgerTokens.small(p.ink3)),
      Semantics(
        label: hidden
            ? _s.t('amount_hidden')
            : '${parts.prefix}${parts.whole}${parts.decimal}',
        child: ExcludeSemantics(
          child: SplitMoneyText(
            prefix: parts.prefix,
            whole: parts.whole,
            decimal: parts.decimal,
            style: LedgerTokens.total(p.ink),
          ),
        ),
      ),
      if (under != null) under,
    ];
  }

  /// A line of words with one part of it written strongly, wherever the
  /// language puts that part.
  Widget _richLine(
    String template, {
    required String slot,
    required String value,
    required TextStyle strong,
    required TextStyle quiet,
  }) {
    final mark = '{$slot}';
    final at = template.indexOf(mark);
    if (at < 0) return Text(template, style: quiet);
    return Text.rich(
      TextSpan(
        children: [
          if (at > 0) TextSpan(text: template.substring(0, at), style: quiet),
          TextSpan(text: value, style: strong),
          if (at + mark.length < template.length)
            TextSpan(
              text: template.substring(at + mark.length),
              style: quiet,
            ),
        ],
      ),
    );
  }

  /// The head of a table: small quiet words, over a stronger rule unless
  /// the first row under it brings its own.
  Widget _tableHead(
    BuildContext context,
    String label,
    List<(String, double)> columns, {
    bool rule = true,
  }) {
    final p = LedgerPalette.of(context);
    final style = LedgerTokens.label(p.ink3);
    return _TableLine(
      label: label,
      labelStyle: style,
      cells: [for (final c in columns) _Cell(c.$1, c.$2, style)],
      minHeight: rule ? 28 : 24,
      ruleBelow: rule ? p.lineStrong : null,
    );
  }

  /// The sources of the money that came in, largest first, up to four. With
  /// more than four, the last row is the rest together, so the rows still
  /// add up to the money in.
  List<({String label, int now, int before})> _sources(
    CashFlowReport cur,
    CashFlowReport prev,
  ) {
    int now(String n) => cur.inBySourceMinor[n] ?? 0;
    int before(String n) => prev.inBySourceMinor[n] ?? 0;
    final names = {
      ...cur.inBySourceMinor.keys,
      ...prev.inBySourceMinor.keys,
    }.where((n) => now(n) != 0 || before(n) != 0).toList()
      ..sort((a, b) {
        final byNow = now(b).compareTo(now(a));
        if (byNow != 0) return byNow;
        final byBefore = before(b).compareTo(before(a));
        return byBefore != 0 ? byBefore : a.compareTo(b);
      });
    String shown(String name) {
      final translated = _s.category(name);
      return translated != name ? translated : _store.partyLabel(name);
    }

    if (names.length <= 4) {
      return [
        for (final n in names) (label: shown(n), now: now(n), before: before(n)),
      ];
    }
    // Money with no name on it goes with the rest.
    final top = names.where((n) => n != 'Other').take(3).toList();
    final rest = names.where((n) => !top.contains(n));
    return [
      for (final n in top) (label: shown(n), now: now(n), before: before(n)),
      (
        label: _s.t('group_other'),
        now: rest.fold<int>(0, (sum, n) => sum + now(n)),
        before: rest.fold<int>(0, (sum, n) => sum + before(n)),
      ),
    ];
  }

  /// 14 Cash flow: the closing balance, the share of the money in that was
  /// not spent, a bridge from opening to closing, and the statement.
  List<Widget> _cashFlowTab(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = _s;
    final bn = _bn;
    final flows = _cashFlows(_entryRecords());
    final cur = flows.current;
    final prev = flows.previous;

    final share = cur.shareLeftPercent;
    Widget? under;
    if (share != null && share >= 0) {
      under = _richLine(
        s.t('rep_not_spent'),
        slot: 'percent',
        value: _percent(share),
        strong: LedgerTokens.small(p.inColor),
        quiet: LedgerTokens.small(p.ink3),
      );
    } else if (share != null) {
      under = _richLine(
        s.t('rep_spent_over'),
        slot: 'amount',
        value: _money(cur.spentMinor - cur.inMinor),
        strong: LedgerTokens.smallStrong(p.ink),
        quiet: LedgerTokens.small(p.ink3),
      );
    }

    // The bridge. Each step starts where the one before it ended. "Other" is
    // lent, borrowed, repaid and not explained together.
    var level = cur.openingMinor;
    ChartBarGroup step(String label, int change) {
      final from = level;
      level += change;
      return ChartBarGroup(
        label: label,
        bars: [
          ChartBar(from / 100, level / 100, change >= 0 ? p.inColor : p.ink),
        ],
      );
    }

    final bridge = [
      ChartBarGroup(
        label: LedgerFormat.shortDate(cur.from, bangla: bn),
        bars: [ChartBar(0, cur.openingMinor / 100, p.barMuted)],
      ),
      step(s.t('in_label'), cur.inMinor),
      step(s.t('rep_bar_back'), cur.paidBackMinor),
      step(s.t('spent_label'), -cur.spentMinor),
      step(s.t('saved_label'), -cur.savedMinor),
      step(
        s.t('group_other'),
        cur.borrowedIntoAccountMinor -
            cur.lentMinor -
            cur.repaidMinor +
            cur.notExplainedMinor,
      ),
      ChartBarGroup(
        label: LedgerFormat.shortDate(cur.to, bangla: bn),
        strong: true,
        bars: [ChartBar(0, cur.closingMinor / 100, p.ink)],
      ),
    ];
    // No chart while amounts are hidden, as on Home.
    final hasBridge = !_store.hideAmounts &&
        bridge.any((g) => g.bars.any((b) => b.from != b.to));

    // The statement. Rows that are zero in both columns are left out.
    final rows = <Widget>[];
    void add(
      String label,
      String value,
      String compare, {
      bool sub = false,
      bool total = false,
      Color? color,
      VoidCallback? onTap,
    }) {
      rows.add(_TableLine(
        label: label,
        labelStyle: total
            ? LedgerTokens.strong(p.ink)
            : sub
                ? LedgerTokens.small(p.ink2)
                : LedgerTokens.body(p.ink),
        cells: [
          _Cell(
            value,
            100,
            sub
                ? LedgerTokens.small(p.ink2)
                : LedgerTokens.strong(color ?? p.ink),
          ),
          _Cell(compare, 96, LedgerTokens.small(p.ink3)),
        ],
        minHeight: total ? 40 : (sub ? 30 : 36),
        indent: sub ? 12 : 0,
        // The last row has an ink rule above it.
        ruleAbove: total ? p.ink : null,
        ruleBelow: total ? null : p.line,
        onTap: onTap,
      ));
    }

    bool shown(int a, int b) => a != 0 || b != 0;
    void inflow(String label, int now, int before, String kind) {
      if (!shown(now, before)) return;
      add(
        label,
        _money(now, plus: true),
        _money(before),
        color: now > 0 ? p.inColor : null,
        onTap: () => _openLedger(kind: kind),
      );
    }

    void outflow(String label, int now, int before, String kind) {
      if (!shown(now, before)) return;
      add(
        label,
        _money(-now),
        _money(-before),
        onTap: () => _openLedger(kind: kind),
      );
    }

    add(
      s.t('opening_balance'),
      _money(cur.openingMinor),
      _money(prev.openingMinor),
    );
    inflow(s.t('rep_money_in'), cur.inMinor, prev.inMinor, 'income');
    if (shown(cur.inMinor, prev.inMinor)) {
      for (final src in _sources(cur, prev)) {
        add(src.label, _money(src.now), _money(src.before), sub: true);
      }
    }
    inflow(
      s.t('rep_paid_back'),
      cur.paidBackMinor,
      prev.paidBackMinor,
      'paid_back',
    );
    inflow(
      s.t('kind_borrowed'),
      cur.borrowedIntoAccountMinor,
      prev.borrowedIntoAccountMinor,
      'borrowed',
    );
    outflow(s.t('spent_label'), cur.spentMinor, prev.spentMinor, 'spend');
    outflow(s.t('saved_label'), cur.savedMinor, prev.savedMinor, 'saving');
    outflow(s.t('kind_lent'), cur.lentMinor, prev.lentMinor, 'lent');
    outflow(s.t('kind_repaid'), cur.repaidMinor, prev.repaidMinor, 'repaid');
    if (shown(cur.notExplainedMinor, prev.notExplainedMinor)) {
      add(
        s.t('not_explained'),
        _money(cur.notExplainedMinor, plus: true),
        _money(prev.notExplainedMinor, plus: true),
        color: cur.notExplainedMinor != 0 ? p.alert : null,
      );
    }
    add(
      s.t('closing_balance'),
      _money(cur.closingMinor),
      _money(prev.closingMinor),
      total: true,
    );

    String days(DateTime to) => s.format('days_range', {
          'from': LedgerFormat.digits('1', bangla: bn),
          'to': LedgerFormat.shortDate(to, bangla: bn),
        });

    return [
      ..._mainFigure(
        context,
        label: s.format('rep_closing_on', {
          'date': LedgerFormat.dayMonthFull(cur.to, bangla: bn),
        }),
        minor: cur.closingMinor,
        under: under,
      ),
      if (hasBridge) ...[
        const SizedBox(height: 14),
        LedgerChart.bars(
          groups: bridge,
          barWidth: 30,
          scaleLabel: _scale,
          semanticsLabel: s.format('rep_bridge_says', {
            'opening': _money(cur.openingMinor),
            'from': LedgerFormat.dayMonthFull(cur.from, bangla: bn),
            'closing': _money(cur.closingMinor),
            'to': LedgerFormat.dayMonthFull(cur.to, bangla: bn),
          }),
        ),
      ],
      const SizedBox(height: LedgerTokens.space16),
      _tableHead(context, s.t('statement'), [
        (days(cur.to), 100),
        (days(prev.to), 96),
      ]),
      ...rows,
    ];
  }

  /// 20 Spending: what was spent, the difference from the same days last
  /// month, both months as lines, then the three groups with size bars and
  /// the change.
  List<Widget> _spendingTab(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = _s;
    final bn = _bn;
    final entries = _entryRecords();
    final flows = _cashFlows(entries);
    final cur = flows.current;
    final prev = flows.previous;
    final sp = ReportsEngine.spending(
      current: cur,
      previousSameDays: prev,
      entries: entries,
      currency: _store.primaryPack.currency,
      purseFilter: _store.purseFilter,
    );

    final lastWhole = sp.dailyCumulativeLastMonthWhole;
    final hasLast = lastWhole.any((v) => v != 0);
    final lastDate = LedgerFormat.dayMonthFull(prev.to, bangla: bn);
    final diff = sp.spentMinor - sp.lastMonthSameDaysSpentMinor;
    Widget? under;
    if (hasLast && diff == 0) {
      under = Text(
        s.format('rep_same_as_by', {'date': lastDate}),
        style: LedgerTokens.small(p.ink3),
      );
    } else if (hasLast) {
      under = _richLine(
        s.format('rep_than_by', {'date': lastDate}),
        slot: 'change',
        value: s.format(diff > 0 ? 'rep_more' : 'rep_less', {
          'amount': _money(diff.abs()),
        }),
        strong: LedgerTokens.smallStrong(p.ink),
        quiet: LedgerTokens.small(p.ink3),
      );
    }

    // Both months day by day, over the days of the longer one.
    List<ChartPoint> line(List<int> cumulative) => [
          for (int d = 1; d <= cumulative.length; d++)
            ChartPoint(
              label: LedgerFormat.digits('$d', bangla: bn),
              value: cumulative[d - 1] / 100,
              x: d.toDouble(),
            ),
        ];
    final points = line(sp.dailyCumulativeThisMonth);
    final days = math.max(
      DateTime(cur.from.year, cur.from.month + 1, 0).day,
      hasLast ? lastWhole.length : 0,
    );

    // The three groups, and under each its categories, largest first. One
    // bar scale for all of them.
    int now(String n) => sp.categoriesMinor[n] ?? 0;
    int before(String n) => sp.lastMonthCategoriesMinor[n] ?? 0;
    final names = {
      ...sp.categoriesMinor.keys,
      ...sp.lastMonthCategoriesMinor.keys,
    }.where((n) => now(n) != 0 || before(n) != 0).toList();
    var longest = 0;
    for (final n in names) {
      longest = math.max(longest, now(n).abs());
    }
    final rows = <Widget>[];
    for (final (group, key) in const [
      ('Fixed', 'group_fixed'),
      ('Everyday', 'group_everyday'),
      ('Other', 'group_other'),
    ]) {
      final inGroup = names.where((n) => categoryGroup(n) == group).toList()
        ..sort((a, b) {
          final byAmount = now(b).compareTo(now(a));
          return byAmount != 0 ? byAmount : a.compareTo(b);
        });
      if (inGroup.isEmpty) continue;
      // A little air above every group but the first.
      if (rows.isNotEmpty) rows.add(const SizedBox(height: LedgerTokens.space4));
      rows.add(_TableLine(
        label: s.t(key),
        labelStyle: LedgerTokens.strong(p.ink),
        cells: [
          _Cell(
            _money(sp.groupsMinor[group] ?? 0),
            82,
            LedgerTokens.strong(p.ink),
          ),
          _Cell(
            _money(sp.groupChangeMinor[group] ?? 0, plus: true),
            76,
            LedgerTokens.small(p.ink3),
          ),
        ],
        minHeight: 32,
        ruleBelow: p.lineStrong,
      ));
      for (final n in inGroup) {
        rows.add(_TableLine(
          label: s.category(n),
          labelStyle: LedgerTokens.body(p.ink),
          labelWidth: 108,
          bar: _SizeBar(
            fraction: longest == 0 ? 0 : now(n).abs() / longest,
            // Money that came back is the only green one.
            color: now(n) < 0 ? p.inColor : p.ink,
          ),
          cells: [
            _Cell(_money(now(n)), 82, LedgerTokens.strong(p.ink)),
            _Cell(
              _money(now(n) - before(n), plus: true),
              76,
              LedgerTokens.small(p.ink3),
            ),
          ],
          minHeight: 32,
          ruleBelow: p.line,
          onTap: () => _openLedger(category: n),
        ));
      }
    }

    return [
      ..._mainFigure(
        context,
        label: s.format('rep_spent_days', {
          'from': LedgerFormat.digits('1', bangla: bn),
          'to': LedgerFormat.dayMonthFull(cur.to, bangla: bn),
        }),
        minor: sp.spentMinor,
        under: under,
      ),
      // With under three days of data, the chart is left out. So it is
      // while amounts are hidden.
      if (points.length >= 3 && !_store.hideAmounts) ...[
        const SizedBox(height: LedgerTokens.space4),
        LedgerChart.steppedLine(
          points: points,
          comparePoints: hasLast ? line(lastWhole) : null,
          startLabel: LedgerFormat.digits('1', bangla: bn),
          endLabel: LedgerFormat.digits('$days', bangla: bn),
          domainStart: 1,
          domainEnd: days.toDouble(),
          mainLabel: LedgerFormat.monthFull(cur.from.month, bangla: bn),
          compareLabel: hasLast
              ? LedgerFormat.monthFull(prev.from.month, bangla: bn)
              : null,
          scaleLabel: _scale,
          height: 126,
          semanticsLabel: s.format('rep_lines_say', {
            'now': _money(sp.spentMinor),
            'date': LedgerFormat.dayMonthFull(cur.to, bangla: bn),
            'last': _money(sp.lastMonthSameDaysSpentMinor),
            'lastDate': lastDate,
          }),
        ),
      ],
      const SizedBox(height: LedgerTokens.space8),
      // Each group row brings the rule of this table.
      _tableHead(
        context,
        s.t('category_label'),
        [
          (
            s.format('rep_against', {
              'month': LedgerFormat.monthShort(prev.from.month, bangla: bn),
            }),
            158,
          ),
        ],
        rule: false,
      ),
      ...rows,
    ];
  }

  /// 21 Trend: the average left over from complete months, paired bars, and
  /// a table, newest first. A month opens its Cash flow.
  List<Widget> _trendTab(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = _s;
    final bn = _bn;
    final now = _store.now;
    final pack = _store.primaryPack;
    final entries = _entryRecords();
    final tr = ReportsEngine.trend(
      accounts: _accountInfos(),
      entries: entries,
      printedMessages: _printedMessages(),
      entryIdsByMessage: _store.entryIdsByMessage,
      checks: _store.computedChecks,
      now: now,
      currency: pack.currency,
      monthCount: switch (_rangeIndex) {
        0 => 6,
        1 => 12,
        _ => math.min(_monthsOfEntries(), 120),
      },
      purseFilter: _store.purseFilter,
    );

    // Months before the first one with anything in it are left out.
    bool hasData(MonthTrendRow m) => m.inMinor != 0 || m.spentMinor != 0;
    final first = tr.months.indexWhere(hasData);
    final months = first < 0
        ? tr.months.sublist(tr.months.length - 1)
        : tr.months.sublist(first);

    String shortName(MonthTrendRow m) {
      final name = LedgerFormat.monthShort(m.month, bangla: bn);
      if (m.year == now.year) return name;
      return '$name ${LedgerFormat.digits('${m.year}', bangla: bn)}';
    }

    final quiet = LedgerTokens.small(p.ink2);
    final faint = LedgerTokens.small(p.ink3);
    final average = tr.averageLeftMinor;
    final averaged = tr.averagedMonths;
    final hasAverage = average != null && averaged.length >= 2;
    final share = tr.averageLeftPercent;
    final covered = ReportsEngine.daysCovered(
      entries: entries,
      now: now,
      currency: pack.currency,
      totalBalanceMinor: _store.totalBalanceMinor,
      purseFilter: _store.purseFilter,
    );

    // The bars hold the newest two years at most. The table has every month.
    final drawn =
        months.length > 24 ? months.sublist(months.length - 24) : months;
    final hasChart =
        !_store.hideAmounts && months.where(hasData).length >= 2;

    final fy = ReportsEngine.fiscalYearRange(
      yearStartsMonth: pack.yearStartsMonth,
      asOf: now,
    );
    String monthOfYear(DateTime d) =>
        '${LedgerFormat.monthShort(d.month, bangla: bn)} '
        '${LedgerFormat.digits('${d.year}', bangla: bn)}';
    final yearName = fy.from.month == 1
        ? LedgerFormat.digits('${fy.from.year}', bangla: bn)
        : s.format('year_range', {
            'from': monthOfYear(fy.from),
            'to': monthOfYear(fy.to),
          });

    Widget keyOf(Color color, String words) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 8, height: 8, color: color),
            const SizedBox(width: 6),
            Text(words, style: LedgerTokens.label(p.ink2)),
          ],
        );

    return [
      RangeSelector(
        labels: [s.t('rep_range_6'), s.t('rep_range_12'), s.t('range_all')],
        index: _rangeIndex,
        onChanged: (i) => setState(() => _rangeIndex = i),
      ),
      const SizedBox(height: LedgerTokens.space4),
      // With one month of data, the table only.
      if (hasAverage) ...[
        ..._mainFigure(
          context,
          label: s.format('rep_average_head', {
            'from': LedgerFormat.monthFull(averaged.first.month, bangla: bn),
            'to': LedgerFormat.monthFull(averaged.last.month, bangla: bn),
          }),
          minor: average,
          under: share == null
              ? null
              : _richLine(
                  s.t('rep_of_money_in'),
                  slot: 'percent',
                  value: _percent(share),
                  strong: LedgerTokens.smallStrong(p.ink),
                  quiet: faint,
                ),
        ),
        if (covered != null)
          Text(
            s.format('days_covered', {
              'days': LedgerFormat.digits(
                '${covered.daysCovered}',
                bangla: bn,
              ),
            }),
            style: quiet,
          ),
      ],
      if (hasChart) ...[
        const SizedBox(height: LedgerTokens.space16),
        LedgerChart.bars(
          groups: [
            for (final m in drawn)
              ChartBarGroup(
                label: LedgerFormat.monthShort(m.month, bangla: bn),
                strong: m.year == now.year && m.month == now.month,
                bars: [
                  ChartBar(0, m.inMinor / 100, p.barMuted),
                  ChartBar(0, m.spentMinor / 100, p.ink),
                ],
              ),
          ],
          barWidth: 17,
          barGap: 1,
          height: 168,
          scaleLabel: _scale,
          semanticsLabel: s.format('rep_bars_say', {
            'from': LedgerFormat.monthFull(drawn.first.month, bangla: bn),
            'to': LedgerFormat.monthFull(drawn.last.month, bangla: bn),
          }),
        ),
        const SizedBox(height: LedgerTokens.space8),
        // A key, because the bars come in pairs.
        Row(
          children: [
            keyOf(p.barMuted, s.t('in_label')),
            const SizedBox(width: LedgerTokens.space16),
            keyOf(p.ink, s.t('spent_label')),
          ],
        ),
        const SizedBox(height: LedgerTokens.space4),
      ],
      const SizedBox(height: LedgerTokens.space16),
      _tableHead(context, s.t('range_month'), [
        (s.t('in_label'), 62),
        (s.t('spent_label'), 66),
        (s.t('rep_left'), 60),
        (s.t('rep_closing'), 92),
      ]),
      for (final m in months.reversed)
        _TableLine(
          label: m.isComplete
              ? shortName(m)
              : s.format('month_so_far', {'month': shortName(m)}),
          labelStyle: LedgerTokens.strong(p.ink),
          cells: [
            // In and Spent are in whole units here.
            _Cell(_money(m.inMinor, whole: true), 62, quiet),
            _Cell(_money(m.spentMinor, whole: true), 66, quiet),
            _Cell(
              m.leftPercent == null ? '' : _percent(m.leftPercent!),
              60,
              quiet,
            ),
            _Cell(_money(m.closingMinor), 92, LedgerTokens.strong(p.ink)),
          ],
          minHeight: 38,
          ruleBelow: p.line,
          onTap: () => setState(() {
            _selectedMonth = DateTime(m.year, m.month, 1);
            _tabIndex = 0;
          }),
        ),
      if (hasAverage && !months.last.isComplete) ...[
        const SizedBox(height: LedgerTokens.space12),
        Text(
          s.format('rep_not_over', {
            'month': LedgerFormat.monthFull(months.last.month, bangla: bn),
          }),
          style: faint,
        ),
      ],
      // The year, from a row at the foot.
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
                      Text(yearName, style: quiet),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: p.ink3),
              ],
            ),
          ),
        ),
      ],
    ];
  }
}

/// One number of a table line, in a column of a fixed width.
class _Cell {
  final String text;
  final double width;
  final TextStyle style;
  const _Cell(this.text, this.width, this.style);
}

/// One line of a table: a label, sometimes a size bar after it, and numbers
/// in right-aligned columns. A line that can be tapped is 48 high, even
/// where the drawing is smaller.
class _TableLine extends StatelessWidget {
  final String label;
  final TextStyle labelStyle;
  final List<_Cell> cells;
  final double minHeight;
  final double indent;
  final Color? ruleAbove;
  final Color? ruleBelow;

  /// With a width, the label takes that much and [bar] fills what is left
  /// before the numbers, so every bar starts at the same left edge.
  final double? labelWidth;
  final Widget? bar;
  final VoidCallback? onTap;

  const _TableLine({
    required this.label,
    required this.labelStyle,
    required this.cells,
    required this.minHeight,
    this.indent = 0,
    this.ruleAbove,
    this.ruleBelow,
    this.labelWidth,
    this.bar,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isLargeText = MediaQuery.textScalerOf(context).scale(14) >= 22;
    final Widget content = isLargeText
        // With large text the numbers go under the label.
        ? Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: labelStyle),
                Wrap(
                  spacing: 12,
                  children: [
                    for (final c in cells)
                      if (c.text.isNotEmpty) Text(c.text, style: c.style),
                  ],
                ),
              ],
            ),
          )
        : Row(
            children: [
              if (labelWidth == null)
                Expanded(child: Text(label, style: labelStyle))
              else ...[
                SizedBox(
                  width: labelWidth,
                  child: Text(
                    label,
                    style: labelStyle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Expanded(child: bar ?? const SizedBox.shrink()),
              ],
              for (final c in cells)
                SizedBox(
                  width: c.width,
                  // A number too long for its column is drawn smaller, never
                  // broken over two lines.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(c.text, style: c.style),
                  ),
                ),
            ],
          );
    final box = Container(
      constraints: BoxConstraints(
        minHeight: onTap != null ? math.max(48.0, minHeight) : minHeight,
      ),
      padding: EdgeInsets.only(left: indent),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        border: Border(
          top: ruleAbove == null
              ? BorderSide.none
              : BorderSide(color: ruleAbove!),
          bottom: ruleBelow == null
              ? BorderSide.none
              : BorderSide(color: ruleBelow!),
        ),
      ),
      child: content,
    );
    return onTap == null ? box : InkWell(onTap: onTap, child: box);
  }
}

/// A bar from the common left edge. The longest one fills the room there is.
class _SizeBar extends StatelessWidget {
  final double fraction;
  final Color color;
  const _SizeBar({required this.fraction, required this.color});

  @override
  Widget build(BuildContext context) {
    if (!(fraction > 0)) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, c) => Align(
        alignment: Alignment.centerLeft,
        child: Container(
          // The smallest bar is 2 wide.
          width: math.max(2.0, c.maxWidth * fraction.clamp(0.0, 1.0)),
          height: 8,
          color: color,
        ),
      ),
    );
  }
}
