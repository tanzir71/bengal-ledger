import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/strings.dart';
import '../app/tokens.dart';
import '../data/models.dart';
import '../ledger/recurring.dart';
import '../ledger/totals.dart';
import '../widgets/ledger_chart.dart';
import '../widgets/parts.dart';
import 'add_entry_screen.dart';

/// Screen 13: the payments of the next 30 days, and about what is left
/// after each one. Bills, rent, recharges and savings are found from past
/// entries. A parcel is added by hand.
class ComingUpScreen extends StatefulWidget {
  final LedgerStore store;

  /// "About 45 days of your usual spending", from M17.
  final int? daysCovered;

  /// The "+" of the bar. With none, Add opens on Parcel.
  final VoidCallback? onAdd;

  const ComingUpScreen({
    super.key,
    required this.store,
    this.daysCovered,
    this.onAdd,
  });

  @override
  State<ComingUpScreen> createState() => _ComingUpScreenState();
}

class _ComingUpScreenState extends State<ComingUpScreen> {
  /// The rhythms of a stored plan that only marks a payment the app found
  /// as paused or removed. It holds no date or amount of the user's.
  static const Set<String> _markerRhythms = {'monthly', 'every_days'};

  LedgerStore get _store => widget.store;

  List<ComingUpItem> _items() => RecurringEngine.buildComingUp(
        entries: [
          for (final e in _store.entries)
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
              source: e.source,
            ),
        ],
        storedPlans: [
          for (final pl in _store.plans)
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
        currency: _store.primaryPack.currency,
        now: _store.now,
        totalBalanceMinor: _store.totalBalanceMinor,
      );

  Plan? _planOf(int? id) {
    if (id == null) return null;
    for (final pl in _store.plans) {
      if (pl.id == id) return pl;
    }
    return null;
  }

  Plan _copy(Plan pl, {String? state, int? nextAt, int? amountMinor}) => Plan(
        id: pl.id,
        party: pl.party,
        category: pl.category,
        kind: pl.kind,
        amountMinor: amountMinor ?? pl.amountMinor,
        amountVaries: amountMinor == null ? pl.amountVaries : false,
        rhythm: pl.rhythm,
        nextAt: nextAt ?? pl.nextAt,
        state: state ?? pl.state,
        source: pl.source,
      );

  /// A stored plan for a payment the app found: its mark as paused or
  /// removed, or the date and amount the user gave it.
  Plan _planFor(
    ComingUpItem item, {
    required String state,
    String? rhythm,
    int? nextAt,
    int? amountMinor,
  }) =>
      Plan(
        party: item.party,
        category: item.category,
        kind: item.kind,
        amountMinor: amountMinor ?? item.amountMinor,
        amountVaries: rhythm == null && item.amountVaries,
        rhythm:
            rhythm ?? (item.basis == 'every_days' ? 'every_days' : 'monthly'),
        nextAt: nextAt ?? item.date.millisecondsSinceEpoch,
        state: state,
        source: PlanSource.found,
      );

  /// A parcel joins the ledger when the user taps Paid: an entry in cash,
  /// today.
  Future<void> _markPaid(ComingUpItem item) async {
    final r = _store.repos;
    final plan = _planOf(item.planId);
    if (r == null || plan == null) return;
    final currency = _store.primaryPack.currency;
    final cash = await r.accounts.ensureCashAccount(currency);
    final nowMs = _store.now.millisecondsSinceEpoch;
    await r.entries.insert(LedgerEntry(
      kind: EntryKind.spend,
      amountMinor: item.amountMinor,
      currency: currency,
      accountId: cash.id,
      party: item.party,
      category: item.category ?? 'Shopping',
      occurredAt: nowMs,
      source: EntrySource.hand,
      createdAt: nowMs,
      updatedAt: nowMs,
    ));
    await r.plans.update(_copy(plan, state: PlanState.done));
    await _store.reload();
  }

  Future<void> _pause(ComingUpItem item) async {
    final r = _store.repos;
    if (r == null) return;
    final plan = _planOf(item.planId);
    if (plan != null) {
      await r.plans.update(_copy(plan, state: PlanState.paused));
    } else {
      await r.plans.insert(_planFor(item, state: PlanState.paused));
    }
    await _store.reload();
  }

  Future<void> _resume(Plan plan) async {
    final r = _store.repos;
    if (r == null || plan.id == null) return;
    final marker = plan.source == PlanSource.found &&
        _markerRhythms.contains(plan.rhythm);
    if (marker) {
      // The app finds it from the entries again.
      await r.plans.delete(plan.id!);
    } else {
      await r.plans.update(_copy(plan, state: PlanState.active));
    }
    await _store.reload();
  }

