import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/strings.dart';
import '../app/tokens.dart';
import '../data/models.dart';
import '../ledger/balance_check.dart';
import '../ledger/balance_history.dart';
import '../ledger/pairing.dart';
import '../ledger/totals.dart';
import '../widgets/parts.dart';

/// Screen 06: the Ledger. Chips for month, account and kind; In, Spent and
/// the count for what is showing; day groups, newest first, with the balance
/// of its account under each amount; gaps at their place in time. Hold a row
/// to change its kind, split it or delete it. A delete shows Undo for six
/// seconds.
class LedgerScreen extends StatefulWidget {
  final LedgerStore store;
  final ValueChanged<LedgerEntry> onOpenEntry;
  final ValueChanged<ComputedCheck>? onOpenGap;
  final VoidCallback? onOpenSearch;
  final int? initialAccountId;
  final String? initialKind;
  final String? initialMonthKey; // yyyy-MM

  /// A row of Reports opens the ledger with its own filter.
  final String? initialCategory;

  /// Only these entries, of any month, under a chip with [onlyLabel]: the
  /// link of the line that says what an update changed.
  final Set<int>? onlyEntryIds;
  final String? onlyLabel;

  const LedgerScreen({
    super.key,
    required this.store,
    required this.onOpenEntry,
    this.onOpenGap,
    this.onOpenSearch,
    this.initialAccountId,
    this.initialKind,
    this.initialMonthKey,
    this.initialCategory,
    this.onlyEntryIds,
    this.onlyLabel,
  });

