import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/strings.dart';
import '../app/tokens.dart';
import '../parsing/template_reader.dart';
import '../widgets/parts.dart';

/// Screen 25: Teach this message. The user taps the parts of a message no
/// layout fits: the amount, the balance, who or where, the charge and the
/// reference. That becomes a layout for the sender, kept on this phone, and
/// it starts as proving.
class TeachMessageScreen extends StatefulWidget {
  final LedgerStore store;
  final String sender;
  final String messageBody;
  final DateTime? messageTime;

  /// How many earlier messages from the sender are written the same way.
  /// Left out, the screen counts them itself among the messages that wait
  /// in Review, and counts again whenever a part is picked.
  final int? matchingEarlierCount;
  final Map<String, String> initialPicks;
  final Future<void> Function(TemplateLayout layout)? onSaved;

  const TeachMessageScreen({
    super.key,
    required this.store,
    required this.sender,
    required this.messageBody,
    this.messageTime,
    this.matchingEarlierCount,
    this.initialPicks = const {},
    this.onSaved,
  });

  @override
  State<TeachMessageScreen> createState() => _TeachMessageScreenState();
}

class _Word {
  final int start;
  final int end;
  const _Word(this.start, this.end);
}

class _TeachMessageScreenState extends State<TeachMessageScreen> {
  static const _slotOrder = [
    'amount',
    'balance',
    'party',
    'charge',
    'reference',
  ];
  static const _slotKeys = {
    'amount': 'amount_label',
    'balance': 'balance_after',
    'party': 'party_label',
    'charge': 'charge_label',
    'reference': 'reference_label',
  };

  late final List<_Word> _words;

  /// For each slot, the first and last word of the part the user picked.
  final Map<String, (int, int)> _ranges = {};
  final Set<String> _skipped = {};
  final List<TapGestureRecognizer> _recognizers = [];
  String _kind = 'spend'; // spend | income | move
  String _direction = 'out'; // out | in
  bool _saving = false;

  String get _body => widget.messageBody;

  @override
  void initState() {
    super.initState();
    _words = [
      for (final m in RegExp(r'\S+').allMatches(_body)) _Word(m.start, m.end),
    ];
    // Picks handed in are found again in the message, so that they show in
    // it like parts the user tapped.
    for (final slot in _slotOrder) {
      final pick = widget.initialPicks[slot];
      if (pick == null || pick.isEmpty) continue;
      final at = _body.indexOf(pick);
      if (at < 0) continue;
      final end = at + pick.length;
      int? first;
      int? last;
      for (var i = 0; i < _words.length; i++) {
        if (_words[i].end <= at || _words[i].start >= end) continue;
        first ??= i;
        last = i;
      }
      if (first != null && last != null) _ranges[slot] = (first, last);
    }
  }

  @override
  void dispose() {
    for (final r in _recognizers) {
      r.dispose();
    }
    super.dispose();
  }

  /// The words of a slot as they stand in the message, without the full
  /// stop or comma that ends them.
  String? _pick(String slot) {
    final range = _ranges[slot];
    if (range == null) return null;
    final text = _body.substring(_words[range.$1].start, _words[range.$2].end);
    final cleaned = text.replaceAll(RegExp(r'[.,;:]+$'), '');
    return cleaned.isEmpty ? null : cleaned;
  }

  String? _slotOfWord(int index) {
    for (final e in _ranges.entries) {
      if (index >= e.value.$1 && index <= e.value.$2) return e.key;
    }
    return null;
  }

  String? _nextEmptySlot() {
    for (final slot in _slotOrder) {
      if (!_ranges.containsKey(slot) && !_skipped.contains(slot)) return slot;
    }
    return null;
  }

