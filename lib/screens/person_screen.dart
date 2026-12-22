import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../data/models.dart';
import '../ledger/dues.dart';
import '../platform/messages_app.dart';
import '../widgets/parts.dart';
import 'people_screen.dart' show duesOf;

/// Screen 12: one person. What is open, the history between the user and
/// them, and how new payments count.
class PersonScreen extends StatefulWidget {
  final LedgerStore store;

  /// Who the screen is about. The sums are read from the ledger each time,
  /// so they follow what the user does here.
  final PersonActivity person;
  final ValueChanged<LedgerEntry> onOpenEntry;

  /// The phone's messages app. A test puts its own in.
  final MessagesApp messagesApp;

  const PersonScreen({
    super.key,
    required this.store,
    required this.person,
    required this.onOpenEntry,
    this.messagesApp = const AndroidMessagesApp(),
  });

  @override
  State<PersonScreen> createState() => _PersonScreenState();
}

class _PersonScreenState extends State<PersonScreen> {
  /// The person kept under the number, once the user names it here.
  int? _namedId;

  LedgerStore get _store => widget.store;

  int? get _personId => widget.person.personId ?? _namedId;

  PersonActivity _live(DuesSummary dues) {
    final found = dues.find(personId: _personId, name: widget.person.name);
    if (found != null) return found;
    final kept = _kept();
    final given = widget.person;
    if (kept == null) return given;
    return PersonActivity(
      personId: kept.id,
      name: kept.name,
      number: kept.number,
      youPaidMinor: given.youPaidMinor,
      youGotMinor: given.youGotMinor,
      openOwedToYouMinor: given.openOwedToYouMinor,
      openYouOweMinor: given.openYouOweMinor,
    );
  }

