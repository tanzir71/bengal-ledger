import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/strings.dart';
import '../app/tokens.dart';
import '../data/models.dart';
import '../ledger/dues.dart';
import '../ledger/totals.dart';
import '../widgets/parts.dart';

/// What is owed either way and everyone money went to or came from, as the
/// ledger stands now. Screens 11 and 12 read the same sums.
DuesSummary duesOf(LedgerStore store) {
  final currency = store.primaryPack.currency;
  final creditOwed = <String, int>{};
  for (final a in store.activeAccounts) {
    if (a.type == AccountType.credit && a.currency == currency) {
      final owed = store.accountBalanceMinor(a);
      if (owed > 0) creditOwed[a.name] = owed;
    }
  }
  return DuesEngine.compute(
    entries: [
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
          source: e.source,
        ),
    ],
    people: [
      for (final pr in store.people)
        PersonRecord(
          id: pr.id!,
          name: pr.name,
          number: pr.number,
          category: pr.defaultCategory,
        ),
    ],
    currency: currency,
    now: store.now,
    creditProviderOwedMinor: creditOwed,
  );
}

/// Screen 11: what is open between the user and other people, then everyone
/// money went to or came from.
class PeopleScreen extends StatefulWidget {
  final LedgerStore store;
  final ValueChanged<PersonActivity> onOpenPerson;
  final VoidCallback onOpenComingUp;

  const PeopleScreen({
    super.key,
    required this.store,
    required this.onOpenPerson,
    required this.onOpenComingUp,
  });