  void _tapWord(int index) {
    final cleaned = _body
        .substring(_words[index].start, _words[index].end)
        .replaceAll(RegExp(r'[.,;:]+$'), '');
    if (cleaned.isEmpty) return;

    // A word that is already part of a pick takes that pick away.
    final owner = _slotOfWord(index);
    if (owner != null) {
      setState(() => _ranges.remove(owner));
      return;
    }

    // A name can be more than one word: the word next to it joins it.
    final party = _ranges['party'];
    if (party != null && (index == party.$2 + 1 || index == party.$1 - 1)) {
      setState(() {
        _ranges['party'] = index < party.$1 ? (index, party.$2) : (party.$1, index);
      });
      return;
    }

    final next = _nextEmptySlot();
    if (next == null) return;
    setState(() {
      _ranges[next] = (index, index);
      _skipped.remove(next);
    });
  }

  void _toggleSkip(String slot) {
    setState(() {
      if (_skipped.contains(slot)) {
        _skipped.remove(slot);
      } else {
        _ranges.remove(slot);
        _skipped.add(slot);
      }
    });
  }

  Map<String, String> _pickedMap() => {
        for (final slot in _slotOrder)
          if (_pick(slot) != null) slot: _pick(slot)!,
      };

  TemplateLayout? _layout() {
    final picked = _pickedMap();
    if (!picked.containsKey('amount')) return null;
    return TemplateLayout(
      country: widget.store.primaryPack.id,
      sender: widget.sender,
      template: TemplateReader.buildTemplate(message: _body, picks: picked),
      kind: _kind,
      direction: _direction,
      origin: 'taught',
      state: 'proving',
      agreed: 0,
      safeCopy: TemplateReader.buildSafeCopy(
        message: _body,
        party: picked['party'],
      ),
    );
  }

  /// The other messages from this sender that wait in Review and that the
  /// layout, as picked so far, would read.
  int _countEarlier(TemplateLayout? layout) {
    final given = widget.matchingEarlierCount;
    if (given != null) return given;
    if (layout == null) return 0;
    var count = 0;
    for (final m in widget.store.reviewMessages) {
      if (m.sender.trim().toLowerCase() != widget.sender.trim().toLowerCase()) {
        continue;
      }
      if (m.body.trim() == _body.trim()) continue;
      final reading = TemplateReader.match(
        layout: layout,
        sender: m.sender,
        body: m.body,
        currency: widget.store.primaryPack.currency,
        receivedAtMs: m.receivedAt,
      );
      if (reading != null) count++;
    }
    return count;
  }

  Future<void> _save() async {
    final layout = _layout();
    if (layout == null || _saving) return;
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    await widget.store.saveTaughtLayout(layout);
    await widget.onSaved?.call(layout);
    if (mounted) navigator.maybePop(layout);
  }

  TextSpan _messageSpans(LedgerPalette p, AppStrings s) {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (var i = 0; i < _words.length; i++) {
      final w = _words[i];
      if (w.start > cursor) {
        spans.add(TextSpan(text: _body.substring(cursor, w.start)));
      }
      final slot = _slotOfWord(i);
      final picked = slot != null;
      final word = _body.substring(w.start, w.end);
      final recognizer = TapGestureRecognizer()..onTap = () => _tapWord(i);
      _recognizers.add(recognizer);
      spans.add(TextSpan(
        text: word,
        // Each part is its own button for a screen reader, and a picked
        // one says what it is: "amount, 1,500.00".
        semanticsLabel:
            picked ? '${s.t(_slotKeys[slot]!).toLowerCase()}, $word' : null,
        style: picked
            ? LedgerTokens.messageHighlight(p.ink)
            : LedgerTokens.body(p.ink2),
        recognizer: recognizer,
      ));
      cursor = w.end;
    }
    if (cursor < _body.length) {
      spans.add(TextSpan(text: _body.substring(cursor)));
    }
    return TextSpan(style: LedgerTokens.body(p.ink2), children: spans);
  }

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = widget.store.strings;
    final bn = s.isBangla;
    final layout = _layout();
    final hasAmount = layout != null;
    final earlier = _countEarlier(layout);
    final at = widget.messageTime;
    final timeText = at == null
        ? ''
        : '${LedgerFormat.dayDate(at, bangla: bn)}, '
            '${LedgerFormat.time12h(at, bangla: bn)}';