  Person? _kept() {
    final id = _personId;
    if (id == null) return null;
    for (final p in _store.people) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// The entries between the user and this person, newest first.
  List<LedgerEntry> _history(PersonActivity a) {
    final ids = a.entryIds.toSet();
    final number = a.number;
    final out = <LedgerEntry>[
      for (final e in _store.entries)
        if (ids.isNotEmpty
            ? ids.contains(e.id)
            : (a.personId != null && e.personId == a.personId) ||
                e.party == a.name ||
                (number != null && e.party == number))
          e,
    ];
    out.sort((x, y) => y.occurredAt.compareTo(x.occurredAt));
    return out;
  }

  String _money(int minor, {bool plus = false, bool hide = true}) =>
      LedgerFormat.money(
        minor,
        pack: _store.primaryPack,
        plusForPositive: plus,
        banglaDigits: _store.strings.isBangla,
        hidden: hide && _store.hideAmounts,
      );

  /// "Hi Nadia, a reminder about the 2,500.00 taka from 8 December."
  String reminderText(PersonActivity a, DateTime since) {
    final s = _store.strings;
    final bn = s.isBangla;
    final pack = _store.primaryPack;
    return s.format('reminder_text', {
      'name': a.named ? a.name : LedgerFormat.digits(a.name, bangla: bn),
      'amount': _money(a.openOwedToYouMinor, hide: false),
      'money': bn ? pack.moneyNameBn : pack.moneyName,
      'date': LedgerFormat.dayMonthFull(since, bangla: bn),
    });
  }

  /// Opens the phone's messages app with the text ready. The user picks the
  /// contact and sends it. With no such app, the share sheet takes the text.
  Future<void> _writeReminder(PersonActivity a, DateTime since) async {
    final text = reminderText(a, since);
    final opened =
        await widget.messagesApp.compose(body: text, number: a.number);
    if (opened) return;
    try {
      await SharePlus.instance.share(ShareParams(text: text));
    } catch (_) {
      // Nothing on this phone takes a text. Nothing was sent either way.
    }
  }

  Future<String?> _askName(String title, String initial) {
    final s = _store.strings;
    String typed = initial;
    return showModalBottomSheet<String>(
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
                Text(title, style: LedgerTokens.title(p.ink)),
                const SizedBox(height: LedgerTokens.space12),
                TextFormField(
                  initialValue: initial,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(hintText: s.t('account_name')),
                  onChanged: (v) => typed = v,
                  onFieldSubmitted: (v) => Navigator.pop(ctx, v),
                ),
                const SizedBox(height: LedgerTokens.space12),
                LedgerButton(
                  label: s.t('save'),
                  expand: true,
                  onPressed: () => Navigator.pop(ctx, typed),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// The "..." menu: a new name for the person, or a first name for a
  /// number.
  void _showMenu(PersonActivity a) {
    final s = _store.strings;
    final named = _kept() != null;
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        final p = LedgerPalette.of(ctx);
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(Icons.edit_outlined, color: p.ink),
                title: Text(
                  s.t(named ? 'rename' : 'add_a_name'),
                  style: LedgerTokens.body(p.ink),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _rename(a);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _rename(PersonActivity a) async {
    final s = _store.strings;
    final kept = _kept();
    final name = await _askName(
      s.t(kept == null ? 'name_this_number' : 'rename'),
      kept?.name ?? (a.named ? a.name : ''),
    );
    final clean = name?.trim() ?? '';
    final r = _store.repos;
    if (clean.isEmpty || r == null) return;
    if (kept != null) {
      await r.people.update(Person(
        id: kept.id,
        name: clean,
        number: kept.number,
        defaultKind: kept.defaultKind,
        defaultCategory: kept.defaultCategory,
      ));
    } else {
      final number = a.number;
      final id = await r.people.insert(Person(name: clean, number: number));
      final nowMs = _store.now.millisecondsSinceEpoch;
      for (final e in _history(a)) {
        if (e.id == null || e.personId != null) continue;
        await r.entries.updateFields(e.id!, personId: id, updatedAt: nowMs);
      }
      _namedId = id;
    }
    await _store.reload();
  }

  /// "Paid back", or "Repaid" when it is the user who owes: an entry for
  /// the money, into or out of the account the user picks.
  Future<void> _settle(PersonActivity a, {required bool theyPay}) async {
    final s = _store.strings;
    final bn = s.isBangla;
    final r = _store.repos;
    if (r == null) return;
    final currency = _store.primaryPack.currency;
    final open = theyPay ? a.openOwedToYouMinor : a.openYouOweMinor;
    // Cash first: money that came through an account is read from its SMS.
    // A null id is cash on a phone that has no cash account yet.
    Account? cash;
    for (final acc in _store.accounts) {
      if (acc.type == AccountType.cash && acc.currency == currency) {
        cash = acc;
        break;
      }
    }
    final choices = <(int?, String)>[
      (cash?.id, cash == null ? s.t('cash_name') : _store.accountLabel(cash)),
      for (final acc in _store.activeAccounts)
        if (acc.id != null &&
            acc.id != cash?.id &&
            acc.currency == currency &&
            acc.type != AccountType.credit)
          (acc.id, _store.accountLabel(acc)),
    ];
    String typed = MoneyMinor.formatPlain(open);
    int chosen = 0;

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
                    s.format(
                      theyPay ? 'person_paid_you_back' : 'you_paid_person_back',
                      {'name': _store.partyLabel(a.name)},
                    ),
                    style: LedgerTokens.title(p.ink),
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
                  Text(
                    s.t(theyPay ? 'to_account' : 'from_account'),
                    style: LedgerTokens.label(p.ink2),
                  ),
                  const SizedBox(height: LedgerTokens.space4),
                  ChipGroup(
                    children: [
                      for (int i = 0; i < choices.length; i++)
                        LedgerChip(
                          label: choices[i].$2,
                          selected: i == chosen,
                          onTap: () => setSheet(() => chosen = i),
                        ),
                    ],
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
    if (amount == null || amount <= 0) return;
    final accountId = choices[chosen].$1 ??
        (await r.accounts.ensureCashAccount(currency)).id;

    final nowMs = _store.now.millisecondsSinceEpoch;
    await r.entries.insert(LedgerEntry(
      kind: theyPay ? EntryKind.paidBack : EntryKind.repaid,
      amountMinor: amount,
      currency: currency,
      accountId: accountId,
      personId: a.personId,
      party: a.number != null && !a.named ? a.number : a.name,
      occurredAt: nowMs,
      source: EntrySource.hand,
      createdAt: nowMs,
      updatedAt: nowMs,
    ));
    await _store.reload();
  }

  /// A rule the user taught in Review is how a new payment of this person
  /// counts. With none, the ledger asks.
  List<LedgerRule> _rulesFor(PersonActivity a) => [
        for (final rule in _store.rules)
          if ((a.personId != null && rule.personId == a.personId) ||
              (rule.party != null &&
                  (rule.party == a.name || rule.party == a.number)))
            rule,
      ];

  String _countsAs(PersonActivity a) {
    final s = _store.strings;
    final rules = _rulesFor(a);
    final kept = _kept();
    final category = rules.isNotEmpty
        ? rules.last.category
        : (kept?.defaultCategory);
    final kind = rules.isNotEmpty ? rules.last.kind : kept?.defaultKind;
    if (category != null && category.isNotEmpty) return s.category(category);
    if (kind != null && kind.isNotEmpty) return s.t('kind_$kind');
    return s.t('ask_me');
  }

  /// Back to "Ask me": what was learned for this person is let go.
  Future<void> _askAgain(PersonActivity a) async {
    final r = _store.repos;
    if (r == null) return;
    for (final rule in _rulesFor(a)) {
      if (rule.id != null) await r.rules.delete(rule.id!);
    }
    final kept = _kept();
    if (kept != null &&
        (kept.defaultKind != null || kept.defaultCategory != null)) {
      await r.people.update(
        Person(id: kept.id, name: kept.name, number: kept.number),
      );
    }
    await _store.reload();
  }

  void _pickCountsAs(PersonActivity a, String current) {
    final s = _store.strings;
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        final p = LedgerPalette.of(ctx);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(LedgerTokens.sidePadding),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.t('new_payments_count_as'),
                  style: LedgerTokens.title(p.ink),
                ),
                const SizedBox(height: LedgerTokens.space12),
                ChipGroup(
                  children: [
                    LedgerChip(
                      label: current,
                      selected: true,
                      onTap: () => Navigator.pop(ctx),
                    ),
                    LedgerChip(
                      label: s.t('ask_me'),
                      selected: false,
                      onTap: () {
                        Navigator.pop(ctx);
                        _askAgain(a);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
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
    final bn = s.isBangla;
    final pack = _store.primaryPack;
    final hidden = _store.hideAmounts;

    final dues = duesOf(_store);
    final a = _live(dues);
    final history = _history(a);
    final accountById = {for (final acc in _store.accounts) acc.id: acc};

    final owesYou = a.openOwedToYouMinor > 0;
    final youOwe = !owesYou && a.openYouOweMinor > 0;
    const dueKinds = {
      EntryKind.lent,
      EntryKind.paidBack,
      EntryKind.borrowed,
      EntryKind.repaid,
    };
    final hadDues = history.any((e) => dueKinds.contains(e.kind));

    LedgerEntry? latest(String kind) {
      for (final e in history) {
        if (e.kind == kind) return e;
      }
      return null;
    }

    DateTime at(LedgerEntry e) =>
        DateTime.fromMillisecondsSinceEpoch(e.occurredAt);

    final lent = latest(EntryKind.lent);
    final borrowed = latest(EntryKind.borrowed);
    final sinceMonth = LedgerFormat.monthFull(
      DateTime.fromMillisecondsSinceEpoch(dues.sinceMs).month,
      bangla: bn,
    );

    // The label, the figure and the line under it.
    final String headLabel;
    final int headMinor;
    String headLine = '';
    if (owesYou) {
      headLabel = s.t('owes_you');
      headMinor = a.openOwedToYouMinor;
      if (lent != null) {
        final date = LedgerFormat.dayDate(at(lent), bangla: bn);
        final from = accountById[lent.accountId];
        headLine = from == null
            ? s.format('lent_on', {'date': date})
            : s.format('lent_on_from', {
                'date': date,
                'account': _store.accountLabel(from),
              });
      }
    } else if (youOwe) {
      headLabel = s.t('you_owe');
      headMinor = a.openYouOweMinor;
      if (borrowed != null) {
        headLine = s.format('owe_since', {
          'date': LedgerFormat.dayDate(at(borrowed), bangla: bn),
        });
      }
    } else if (hadDues) {
      headLabel = s.t('nothing_open');
      headMinor = 0;
    } else if (a.youGotMinor > a.youPaidMinor) {
      headLabel = s.format('person_got_since', {'month': sinceMonth});
      headMinor = a.youGotMinor;
      if (a.youPaidMinor > 0) {
        headLine = s.format('person_also_paid', {
          'amount': _money(a.youPaidMinor),
        });
      }
    } else {
      headLabel = s.format('person_paid_since', {'month': sinceMonth});
      headMinor = a.youPaidMinor;
      if (a.youGotMinor > 0) {
        headLine = s.format('person_also_got', {
          'amount': _money(a.youGotMinor),
        });
      }
    }
    final split = LedgerFormat.splitMoney(
      headMinor,
      pack: pack,
      showSign: true,
      banglaDigits: bn,
      hidden: hidden,
    );

    final shownName =
        a.named ? _store.partyLabel(a.name) : LedgerFormat.digits(a.name, bangla: bn);
    final number = a.number;
    final countsAs = _countsAs(a);
    final canAskAgain = countsAs != s.t('ask_me');

    String title(LedgerEntry e) {
      switch (e.kind) {
        case EntryKind.income:
          return s.t('ledger_income');
        case EntryKind.spend:
          return (e.category ?? '').isEmpty
              ? s.t('kind_spend')
              : s.category(e.category);
        default:
          return s.t('kind_${e.kind}');
      }
    }

    String line(LedgerEntry e) {
      final dt = at(e);
      final parts = <String>[
        '${LedgerFormat.shortDate(dt, bangla: bn)} '
            '${LedgerFormat.digits('${dt.year}', bangla: bn)}',
      ];
      final acc = accountById[e.accountId];
      if (acc != null) {
        parts.add(
          acc.type == AccountType.cash
              ? s.t('cash_in_line')
              : _store.accountLabel(acc),
        );
      }
      if (e.feeMinor > 0) {
        parts.add(s.format('charge_in_line', {'amount': _money(e.feeMinor)}));
      }
      return parts.join(', ');
    }

    return Scaffold(
      appBar: LedgerCloseBar(
        title: shownName,
        closeLabel: s.t('back'),
        back: true,
        icons: [
          IconButton(
            tooltip: s.t('more_actions'),
            icon: Icon(Icons.more_horiz, color: p.ink, size: 22),
            onPressed: () => _showMenu(a),
          ),
        ],
      ),
      bottomNavigationBar: (owesYou || youOwe)
          ? SafeArea(
              top: false,
              child: Container(
                color: p.canvas,
                padding: const EdgeInsets.fromLTRB(
                  LedgerTokens.sidePadding,
                  LedgerTokens.space8,
                  LedgerTokens.sidePadding,
                  LedgerTokens.space12,
                ),
                child: Row(
                  children: [
                    if (owesYou) ...[
                      Expanded(
                        child: LedgerButton(
                          label: s.t('write_reminder'),
                          kind: LedgerButtonKind.quiet,
                          expand: true,
                          onPressed: () => _writeReminder(
                            a,
                            lent == null ? _store.now : at(lent),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: LedgerButton(
                        label: s.t(owesYou ? 'kind_paid_back' : 'kind_repaid'),
                        expand: true,
                        onPressed: () => _settle(a, theyPay: owesYou),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          LedgerTokens.sidePadding,
          LedgerTokens.space12,
          LedgerTokens.sidePadding,
          LedgerTokens.space20,
        ),
        children: [
          Text(headLabel, style: LedgerTokens.small(p.ink2)),
          SplitMoneyText(
            prefix: split.prefix,
            whole: split.whole,
            decimal: split.decimal,
            style: LedgerTokens.total(p.ink),
          ),
          if (headLine.isNotEmpty) ...[
            const SizedBox(height: LedgerTokens.space4),
            Text(headLine, style: LedgerTokens.body(p.ink2)),
          ],
          if (owesYou || youOwe) ...[
            const SizedBox(height: LedgerTokens.space20),
            Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              decoration: BoxDecoration(
                color: p.sunken,
                borderRadius: BorderRadius.circular(LedgerTokens.radiusPanel),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.t(owesYou
                        ? 'closes_when_paid_back'
                        : 'closes_when_you_repay'),
                    style: LedgerTokens.strong(p.ink),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    owesYou
                        ? s.format('closes_when_note', {
                            'from': number == null
                                ? shownName
                                : LedgerFormat.digits(number, bangla: bn),
                          })
                        : s.t('closes_when_you_repay_note'),
                    style: LedgerTokens.small(p.ink2),
                  ),
                ],
              ),
            ),
          ],
          if (history.isNotEmpty) ...[
            const SizedBox(height: LedgerTokens.space16),
            SectionHead(title: s.t('between_you')),
            for (final e in history)
              EntryRow(
                title: title(e),
                subtitle: line(e),
                amountText: _money(
                  e.amountMinor,
                  plus: e.kind == EntryKind.paidBack ||
                      e.kind == EntryKind.income,
                ),
                type: e.kind == EntryKind.paidBack || e.kind == EntryKind.income
                    ? EntryRowType.inFlow
                    : EntryRowType.outFlow,
                onTap: () => widget.onOpenEntry(e),
              ),
          ],
          const SizedBox(height: LedgerTokens.space20),
          if (number != null)
            _Fact(
              label: s.t('number_label'),
              value: LedgerFormat.digits(number, bangla: bn),
            ),
          _Fact(
            label: s.t('new_payments_count_as'),
            value: countsAs,
            onTap: canAskAgain ? () => _pickCountsAs(a, countsAs) : null,
          ),
        ],
      ),
    );
  }
}

/// A fact about the person: the words at the left, the value at the right.
class _Fact extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback? onTap;

  const _Fact({required this.label, required this.value, this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final isLargeText = MediaQuery.textScalerOf(context).scale(14) >= 22;
    final words = Text(label, style: LedgerTokens.body(p.ink2));
    final what = Text(value, style: LedgerTokens.strong(p.ink));
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: BoxConstraints(minHeight: onTap == null ? 45 : 48),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p.line)),
        ),
        child: isLargeText
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [words, const SizedBox(height: 2), what],
              )
            : Row(
                children: [
                  Expanded(child: words),
                  const SizedBox(width: 12),
                  what,
                ],
              ),
      ),
    );
  }
}
