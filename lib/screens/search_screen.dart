import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/strings.dart';
import '../app/tokens.dart';
import '../data/models.dart';
import '../ledger/search.dart';
import '../ledger/totals.dart';
import '../widgets/parts.dart';
import 'ledger_screen.dart' show entryRowWords;

/// Screen 15: Search. Reads plain words, shows what it understood as chips
/// that can be removed, then the count, the total and the average, a bar per
/// month (up to six), and the entries.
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

  /// The words the reader knows for a month, in the order of the year.
  static const _monthWords = [
    'january', 'february', 'march', 'april', 'may', 'june',
    'july', 'august', 'september', 'october', 'november', 'december',
  ];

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

  void _setQuery(String query) {
    _controller.value = TextEditingValue(
      text: query,
      selection: TextSelection.collapsed(offset: query.length),
    );
    setState(() => _query = query);
  }

  /// The search again from what was understood, with one part left out.
  String _without(
    SearchFilter f, {
    String? term,
    bool over = false,
    bool under = false,
    bool month = false,
    bool cash = false,
    bool kind = false,
  }) {
    return [
      for (final t in f.terms)
        if (t != term) t,
      if (f.overMinor != null && !over) 'over ${f.overMinor! ~/ 100}',
      if (f.underMinor != null && !under) 'under ${f.underMinor! ~/ 100}',
      if (f.month != null && !month) 'in ${_monthWords[f.month! - 1]}',
      if (f.cashOnly && !cash) 'cash',
      if (f.kind != null && !kind)
        switch (f.kind!) {
          EntryKind.move => 'moved',
          EntryKind.spend => 'spent',
          _ => 'got',
        },
    ].join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final p = LedgerPalette.of(context);
    final s = store?.strings ?? const AppStrings('en');
    final bn = s.isBangla;

    final bar = PreferredSize(
      preferredSize: const Size.fromHeight(56),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 56,
          child: Row(
            children: [
              const SizedBox(width: 4),
              IconButton(
                tooltip: s.t('back'),
                icon: Icon(Icons.arrow_back, color: p.ink, size: 22),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              Expanded(
                child: Semantics(
                  label: s.t('search_field'),
                  child: SizedBox(
                    height: 48,
                    child: Center(
                      child: TextField(
                        controller: _controller,
                        autofocus: widget.initialQuery.isEmpty,
                        style: LedgerTokens.body(p.ink),
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: s.t('search_hint'),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                        ),
                        onChanged: (v) => setState(() => _query = v),
                      ),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: s.t('search_clear'),
                icon: Icon(Icons.close, color: p.ink, size: 22),
                onPressed: () => _setQuery(''),
              ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );

    if (store == null) {
      return Scaffold(appBar: bar, body: const SizedBox.shrink());
    }

    final pack = store.primaryPack;
    final accById = <int, Account>{
      for (final a in store.accounts)
        if (a.id != null) a.id!: a,
    };
    final accountsById = <int, AccountInfo>{
      for (final a in accById.values)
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

    final hasQuery = _query.trim().isNotEmpty;

    String plain(int minor) => LedgerFormat.money(
          minor,
          pack: pack,
          banglaDigits: bn,
          hidden: store.hideAmounts,
        );
    String whole(int minor) => LedgerFormat.money(
          minor,
          pack: pack,
          banglaDigits: bn,
          wholeOnly: true,
        );

    if (!hasQuery) {
      return Scaffold(
        appBar: bar,
        body: ListView(
          padding: const EdgeInsets.fromLTRB(
            LedgerTokens.sidePadding,
            LedgerTokens.space8,
            LedgerTokens.sidePadding,
            LedgerTokens.space20,
          ),
          children: [
            Text(s.t('search_try'), style: LedgerTokens.small(p.ink2)),
            const SizedBox(height: LedgerTokens.space8),
            ChipGroup(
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
                    onTap: () => _setQuery(sample),
                  ),
              ],
            ),
          ],
        ),
      );
    }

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

    final result = SearchEngine.execute(
      query: _query,
      entries: records,
      accountsById: accountsById,
      messageBodiesByEntry: msgBodies,
    );
    final f = result.filter;

    // What it understood, as chips. A dark chip is taken out with a tap.
    Widget understood(String label, String rest) => Semantics(
          button: true,
          label: s.format('search_remove', {'what': label}),
          excludeSemantics: true,
          child: LedgerChip(
            label: label,
            selected: true,
            onTap: () => _setQuery(rest),
          ),
        );
    final chips = <Widget>[
      for (final t in f.terms)
        understood(
          '${t[0].toUpperCase()}${t.substring(1)}',
          _without(f, term: t),
        ),
      if (f.overMinor != null)
        understood(
          s.format('search_over', {'amount': whole(f.overMinor!)}),
          _without(f, over: true),
        ),
      if (f.underMinor != null)
        understood(
          s.format('search_under', {'amount': whole(f.underMinor!)}),
          _without(f, under: true),
        ),
      if (f.cashOnly) understood(s.t('cash_name'), _without(f, cash: true)),
      if (f.kind != null)
        understood(s.t('kind_${f.kind}'), _without(f, kind: true)),
      if (f.month != null)
        understood(
          s.format('search_in_month', {
            'month': LedgerFormat.monthFull(f.month!, bangla: bn),
          }),
          _without(f, month: true),
        )
      else
        LedgerChip(label: s.t('search_any_time'), selected: false),
    ];

    final matches = [...result.matches]
      ..sort((a, b) => b.occurredAtMs.compareTo(a.occurredAtMs));
    final allPayments = matches.every((e) => e.kind == EntryKind.spend);
    final count = LedgerFormat.digits('${result.count}', bangla: bn);
    final countLine = result.count == 1
        ? s.t(allPayments ? 'search_payments_one' : 'search_entries_one')
        : s.format(
            allPayments ? 'search_payments_many' : 'search_entries_many',
            {'count': count},
          );
    final total = LedgerFormat.splitMoney(
      result.totalMinor,
      pack: pack,
      showSign: true,
      banglaDigits: bn,
      hidden: store.hideAmounts,
    );

    // A bar for each month from the first match to the last, six at most.
    final bars = <({int year, int month, int minor})>[];
    if (matches.isNotEmpty) {
      final first =
          DateTime.fromMillisecondsSinceEpoch(matches.last.occurredAtMs);
      final last =
          DateTime.fromMillisecondsSinceEpoch(matches.first.occurredAtMs);
      var y = first.year;
      var m = first.month;
      while (y < last.year || (y == last.year && m <= last.month)) {
        final key =
            '${y.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}';
        bars.add((year: y, month: m, minor: result.byMonthMinor[key] ?? 0));
        m += 1;
        if (m > 12) {
          m = 1;
          y += 1;
        }
      }
      if (bars.length > 6) bars.removeRange(0, bars.length - 6);
    }

    // The entries, newest first, under the day they fell on.
    final days = <({DateTime day, List<EntryRecord> items})>[];
    for (final rec in matches) {
      final dt = DateTime.fromMillisecondsSinceEpoch(rec.occurredAtMs);
      final day = DateTime(dt.year, dt.month, dt.day);
      if (days.isEmpty || days.last.day != day) {
        days.add((day: day, items: [rec]));
      } else {
        days.last.items.add(rec);
      }
    }

    return Scaffold(
      appBar: bar,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          LedgerTokens.sidePadding,
          LedgerTokens.space8,
          LedgerTokens.sidePadding,
          LedgerTokens.space28,
        ),
        children: [
          ChipGroup(children: chips),
          const SizedBox(height: LedgerTokens.space12),
          if (matches.isEmpty)
            Text(s.t('search_none'), style: LedgerTokens.body(p.ink2))
          else ...[
            Text(countLine, style: LedgerTokens.small(p.ink2)),
            SplitMoneyText(
              prefix: total.prefix,
              whole: total.whole,
              decimal: total.decimal,
              style: LedgerTokens.total(p.ink),
            ),
            Text(
              s.format('search_average', {
                'amount': plain(result.averageMinor),
              }),
              style: LedgerTokens.small(p.ink2),
            ),
            if (bars.length > 1) ...[
              const SizedBox(height: LedgerTokens.space20),
              _MonthBars(
                bars: [
                  for (final b in bars)
                    (
                      name: LedgerFormat.monthShort(b.month, bangla: bn),
                      amount: plain(b.minor),
                      minor: b.minor,
                      now: b.year == store.now.year &&
                          b.month == store.now.month,
                    ),
                ],
              ),
            ],
            const SizedBox(height: LedgerTokens.space28),
            for (final d in days)
              DayGroup(
                dayNumber: LedgerFormat.digits('${d.day.day}', bangla: bn),
                weekday: LedgerFormat.monthShort(d.day.month, bangla: bn),
                children: [
                  for (final rec in d.items)
                    Builder(builder: (context) {
                      final entry = entryById[rec.id]!;
                      final words =
                          entryRowWords(store, entry, accById, plain);
                      final isIn = rec.kind == EntryKind.income ||
                          rec.kind == EntryKind.refund ||
                          rec.kind == EntryKind.paidBack;
                      final isMoved = rec.kind == EntryKind.move ||
                          rec.kind == EntryKind.saving;
                      return EntryRow(
                        title: words.title,
                        subtitle: words.subtitle,
                        amountText: isIn
                            ? '+${plain(rec.amountMinor)}'
                            : plain(rec.amountMinor),
                        type: isIn
                            ? EntryRowType.inFlow
                            : (isMoved
                                ? EntryRowType.moved
                                : EntryRowType.outFlow),
                        onTap: () => widget.onOpenEntry?.call(entry),
                      );
                    }),
                ],
              ),
          ],
        ],
      ),
    );
  }
}

/// One bar a month, from zero, with the amount over it and the month under
/// it. The month that holds today is drawn in ink.
class _MonthBars extends StatelessWidget {
  final List<({String name, String amount, int minor, bool now})> bars;

  const _MonthBars({required this.bars});

  static const double _tallest = 34;

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    var most = 1;
    for (final b in bars) {
      if (b.minor > most) most = b.minor;
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < bars.length; i++) ...[
          if (i > 0) const SizedBox(width: LedgerTokens.space12),
          Expanded(
            child: Semantics(
              label: '${bars[i].name}, ${bars[i].amount}',
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    bars[i].amount,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: LedgerTokens.label(p.ink2),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    height: bars[i].minor <= 0
                        ? 1
                        : (_tallest * bars[i].minor / most).clamp(2, _tallest),
                    color: bars[i].now ? p.ink : p.barMuted,
                  ),
                  const SizedBox(height: LedgerTokens.space8),
                  Text(
                    bars[i].name,
                    style: bars[i].now
                        ? LedgerTokens.label(p.ink)
                        : LedgerTokens.label(p.ink2),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