    final saveLabel = earlier > 0
        ? s.format('teach_save_more', {'count': s.number(earlier)})
        : s.t('save');

    return Scaffold(
      appBar: LedgerCloseBar(
        title: s.t('teach_title'),
        closeLabel: s.t('close'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          LedgerTokens.sidePadding,
          LedgerTokens.space8,
          LedgerTokens.sidePadding,
          LedgerTokens.space20,
        ),
        children: [
          Text(s.t('teach_heading'), style: LedgerTokens.title(p.ink)),
          const SizedBox(height: LedgerTokens.space8),
          Text(
            s.format('teach_body', {'sender': widget.sender}),
            style: LedgerTokens.small(p.ink2),
          ),
          const SizedBox(height: LedgerTokens.space16),
          // The message. Every word in it can be tapped.
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.surface,
              border: Border.all(color: p.line),
              borderRadius: BorderRadius.circular(LedgerTokens.radiusPanel),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 2,
                    children: [
                      Text(widget.sender, style: LedgerTokens.smallStrong(p.ink)),
                      if (timeText.isNotEmpty)
                        Text(timeText, style: LedgerTokens.label(p.ink3)),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text.rich(_messageSpans(p, s)),
              ],
            ),
          ),
          const SizedBox(height: LedgerTokens.space12),
          // One row for each part.
          Container(
            padding:
                const EdgeInsets.symmetric(horizontal: LedgerTokens.space16),
            decoration: BoxDecoration(
              color: p.surface,
              border: Border.all(color: p.line),
              borderRadius: BorderRadius.circular(LedgerTokens.radiusPanel),
            ),
            child: Column(
              children: [
                for (final slot in _slotOrder)
                  InkWell(
                    onTap: () => _toggleSkip(slot),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 48),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        border: slot == _slotOrder.last
                            ? null
                            : Border(bottom: BorderSide(color: p.line)),
                      ),
                      child: Row(
                        children: [
                          Text(
                            s.t(_slotKeys[slot]!),
                            style: LedgerTokens.body(p.ink2),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              _pick(slot) ??
                                  (_skipped.contains(slot)
                                      ? s.t('teach_not_in_msg')
                                      : s.t('teach_tap_hint')),
                              textAlign: TextAlign.right,
                              style: _pick(slot) != null
                                  ? LedgerTokens.strong(p.ink)
                                  : LedgerTokens.body(p.ink3),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: LedgerTokens.space12),
          Text(s.t('this_money'), style: LedgerTokens.label(p.ink3)),
          ChipGroup(
            children: [
              LedgerChip(
                label: s.t('went_out'),
                selected: _kind == 'spend',
                onTap: () => setState(() {
                  _kind = 'spend';
                  _direction = 'out';
                }),
              ),
              LedgerChip(
                label: s.t('came_in'),
                selected: _kind == 'income',
                onTap: () => setState(() {
                  _kind = 'income';
                  _direction = 'in';
                }),
              ),
              LedgerChip(
                label: s.t('kind_move'),
                selected: _kind == 'move',
                onTap: () => setState(() {
                  _kind = 'move';
                  _direction = 'out';
                }),
              ),
            ],
          ),
          if (earlier > 0) ...[
            const SizedBox(height: LedgerTokens.space4),
            Text(
              s.format(earlier == 1 ? 'teach_more_one' : 'teach_more_many', {
                'count': s.number(earlier),
                'sender': widget.sender,
              }),
              style: LedgerTokens.small(p.ink2),
            ),
          ],
        ],
      ),
      bottomNavigationBar: BottomActions(
        quietLabel: s.t('not_now'),
        onQuiet: () => Navigator.of(context).maybePop(),
        primaryLabel: saveLabel,
        onPrimary: hasAmount && !_saving ? _save : null,
      ),
    );
  }
}
