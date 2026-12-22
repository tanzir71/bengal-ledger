import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../data/models.dart';
import '../ledger/balance_check.dart';
import '../ledger/balance_history.dart';
import '../ledger/totals.dart';
import '../widgets/parts.dart';

/// Screen 06: Ledger (lazy ListView.builder with day groups, balance after each entry,
/// open gaps at their place in time, filters, and hold-to-delete with 6-second Undo).
class LedgerScreen extends StatefulWidget {
  final LedgerStore store;
  final ValueChanged<LedgerEntry> onOpenEntry;
  final ValueChanged<ComputedCheck>? onOpenGap;
  final int? initialAccountId;
  final String? initialKind;
  final String? initialMonthKey; // yyyy-MM

  const LedgerScreen({
    super.key,
    required this.store,
    required this.onOpenEntry,
    this.onOpenGap,
    this.initialAccountId,
    this.initialKind,
    this.initialMonthKey,
  });

  @override
  State<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends State<LedgerScreen> {
  int? _accountId;
  String? _kind;
  String? _monthKey;

  @override
  void initState() {
    super.initState();
    _accountId = widget.initialAccountId;
    _kind = widget.initialKind;
    _monthKey = widget.initialMonthKey ??
        '${widget.store.now.year.toString().padLeft(4, '0')}-${widget.store.now.month.toString().padLeft(2, '0')}';
  }

  Future<void> _deleteWithUndo(LedgerEntry entry) async {
    final repos = widget.store.repos;
    if (repos == null || entry.id == null) return;
    await repos.entries.softDelete(
      entry.id!,
      deletedAt: widget.store.now.millisecondsSinceEpoch,
    );
    await widget.store.reload();
    if (!mounted) return;
    final s = widget.store.strings;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 6),
        content: Text(s.t('entry_deleted')),
        action: SnackBarAction(
          label: s.t('undo'),
          onPressed: () async {
            await repos.entries.restore(entry.id!);
            await widget.store.reload();
          },
        ),
      ),
    );
  }

  void _showRowMenu(LedgerEntry entry) {
    final s = widget.store.strings;
    final p = LedgerPalette.of(context);
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.swap_horiz, color: p.ink),
              title: Text(s.t('change_kind'), style: LedgerTokens.body(p.ink)),
              onTap: () async {
                Navigator.pop(ctx);
                final nextKind = entry.kind == EntryKind.spend
                    ? EntryKind.move
                    : EntryKind.spend;
                await widget.store.repos?.entries.updateFields(
                  entry.id!,
                  kind: nextKind,
                  updatedAt: widget.store.now.millisecondsSinceEpoch,
                );
                await widget.store.reload();
              },
            ),
            ListTile(
              leading: Icon(Icons.delete_outline, color: p.alert),
              title: Text(s.t('delete'), style: LedgerTokens.body(p.alert)),
              onTap: () {
                Navigator.pop(ctx);
                _deleteWithUndo(entry);
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final store = widget.store;
    final s = store.strings;
    final pack = store.primaryPack;
    final bn = s.isBangla;
    final hidden = store.hideAmounts;

    final accById = {for (final a in store.accounts) a.id!: a};
    final allEntries = store.filteredEntries;

    // Compute balance after each entry across full ledger
    final balAfter = BalanceHistoryEngine.balanceAfterEachEntry(
      accounts: store.accounts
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
          .toList(),
      allEntries: store.entries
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
          .toList(),
      allMessages: store.messages
          .where((m) => m.accountId != null && m.statedBalanceMinor != null)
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

    // Filter entries
    final filtered = allEntries.where((e) {
      if (_accountId != null &&
          e.accountId != _accountId &&
          e.toAccountId != _accountId) {
        return false;
      }
      if (_kind != null && e.kind != _kind) return false;
      if (_monthKey != null) {
        final dt = DateTime.fromMillisecondsSinceEpoch(e.occurredAt);
        final key =
            '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}';
        if (key != _monthKey) return false;
      }
      return true;
    }).toList();

    final summary = summarizeEntries(
      filtered
          .where((e) => e.currency == pack.currency)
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
    );

    // Open gaps matching current account/month filter
    final openGaps = store.computedChecks.where((c) {
      if (c.state != CheckState.open) return false;
      if (_accountId != null && c.accountId != _accountId) return false;
      if (_monthKey != null) {
        final dt = DateTime.fromMillisecondsSinceEpoch(c.midAtMs);
        final key =
            '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}';
        if (key != _monthKey) return false;
      }
      return true;
    }).toList();

    // Merge entries and open gaps chronologically (newest first) into DayGroups
    final timeline = <({int atMs, LedgerEntry? entry, ComputedCheck? gap})>[
      for (final e in filtered) (atMs: e.occurredAt, entry: e, gap: null),
      for (final g in openGaps) (atMs: g.midAtMs, entry: null, gap: g),
    ]..sort((a, b) => b.atMs.compareTo(a.atMs));

    final dayBlocks =
        <({DateTime day, List<({LedgerEntry? entry, ComputedCheck? gap})> items})>[];
    for (final item in timeline) {
      final dt = DateTime.fromMillisecondsSinceEpoch(item.atMs);
      final day = DateTime(dt.year, dt.month, dt.day);
      if (dayBlocks.isEmpty || dayBlocks.last.day != day) {
        dayBlocks.add((day: day, items: [(entry: item.entry, gap: item.gap)]));
      } else {
        dayBlocks.last.items.add((entry: item.entry, gap: item.gap));
      }
    }

    // Available months
    final monthKeys = <String>{};
    for (final e in allEntries) {
      final dt = DateTime.fromMillisecondsSinceEpoch(e.occurredAt);
      monthKeys.add(
          '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}');
    }
    final sortedMonths = monthKeys.toList()..sort((a, b) => b.compareTo(a));

    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              LedgerTokens.sidePadding,
              12,
              LedgerTokens.sidePadding,
              8,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.t('tab_ledger'), style: LedgerTokens.title(p.ink)),
                if (store.hasWorkItems) ...[
                  const SizedBox(height: 8),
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
                ],
                const SizedBox(height: 8),
                // Filter chips row
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      LedgerChip(
                        label: _monthKey == null
                            ? s.t('all_months')
                            : _formatMonthKey(_monthKey!, bn),
                        selected: _monthKey != null,
                        onTap: () {
                          setState(() {
                            if (_monthKey == null && sortedMonths.isNotEmpty) {
                              _monthKey = sortedMonths.first;
                            } else {
                              final idx = sortedMonths.indexOf(_monthKey ?? '');
                              if (idx < 0 || idx + 1 >= sortedMonths.length) {
                                _monthKey = null;
                              } else {
                                _monthKey = sortedMonths[idx + 1];
                              }
                            }
                          });
                        },
                      ),
                      const SizedBox(width: 8),
                      LedgerChip(
                        label: _accountId == null
                            ? s.t('all_accounts')
                            : (accById[_accountId]?.name ?? s.t('all_accounts')),
                        selected: _accountId != null,
                        onTap: () {
                          final accs = store.activeAccounts;
                          if (accs.isEmpty) return;
                          setState(() {
                            if (_accountId == null) {
                              _accountId = accs.first.id;
                            } else {
                              final i = accs.indexWhere((a) => a.id == _accountId);
                              _accountId =
                                  (i < 0 || i + 1 >= accs.length) ? null : accs[i + 1].id;
                            }
                          });
                        },
                      ),
                      const SizedBox(width: 8),
                      LedgerChip(
                        label: _kind == null ? s.t('all_kinds') : _kindLabel(_kind!, s),
                        selected: _kind != null,
                        onTap: () {
                          const kinds = [
                            EntryKind.spend,
                            EntryKind.income,
                            EntryKind.move,
                            EntryKind.saving,
                          ];
                          setState(() {
                            if (_kind == null) {
                              _kind = kinds.first;
                            } else {
                              final i = kinds.indexOf(_kind!);
                              _kind = (i < 0 || i + 1 >= kinds.length) ? null : kinds[i + 1];
                            }
                          });
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                // Summary strip: In, Spent, count
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(color: p.line),
                      bottom: BorderSide(color: p.line),
                    ),
                  ),
                  child: Wrap(
                    spacing: 16,
                    runSpacing: 4,
                    children: [
                      Text(
                        '${s.t('in_label')} ${LedgerFormat.money(summary.inMinor, pack: pack, banglaDigits: bn, hidden: hidden)}',
                        style: LedgerTokens.smallStrong(p.inColor),
                      ),
                      Text(
                        '${s.t('spent_label')} ${LedgerFormat.money(summary.spentMinor, pack: pack, banglaDigits: bn, hidden: hidden)}',
                        style: LedgerTokens.smallStrong(p.ink),
                      ),
                      Text(
                        s.format('entries_count', {'count': '${filtered.length}'}),
                        style: LedgerTokens.small(p.ink3),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Lazy ListView.builder over DayGroups (passes M9 20,000-entry lazy scroll requirement!)
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(
                LedgerTokens.sidePadding,
                0,
                LedgerTokens.sidePadding,
                28,
              ),
              itemCount: dayBlocks.length,
              itemBuilder: (context, index) {
                final block = dayBlocks[index];
                final dayStr = bn
                    ? LedgerFormat.toBanglaDigits(block.day.day.toString())
                    : block.day.day.toString();
                final wdStr = LedgerFormat.weekdayShort(block.day.weekday, bangla: bn);

                return DayGroup(
                  dayNumber: dayStr,
                  weekday: wdStr,
                  children: [
                    for (final item in block.items)
                      if (item.gap != null)
                        Builder(builder: (context) {
                          final g = item.gap!;
                          final accName = accById[g.accountId]?.name ?? '';
                          return EntryRow(
                            title: g.waitingForReview
                                ? s.t('waiting_for_answer')
                                : s.t('not_explained'),
                            subtitle: accName,
                            amountText: LedgerFormat.money(
                              g.gapMinor.abs(),
                              pack: pack,
                              banglaDigits: bn,
                              hidden: hidden,
                            ),
                            type: EntryRowType.ask,
                            onTap: widget.onOpenGap != null
                                ? () => widget.onOpenGap!(g)
                                : null,
                          );
                        })
                      else
                        Builder(builder: (context) {
                          final e = item.entry!;
                          final acc = e.accountId != null ? accById[e.accountId!] : null;
                          final accName = acc == null
                              ? ''
                              : (acc.type == AccountType.cash
                                  ? s.t('cash_name')
                                  : acc.name);
                          final isIn = e.kind == EntryKind.income ||
                              e.kind == EntryKind.refund ||
                              e.kind == EntryKind.paidBack;
                          final isMoved =
                              e.kind == EntryKind.move || e.kind == EntryKind.saving;
                          final afterBal = e.id != null ? balAfter[e.id!] : null;
                          final subParts = <String>[
                            if (e.category != null && e.category!.isNotEmpty) e.category!,
                            if (accName.isNotEmpty) accName,
                            LedgerFormat.time12h(
                              DateTime.fromMillisecondsSinceEpoch(e.occurredAt),
                              bangla: bn,
                            ),
                          ];
                          return EntryRow(
                            title: (e.party?.isNotEmpty ?? false)
                                ? e.party!
                                : _kindLabel(e.kind, s),
                            subtitle: subParts.join(' · '),
                            amountText: LedgerFormat.money(
                              e.amountMinor,
                              pack: pack,
                              plusForPositive: isIn,
                              banglaDigits: bn,
                              hidden: hidden,
                            ),
                            balanceAfterText: afterBal != null
                                ? LedgerFormat.money(
                                    afterBal,
                                    pack: pack,
                                    banglaDigits: bn,
                                    hidden: hidden,
                                  )
                                : null,
                            type: isIn
                                ? EntryRowType.inFlow
                                : (isMoved ? EntryRowType.moved : EntryRowType.outFlow),
                            onTap: () => widget.onOpenEntry(e),
                            onLongPress: () => _showRowMenu(e),
                          );
                        }),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  String _formatMonthKey(String key, bool bn) {
    final parts = key.split('-');
    if (parts.length != 2) return key;
    final m = int.tryParse(parts[1]) ?? 1;
    final y = bn ? LedgerFormat.toBanglaDigits(parts[0]) : parts[0];
    return '${LedgerFormat.monthShort(m, bangla: bn)} $y';
  }

  String _kindLabel(String kind, dynamic s) {
    return switch (kind) {
      EntryKind.income => s.t('kind_income'),
      EntryKind.move => s.t('kind_move'),
      EntryKind.saving => s.t('kind_saving'),
      EntryKind.refund => s.t('kind_refund'),
      EntryKind.lent => s.t('kind_lent'),
      EntryKind.paidBack => s.t('kind_paid_back'),
      EntryKind.borrowed => s.t('kind_borrowed'),
      EntryKind.repaid => s.t('kind_repaid'),
      _ => s.t('kind_spend'),
    };
  }
}
