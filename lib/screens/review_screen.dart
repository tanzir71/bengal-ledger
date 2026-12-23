import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/review_item.dart';
import '../app/strings.dart';
import '../app/tokens.dart';
import '../data/models.dart';
import '../parsing/models.dart';
import '../parsing/text_tidy.dart';
import '../widgets/parts.dart';
import 'not_confirmed_screen.dart';
import 'question_screen.dart';
import 'teach_message_screen.dart';

/// Screen 05: Review. One thing at a time: a message with a question of its
/// own, a message read in full that asks "Is this right?", money held as not
/// confirmed (screen 26), or a "worth a look" question (screen 30).
class ReviewScreen extends StatefulWidget {
  final LedgerStore store;
  final VoidCallback? onDone;

  /// Opens screen 25 for a message no layout fits. Left out, the screen
  /// opens it itself.
  final ValueChanged<LedgerMessage>? onTeachMessage;

  const ReviewScreen({
    super.key,
    required this.store,
    this.onDone,
    this.onTeachMessage,
  });

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  static const _yes = 'yes';
  static const _notMine = 'not_mine';
  static const _closed = 'closed';

  static const _outKinds = [
    EntryKind.spend,
    EntryKind.move,
    EntryKind.lent,
    EntryKind.saving,
  ];
  static const _inKinds = [
    EntryKind.income,
    EntryKind.move,
    EntryKind.paidBack,
    EntryKind.borrowed,
  ];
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

  /// What the user put off with "Later" while this screen is open.
  final List<String> _later = [];

  String? _loadedKey;
  String _accountAnswer = _yes;
  String _kind = EntryKind.spend;
  bool _inflow = false;
  int? _otherAccountId;
  bool _remember = true;
  bool _changing = false;
  bool _busy = false;
  final _party = TextEditingController();
  final _amount = TextEditingController();
  final _balance = TextEditingController();

  LedgerStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    _store.addListener(_onStore);
  }

  @override
  void didUpdateWidget(ReviewScreen old) {
    super.didUpdateWidget(old);
    if (old.store != widget.store) {
      old.store.removeListener(_onStore);
      widget.store.addListener(_onStore);
    }
  }

  @override
  void dispose() {
    _store.removeListener(_onStore);
    _party.dispose();
    _amount.dispose();
    _balance.dispose();
    super.dispose();
  }

  void _onStore() {
    if (mounted) setState(() {});
  }

  void _close() {
    if (widget.onDone != null) {
      widget.onDone!();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  /// The item to show: the oldest one the user has not put off.
  ReviewItem _pick(List<ReviewItem> items) {
    _later.removeWhere((k) => !items.any((i) => i.key == k));
    for (final item in items) {
      if (!_later.contains(item.key)) return item;
    }
    _later.clear();
    return items.first;
  }

  void _putOff(ReviewItem item, List<ReviewItem> items) {
    final others =
        items.where((i) => i.key != item.key && !_later.contains(i.key));
    if (others.isEmpty) {
      _close();
      return;
    }
    setState(() {
      _later.add(item.key);
      _loadedKey = null;
    });
  }

  /// 04, "Rules from answers": after an answer, offer once. It is not drawn,
  /// so it is a sheet with a question and two buttons.
  Future<void> _offerEarlier() async {
    final offer = _store.ruleOffer;
    if (offer == null || !mounted) return;
    final s = _store.strings;
    final n = offer.uses.length;
    final yes = await showModalBottomSheet<bool>(
      context: context,
      builder: (ctx) {
        final p = LedgerPalette.of(ctx);
        return SafeArea(
          child: Padding(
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
                Text(
                  n == 1
                      ? s.t('rule_offer_one')
                      : s.format('rule_offer_many', {'n': s.number(n)}),
                  style: LedgerTokens.strong(p.ink),
                ),
                const SizedBox(height: LedgerTokens.space16),
                Row(
                  children: [
                    Expanded(
                      child: LedgerButton(
                        label: s.t('not_now'),
                        kind: LedgerButtonKind.quiet,
                        expand: true,
                        onPressed: () => Navigator.pop(ctx, false),
                      ),
                    ),
                    const SizedBox(width: LedgerTokens.space12),
                    Expanded(
                      child: LedgerButton(
                        label: s.t('yes_use_it'),
                        expand: true,
                        onPressed: () => Navigator.pop(ctx, true),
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
    if (yes == true) {
      await _store.useRuleOffer();
    } else {
      _store.dismissRuleOffer();
    }
  }

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _loadedKey = null;
        });
      }
    }
  }

  List<String> _kindsFor(bool inflow, String? read) {
    final list = [...(inflow ? _inKinds : _outKinds)];
    if (read != null && _kindKeys.containsKey(read) && !list.contains(read)) {
      list.add(read);
    }
    return list;
  }

  void _load(ReviewItem item, Reading? reading) {
    if (_loadedKey == item.key) return;
    _loadedKey = item.key;
    _accountAnswer = _yes;
    _inflow = reading?.direction == FlowDirection.inflow;
    final kinds = _kindsFor(_inflow, reading?.kind);
    _kind = reading?.ask == AskReason.sameMoney
        ? EntryKind.move
        : (kinds.contains(reading?.kind) ? reading!.kind! : kinds.first);
    _otherAccountId = null;
    _remember = true;
    _changing = false;
    _party.text = reading?.party ?? '';
    final pack = _store.primaryPack;
    _amount.text = reading?.amountMinor == null
        ? ''
        : LedgerFormat.money(reading!.amountMinor!, pack: pack);
    _balance.text = reading?.balanceMinor == null
        ? ''
        : LedgerFormat.money(reading!.balanceMinor!, pack: pack);
  }

  String _money(int minor) => LedgerFormat.money(
        minor,
        pack: _store.primaryPack,
        banglaDigits: _store.strings.isBangla,
      );

  /// The figures and names the reader used, as the message may write them.
  List<String> _highlights(Reading? reading) {
    if (reading == null) return const [];
    final pack = _store.primaryPack;
    final terms = <String>[];
    void figure(int? minor) {
      if (minor == null) return;
      final latin = LedgerFormat.money(minor, pack: pack);
      terms
        ..add(latin)
        ..add(LedgerFormat.toBanglaDigits(latin));
    }

    figure(reading.amountMinor);
    figure(reading.balanceMinor);
    if (reading.feeMinor > 0) figure(reading.feeMinor);
    for (final word in [
      reading.accountMask,
      reading.party,
      reading.reference,
    ]) {
      if (word != null && word.trim().length > 1) terms.add(word.trim());
    }
    return terms;
  }

  String _when(LedgerMessage msg) {
    final bn = _store.strings.isBangla;
    final at = DateTime.fromMillisecondsSinceEpoch(msg.receivedAt);
    return '${LedgerFormat.dayDate(at, bangla: bn)}, '
        '${LedgerFormat.time12h(at, bangla: bn)}';
  }

  Future<void> _teach(LedgerMessage msg) async {
    if (widget.onTeachMessage != null) {
      widget.onTeachMessage!(msg);
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => TeachMessageScreen(
        store: _store,
        sender: msg.sender,
        messageBody: msg.body,
        messageTime: DateTime.fromMillisecondsSinceEpoch(msg.receivedAt),
      ),
    ));
    if (mounted) setState(() => _loadedKey = null);
  }

  @override
  Widget build(BuildContext context) {
    final s = _store.strings;
    final items = _store.reviewItems;
    if (items.isEmpty) return _allClear(context, s);

    final item = _pick(items);
    final index = items.indexOf(item) + 1;
    final later = items.length > 1 ? () => _putOff(item, items) : null;

    switch (item.type) {
      case ReviewItemType.notConfirmed:
        final msg = item.message!;
        final view = _store.heldView(msg);
        if (view == null) {
          return _plain(
            context,
            s,
            message: msg,
            onSkip: () =>
                _run(() => _store.answerHeldMessage(msg, came: false)),
            onLater: later,
          );
        }
        return NotConfirmedScreen.forHeld(
          key: ValueKey(item.key),
          store: _store,
          view: view,
          popWhenAnswered: false,
          onLater: later,
          onNeverCame: () =>
              _run(() => _store.answerHeldMessage(msg, came: false)),
          onIsInBalance: () =>
              _run(() => _store.answerHeldMessage(msg, came: true)),
        );
      case ReviewItemType.question:
        final question = item.question!;
        final view = _store.questionView(question);
        final screen = view == null
            ? null
            : questionScreenFor(
                store: _store,
                view: view,
                index: index,
                totalCount: items.length,
                onLater: later,
                onFine: () =>
                    _run(() => _store.answerQuestion(question, acted: false)),
                onActed: () =>
                    _run(() => _store.answerQuestion(question, acted: true)),
              );
        if (screen == null) {
          return _plain(
            context,
            s,
            onSkip: () =>
                _run(() => _store.answerQuestion(question, acted: false)),
            onLater: later,
          );
        }
        return KeyedSubtree(key: ValueKey(item.key), child: screen);
      case ReviewItemType.unsure:
      case ReviewItemType.isThisRight:
        return _messageItem(context, s, item, items);
    }
  }

  Widget _allClear(BuildContext context, AppStrings s) {
    final p = LedgerPalette.of(context);
    return Scaffold(
      appBar: LedgerCloseBar(
        title: s.t('needs_a_look'),
        closeLabel: s.t('close'),
        onClose: _close,
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(LedgerTokens.sidePadding),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.check_circle_outline, size: 40, color: p.inColor),
              const SizedBox(height: LedgerTokens.space12),
              Text(s.t('all_clear'), style: LedgerTokens.title(p.ink)),
              const SizedBox(height: LedgerTokens.space4),
              Text(
                s.t('review_all_clear_note'),
                style: LedgerTokens.small(p.ink2),
              ),
              const SizedBox(height: LedgerTokens.space20),
              LedgerButton(
                label: s.t('tab_home'),
                kind: LedgerButtonKind.quiet,
                onPressed: _close,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// An item the ledger can no longer explain: its entry or its account is
  /// gone. The user can only let it go.
  Widget _plain(
    BuildContext context,
    AppStrings s, {
    LedgerMessage? message,
    required VoidCallback onSkip,
    VoidCallback? onLater,
  }) {
    final p = LedgerPalette.of(context);
    return Scaffold(
      appBar: LedgerCloseBar(
        title: s.t('needs_a_look'),
        closeLabel: s.t('close'),
        onClose: _close,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          LedgerTokens.sidePadding,
          LedgerTokens.space8,
          LedgerTokens.sidePadding,
          LedgerTokens.space20,
        ),
        children: [
          Text(s.t('review_no_longer'), style: LedgerTokens.title(p.ink)),
          if (message != null) ...[
            const SizedBox(height: LedgerTokens.space16),
            MessagePanel(
              sender: message.sender,
              timeText: _when(message),
              body: message.body,
              highlightTerms: const [],
            ),
          ],
        ],
      ),
      bottomNavigationBar: BottomActions(
        quietLabel: onLater == null ? null : s.t('later'),
        onQuiet: onLater,
        primaryLabel: s.t('review_skip'),
        onPrimary: _busy ? null : onSkip,
      ),
    );
  }

  Widget _messageItem(
    BuildContext context,
    AppStrings s,
    ReviewItem item,
    List<ReviewItem> items,
  ) {
    final p = LedgerPalette.of(context);
    final msg = item.message!;
    final reading = item.reading ?? _store.readingFor(msg);
    _load(item, reading);

    final amount = reading?.amountMinor;
    final asksAccount =
        reading?.ask == AskReason.whoseAccount && msg.accountId == null;
    final readInFull = item.type == ReviewItemType.isThisRight;
    final asksRight = readInFull && !_changing;
    final mine = !asksAccount || _accountAnswer == _yes;
    final editFigures = _changing || amount == null;
    final left = items.length - 1;

    // The first question names the screen.
    final String title;
    final String note;
    var whatForIsTitle = false;
    if (asksAccount) {
      title = s.t('ask_whose_account');
      note = s.format('review_account_note', {'sender': msg.sender});
    } else if (item.kept != null) {
      // A row of a ledger kept by version 1. Its amount is counted until
      // the user says. Not drawn in `05`: the parts of "Is this right?".
      title = s.t('ask_is_this_right');
      final old = _money(item.kept!.amountMinor);
      final read = item.readAmountMinor;
      note = read != null && read != item.kept!.amountMinor
          ? s.format('review_old_amount_note', {
              'old': old,
              'new': _money(read),
            })
          : s.format('review_old_row_note', {'old': old});
    } else if (readInFull) {
      title = s.t('ask_is_this_right');
      note = s.t('review_right_note');
    } else if (reading?.ask == AskReason.sameMoney) {
      title = s.t('ask_same_money');
      note = s.t('review_same_money_note');
    } else if (reading?.ask == AskReason.whoOrWhere) {
      title = s.t('ask_who_or_where');
      note = s.t('review_who_note');
    } else {
      whatForIsTitle = true;
      title = amount == null
          ? s.t('ask_what_for')
          : s.format('review_what_for', {'amount': _money(amount)});
      note = s.t('review_what_for_note');
    }

    final typedAmount =
        editFigures ? parseAmountMinor(_amount.text) : amount;
    final typedBalance = _changing && _balance.text.trim().isNotEmpty
        ? parseAmountMinor(_balance.text)
        : null;
    final canSave = !_busy &&
        (!mine || (typedAmount != null && typedAmount > 0));

    final others = [
      for (final a in _store.activeAccounts)
        if (a.id != msg.accountId) a,
    ];
    final suggestions = _kind == EntryKind.move
        ? const <String>[]
        : _store.partySuggestions(inflow: _inflow);
    final canTeach = !readInFull &&
        reading?.layoutId == null &&
        msg.origin == MessageOrigin.inbox;

    Future<void> save() => _run(() async {
          if (!mine) {
            await _store.answerAccountNotCounted(
              msg,
              closed: _accountAnswer == _closed,
            );
            return;
          }
          await _store.answerReviewMessage(
            msg,
            kind: _kind,
            inflow: _inflow,
            party: _kind == EntryKind.move ? null : _party.text,
            otherAccountId: _kind == EntryKind.move ? _otherAccountId : null,
            remember: _remember,
            amountMinor: editFigures ? typedAmount : null,
            balanceMinor: typedBalance,
          );
          await _offerEarlier();
        });

    return Scaffold(
      key: ValueKey(item.key),
      appBar: LedgerCloseBar(
        title: s.t('needs_a_look'),
        closeLabel: s.t('close'),
        onClose: _close,
        actionLabel: asksRight && items.length > 1 ? s.t('later') : null,
        onAction: () => _putOff(item, items),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          LedgerTokens.sidePadding,
          LedgerTokens.space8,
          LedgerTokens.sidePadding,
          LedgerTokens.space20,
        ),
        children: [
          Text(title, style: LedgerTokens.title(p.ink)),
          const SizedBox(height: LedgerTokens.space4),
          Text(note, style: LedgerTokens.small(p.ink2)),
          const SizedBox(height: LedgerTokens.space12),
          MessagePanel(
            sender: msg.sender,
            timeText: _when(msg),
            body: msg.body,
            highlightTerms: _highlights(reading),
          ),
          if (asksAccount)
            ChipGroup(
              children: [
                for (final (value, key) in const [
                  (_yes, 'review_yes_add'),
                  (_notMine, 'review_not_mine'),
                  (_closed, 'review_closed_account'),
                ])
                  LedgerChip(
                    label: s.t(key),
                    selected: _accountAnswer == value,
                    onTap: () => setState(() => _accountAnswer = value),
                  ),
              ],
            ),
          if (asksRight && reading != null) ...[
            const SizedBox(height: LedgerTokens.space12),
            _readPanel(p, s, reading),
          ],
          if (!asksRight && mine) ...[
            if (_changing) ...[
              const SizedBox(height: LedgerTokens.space12),
              Text(s.t('this_money'), style: LedgerTokens.label(p.ink3)),
              ChipGroup(
                children: [
                  LedgerChip(
                    label: s.t('went_out'),
                    selected: !_inflow,
                    onTap: () => _setWay(false, reading),
                  ),
                  LedgerChip(
                    label: s.t('came_in'),
                    selected: _inflow,
                    onTap: () => _setWay(true, reading),
                  ),
                ],
              ),
            ],
            if (!whatForIsTitle) ...[
              const SizedBox(height: LedgerTokens.space12),
              Text(
                typedAmount == null
                    ? s.t('ask_what_for')
                    : s.format(
                        'review_what_for',
                        {'amount': _money(typedAmount)},
                      ),
                style: LedgerTokens.strong(p.ink),
              ),
            ],
            ChipGroup(
              children: [
                for (final kind in _kindsFor(_inflow, reading?.kind))
                  LedgerChip(
                    label: s.t(_kindKeys[kind]!),
                    selected: _kind == kind,
                    onTap: () => setState(() => _kind = kind),
                  ),
              ],
            ),
            if (_kind == EntryKind.move) ...[
              if (others.isNotEmpty) ...[
                const SizedBox(height: LedgerTokens.space4),
                Text(
                  s.t(_inflow ? 'review_moved_from' : 'review_moved_to'),
                  style: LedgerTokens.label(p.ink3),
                ),
                ChipGroup(
                  children: [
                    for (final a in others)
                      LedgerChip(
                        label: a.name,
                        selected: _otherAccountId == a.id,
                        onTap: () => setState(() => _otherAccountId = a.id),
                      ),
                  ],
                ),
              ],
            ] else ...[
              const SizedBox(height: LedgerTokens.space4),
              TextField(
                controller: _party,
                style: LedgerTokens.body(p.ink),
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  hintText: s.t('party_label'),
                  isDense: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
              if (suggestions.isNotEmpty) ...[
                const SizedBox(height: LedgerTokens.space4),
                ChipGroup(
                  children: [
                    for (final name in suggestions)
                      LedgerChip(
                        label: name,
                        selected: _party.text.trim().toLowerCase() ==
                            name.toLowerCase(),
                        onTap: () => setState(() => _party.text = name),
                      ),
                  ],
                ),
              ],
            ],
            if (editFigures) ...[
              const SizedBox(height: LedgerTokens.space12),
              Text(s.t('amount_label'), style: LedgerTokens.label(p.ink3)),
              const SizedBox(height: LedgerTokens.space4),
              TextField(
                controller: _amount,
                style: LedgerTokens.body(p.ink),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(isDense: true),
                onChanged: (_) => setState(() {}),
              ),
            ],
            if (_changing) ...[
              const SizedBox(height: LedgerTokens.space12),
              Text(s.t('balance_after'), style: LedgerTokens.label(p.ink3)),
              const SizedBox(height: LedgerTokens.space4),
              TextField(
                controller: _balance,
                style: LedgerTokens.body(p.ink),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: s.t('review_no_balance'),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ],
            const SizedBox(height: LedgerTokens.space16),
            Divider(height: 1, thickness: 1, color: p.line),
            const SizedBox(height: LedgerTokens.space4),
            LedgerSwitchRow(
              title: s.format('review_remember', {'sender': msg.sender}),
              subtitle: s.t('review_remember_note'),
              value: _remember,
              ruled: false,
              onChanged: (v) => setState(() => _remember = v),
            ),
            if (canTeach) ...[
              const SizedBox(height: LedgerTokens.space8),
              Text(
                s.t('review_teach_note'),
                style: LedgerTokens.small(p.ink2),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: LedgerButton(
                  label: s.t('teach_title'),
                  kind: LedgerButtonKind.quiet,
                  onPressed: () => _teach(msg),
                ),
              ),
            ],
          ],
        ],
      ),
      bottomNavigationBar: asksRight
          ? BottomActions(
              quietLabel: s.t('change'),
              onQuiet: () => setState(() => _changing = true),
              primaryLabel: s.t('yes_count_it'),
              onPrimary: _busy
                  ? null
                  : () => _run(() => _store.confirmWaitingMessage(msg)),
            )
          : BottomActions(
              quietLabel: s.t('later'),
              onQuiet: () => _putOff(item, items),
              primaryLabel: left > 0
                  ? s.format('save_and_next', {'left': s.number(left)})
                  : s.t('save'),
              onPrimary: canSave ? save : null,
            ),
    );
  }

  void _setWay(bool inflow, Reading? reading) {
    if (_inflow == inflow) return;
    setState(() {
      _inflow = inflow;
      final kinds = _kindsFor(inflow, reading?.kind);
      if (!kinds.contains(_kind)) _kind = kinds.first;
    });
  }

  /// "Is this right?": everything the layout read, filled in.
  Widget _readPanel(LedgerPalette p, AppStrings s, Reading reading) {
    final rows = <(String, String)>[
      (
        s.t('this_money'),
        '${s.t(_inflow ? 'came_in' : 'went_out')} · '
            '${s.t(_kindKeys[_kind] ?? 'review_kind_spend')}',
      ),
      if (reading.amountMinor != null)
        (s.t('amount_label'), _money(reading.amountMinor!)),
      (
        s.t('balance_after'),
        reading.balanceMinor == null
            ? s.t('review_no_balance')
            : _money(reading.balanceMinor!),
      ),
      if (reading.party != null && reading.party!.trim().isNotEmpty)
        (s.t('party_label'), reading.party!.trim()),
      if (reading.feeMinor > 0)
        (s.t('charge_label'), _money(reading.feeMinor)),
      if (reading.reference != null && reading.reference!.trim().isNotEmpty)
        (s.t('reference_label'), reading.reference!.trim()),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: LedgerTokens.space16),
      decoration: BoxDecoration(
        color: p.surface,
        border: Border.all(color: p.line),
        borderRadius: BorderRadius.circular(LedgerTokens.radiusPanel),
      ),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++)
            Container(
              constraints: const BoxConstraints(minHeight: 40),
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                border: i == rows.length - 1
                    ? null
                    : Border(bottom: BorderSide(color: p.line)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(rows[i].$1, style: LedgerTokens.body(p.ink2)),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      rows[i].$2,
                      textAlign: TextAlign.right,
                      style: LedgerTokens.strong(p.ink).copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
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
}
