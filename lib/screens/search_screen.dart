import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/strings.dart';
import '../app/tokens.dart';
import '../data/models.dart';
import '../ledger/search.dart';
import '../ledger/totals.dart';
import '../widgets/parts.dart';

/// Screen 15: Search with plain-phrase understanding, removable filter chips,
/// count/total/average strip, monthly size bars (up to 6), and matching entries.
class SearchScreen extends StatefulWidget {
  final LedgerStore? store;
  final String initialQuery;
  final void Function(LedgerEntry entry)? onOpenEntry;

  const SearchScreen({
    super.key,
    this.store,
    this.initialQuery = '',
    this.onOpenEntry,
  });

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  late final TextEditingController _controller;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _query = widget.initialQuery;
    _controller = TextEditingController(text: widget.initialQuery);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _removeChip(String chip) {
    // Strip the matching phrase from the query string
    final escaped = RegExp.escape(chip);
    final cleaned = _query
        .replaceFirst(RegExp(escaped, caseSensitive: false), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    setState(() {
      _query = cleaned;
      _controller.text = cleaned;
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final p = LedgerPalette.of(context);
    final s = store?.strings ?? const AppStrings('en');

    if (store == null) {
      return Scaffold(
        appBar: AppBar(title: Text(s.t('search_hint'))),
        body: const SizedBox.shrink(),
      );
    }

    final pack = store.primaryPack;
    final accountsById = <int, AccountInfo>{
      for (final a in store.accounts)
        if (a.id != null)
          a.id!: AccountInfo(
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
    };
    final entryById = <int, LedgerEntry>{
      for (final e in store.entries)
        if (e.id != null) e.id!: e,
    };
    final msgBodies = <int, String>{};
    for (final e in store.entries) {
      if (e.id == null) continue;
      final msgs = store.messagesForEntry(e.id!);
      if (msgs.isNotEmpty) {
        msgBodies[e.id!] = msgs.map((m) => m.body).join(' ');
      }
    }

    final records = store.filteredEntries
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

    final hasQuery = _query.trim().isNotEmpty;
    final result = hasQuery
        ? SearchEngine.execute(
            query: _query,
            entries: records,
            accountsById: accountsById,
            messageBodiesByEntry: msgBodies,
          )
        : null;

    String fmt(int m) {
      if (store.hideAmounts) return '••••';
      return LedgerFormat.money(
        m,
        pack: pack,
        banglaDigits: s.isBangla,
      );
    }

    final chips = result?.filter.toChips() ?? const <String>[];
    final monthEntries = (result?.byMonthMinor.entries.toList() ?? [])
      ..sort((a, b) => a.key.compareTo(b.key));
    final lastSixMonths = monthEntries.length > 6
        ? monthEntries.sublist(monthEntries.length - 6)
        : monthEntries;
    final maxMonth = lastSixMonths.fold<int>(
      1,
      (m, e) => math.max(m, e.value.abs()),
    );

    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _controller,
          style: LedgerTokens.body(p.ink),
          decoration: InputDecoration(
            hintText: s.t('search_hint'),
            hintStyle: LedgerTokens.body(p.ink3),
            border: InputBorder.none,
          ),
          onChanged: (v) => setState(() => _query = v),
        ),
        actions: [
          if (hasQuery)
            IconButton(
              tooltip: 'Clear',
              icon: Icon(Icons.close, color: p.ink),
              onPressed: () {
                _controller.clear();
                setState(() => _query = '');
              },
            ),
        ],
      ),
      body: !hasQuery
          ? Padding(
              padding: const EdgeInsets.all(LedgerTokens.space20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Try searching by name, amount or month.',
                    style: LedgerTokens.small(p.ink2),
                  ),
                  const SizedBox(height: LedgerTokens.space12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final sample in const [
                        'pathao over 300',
                        'in november',
                        'cash',
                        'moved',
                      ])
                        LedgerChip(
                          label: sample,
                          selected: false,
                          onTap: () {
                            _controller.text = sample;
                            setState(() => _query = sample);
                          },
                        ),
                    ],
                  ),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(
                LedgerTokens.space20,
                LedgerTokens.space8,
                LedgerTokens.space20,
                LedgerTokens.space28,
              ),
              children: [
                if (chips.isNotEmpty) ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final c in chips)
                        LedgerChip(
                          label: '$c ×',
                          selected: true,
                          onTap: () => _removeChip(c),
                        ),
                    ],
                  ),
                  const SizedBox(height: LedgerTokens.space16),
                ],
                Container(
                  padding: const EdgeInsets.symmetric(vertical: LedgerTokens.space12),
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(color: p.line),
                      bottom: BorderSide(color: p.line),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _StatCell(
                          label: 'Count',
                          value: LedgerFormat.digits(
                            '${result!.count}',
                            bangla: s.isBangla,
                          ),
                        ),
                      ),
                      Expanded(
                        child: _StatCell(
                          label: 'Total',
                          value: fmt(result.totalMinor),
                        ),
                      ),
                      Expanded(
                        child: _StatCell(
                          label: 'Average',
                          value: fmt(result.averageMinor),
                        ),
                      ),
                    ],
                  ),
                ),
                if (lastSixMonths.isNotEmpty) ...[
                  const SizedBox(height: LedgerTokens.space16),
                  for (final m in lastSixMonths)
                    SizeBarRow(
                      label: m.key,
                      fraction: m.value / maxMonth,
                      amountText: fmt(m.value),
                      barHeight: 8,
                    ),
                ],
                const SizedBox(height: LedgerTokens.space16),
                if (result.matches.isEmpty)
                  Text('No matching entries.', style: LedgerTokens.body(p.ink2))
                else
                  for (final rec in result.matches) ...[
                    Builder(builder: (context) {
                      final entry = entryById[rec.id];
                      final accName = rec.accountId != null
                          ? (accountsById[rec.accountId!]?.name ?? '')
                          : '';
                      final dt =
                          DateTime.fromMillisecondsSinceEpoch(rec.occurredAtMs);
                      final dateStr =
                          LedgerFormat.shortMonthDay(dt, bangla: s.isBangla);
                      final isIn = rec.kind == 'income' ||
                          rec.kind == 'refund' ||
                          rec.kind == 'paid_back';
                      final rowType = rec.kind == 'move'
                          ? EntryRowType.moved
                          : isIn
                              ? EntryRowType.inFlow
                              : EntryRowType.outFlow;
                      return EntryRow(
                        title: rec.party ?? rec.category ?? rec.kind,
                        subtitle: '$dateStr · $accName',
                        amountText: isIn
                            ? '+${fmt(rec.amountMinor)}'
                            : fmt(rec.amountMinor),
                        type: rowType,
                        onTap: entry != null
                            ? () => widget.onOpenEntry?.call(entry)
                            : null,
                      );
                    }),
                  ],
              ],
            ),
    );
  }
}

class _StatCell extends StatelessWidget {
  final String label;
  final String value;
  const _StatCell({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: LedgerTokens.label(p.ink3)),
        const SizedBox(height: 2),
        Text(value, style: LedgerTokens.strong(p.ink)),
      ],
    );
  }
}