  @override
  State<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends State<PeopleScreen> {
  bool _searching = false;
  String _query = '';

  bool _matches(String name, String? number) {
    final q = LedgerFormat.toLatinDigits(_query.trim().toLowerCase());
    if (q.isEmpty) return true;
    return name.toLowerCase().contains(q) ||
        (number ?? '').toLowerCase().contains(q);
  }

  /// "Tap a bare number to name it." The payments of the number gather
  /// under the name.
  Future<void> _nameNumber(PersonActivity person) async {
    final store = widget.store;
    final s = store.strings;
    final number = person.number ?? person.name;
    String typed = '';
    final name = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final p = LedgerPalette.of(ctx);
        return SafeArea(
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
                  s.t('name_this_number'),
                  style: LedgerTokens.title(p.ink),
                ),
                const SizedBox(height: LedgerTokens.space4),
                Text(
                  LedgerFormat.digits(number, bangla: s.isBangla),
                  style: LedgerTokens.small(p.ink2),
                ),
                const SizedBox(height: LedgerTokens.space12),
                TextFormField(
                  initialValue: '',
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(hintText: s.t('account_name')),
                  onChanged: (v) => typed = v,
                  onFieldSubmitted: (v) => Navigator.pop(ctx, v),
                ),
                const SizedBox(height: LedgerTokens.space12),
                Row(
                  children: [
                    LedgerButton(
                      label: s.t('cancel'),
                      kind: LedgerButtonKind.quiet,
                      onPressed: () => Navigator.pop(ctx),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: LedgerButton(
                        label: s.t('save'),
                        expand: true,
                        onPressed: () => Navigator.pop(ctx, typed),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    final clean = name?.trim() ?? '';
    final r = store.repos;
    if (clean.isEmpty || r == null) return;

    final kept = await r.people.findByNumber(number);
    final int id;
    if (kept?.id != null) {
      id = kept!.id!;
      await r.people.update(Person(
        id: id,
        name: clean,
        number: kept.number,
        defaultKind: kept.defaultKind,
        defaultCategory: kept.defaultCategory,
      ));
    } else {
      id = await r.people.insert(Person(name: clean, number: number));
    }
    final nowMs = store.now.millisecondsSinceEpoch;
    for (final e in store.entries) {
      if (e.id == null || e.personId != null) continue;
      if ((e.party ?? '').trim() != number) continue;
      await r.entries.updateFields(e.id!, personId: id, updatedAt: nowMs);
    }
    await store.reload();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    final store = widget.store;
    final p = LedgerPalette.of(context);
    final s = store.strings;
    final pack = store.primaryPack;
    final bn = s.isBangla;
    final hidden = store.hideAmounts;

    final dues = duesOf(store);

    String money(int minor) => LedgerFormat.money(
          minor,
          pack: pack,
          banglaDigits: bn,
          hidden: hidden,
        );
    String day(int ms) => LedgerFormat.shortDate(
          DateTime.fromMillisecondsSinceEpoch(ms),
          bangla: bn,
        );

    final net = dues.netMinor;
    final splitNet = LedgerFormat.splitMoney(
      net.abs(),
      pack: pack,
      showSign: true,
      banglaDigits: bn,
      hidden: hidden,
    );

    final accountByName = {for (final a in store.accounts) a.name: a};
    final open = [
      for (final d in dues.openDues)
        if (_matches(d.party, d.number)) d,
    ];
    final everyone = [
      for (final person in dues.everyone)
        if (_matches(person.name, person.number)) person,
    ];
    final nobody = dues.openDues.isEmpty && dues.everyone.isEmpty;
    final since = DateTime.fromMillisecondsSinceEpoch(dues.sinceMs);

    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top bar: the name of the screen, and search.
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
                    child: _searching
                        ? TextField(
                            autofocus: true,
                            style: LedgerTokens.body(p.ink),
                            textInputAction: TextInputAction.search,
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: s.t('people_search_hint'),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                            ),
                            onChanged: (v) => setState(() => _query = v),
                          )
                        : Text(
                            s.t('tab_people'),
                            style: LedgerTokens.strong(p.ink),
                          ),
                  ),
                  IconButton(
                    icon: Icon(
                      _searching ? Icons.close : Icons.search,
                      size: 20,
                      color: p.ink,
                    ),
                    tooltip: _searching ? s.t('close') : s.t('search'),
                    onPressed: () => setState(() {
                      _searching = !_searching;
                      _query = '';
                    }),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                LedgerTokens.sidePadding,
                LedgerTokens.space4,
                LedgerTokens.sidePadding,
                LedgerTokens.space20,
              ),
              children: [
                Text(
                  net >= 0 ? s.t('owed_to_you_net') : s.t('you_owe_net'),
                  style: LedgerTokens.small(p.ink2),
                ),
                SplitMoneyText(
                  prefix: splitNet.prefix,
                  whole: splitNet.whole,
                  decimal: splitNet.decimal,
                  style: LedgerTokens.total(p.ink),
                ),
                if (dues.owedToYouMinor > 0 || dues.youOweMinor > 0)
                  _FigureLine(
                    template: s.t('dues_split'),
                    figures: {
                      'owed': money(dues.owedToYouMinor),
                      'owe': money(dues.youOweMinor),
                    },
                  ),
                if (nobody) ...[
                  const SizedBox(height: LedgerTokens.space28),
                  Text(s.t('people_none'), style: LedgerTokens.small(p.ink2)),
                ] else if (open.isEmpty && everyone.isEmpty) ...[
                  const SizedBox(height: LedgerTokens.space28),
                  Text(
                    s.t('people_none_found'),
                    style: LedgerTokens.small(p.ink2),
                  ),
                ],
                if (open.isNotEmpty) ...[
                  const SizedBox(height: LedgerTokens.space20),
                  _TableHead(
                    label: s.t('people_open_head'),
                    first: s.t('people_age_head'),
                    second: s.t('amount_label'),
                  ),
                  for (final d in open)
                    _PeopleRow(
                      title: d.isProvider
                          ? (accountByName[d.party] == null
                              ? d.party
                              : store.accountLabel(accountByName[d.party]!))
                          : store.partyLabel(d.party),
                      subtitle: d.isProvider
                          ? s.t('you_owe')
                          : s.format(
                              d.isOwedToYou
                                  ? 'due_owes_you_lent'
                                  : 'due_you_owe_since',
                              {'date': day(d.sinceAtMs)},
                            ),
                      first: d.isProvider ? '' : _age(d.ageDays, s, bn),
                      firstStyle: LedgerTokens.small(p.ink2),
                      second: money(d.amountMinor),
                      secondStyle: LedgerTokens.strong(p.ink),
                      onTap: d.isProvider
                          ? null
                          : () => widget.onOpenPerson(
                                dues.find(
                                      personId: d.personId,
                                      name: d.party,
                                    ) ??
                                    PersonActivity(
                                      personId: d.personId,
                                      name: d.party,
                                      number: d.number,
                                      youPaidMinor: 0,
                                      youGotMinor: 0,
                                      openOwedToYouMinor:
                                          d.isOwedToYou ? d.amountMinor : 0,
                                      openYouOweMinor:
                                          d.isOwedToYou ? 0 : d.amountMinor,
                                    ),
                              ),
                    ),
                ],
                if (everyone.isNotEmpty) ...[
                  const SizedBox(height: LedgerTokens.space28),
                  _TableHead(
                    label: s.format('people_everyone_since', {
                      'month': LedgerFormat.monthFull(since.month, bangla: bn),
                    }),
                    first: s.t('you_paid'),
                    second: s.t('you_got'),
                  ),
                  for (final person in everyone)
                    _PeopleRow(
                      title: person.named
                          ? store.partyLabel(person.name)
                          : LedgerFormat.digits(person.name, bangla: bn),
                      subtitle: _personLine(person, s, bn),
                      first: money(person.youPaidMinor),
                      firstStyle: LedgerTokens.body(
                        person.youPaidMinor == 0 ? p.ink3 : p.ink,
                      ),
                      second: money(person.youGotMinor),
                      secondStyle: LedgerTokens.body(
                        person.youGotMinor == 0 ? p.ink3 : p.inColor,
                      ),
                      onTap: person.named
                          ? () => widget.onOpenPerson(person)
                          : () => _nameNumber(person),
                    ),
                ],
                // A quiet way on to what is coming up.
                const SizedBox(height: LedgerTokens.space12),
                InkWell(
                  onTap: widget.onOpenComingUp,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            s.t('coming_up'),
                            style: LedgerTokens.small(p.ink2),
                          ),
                        ),
                        Icon(Icons.chevron_right, size: 18, color: p.ink3),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _age(int days, AppStrings s, bool bn) {
    if (days <= 0) return s.t('age_today');
    if (days == 1) return s.t('age_one_day');
    return s.format('age_days', {
      'count': LedgerFormat.digits('$days', bangla: bn),
    });
  }

  /// The second line of a person: what the payments were, and how many.
  static String _personLine(PersonActivity a, AppStrings s, bool bn) {
    String n(int value) => LedgerFormat.digits('$value', bangla: bn);
    String day(int ms) => LedgerFormat.shortDate(
          DateTime.fromMillisecondsSinceEpoch(ms),
          bangla: bn,
        );
    String payments(String word, int count) => count == 1
        ? s.format('person_cat_payment_one', {'category': word})
        : s.format('person_cat_payments', {
            'category': word,
            'count': n(count),
          });

    if (!a.named) {
      return a.paymentCount == 1
          ? s.t('person_not_named_one')
          : s.format('person_not_named', {'count': n(a.paymentCount)});
    }
    if (a.lentCount > 0) {
      return a.lentCount == 1
          ? s.t('person_lent_one')
          : s.format('person_lent_times', {'count': n(a.lentCount)});
    }
    if (a.borrowedCount > 0) {
      return a.borrowedCount == 1
          ? s.t('person_borrowed_one')
          : s.format('person_borrowed_times', {'count': n(a.borrowedCount)});
    }
    if (a.paidBackCount > 0 && a.lastPaidBackAtMs != null) {
      return s.format('person_paid_back_on', {
        'date': day(a.lastPaidBackAtMs!),
      });
    }
    if (a.repaidCount > 0 && a.lastRepaidAtMs != null) {
      return s.format('person_repaid_on', {'date': day(a.lastRepaidAtMs!)});
    }
    if (a.spendCount > 0 && a.spendCount >= a.incomeCount) {
      return payments(
        a.topCategory == null ? s.t('kind_spend') : s.category(a.topCategory),
        a.spendCount,
      );
    }
    if (a.incomeCount > 0) {
      return payments(s.t('ledger_income'), a.incomeCount);
    }
    return '';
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

/// The head of a table of people: a label and two columns of figures.
class _TableHead extends StatelessWidget {
  final String label;
  final String first;
  final String second;

  const _TableHead({
    required this.label,
    required this.first,
    required this.second,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final style = LedgerTokens.label(p.ink2);
    final isLargeText = MediaQuery.textScalerOf(context).scale(14) >= 22;
    return Container(
      constraints: const BoxConstraints(minHeight: 32),
      padding: const EdgeInsets.only(bottom: 6),
      alignment: Alignment.bottomLeft,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.lineStrong)),
      ),
      child: isLargeText
          ? Text('$label, $first, $second', style: style)
          : Row(
              children: [
                Expanded(child: Text(label, style: style)),
                SizedBox(
                  width: _PeopleRow.firstWidth,
                  child: Text(first, textAlign: TextAlign.right, style: style),
                ),
                SizedBox(
                  width: _PeopleRow.secondWidth,
                  child:
                      Text(second, textAlign: TextAlign.right, style: style),
                ),
              ],
            ),
    );
  }
}

/// A person, with two figures at the right.
class _PeopleRow extends StatelessWidget {
  static const double firstWidth = 104;
  static const double secondWidth = 92;

  final String title;
  final String subtitle;
  final String first;
  final TextStyle firstStyle;
  final String second;
  final TextStyle secondStyle;
  final VoidCallback? onTap;

  const _PeopleRow({
    required this.title,
    required this.subtitle,
    required this.first,
    required this.firstStyle,
    required this.second,
    required this.secondStyle,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final isLargeText = MediaQuery.textScalerOf(context).scale(14) >= 22;

    final names = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: LedgerTokens.strong(p.ink)),
        if (subtitle.isNotEmpty)
          Text(subtitle, style: LedgerTokens.small(p.ink2)),
      ],
    );

    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.only(top: 8, bottom: 7),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p.line)),
        ),
        child: isLargeText
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  names,
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 12,
                    children: [
                      if (first.isNotEmpty) Text(first, style: firstStyle),
                      Text(second, style: secondStyle),
                    ],
                  ),
                ],
              )
            : Row(
                children: [
                  Expanded(child: names),
                  SizedBox(
                    width: firstWidth,
                    child: Text(
                      first,
                      textAlign: TextAlign.right,
                      style: firstStyle,
                    ),
                  ),
                  SizedBox(
                    width: secondWidth,
                    child: Text(
                      second,
                      textAlign: TextAlign.right,
                      style: secondStyle,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