  /// It is not expected any more.
  Future<void> _remove(ComingUpItem item) async {
    final r = _store.repos;
    if (r == null) return;
    final plan = _planOf(item.planId);
    if (plan == null) {
      await r.plans.insert(_planFor(item, state: PlanState.done));
    } else if (plan.source == PlanSource.hand) {
      await r.plans.delete(plan.id!);
    } else {
      await r.plans.update(_copy(plan, state: PlanState.done));
    }
    await _store.reload();
  }

  Future<void> _removePaused(Plan plan) async {
    final r = _store.repos;
    if (r == null || plan.id == null) return;
    if (plan.source == PlanSource.hand) {
      await r.plans.delete(plan.id!);
    } else {
      await r.plans.update(_copy(plan, state: PlanState.done));
    }
    await _store.reload();
  }

  /// The date or the amount, as the user knows it. A payment the app found
  /// keeps the user's values until it is paid.
  Future<void> _change(ComingUpItem item) async {
    final s = _store.strings;
    final bn = s.isBangla;
    final today = DateTime(_store.now.year, _store.now.month, _store.now.day);
    DateTime date = item.date.isBefore(today) ? today : item.date;
    String typed = MoneyMinor.formatPlain(item.amountMinor);

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final p = LedgerPalette.of(ctx);
        return StatefulBuilder(
          builder: (ctx, setSheet) => SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                LedgerTokens.sidePadding,
                LedgerTokens.space16,
                LedgerTokens.sidePadding,
                MediaQuery.of(ctx).viewInsets.bottom + LedgerTokens.space16,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _store.partyLabel(item.party),
                    style: LedgerTokens.title(p.ink),
                  ),
                  const SizedBox(height: LedgerTokens.space8),
                  LedgerTableRow(
                    label: s.t('date_label'),
                    primaryValue: LedgerFormat.dayDate(date, bangla: bn),
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: ctx,
                        initialDate: date,
                        firstDate: today,
                        lastDate: today.add(const Duration(days: 366)),
                      );
                      if (picked != null) setSheet(() => date = picked);
                    },
                  ),
                  const SizedBox(height: LedgerTokens.space12),
                  Text(s.t('amount_label'), style: LedgerTokens.label(p.ink2)),
                  const SizedBox(height: LedgerTokens.space4),
                  TextFormField(
                    initialValue: LedgerFormat.digits(typed, bangla: bn),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (v) => typed = v,
                  ),
                  const SizedBox(height: LedgerTokens.space12),
                  LedgerButton(
                    label: s.t('save'),
                    expand: true,
                    onPressed: () => Navigator.pop(ctx, true),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (saved != true) return;
    final amount = MoneyMinor.tryParse(LedgerFormat.toLatinDigits(typed));
    final r = _store.repos;
    if (r == null || amount == null || amount <= 0) return;
    final nextAt = DateTime(date.year, date.month, date.day)
        .millisecondsSinceEpoch;
    final plan = _planOf(item.planId);
    if (plan != null) {
      await r.plans.update(_copy(plan, nextAt: nextAt, amountMinor: amount));
    } else {
      await r.plans.insert(_planFor(
        item,
        state: PlanState.active,
        rhythm: RecurringEngine.changedRhythm,
        nextAt: nextAt,
        amountMinor: amount,
      ));
    }
    await _store.reload();
  }

  /// Hold a row: pause it, change its date or amount, or remove it. A
  /// parcel can be paid before its day.
  void _showMenu(List<(IconData, String, VoidCallback, bool)> actions) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        final p = LedgerPalette.of(ctx);
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (icon, label, run, alert) in actions)
                ListTile(
                  leading: Icon(icon, color: alert ? p.alert : p.ink),
                  title: Text(
                    label,
                    style: LedgerTokens.body(alert ? p.alert : p.ink),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    run();
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  void _itemMenu(ComingUpItem item) {
    final s = _store.strings;
    _showMenu([
      if (item.basis == 'hand' && item.planId != null)
        (Icons.check, s.t('paid_btn'), () => _markPaid(item), false),
      (Icons.pause, s.t('plan_pause'), () => _pause(item), false),
      (Icons.edit_outlined, s.t('plan_change'), () => _change(item), false),
      (Icons.delete_outline, s.t('remove'), () => _remove(item), true),
    ]);
  }

  void _pausedMenu(Plan plan) {
    final s = _store.strings;
    _showMenu([
      (Icons.play_arrow, s.t('plan_resume'), () => _resume(plan), false),
      (Icons.delete_outline, s.t('remove'), () => _removePaused(plan), true),
    ]);
  }

  void _add() {
    final onAdd = widget.onAdd;
    if (onAdd != null) {
      onAdd();
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AddEntryScreen(store: _store, initialKind: 'parcel'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = _store.strings;
    final pack = _store.primaryPack;
    final bn = s.isBangla;
    final hidden = _store.hideAmounts;
    final now = _store.now;
    final today = DateTime(now.year, now.month, now.day);

    final totalNow = _store.totalBalanceMinor;
    final items = _items();
    final paused = [
      for (final pl in _store.plans)
        if (pl.state == PlanState.paused) pl,
    ];

    String money(int minor) => LedgerFormat.money(
          minor,
          pack: pack,
          signed: minor < 0,
          banglaDigits: bn,
          hidden: hidden,
        );
    String digits(int value) => LedgerFormat.digits('$value', bangla: bn);

    final leftAfter = items.isEmpty ? totalNow : items.last.leftAfterMinor;
    final splitLeft = LedgerFormat.splitMoney(
      leftAfter,
      pack: pack,
      showSign: true,
      signed: leftAfter < 0,
      banglaDigits: bn,
      hidden: hidden,
    );
    final sum = items.fold<int>(0, (a, item) => a + item.amountMinor);

    // The biggest payment is named on the line.
    ComingUpItem? biggest;
    for (final item in items) {
      if (biggest == null || item.amountMinor > biggest.amountMinor) {
        biggest = item;
      }
    }
    DateTime onLine(ComingUpItem item) =>
        item.date.isBefore(today) ? today : item.date;

    // Payments of one day stand under one date.
    final days = <DateTime, List<ComingUpItem>>{};
    for (final item in items) {
      days.putIfAbsent(item.date, () => <ComingUpItem>[]).add(item);
    }

    return Scaffold(
      appBar: LedgerCloseBar(
        title: s.t('coming_up'),
        closeLabel: s.t('back'),
        back: true,
        icons: [
          IconButton(
            tooltip: s.t('add_payment_tip'),
            icon: Icon(Icons.add, color: p.ink, size: 24),
            onPressed: _add,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          LedgerTokens.sidePadding,
          LedgerTokens.space12,
          LedgerTokens.sidePadding,
          LedgerTokens.space20,
        ),
        children: [
          Text(
            items.isEmpty
                ? s.t('left_after_coming_up')
                : s.format('left_on_date', {
                    'date':
                        LedgerFormat.dayMonthFull(items.last.date, bangla: bn),
                  }),
            style: LedgerTokens.small(p.ink2),
          ),
          SplitMoneyText(
            prefix: splitLeft.prefix,
            whole: splitLeft.whole,
            decimal: splitLeft.decimal,
            style: LedgerTokens.total(p.ink),
          ),
          if (items.isNotEmpty)
            _FigureLine(
              template: s.t('now_less_coming'),
              figures: {'now': money(totalNow), 'sum': money(sum)},
            ),
          if (widget.daysCovered != null)
            Text(
              s.format('days_covered', {'days': digits(widget.daysCovered!)}),
              style: LedgerTokens.small(p.ink2),
            ),
          if (!hidden && items.isNotEmpty && items.last.date.isAfter(today)) ...[
            const SizedBox(height: LedgerTokens.space16),
            LedgerChart.steppedLine(
              height: 120,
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
                    x: onLine(item).millisecondsSinceEpoch.toDouble(),
                    isFuture: true,
                    note: identical(item, biggest) && items.length > 1
                        ? _store.partyLabel(item.party)
                        : null,
                  ),
              ],
              domainStart: today.millisecondsSinceEpoch.toDouble(),
              domainEnd: items.last.date.millisecondsSinceEpoch.toDouble(),
              startLabel: LedgerFormat.axisDate(today, bangla: bn),
              endLabel: LedgerFormat.axisDate(items.last.date, bangla: bn),
              scaleLabel: (v) => LedgerFormat.scale(v, pack: pack, bangla: bn),
              semanticsLabel: s.t('chart_ahead_label'),
            ),
          ],
          const SizedBox(height: LedgerTokens.space8),
          if (items.isEmpty && paused.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: LedgerTokens.space12),
              child: Text(s.t('coming_none'), style: LedgerTokens.body(p.ink2)),
            )
          else
            // The head of the table.
            Container(
              height: 32,
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: p.lineStrong)),
              ),
              child: Row(
                children: [
                  const SizedBox(width: 44),
                  Expanded(
                    child: Text(
                      s.t('coming_payment_head'),
                      style: LedgerTokens.label(p.ink2),
                    ),
                  ),
                  Text(
                    s.t('coming_amount_head'),
                    style: LedgerTokens.label(p.ink2),
                  ),
                ],
              ),
            ),
          for (final day in days.entries)
            DayGroup(
              dayNumber: digits(day.key.day),
              weekday: LedgerFormat.monthShort(day.key.month, bangla: bn),
              children: [
                for (final item in day.value) ...[
                  EntryRow(
                    title: _store.partyLabel(item.party),
                    subtitle: _how(item, s, bn),
                    amountText: item.amountVaries && item.basis != 'changed'
                        ? s.format('about_amount', {
                            'amount': money(item.amountMinor),
                          })
                        : money(item.amountMinor),
                    balanceAfterText: money(item.leftAfterMinor),
                    // Money put away is the user's own: it is drawn quietly.
                    type: item.kind == EntryKind.saving
                        ? EntryRowType.moved
                        : EntryRowType.outFlow,
                    dense: true,
                    onLongPress: () => _itemMenu(item),
                  ),
                  // "Parcels get a Paid button when their day comes."
                  if (item.basis == 'hand' &&
                      item.planId != null &&
                      !item.date.isAfter(today))
                    Align(
                      alignment: Alignment.centerLeft,
                      child: LedgerButton(
                        label: s.t('paid_btn'),
                        kind: LedgerButtonKind.quiet,
                        onPressed: () => _markPaid(item),
                      ),
                    ),
                ],
              ],
            ),
          // What the user paused is not counted. It waits here.
          for (final plan in paused)
            DayGroup(
              dayNumber: digits(
                DateTime.fromMillisecondsSinceEpoch(plan.nextAt).day,
              ),
              weekday: LedgerFormat.monthShort(
                DateTime.fromMillisecondsSinceEpoch(plan.nextAt).month,
                bangla: bn,
              ),
              children: [
                EntryRow(
                  title: _store.partyLabel(plan.party),
                  subtitle: s.t('plan_paused'),
                  amountText: money(plan.amountMinor),
                  type: EntryRowType.moved,
                  dense: true,
                  onLongPress: () => _pausedMenu(plan),
                ),
              ],
            ),
          const SizedBox(height: LedgerTokens.space12),
          Text(s.t('salary_note'), style: LedgerTokens.small(p.ink2)),
        ],
      ),
    );
  }

  /// The second line says how the app knows.
  static String _how(ComingUpItem item, AppStrings s, bool bn) {
    String n(int value) => LedgerFormat.digits('$value', bangla: bn);
    switch (item.basis) {
      case 'hand':
        return s.t('how_parcel');
      case 'notice':
        return s.t('how_notice');
      case 'changed':
        return s.t('how_changed');
      case 'every_days':
        return s.format('how_every_days', {
          'count': n(_roundDays(item.basisCount ?? 30)),
        });
      default:
        final day = _ordinal(item.basisDay ?? item.date.day, s, bn);
        if (item.kind == EntryKind.saving) {
          return s.format('how_monthly_saving', {'day': day});
        }
        if (item.amountVaries) {
          return s.format('how_monthly_varies', {'day': day});
        }
        final count = item.basisCount ?? 0;
        return count < 2
            ? s.format('how_monthly_plain', {'day': day})
            : s.format('how_monthly', {'day': day, 'count': n(count)});
    }
  }

  /// "Every 30 days or so": from 20 days up the gap is said to the nearest
  /// five, since a month is 30 or 31 days long.
  static int _roundDays(int days) =>
      days < 20 ? days : ((days + 2) ~/ 5) * 5;

  /// "2nd", "13th". Bangla writes the number alone.
  static String _ordinal(int day, AppStrings s, bool bn) {
    final teens = day % 100 >= 11 && day % 100 <= 13;
    final key = teens
        ? 'ordinal_other'
        : switch (day % 10) {
            1 => 'ordinal_one',
            2 => 'ordinal_two',
            3 => 'ordinal_three',
            _ => 'ordinal_other',
          };
    return s.format(key, {'n': LedgerFormat.digits('$day', bangla: bn)});
  }
}

/// A sentence with figures in it: the words quiet, the figures in ink.
class _FigureLine extends StatelessWidget {
  final String template;
  final Map<String, String> figures;

  const _FigureLine({required this.template, required this.figures});

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final spans = <TextSpan>[];
    var rest = 0;
    for (final m in RegExp(r'\{(\w+)\}').allMatches(template)) {
      if (m.start > rest) {
        spans.add(TextSpan(text: template.substring(rest, m.start)));
      }
      spans.add(TextSpan(
        text: figures[m.group(1)] ?? '',
        style: LedgerTokens.small(p.ink),
      ));
      rest = m.end;
    }
    if (rest < template.length) {
      spans.add(TextSpan(text: template.substring(rest)));
    }
    return Text.rich(
      TextSpan(style: LedgerTokens.small(p.ink2), children: spans),
    );
  }
}
