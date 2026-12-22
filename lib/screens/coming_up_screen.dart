import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../data/models.dart';
import '../ledger/recurring.dart';
import '../ledger/totals.dart';
import '../widgets/ledger_chart.dart';
import '../widgets/parts.dart';

/// Screen 13: Coming up (next 30 days repeating bills/savings + hand parcels).
class ComingUpScreen extends StatelessWidget {
  final LedgerStore store;
  final int? daysCovered; // Populated in M17

  const ComingUpScreen({
    super.key,
    required this.store,
    this.daysCovered,
  });

  Future<void> _markParcelPaid(ComingUpItem item) async {
    final r = store.repos;
    if (r == null || item.planId == null) return;
    final cash = await r.accounts.ensureCashAccount(store.primaryPack.currency);
    final nowMs = store.now.millisecondsSinceEpoch;
    await r.entries.insert(LedgerEntry(
      kind: EntryKind.spend,
      amountMinor: item.amountMinor,
      currency: store.primaryPack.currency,
      accountId: cash.id,
      party: item.party,
      category: item.category ?? 'Shopping',
      occurredAt: nowMs,
      source: EntrySource.hand,
      createdAt: nowMs,
      updatedAt: nowMs,
    ));
    final plan = store.plans.firstWhere((pl) => pl.id == item.planId);
    await r.plans.update(Plan(
      id: plan.id,
      party: plan.party,
      category: plan.category,
      kind: plan.kind,
      amountMinor: plan.amountMinor,
      amountVaries: plan.amountVaries,
      rhythm: plan.rhythm,
      nextAt: plan.nextAt,
      state: PlanState.done,
      source: plan.source,
    ));
    await store.reload();
  }

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = store.strings;
    final pack = store.primaryPack;
    final bn = s.isBangla;
    final hidden = store.hideAmounts;

    final totalNow = store.totalBalanceMinor;
    final items = RecurringEngine.buildComingUp(
      entries: store.entries
          .map((e) => EntryRecord(
                id: e.id!,
                kind: e.kind,
                amountMinor: e.amountMinor,
                feeMinor: e.feeMinor,
                currency: e.currency,
                accountId: e.accountId,
                toAccountId: e.toAccountId,
                party: e.party,
                category: e.category,
                occurredAtMs: e.occurredAt,
                source: e.source,
              ))
          .toList(),
      storedPlans: store.plans
          .map((pl) => StoredPlanInput(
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
              ))
          .toList(),
      currency: pack.currency,
      now: store.now,
      totalBalanceMinor: totalNow,
    );

    final leftAfter = items.isEmpty ? totalNow : items.last.leftAfterMinor;
    final splitLeft = LedgerFormat.splitMoney(
      leftAfter,
      pack: pack,
      showSign: true,
      banglaDigits: bn,
      hidden: hidden,
    );

    final futurePoints = <ChartPoint>[
      ChartPoint(
        label: LedgerFormat.shortDate(store.now, bangla: bn),
        value: totalNow / 100.0,
        isFuture: false,
      ),
      for (final item in items)
        ChartPoint(
          label: LedgerFormat.shortDate(item.date, bangla: bn),
          value: item.leftAfterMinor / 100.0,
          isFuture: true,
        ),
    ];

    return Scaffold(
      appBar: AppBar(title: Text(s.t('coming_up'))),
      body: ListView(
        padding: const EdgeInsets.all(LedgerTokens.sidePadding),
        children: [
          Text(s.t('left_after_coming_up'), style: LedgerTokens.small(p.ink2)),
          const SizedBox(height: 4),
          SplitMoneyText(
            prefix: splitLeft.prefix,
            whole: splitLeft.whole,
            decimal: splitLeft.decimal,
            style: LedgerTokens.total(p.ink),
          ),
          if (daysCovered != null) ...[
            const SizedBox(height: 4),
            Text(
              s.format('days_covered', {
                'days': bn
                    ? LedgerFormat.toBanglaDigits(daysCovered.toString())
                    : daysCovered.toString(),
              }),
              style: LedgerTokens.small(p.ink2),
            ),
          ],
          const SizedBox(height: LedgerTokens.space12),
          LedgerChart.steppedLine(
            points: futurePoints,
            semanticsLabel: 'Projected balance over the next 30 days',
          ),
          const SizedBox(height: LedgerTokens.space16),
          for (final item in items)
            DayGroup(
              dayNumber: bn
                  ? LedgerFormat.toBanglaDigits(item.date.day.toString())
                  : item.date.day.toString(),
              weekday: LedgerFormat.weekdayShort(item.date.weekday, bangla: bn),
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    EntryRow(
                      title: item.party,
                      subtitle: item.howKnown,
                      amountText:
                          '${item.amountVaries ? 'about ' : ''}${LedgerFormat.money(item.amountMinor, pack: pack, banglaDigits: bn, hidden: hidden)}',
                      balanceAfterText: LedgerFormat.money(
                        item.leftAfterMinor,
                        pack: pack,
                        banglaDigits: bn,
                        hidden: hidden,
                      ),
                    ),
                    if (item.source == 'hand' && item.planId != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6, bottom: 8),
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: LedgerButton(
                            label: s.t('paid_btn'),
                            kind: LedgerButtonKind.quiet,
                            onPressed: () => _markParcelPaid(item),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          const SizedBox(height: LedgerTokens.space20),
          Text(s.t('salary_note'), style: LedgerTokens.small(p.ink3)),
        ],
      ),
    );
  }
}