  @override
  State<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends State<LedgerScreen> {
  int? _accountId;
  String? _kind;
  String? _monthKey;
  String? _category;
  Set<int>? _onlyIds;

  static const _kinds = [
    EntryKind.spend,
    EntryKind.income,
    EntryKind.move,
    EntryKind.saving,
  ];

  @override
  void initState() {
    super.initState();
    _accountId = widget.initialAccountId;
    _kind = widget.initialKind;
    _category = widget.initialCategory;
    _onlyIds = widget.onlyEntryIds;
    // Entries picked out one by one may be of any month.
    _monthKey = widget.initialMonthKey ??
        (_onlyIds != null ? null : _keyOf(widget.store.now));
  }

  static String _keyOf(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}';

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

  static const _kindKeys = {
    EntryKind.spend: 'review_kind_spend',
    EntryKind.income: 'review_kind_income',
    EntryKind.move: 'kind_move',
    EntryKind.saving: 'review_kind_saving',
    EntryKind.lent: 'kind_lent',
    EntryKind.paidBack: 'kind_paid_back',
    EntryKind.borrowed: 'kind_borrowed',
    EntryKind.refund: 'kind_refund',
    EntryKind.repaid: 'kind_repaid',
  };

  /// "Change kind" is not drawn. It is a sheet of Review's parts: a chip for
  /// each kind that goes the same way as the money, the other account when
  /// it is a move, and Save.
  Future<void> _showChangeKind(LedgerEntry entry) async {
    final store = widget.store;
    final s = store.strings;
    final kinds = await store.kindsFor(entry);
    final cameIn = await store.entryCameIn(entry);
    if (!mounted) return;
    final wasMove = entry.kind == EntryKind.move;
    final own = wasMove && cameIn ? entry.toAccountId : entry.accountId;
    final farSide =
        wasMove ? (cameIn ? entry.accountId : entry.toAccountId) : null;
    final others = [
      for (final a in store.activeAccounts)
        if (a.id != own) a,
    ];
    var kind = entry.kind;
    var other = farSide;

    final save = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final p = LedgerPalette.of(ctx);
        return StatefulBuilder(
          builder: (ctx, setSheet) {
            final isMove = kind == EntryKind.move;
            final changed =
                kind != entry.kind || (isMove && other != farSide);
            final complete = !isMove || other != null || others.isEmpty;
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  LedgerTokens.sidePadding,
                  LedgerTokens.space20,
                  LedgerTokens.sidePadding,
                  LedgerTokens.space16,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(s.t('change_kind'), style: LedgerTokens.title(p.ink)),
                    const SizedBox(height: LedgerTokens.space8),
                    ChipGroup(
                      children: [
                        for (final k in kinds)
                          LedgerChip(
                            label: s.t(_kindKeys[k] ?? 'review_kind_spend'),
                            selected: kind == k,
                            onTap: () => setSheet(() {
                              kind = k;
                              if (k == EntryKind.move &&
                                  other == null &&
                                  others.length == 1) {
                                other = others.single.id;
                              }
                            }),
                          ),
                      ],
                    ),
                    if (isMove && others.isNotEmpty) ...[
                      const SizedBox(height: LedgerTokens.space4),
                      Text(
                        s.t(cameIn ? 'review_moved_from' : 'review_moved_to'),
                        style: LedgerTokens.label(p.ink3),
                      ),
                      ChipGroup(
                        children: [
                          for (final a in others)
                            LedgerChip(
                              label: a.name,
                              selected: other == a.id,
                              onTap: () => setSheet(() => other = a.id),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: LedgerTokens.space16),
                    LedgerButton(
                      label: s.t('save'),
                      expand: true,
                      onPressed: changed && complete
                          ? () => Navigator.pop(ctx, true)
                          : null,
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    if (save != true) return;
    await store.changeEntryKind(
      entry,
      kind,
      otherAccountId: kind == EntryKind.move ? other : null,
    );
  }

  void _showRowMenu(LedgerEntry entry) {
    final s = widget.store.strings;
    final p = LedgerPalette.of(context);
    // Money between the user's own accounts has one part only.
    final canSplit = entry.amountMinor > 1;
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.swap_horiz, color: p.ink),
              title: Text(s.t('change_kind'), style: LedgerTokens.body(p.ink)),
              onTap: () {
                Navigator.pop(ctx);
                _showChangeKind(entry);
              },
            ),
            if (canSplit)
              ListTile(
                leading: Icon(Icons.call_split, color: p.ink),
                title: Text(s.t('split'), style: LedgerTokens.body(p.ink)),
                onTap: () {
                  Navigator.pop(ctx);
                  showSplitSheet(context, widget.store, entry);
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

  /// Every choice of the three chips in one sheet.
  void _showFilters(List<String> months) {
    final store = widget.store;
    final s = store.strings;
    final bn = s.isBangla;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final p = LedgerPalette.of(ctx);
        return StatefulBuilder(
          builder: (ctx, setSheet) {
            void pick(VoidCallback change) {
              setState(change);
              setSheet(() {});
            }

            Widget head(String key) => Padding(
                  padding: const EdgeInsets.only(
                    top: LedgerTokens.space12,
                    bottom: LedgerTokens.space4,
                  ),
                  child: Text(s.t(key), style: LedgerTokens.smallStrong(p.ink2)),
                );

            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  LedgerTokens.sidePadding,
                  LedgerTokens.space20,
                  LedgerTokens.sidePadding,
                  LedgerTokens.space20,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.t('filters'), style: LedgerTokens.title(p.ink)),
                    head('filter_month'),
                    ChipGroup(
                      children: [
                        LedgerChip(
                          label: s.t('all_months'),
                          selected: _monthKey == null,
                          onTap: () => pick(() => _monthKey = null),
                        ),
                        for (final key in months)
                          LedgerChip(
                            label: _monthLabel(key, bn),
                            selected: _monthKey == key,
                            onTap: () => pick(() => _monthKey = key),
                          ),
                      ],
                    ),
                    head('filter_account'),
                    ChipGroup(
                      children: [
                        LedgerChip(
                          label: s.t('all_accounts'),
                          selected: _accountId == null,
                          onTap: () => pick(() => _accountId = null),
                        ),
                        for (final a in store.activeAccounts)
                          LedgerChip(
                            label: store.accountLabel(a),
                            selected: _accountId == a.id,
                            onTap: () => pick(() => _accountId = a.id),
                          ),
                      ],
                    ),
                    head('filter_kind'),
                    ChipGroup(
                      children: [
                        LedgerChip(
                          label: s.t('all_kinds'),
                          selected: _kind == null,
                          onTap: () => pick(() => _kind = null),
                        ),
                        for (final kind in _kinds)
                          LedgerChip(
                            label: s.t('kind_$kind'),
                            selected: _kind == kind,
                            onTap: () => pick(() => _kind = kind),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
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

    String money(int minor, {bool plus = false}) => LedgerFormat.money(
          minor,
          pack: pack,
          plusForPositive: plus,
          banglaDigits: bn,
          hidden: hidden,
        );

    final accById = {for (final a in store.accounts) a.id!: a};
    final allEntries = store.filteredEntries;

    // The balance of its account right after each entry.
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

    final filtered = allEntries.where((e) {
      if (_onlyIds != null && !_onlyIds!.contains(e.id)) return false;
      if (_accountId != null &&
          e.accountId != _accountId &&
          e.toAccountId != _accountId) {
        return false;
      }
      if (_kind != null && e.kind != _kind) return false;
      if (_category != null && (e.category ?? 'Other') != _category) {
        return false;
      }
      if (_monthKey != null &&
          _keyOf(DateTime.fromMillisecondsSinceEpoch(e.occurredAt)) !=
              _monthKey) {
        return false;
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

    // Open gaps that fit the account and the month.
    final openGaps = _kind != null || _category != null || _onlyIds != null
        ? const <ComputedCheck>[]
        : store.computedChecks.where((c) {
            if (c.state != CheckState.open) return false;
            if (_accountId != null && c.accountId != _accountId) return false;
            if (_monthKey != null &&
                _keyOf(DateTime.fromMillisecondsSinceEpoch(c.midAtMs)) !=
                    _monthKey) {
              return false;
            }
            return true;
          }).toList();

    // Entries and gaps by day, newest first. A gap has no hour of its own,
    // so it comes after the entries of its day.
    final timeline = <({int atMs, LedgerEntry? entry, ComputedCheck? gap})>[
      for (final e in filtered) (atMs: e.occurredAt, entry: e, gap: null),
      for (final g in openGaps)
        (atMs: _startOfDay(g.midAtMs), entry: null, gap: g),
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

    final monthKeys = <String>{
      for (final e in allEntries)
        _keyOf(DateTime.fromMillisecondsSinceEpoch(e.occurredAt)),
    };
    final sortedMonths = monthKeys.toList()..sort((a, b) => b.compareTo(a));

    Widget figure(String label, String value, {Color? color}) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: LedgerTokens.small(p.ink2)),
              Text(value, style: LedgerTokens.strong(color ?? p.ink)),
            ],
          ),
        );

    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top bar: the name of the screen, search and filters.
          SizedBox(
            height: 48,
            child: Padding(
              padding: const EdgeInsets.only(
                left: LedgerTokens.sidePadding,
                right: 6,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      s.t('tab_ledger'),
                      style: LedgerTokens.strong(p.ink),
                    ),
                  ),
                  if (widget.onOpenSearch != null)
                    IconButton(
                      icon: Icon(Icons.search, size: 20, color: p.ink),
                      tooltip: s.t('search'),
                      onPressed: widget.onOpenSearch,
                    ),
                  IconButton(
                    icon: Icon(Icons.tune, size: 20, color: p.ink),
                    tooltip: s.t('filters'),
                    onPressed: () => _showFilters(sortedMonths),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: LedgerTokens.sidePadding,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (store.hasWorkItems)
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
                // The chips say what is showing. Each opens the choices.
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      if (_onlyIds != null) ...[
                        LedgerChip(
                          label: widget.onlyLabel ??
                              s.format('entries_count', {
                                'count': s.number(_onlyIds!.length),
                              }),
                          selected: true,
                          onTap: () => setState(() => _onlyIds = null),
                        ),
                        const SizedBox(width: 8),
                      ],
                      if (_category != null) ...[
                        LedgerChip(
                          label: s.category(_category!),
                          selected: true,
                          onTap: () => setState(() => _category = null),
                        ),
                        const SizedBox(width: 8),
                      ],
                      LedgerChip(
                        label: _monthKey == null
                            ? s.t('all_months')
                            : _monthLabel(_monthKey!, bn),
                        selected: _monthKey != null,
                        onTap: () => _showFilters(sortedMonths),
                      ),
                      const SizedBox(width: 8),
                      LedgerChip(
                        label: _accountId == null || accById[_accountId] == null
                            ? s.t('all_accounts')
                            : store.accountLabel(accById[_accountId]!),
                        selected: _accountId != null,
                        onTap: () => _showFilters(sortedMonths),
                      ),
                      const SizedBox(width: 8),
                      LedgerChip(
                        label: _kind == null
                            ? s.t('all_kinds')
                            : s.t('kind_$_kind'),
                        selected: _kind != null,
                        onTap: () => _showFilters(sortedMonths),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: LedgerTokens.space8),
                // In, Spent and the count for what is showing.
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(color: p.line),
                      bottom: BorderSide(color: p.line),
                    ),
                  ),
                  child: Row(
                    children: [
                      figure(
                        s.t('in_label'),
                        money(summary.inMinor),
                        color: p.inColor,
                      ),
                      figure(s.t('spent_label'), money(summary.spentMinor)),
                      figure(
                        s.t('entries_label'),
                        LedgerFormat.digits('${filtered.length}', bangla: bn),
                      ),
                    ],
                  ),
                ),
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
                          s.t('ledger_entry_head'),
                          style: LedgerTokens.label(p.ink2),
                        ),
                      ),
                      Text(
                        s.t('ledger_amount_head'),
                        style: LedgerTokens.label(p.ink2),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // The days are built as they come into view.
          Expanded(
            child: dayBlocks.isEmpty
                ? Align(
                    alignment: Alignment.topLeft,
                    child: Padding(
                      padding: const EdgeInsets.all(LedgerTokens.sidePadding),
                      child: Text(
                        s.t('nothing_in_ledger'),
                        style: LedgerTokens.body(p.ink2),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(
                      LedgerTokens.sidePadding,
                      0,
                      LedgerTokens.sidePadding,
                      LedgerTokens.space28,
                    ),
                    itemCount: dayBlocks.length,
                    itemBuilder: (context, index) {
                      final block = dayBlocks[index];
                      return DayGroup(
                        dayNumber: LedgerFormat.digits(
                          '${block.day.day}',
                          bangla: bn,
                        ),
                        weekday: LedgerFormat.weekdayShort(
                          block.day.weekday,
                          bangla: bn,
                        ),
                        children: [
                          for (final item in block.items)
                            if (item.gap != null)
                              _gapRow(item.gap!, s, bn, money, accById)
                            else
                              _entryRow(
                                item.entry!,
                                s,
                                money,
                                accById,
                                balAfter,
                              ),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _gapRow(
    ComputedCheck g,
    AppStrings s,
    bool bn,
    String Function(int minor, {bool plus}) money,
    Map<int, Account> accById,
  ) {
    final acc = accById[g.accountId];
    final from = DateTime.fromMillisecondsSinceEpoch(g.fromAtMs);
    final to = DateTime.fromMillisecondsSinceEpoch(g.toAtMs);
    // "19 to 21 Dec", or "30 Nov to 2 Dec" across two months.
    final sameMonth = from.year == to.year && from.month == to.month;
    final days = s.format('days_range', {
      'from': sameMonth
          ? LedgerFormat.digits('${from.day}', bangla: bn)
          : LedgerFormat.shortDate(from, bangla: bn),
      'to': LedgerFormat.shortDate(to, bangla: bn),
    });
    return EntryRow(
      dense: true,
      title:
          g.waitingForReview ? s.t('waiting_for_answer') : s.t('not_explained'),
      subtitle: [
        if (acc != null) widget.store.accountLabel(acc),
        days,
      ].join(', '),
      subtitleColor: LedgerPalette.of(context).alert,
      amountText: money(g.gapMinor.abs()),
      type: EntryRowType.ask,
      onTap: widget.onOpenGap != null ? () => widget.onOpenGap!(g) : null,
    );
  }

  Widget _entryRow(
    LedgerEntry e,
    AppStrings s,
    String Function(int minor, {bool plus}) money,
    Map<int, Account> accById,
    Map<int, int> balAfter,
  ) {
    final isIn = e.kind == EntryKind.income ||
        e.kind == EntryKind.refund ||
        e.kind == EntryKind.paidBack;
    final isMoved = e.kind == EntryKind.move || e.kind == EntryKind.saving;
    final words = entryRowWords(widget.store, e, accById, (m) => money(m));

    final after = e.id != null ? balAfter[e.id!] : null;
    return EntryRow(
      dense: true,
      title: words.title,
      subtitle: words.subtitle,
      amountText: money(e.amountMinor, plus: isIn),
      balanceAfterText: after != null ? money(after) : null,
      type: isIn
          ? EntryRowType.inFlow
          : (isMoved ? EntryRowType.moved : EntryRowType.outFlow),
      onTap: () => widget.onOpenEntry(e),
      onLongPress: () => _showRowMenu(e),
    );
  }

  static int _startOfDay(int ms) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    return DateTime(dt.year, dt.month, dt.day).millisecondsSinceEpoch;
  }

  /// "December" for a month of this year, "Dec 2025" for an earlier one.
  String _monthLabel(String key, bool bn) {
    final parts = key.split('-');
    if (parts.length != 2) return key;
    final y = int.tryParse(parts[0]) ?? widget.store.now.year;
    final m = int.tryParse(parts[1]) ?? 1;
    if (y == widget.store.now.year) {
      return LedgerFormat.monthFull(m, bangla: bn);
    }
    return '${LedgerFormat.monthShort(m, bangla: bn)} '
        '${LedgerFormat.digits('$y', bangla: bn)}';
  }
}

/// One part is cut off and given its own category. The rest stays as it
/// was, and the two add up to the entry exactly.
/// The two lines of an entry's row, as the Ledger words them: who or what on
/// the first, then the category, the account and any charge.
({String title, String subtitle}) entryRowWords(
  LedgerStore store,
  LedgerEntry e,
  Map<int, Account> accById,
  String Function(int minor) money,
) {
  final s = store.strings;
  final acc = e.accountId != null ? accById[e.accountId!] : null;
  final to = e.toAccountId != null ? accById[e.toAccountId!] : null;

  String where(Account a) => a.type == AccountType.cash && a.name == 'Cash'
      ? s.t('cash_in_line')
      : store.accountLabel(a);

  final party = store.partyLabel(e.party);
  final category = s.category(e.category);

  if (e.kind == EntryKind.move && acc != null && to != null) {
    // A move shows the account it left, and where it went.
    return (
      title: s.format('move_title', {
        'from': store.accountLabel(acc),
        'to': store.accountLabel(to),
      }),
      subtitle: s.t('own_money_moved'),
    );
  }
  if (e.kind == EntryKind.refund && party.isNotEmpty) {
    // "Cashback, Shwapno": what came back, and from whom.
    return (
      title: '${category.isNotEmpty ? category : s.t('kind_refund')}, $party',
      subtitle: acc == null ? '' : where(acc),
    );
  }
  final what = category.isNotEmpty
      ? category
      : switch (e.kind) {
          EntryKind.income => s.t('ledger_income'),
          EntryKind.saving => s.t('ledger_saving'),
          EntryKind.spend => '',
          _ => s.t('kind_${e.kind}'),
        };
  return (
    title: party.isNotEmpty
        ? party
        : (what.isNotEmpty ? what : s.t('kind_${e.kind}')),
    subtitle: [
      if (party.isNotEmpty && what.isNotEmpty) what,
      if (acc != null) where(acc),
      if (e.feeMinor > 0)
        s.format('charge_in_line', {'amount': money(e.feeMinor)}),
    ].join(', '),
  );
}

void showSplitSheet(
  BuildContext context,
  LedgerStore store,
  LedgerEntry entry,
) {
  final s = store.strings;
  final pack = store.primaryPack;
  final bn = s.isBangla;
  String typed = '';
  String category = kStartingCategories.firstWhere(
    (c) => c != (entry.category ?? ''),
    orElse: () => kStartingCategories.first,
  );

  String money(int minor) =>
      LedgerFormat.money(minor, pack: pack, banglaDigits: bn);

  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final p = LedgerPalette.of(ctx);
      return StatefulBuilder(
        builder: (ctx, setSheet) {
          final part = MoneyMinor.tryParse(
            LedgerFormat.toLatinDigits(typed.trim()),
          );
          final fits =
              part != null && part > 0 && part < entry.amountMinor;
          final rest = fits ? entry.amountMinor - part : entry.amountMinor;
          // Money that only moved has no category: the part that is cut
          // off becomes spending, and the rest stays what it was.
          final moved =
              entry.kind == EntryKind.move || entry.kind == EntryKind.saving;
          final keeps = s.category(entry.category).isNotEmpty
              ? s.category(entry.category)
              : (moved ? s.t('kind_${entry.kind}') : s.t('cat_other'));
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                LedgerTokens.sidePadding,
                LedgerTokens.space20,
                LedgerTokens.sidePadding,
                LedgerTokens.space20 + MediaQuery.viewInsetsOf(ctx).bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.t('split_title'), style: LedgerTokens.title(p.ink)),
                  const SizedBox(height: LedgerTokens.space4),
                  Text(
                    '${store.partyLabel(entry.party)} ${money(entry.amountMinor)}'
                        .trim(),
                    style: LedgerTokens.small(p.ink2),
                  ),
                  const SizedBox(height: LedgerTokens.space12),
                  TextField(
                    autofocus: true,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(
                        RegExp(r'[0-9০-৯.,]'),
                      ),
                    ],
                    decoration: InputDecoration(
                      labelText: s.t('split_amount_label'),
                      errorText: part != null && part > 0 && !fits
                          ? s.format('split_too_much', {
                              'amount': money(entry.amountMinor),
                            })
                          : null,
                    ),
                    onChanged: (text) => setSheet(() => typed = text),
                  ),
                  const SizedBox(height: LedgerTokens.space12),
                  ChipGroup(
                    children: [
                      for (final cat in kStartingCategories)
                        LedgerChip(
                          label: s.category(cat),
                          selected: category == cat,
                          onTap: () => setSheet(() => category = cat),
                        ),
                    ],
                  ),
                  const SizedBox(height: LedgerTokens.space8),
                  Text(
                    s.format('split_rest', {
                      'amount': money(rest),
                      'category': keeps,
                    }),
                    style: LedgerTokens.small(p.ink2),
                  ),
                  const SizedBox(height: LedgerTokens.space16),
                  LedgerButton(
                    label: s.t('split'),
                    expand: true,
                    onPressed: !fits
                        ? null
                        : () async {
                            Navigator.pop(ctx);
                            await store.repos?.entries.splitEntry(
                              entry.id!,
                              [
                                EntrySplit(
                                  amountMinor: part,
                                  category: category,
                                  kind: moved ? EntryKind.spend : null,
                                ),
                                EntrySplit(amountMinor: rest),
                              ],
                              nowMs: store.now.millisecondsSinceEpoch,
                            );
                            await store.reload();
                          },
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}
