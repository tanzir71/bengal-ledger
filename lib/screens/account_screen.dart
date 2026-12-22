import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/strings.dart';
import '../app/tokens.dart';
import '../data/models.dart';
import '../ledger/balance_check.dart';
import '../ledger/balance_history.dart';
import '../ledger/totals.dart';
import '../widgets/ledger_chart.dart';
import '../widgets/parts.dart';
import 'missing_money_screen.dart' show checkEntryName, checkMessageEntry;

/// Screen 08: Account. The balance and the time of its message, the change,
/// the line over time with any gap shaded, the range, then Came in, Went out
/// and Charges for the range. Three tabs: Checks, Entries, Charges.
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

/// One row of the Checks tab: a message that printed a balance.
typedef _CheckLine = ({
  int messageId,
  int atMs,
  int? shouldBe,
  int says,
  ComputedCheck? check,
});

class _AccountScreenState extends State<AccountScreen> {
  int _tabIndex = 0;
  int _rangeIndex = 0; // 0 = Month, 1 = 3 months, 2 = Year, 3 = All

  Future<String?> _askText({
    required String title,
    required String initial,
    bool number = false,
  }) {
    final s = widget.store.strings;
    String typed = initial;
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextFormField(
          initialValue: initial,
          autofocus: true,
          keyboardType: number
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.text,
          onChanged: (v) => typed = v,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(s.t('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, typed),
            child: Text(s.t('save')),
          ),
        ],
      ),
    );
  }

  Future<void> _renameAccount(Account acc) async {
    final name = await _askText(
      title: widget.store.strings.t('rename'),
      initial: acc.name,
    );
    if (name == null || name.trim().isEmpty) return;
    await widget.store.repos?.accounts.rename(acc.id!, name.trim());
    await widget.store.reload();
    if (mounted) setState(() {});
  }

  /// Cash has no message to give its balance, so the user can set it. The
  /// balance the account began with moves by the difference.
  Future<void> _setCashBalance(Account acc) async {
    final typed = await _askText(
      title: widget.store.strings.t('set_balance'),
      initial: MoneyMinor.formatPlain(widget.store.accountBalanceMinor(acc)),
      number: true,
    );
    if (typed == null) return;
    final target = MoneyMinor.tryParse(LedgerFormat.toLatinDigits(typed));
    if (target == null) return;
    final diff = target - widget.store.accountBalanceMinor(acc);
    await widget.store.repos?.accounts.updateOpening(
      acc.id!,
      acc.openingMinor + diff,
    );
    await widget.store.reload();
    if (mounted) setState(() {});
  }

  Future<void> _closeAccount(Account acc) async {
    final navigator = Navigator.of(context);
    await widget.store.repos?.accounts.updateState(
      acc.id!,
      AccountState.closed,
    );
    await widget.store.reload();
    navigator.maybePop();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final store = widget.store;
    final s = store.strings;
    final pack = store.primaryPack;
    final bn = s.isBangla;
    final hidden = store.hideAmounts;
    final now = store.now;
    final nowMs = now.millisecondsSinceEpoch;

    final acc = store.accounts.cast<Account?>().firstWhere(
          (a) => a?.id == widget.accountId,
          orElse: () => null,
        );
    if (acc == null) {
      return Scaffold(
        appBar: LedgerCloseBar(title: '', closeLabel: s.t('back'), back: true),
        body: Padding(
          padding: const EdgeInsets.all(LedgerTokens.sidePadding),
          child: Text(s.t('account_gone'), style: LedgerTokens.body(p.ink2)),
        ),
      );
    }
    final accId = acc.id!;
    final isCash = acc.type == AccountType.cash;
    final name = store.accountLabel(acc);

    String money(int minor, {bool plus = false, bool change = false}) =>
        LedgerFormat.money(
          minor,
          pack: pack,
          signed: change,
          plusForPositive: plus || change,
          banglaDigits: bn,
          hidden: hidden,
        );
    String dayAndTime(int ms) {
      final dt = DateTime.fromMillisecondsSinceEpoch(ms);
      return '${LedgerFormat.shortDate(dt, bangla: bn)}, '
          '${LedgerFormat.time12h(dt, bangla: bn)}';
    }

    final tabs = isCash
        ? [s.t('tab_entries'), s.t('tab_charges')]
        : [s.t('tab_checks'), s.t('tab_entries'), s.t('tab_charges')];
    final tabIndex = _tabIndex < tabs.length ? _tabIndex : 0;
    final onChecks = !isCash && tabIndex == 0;
    final onEntries = tabIndex == (isCash ? 0 : 1);

    // The account, its entries and its messages, as the ledger sums read them.
    final accInfo = AccountInfo(
      id: accId,
      name: acc.name,
      type: acc.type,
      currency: acc.currency,
      state: acc.state,
      openingMinor: acc.openingMinor,
      openingAtMs: acc.openingAt,
      purse: acc.purse,
      balanceStepMinor: acc.balanceStepMinor,
    );
    final accEntries = [
      for (final e in store.entries)
        if (e.id != null && (e.accountId == accId || e.toAccountId == accId)) e,
    ];
    EntryRecord record(LedgerEntry e) => EntryRecord(
          id: e.id!,
          kind: e.kind,
          amountMinor: e.amountMinor,
          feeMinor: e.feeMinor,
          currency: e.currency,
          accountId: e.accountId,
          toAccountId: e.toAccountId,
          occurredAtMs: e.occurredAt,
          source: e.source,
        );
    final entryRecs = [for (final e in accEntries) record(e)];
    final balanceMessages = [
      for (final m in store.messages)
        if (m.id != null && m.accountId == accId && m.statedBalanceMinor != null)
          m,
    ];
    final messageRecs = [
      for (final m in balanceMessages)
        BalanceMessageRecord(
          id: m.id!,
          accountId: accId,
          receivedAtMs: m.receivedAt,
          statedBalanceMinor: m.statedBalanceMinor!,
          state: m.state,
        ),
    ];
    final steps = BalanceHistoryEngine.buildAccountSteps(
      account: accInfo,
      allEntries: entryRecs,
      allMessages: messageRecs,
      entryIdsByMessage: store.entryIdsByMessage,
    );
    final balance = store.accountBalanceMinor(acc);

    // The range begins where the user picked, or where the account began.
    int firstMs = acc.openingAt != null && acc.openingAt! > 0
        ? acc.openingAt!
        : nowMs;
    for (final e in accEntries) {
      if (e.occurredAt < firstMs) firstMs = e.occurredAt;
    }
    final today = DateTime(now.year, now.month, now.day);
    final firstAt = DateTime.fromMillisecondsSinceEpoch(firstMs);
    var firstDay = DateTime(firstAt.year, firstAt.month, firstAt.day);
    if (firstDay.isAfter(today)) firstDay = today;
    final picked = switch (_rangeIndex) {
      0 => DateTime(now.year, now.month, 1),
      1 => DateTime(now.year, now.month - 2, 1),
      2 => DateTime(now.year, 1, 1),
      _ => firstDay,
    };
    final rangeStart = picked.isBefore(firstDay) ? firstDay : picked;
    final startMs = rangeStart.millisecondsSinceEpoch;
    final balanceAtStart = BalanceHistoryEngine.balanceAt(steps, startMs - 1);
    final change = balance - balanceAtStart;

    // Came in, Went out and Charges for the range.
    final rangeEntries = [
      for (final e in accEntries)
        if (e.occurredAt >= startMs && e.occurredAt <= nowMs) e,
    ];
    int cameIn = 0;
    int wentOut = 0;
    int charges = 0;
    for (final e in rangeEntries) {
      final delta =
          entryDeltaForAccount(record(e), accId, accountType: acc.type);
      if (delta > 0) cameIn += delta;
      if (delta < 0) wentOut += -delta;
      if (e.accountId == accId) charges += e.feeMinor;
    }

    // The checks of this account, oldest first as the ledger works them out.
    final accChecks = [
      for (final c in store.computedChecks)
        if (c.accountId == accId) c,
    ];
    final openGaps = [
      for (final c in accChecks)
        if (c.state == CheckState.open) c,
    ];

    // The line over time: the balance at the start of the range, every step
    // since, and the balance now. Money that is missing leaves the line in
    // the middle of its gap, since no message says when it went.
    final line = <({int ms, int minor})>[
      (ms: startMs, minor: balanceAtStart),
      for (final st in steps)
        if (st.atMs > startMs && st.atMs <= nowMs)
          (ms: st.atMs, minor: st.balanceMinor),
    ];
    for (final g in openGaps) {
      if (g.midAtMs <= startMs || g.midAtMs > nowMs) continue;
      for (int i = 0; i < line.length; i++) {
        if (line[i].ms >= g.midAtMs && line[i].ms < g.toAtMs) {
          line[i] = (ms: line[i].ms, minor: line[i].minor - g.gapMinor);
        }
      }
      line.add((
        ms: g.midAtMs,
        minor: BalanceHistoryEngine.balanceAt(steps, g.midAtMs) - g.gapMinor,
      ));
    }
    line.sort((a, b) => a.ms.compareTo(b.ms));
    line.add((ms: nowMs, minor: balance));
    final daysOfData = today.difference(firstDay).inDays + 1;
    final showChart = !hidden && daysOfData >= 3 && line.length >= 3;

    String gapDays(ComputedCheck g, {bool month = false}) {
      final from = DateTime.fromMillisecondsSinceEpoch(g.fromAtMs);
      final to = DateTime.fromMillisecondsSinceEpoch(g.toAtMs);
      final sameMonth = from.year == to.year && from.month == to.month;
      return s.format('days_range', {
        'from': sameMonth
            ? LedgerFormat.digits('${from.day}', bangla: bn)
            : LedgerFormat.shortDate(from, bangla: bn),
        'to': sameMonth && !month
            ? LedgerFormat.digits('${to.day}', bangla: bn)
            : LedgerFormat.shortDate(to, bangla: bn),
      });
    }

    // Where the balance comes from: its message, or the entries.
    final lastMessage = isCash ? null : store.lastBalanceMessage(accId);
    final kindWord = switch (acc.type) {
      AccountType.wallet => s.t('account_wallet'),
      AccountType.cash => s.t('account_cash'),
      AccountType.savings => s.t('account_savings'),
      AccountType.credit => s.t('account_credit'),
      _ => s.t('account_bank'),
    };
    final String sourceLine;
    if (lastMessage == null) {
      sourceLine = s.format('account_from_entries', {'kind': kindWord});
    } else {
      final at = DateTime.fromMillisecondsSinceEpoch(lastMessage.receivedAt);
      final sameDay =
          at.year == now.year && at.month == now.month && at.day == now.day;
      sourceLine = sameDay
          ? s.format('account_from_message_at', {
              'kind': kindWord,
              'time': LedgerFormat.time12h(at, bangla: bn),
            })
          : s.format('account_from_message_on', {
              'kind': kindWord,
              'date': LedgerFormat.shortDate(at, bangla: bn),
            });
    }

    final splitBalance = LedgerFormat.splitMoney(
      balance,
      pack: pack,
      showSign: true,
      signed: balance < 0,
      banglaDigits: bn,
      hidden: hidden,
    );

    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(sourceLine, style: LedgerTokens.small(p.ink3)),
        Semantics(
          label: hidden
              ? s.t('amount_hidden')
              : '$name ${splitBalance.prefix}${splitBalance.whole}'
                  '${splitBalance.decimal}',
          child: ExcludeSemantics(
            child: SplitMoneyText(
              prefix: splitBalance.prefix,
              whole: splitBalance.whole,
              decimal: splitBalance.decimal,
              style: LedgerTokens.total(p.ink),
            ),
          ),
        ),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: money(change, change: true),
                style: LedgerTokens.small(change >= 0 ? p.inColor : p.ink),
              ),
              TextSpan(
                text: ' ${s.format('since_date', {
                      'date': LedgerFormat.dayMonthFull(rangeStart, bangla: bn),
                    })}',
                style: LedgerTokens.small(p.ink3),
              ),
            ],
          ),
        ),
        if (showChart) ...[
          const SizedBox(height: LedgerTokens.space12),
          LedgerChart.steppedLine(
            height: 150,
            points: [
              for (final pt in line)
                ChartPoint(
                  label: '',
                  value: pt.minor / 100.0,
                  x: pt.ms.toDouble(),
                ),
            ],
            alertBands: [
              for (final g in openGaps)
                if (g.toAtMs > startMs && g.fromAtMs < nowMs)
                  ChartBand.span(
                    (g.fromAtMs < startMs ? startMs : g.fromAtMs).toDouble(),
                    g.toAtMs.toDouble(),
                    topLabel: money(g.gapMinor.abs()),
                    bottomLabel: gapDays(g),
                  ),
            ],
            domainStart: startMs.toDouble(),
            domainEnd: nowMs.toDouble(),
            startLabel: LedgerFormat.axisDate(rangeStart, bangla: bn),
            endLabel: LedgerFormat.axisDate(now, bangla: bn),
            scaleLabel: (v) => LedgerFormat.scale(v, pack: pack, bangla: bn),
            semanticsLabel: s.format('chart_account_label', {'account': name}),
          ),
        ] else
          const SizedBox(height: LedgerTokens.space4),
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
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            border: Border.symmetric(horizontal: BorderSide(color: p.line)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _figure(p, s.t('came_in'), money(cameIn), p.inColor),
              _figure(p, s.t('went_out'), money(wentOut), p.ink),
              _figure(p, s.t('charges_label'), money(charges), p.ink),
            ],
          ),
        ),
        PageTabs(
          tabs: tabs,
          index: tabIndex,
          onChanged: (i) => setState(() => _tabIndex = i),
        ),
      ],
    );

    // What is under the tabs, one builder for each row, so that a long
    // history is built only as it comes into view.
    final rows = <Widget Function()>[];
    Widget quiet(String words) => Padding(
          padding: const EdgeInsets.symmetric(vertical: LedgerTokens.space16),
          child: Text(words, style: LedgerTokens.body(p.ink2)),
        );

    if (onChecks) {
      final lines = _checkLines(
        acc: acc,
        accInfo: accInfo,
        accChecks: accChecks,
        balanceMessages: balanceMessages,
        messageRecs: messageRecs,
        entryRecs: entryRecs,
      );
      if (lines.isEmpty) {
        rows.add(() => quiet(s.t('worked_out')));
      } else {
        // With large text each row names its two figures itself.
        if (!_largeText(context)) rows.add(() => _checksHead(p, s, name));
        for (final l in lines) {
          rows.add(() => _checkRow(p, s, l, acc, name, money, dayAndTime));
        }
      }
    } else if (onEntries) {
      final blocks = _dayBlocks(rangeEntries, [
        for (final g in openGaps)
          if (g.midAtMs >= startMs && g.midAtMs <= nowMs) g,
      ]);
      if (blocks.isEmpty) {
        rows.add(() => quiet(s.t('no_entries_range')));
      } else {
        final balanceAfter = BalanceHistoryEngine.balanceAfterEachEntry(
          accounts: [accInfo],
          allEntries: entryRecs,
          allMessages: messageRecs,
          entryIdsByMessage: store.entryIdsByMessage,
        );
        final accById = {for (final a in store.accounts) a.id!: a};
        final manyMonths = blocks.first.day.year != blocks.last.day.year ||
            blocks.first.day.month != blocks.last.day.month;
        rows.add(() => const SizedBox(height: LedgerTokens.space4));
        for (int i = 0; i < blocks.length; i++) {
          final block = blocks[i];
          final newMonth = manyMonths &&
              (i == 0 ||
                  blocks[i - 1].day.month != block.day.month ||
                  blocks[i - 1].day.year != block.day.year);
          rows.add(
            () => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (newMonth)
                  Padding(
                    padding: const EdgeInsets.only(top: 12, bottom: 4),
                    child: Text(
                      LedgerFormat.monthYear(block.day, bangla: bn),
                      style: LedgerTokens.label(p.ink2),
                    ),
                  ),
                DayGroup(
                  dayNumber:
                      LedgerFormat.digits('${block.day.day}', bangla: bn),
                  weekday: LedgerFormat.weekdayShort(
                    block.day.weekday,
                    bangla: bn,
                  ),
                  children: [
                    for (final item in block.items)
                      if (item.gap != null)
                        EntryRow(
                          dense: true,
                          title: item.gap!.waitingForReview
                              ? s.t('waiting_for_answer')
                              : s.t('not_explained'),
                          subtitle: gapDays(item.gap!, month: true),
                          subtitleColor: p.alert,
                          amountText: money(item.gap!.gapMinor.abs()),
                          type: EntryRowType.ask,
                          onTap: () => widget.onOpenGap(item.gap!),
                        )
                      else
                        _entryRow(
                          s,
                          item.entry!,
                          accId,
                          accById,
                          balanceAfter,
                          money,
                        ),
                  ],
                ),
              ],
            ),
          );
        }
      }
    } else {
      final months = _chargesByMonth(accEntries, accId);
      if (months.isEmpty) {
        rows.add(() => quiet(s.t('no_charges')));
      } else {
        rows.add(() => const SizedBox(height: LedgerTokens.space4));
        for (final m in months) {
          rows.add(
            () => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LedgerTableRow(
                  label: LedgerFormat.monthYear(m.month, bangla: bn),
                  primaryValue: money(m.total),
                ),
                for (final k in m.kinds)
                  LedgerTableRow(
                    kind: LedgerTableRowKind.sub,
                    label: s.t(k.key),
                    primaryValue: money(k.value),
                  ),
                const SizedBox(height: LedgerTokens.space8),
              ],
            ),
          );
        }
      }
    }

    return Scaffold(
      appBar: LedgerCloseBar(
        title: name,
        closeLabel: s.t('back'),
        back: true,
        icons: [
          PopupMenuButton<String>(
            tooltip: s.t('more_actions'),
            icon: Icon(Icons.more_horiz, color: p.ink, size: 22),
            onSelected: (v) {
              if (v == 'rename') _renameAccount(acc);
              if (v == 'set_balance') _setCashBalance(acc);
              if (v == 'close') _closeAccount(acc);
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'rename', child: Text(s.t('rename'))),
              if (isCash)
                PopupMenuItem(
                  value: 'set_balance',
                  child: Text(s.t('set_balance')),
                ),
              PopupMenuItem(value: 'close', child: Text(s.t('close_account'))),
            ],
          ),
        ],
      ),
      body: ListView.builder(
        padding: const EdgeInsets.fromLTRB(
          LedgerTokens.sidePadding,
          LedgerTokens.space4,
          LedgerTokens.sidePadding,
          LedgerTokens.space28,
        ),
        itemCount: rows.length + 1,
        itemBuilder: (context, i) => i == 0 ? header : rows[i - 1](),
      ),
    );
  }

  Widget _figure(LedgerPalette p, String label, String value, Color color) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: LedgerTokens.small(p.ink3)),
          Text(value, style: LedgerTokens.strong(color)),
        ],
      ),
    );
  }

  /// Every message that printed a balance, newest first. Each pair of
  /// balances is one check, named by the later message. The first message
  /// has no balance before it, so it is checked against what the account
  /// began with.
  List<_CheckLine> _checkLines({
    required Account acc,
    required AccountInfo accInfo,
    required List<ComputedCheck> accChecks,
    required List<LedgerMessage> balanceMessages,
    required List<BalanceMessageRecord> messageRecs,
    required List<EntryRecord> entryRecs,
  }) {
    // Card balances are not checked, as with cash.
    if (acc.type == AccountType.card) return const [];
    final store = widget.store;
    final lines = <_CheckLine>[
      for (final c in accChecks.reversed)
        (
          messageId: c.toMessageId,
          atMs: c.toAtMs,
          shouldBe: c.expectedMinor,
          says: c.statedMinor,
          check: c,
        ),
    ];

    BalanceMessageRecord? first;
    if (accChecks.isNotEmpty) {
      for (final m in messageRecs) {
        if (m.id == accChecks.first.fromMessageId) first = m;
      }
    } else {
      for (final m in messageRecs) {
        if (m.state != MessageState.booked) continue;
        if (first == null || m.receivedAtMs < first.receivedAtMs) first = m;
      }
    }
    if (first != null) {
      final linked = <int>{
        for (final m in messageRecs)
          if (m.state == MessageState.booked)
            ...?store.entryIdsByMessage[m.id],
      };
      lines.add((
        messageId: first.id,
        atMs: first.receivedAtMs,
        shouldBe: BalanceCheckEngine.expectedAtFirstMessage(
          account: accInfo,
          first: first,
          allEntries: entryRecs,
          entryIdsByMessage: store.entryIdsByMessage,
          printedLinkedEntryIds: linked,
        ),
        says: first.statedBalanceMinor,
        check: null,
      ));
    }
    return lines;
  }

  Widget _checksHead(LedgerPalette p, AppStrings s, String name) {
    final style = LedgerTokens.label(p.ink3);
    return Container(
      margin: const EdgeInsets.only(top: LedgerTokens.space4),
      constraints: const BoxConstraints(minHeight: 28),
      padding: const EdgeInsets.symmetric(vertical: 5),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.lineStrong)),
      ),
      child: Row(
        children: [
          Expanded(child: Text(s.t('checks_after'), style: style)),
          Text(s.t('checks_should_be'), style: style),
          SizedBox(
            width: 84,
            child: Text(
              s.format('account_says', {'account': name}),
              textAlign: TextAlign.right,
              style: style,
            ),
          ),
          const SizedBox(width: 30),
        ],
      ),
    );
  }

  Widget _checkRow(
    LedgerPalette p,
    AppStrings s,
    _CheckLine l,
    Account acc,
    String name,
    String Function(int minor, {bool plus, bool change}) money,
    String Function(int ms) dayAndTime,
  ) {
    final store = widget.store;
    final accId = acc.id!;
    final c = l.check;
    final entry = checkMessageEntry(store, l.messageId, accId);
    final title = entry == null
        ? s.t('check_balance_message')
        : checkEntryName(store, entry, accId);

    final isOpen = c != null && c.state == CheckState.open;
    final isLeft = c != null && c.state == CheckState.left;
    // A printed balance may be rounded to the step of its account.
    final step = acc.balanceStepMinor < 1 ? 1 : acc.balanceStepMinor;
    final agrees = c != null
        ? c.state == CheckState.ok
        : l.shouldBe != null && (l.shouldBe! - l.says).abs() < step;

    final String second;
    if (isOpen) {
      second = c.waitingForReview
          ? s.t('waiting_for_answer')
          : s.format(c.gapMinor > 0 ? 'check_missing' : 'check_arrived', {
              'amount': money(c.gapMinor.abs()),
            });
    } else if (isLeft && c.gapMinor != 0) {
      second = s.format('check_left', {'amount': money(c.gapMinor.abs())});
    } else {
      second = dayAndTime(l.atMs);
    }

    final VoidCallback? onTap = isOpen
        ? () => widget.onOpenGap(c)
        : (entry == null ? null : () => widget.onOpenEntry(entry));

    final large = _largeText(context);
    final shouldBe = l.shouldBe == null ? '' : money(l.shouldBe!);
    final says = money(l.says);
    final names = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: large ? null : 1,
          overflow: large ? null : TextOverflow.ellipsis,
          style: LedgerTokens.strong(isOpen ? p.alert : p.ink),
        ),
        Text(
          second,
          maxLines: large ? null : 1,
          overflow: large ? null : TextOverflow.ellipsis,
          style: LedgerTokens.small(isOpen ? p.alert : p.ink3),
        ),
      ],
    );
    final mark = SizedBox(
      width: 30,
      child: Align(
        alignment: Alignment.centerRight,
        child: isOpen
            ? Icon(Icons.chevron_right, size: 22, color: p.alert)
            : (agrees ? Icon(Icons.check, size: 20, color: p.inColor) : null),
      ),
    );

    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.only(top: 4, bottom: 5),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p.line)),
        ),
        child: large
            ? Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        names,
                        if (shouldBe.isNotEmpty)
                          Text(
                            '${s.t('checks_should_be')} $shouldBe',
                            style: LedgerTokens.small(p.ink2),
                          ),
                        Text(
                          '${s.format('account_says', {'account': name})} '
                          '$says',
                          style: LedgerTokens.strong(isOpen ? p.alert : p.ink),
                        ),
                      ],
                    ),
                  ),
                  mark,
                ],
              )
            : Row(
                children: [
                  Expanded(child: names),
                  const SizedBox(width: LedgerTokens.space8),
                  Text(shouldBe, style: LedgerTokens.small(p.ink2)),
                  SizedBox(
                    width: 84,
                    child: Text(
                      says,
                      textAlign: TextAlign.right,
                      style: LedgerTokens.strong(isOpen ? p.alert : p.ink),
                    ),
                  ),
                  mark,
                ],
              ),
      ),
    );
  }

  /// The same rule the parts use to stack a row when the text is large.
  static bool _largeText(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(14) >= 22;

  /// Entries and gaps by day, newest first. A gap has no hour of its own, so
  /// it comes after the entries of its day.
  List<
      ({
        DateTime day,
        List<({LedgerEntry? entry, ComputedCheck? gap})> items,
      })> _dayBlocks(List<LedgerEntry> entries, List<ComputedCheck> gaps) {
    int startOfDay(int ms) {
      final dt = DateTime.fromMillisecondsSinceEpoch(ms);
      return DateTime(dt.year, dt.month, dt.day).millisecondsSinceEpoch;
    }

    final timeline = <({int atMs, LedgerEntry? entry, ComputedCheck? gap})>[
      for (final e in entries) (atMs: e.occurredAt, entry: e, gap: null),
      for (final g in gaps) (atMs: startOfDay(g.midAtMs), entry: null, gap: g),
    ]..sort((a, b) => b.atMs.compareTo(a.atMs));

    final blocks = <({
      DateTime day,
      List<({LedgerEntry? entry, ComputedCheck? gap})> items,
    })>[];
    for (final item in timeline) {
      final dt = DateTime.fromMillisecondsSinceEpoch(item.atMs);
      final day = DateTime(dt.year, dt.month, dt.day);
      if (blocks.isEmpty || blocks.last.day != day) {
        blocks.add((day: day, items: [(entry: item.entry, gap: item.gap)]));
      } else {
        blocks.last.items.add((entry: item.entry, gap: item.gap));
      }
    }
    return blocks;
  }

  /// A row of the Ledger of 06. The account is this one, so the second line
  /// leaves its name out.
  Widget _entryRow(
    AppStrings s,
    LedgerEntry e,
    int accId,
    Map<int, Account> accById,
    Map<int, int> balanceAfter,
    String Function(int minor, {bool plus, bool change}) money,
  ) {
    final store = widget.store;
    final from = e.accountId != null ? accById[e.accountId!] : null;
    final to = e.toAccountId != null ? accById[e.toAccountId!] : null;
    final isIn = e.kind == EntryKind.income ||
        e.kind == EntryKind.refund ||
        e.kind == EntryKind.paidBack;
    final isMoved = e.kind == EntryKind.move || e.kind == EntryKind.saving;
    final party = store.partyLabel(e.party);
    final category = s.category(e.category);
    // The charge is named on the account that paid it.
    final charge = e.feeMinor > 0 && e.accountId == accId
        ? s.format('charge_in_line', {'amount': money(e.feeMinor)})
        : '';

    final String title;
    final String subtitle;
    if (e.kind == EntryKind.move && from != null && to != null) {
      title = s.format('move_title', {
        'from': store.accountLabel(from),
        'to': store.accountLabel(to),
      });
      subtitle = [s.t('own_money_moved'), if (charge.isNotEmpty) charge]
          .join(', ');
    } else if (e.kind == EntryKind.refund && party.isNotEmpty) {
      title = '${category.isNotEmpty ? category : s.t('kind_refund')}, $party';
      subtitle = charge;
    } else {
      final what = category.isNotEmpty
          ? category
          : switch (e.kind) {
              EntryKind.income => s.t('ledger_income'),
              EntryKind.saving => s.t('ledger_saving'),
              EntryKind.spend => '',
              _ => s.t('kind_${e.kind}'),
            };
      title = party.isNotEmpty
          ? party
          : (what.isNotEmpty ? what : s.t('kind_${e.kind}'));
      subtitle = [
        if (party.isNotEmpty && what.isNotEmpty) what,
        if (charge.isNotEmpty) charge,
      ].join(', ');
    }

    final after = balanceAfter[e.id!];
    return EntryRow(
      dense: true,
      title: title,
      subtitle: subtitle,
      amountText: money(e.amountMinor, plus: isIn),
      balanceAfterText: after != null ? money(after) : null,
      type: isIn
          ? EntryRowType.inFlow
          : (isMoved ? EntryRowType.moved : EntryRowType.outFlow),
      onTap: () => widget.onOpenEntry(e),
    );
  }

  /// The charges this account paid, by month, newest first, and under each
  /// month the kind of payment the charge was for, the largest first.
  List<({DateTime month, int total, List<MapEntry<String, int>> kinds})>
      _chargesByMonth(List<LedgerEntry> entries, int accId) {
    final cashIds = {
      for (final a in widget.store.accounts)
        if (a.type == AccountType.cash) a.id,
    };
    final byMonth = <int, ({DateTime month, int total, Map<String, int> kinds})>{};
    for (final e in entries) {
      if (e.accountId != accId || e.feeMinor <= 0) continue;
      final dt = DateTime.fromMillisecondsSinceEpoch(e.occurredAt);
      final key = dt.year * 12 + dt.month;
      final String kind;
      if (e.kind == EntryKind.move || e.kind == EntryKind.saving) {
        kind = cashIds.contains(e.toAccountId)
            ? 'charge_kind_cash_out'
            : 'charge_kind_move';
      } else {
        kind = 'charge_kind_pay';
      }
      final was = byMonth[key];
      final kinds = was?.kinds ?? <String, int>{};
      kinds[kind] = (kinds[kind] ?? 0) + e.feeMinor;
      byMonth[key] = (
        month: DateTime(dt.year, dt.month),
        total: (was?.total ?? 0) + e.feeMinor,
        kinds: kinds,
      );
    }
    final keys = byMonth.keys.toList()..sort((a, b) => b.compareTo(a));
    return [
      for (final k in keys)
        (
          month: byMonth[k]!.month,
          total: byMonth[k]!.total,
          kinds: byMonth[k]!.kinds.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value)),
        ),
    ];
  }
}
