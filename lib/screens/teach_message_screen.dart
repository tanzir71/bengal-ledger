import 'package:flutter/material.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../parsing/template_reader.dart';
import '../widgets/parts.dart';

/// Screen 25: Teach this message — tap parts of an unrecognized message to pick
/// Amount, Balance after, Who or where, Charge, Reference, choose kind, and save
/// as a proving template layout.
class TeachMessageScreen extends StatefulWidget {
  final LedgerStore store;
  final String sender;
  final String messageBody;
  final int matchingEarlierCount;
  final Map<String, String> initialPicks;
  final Future<void> Function(TemplateLayout layout)? onSaved;

  const TeachMessageScreen({
    super.key,
    required this.store,
    required this.sender,
    required this.messageBody,
    this.matchingEarlierCount = 0,
    this.initialPicks = const {},
    this.onSaved,
  });

  @override
  State<TeachMessageScreen> createState() => _TeachMessageScreenState();
}

class _TeachMessageScreenState extends State<TeachMessageScreen> {
  static const _slotOrder = [
    'amount',
    'balance',
    'party',
    'charge',
    'reference',
  ];

  late final Map<String, String?> _picks;
  final Set<String> _skipped = {};
  String _kind = 'spend'; // spend | income | move
  String _direction = 'out'; // out | in

  @override
  void initState() {
    super.initState();
    _picks = {
      for (final slot in _slotOrder) slot: widget.initialPicks[slot],
    };
  }

  String? _nextEmptySlot() {
    for (final slot in _slotOrder) {
      if (_picks[slot] == null && !_skipped.contains(slot)) {
        return slot;
      }
    }
    return null;
  }

  void _tapToken(String token) {
    final cleaned = token.replaceAll(RegExp(r'[.,]+$'), '');
    if (cleaned.isEmpty) return;

    // If token is already assigned to a slot, clear that slot
    for (final slot in _slotOrder) {
      if (_picks[slot] == cleaned) {
        setState(() => _picks[slot] = null);
        return;
      }
    }

    final next = _nextEmptySlot();
    if (next == null) return;
    setState(() {
      _picks[next] = cleaned;
      _skipped.remove(next);
    });
  }

  void _toggleSkip(String slot) {
    setState(() {
      if (_skipped.contains(slot)) {
        _skipped.remove(slot);
      } else {
        _picks[slot] = null;
        _skipped.add(slot);
      }
    });
  }

  Future<void> _save() async {
    final pickedMap = <String, String>{
      for (final e in _picks.entries)
        if (e.value != null && e.value!.isNotEmpty) e.key: e.value!,
    };
    if (!pickedMap.containsKey('amount')) return;

    final template = TemplateReader.buildTemplate(
      message: widget.messageBody,
      picks: pickedMap,
    );
    final safeCopy = TemplateReader.buildSafeCopy(
      message: widget.messageBody,
      party: pickedMap['party'],
    );

    final layout = TemplateLayout(
      country: widget.store.primaryPack.id,
      sender: widget.sender,
      template: template,
      kind: _kind,
      direction: _direction,
      origin: 'taught',
      state: 'proving',
      agreed: 0,
      safeCopy: safeCopy,
    );

    await widget.store.saveTaughtLayout(layout);
    await widget.onSaved?.call(layout);
    if (mounted) {
      Navigator.of(context).maybePop(layout);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = widget.store.strings;
    final tokens = widget.messageBody
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    final pickedValues = _picks.values.whereType<String>().toSet();
    final hasAmount = (_picks['amount'] ?? '').isNotEmpty;

    const slotLabels = {
      'amount': 'Amount',
      'balance': 'Balance after',
      'party': 'Who or where',
      'charge': 'Charge',
      'reference': 'Reference',
    };

    final saveLabel = widget.matchingEarlierCount > 0
        ? 'Save and read ${widget.matchingEarlierCount} more'
        : s.t('save');

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Close',
          icon: Icon(Icons.close, color: p.ink),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(s.t('teach_title'), style: LedgerTokens.title(p.ink)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          LedgerTokens.space20,
          LedgerTokens.space8,
          LedgerTokens.space20,
          LedgerTokens.space28,
        ),
        children: [
          Text(s.t('teach_heading'), style: LedgerTokens.title(p.ink)),
          const SizedBox(height: LedgerTokens.space8),
          Text(
            'The app will then read every message from ${widget.sender} that is written this way.',
            style: LedgerTokens.body(p.ink2),
          ),
          const SizedBox(height: LedgerTokens.space16),
          // Interactive message panel with tappable parts
          Container(
            padding: const EdgeInsets.all(LedgerTokens.space16),
            decoration: BoxDecoration(
              color: p.surface,
              border: Border.all(color: p.lineStrong),
              borderRadius: BorderRadius.circular(LedgerTokens.radiusPanel),
            ),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final tok in tokens) ...[
                  Builder(builder: (context) {
                    final clean = tok.replaceAll(RegExp(r'[.,]+$'), '');
                    final isPicked = pickedValues.any((v) => v.contains(clean) && clean.isNotEmpty);
                    String? assignedSlot;
                    for (final e in _picks.entries) {
                      if (e.value != null && e.value!.contains(clean) && clean.isNotEmpty) {
                        assignedSlot = e.key;
                        break;
                      }
                    }
                    return Semantics(
                      button: true,
                      label: assignedSlot != null
                          ? '$assignedSlot, $clean'
                          : 'message part, $clean',
                      child: InkWell(
                        onTap: () => _tapToken(tok),
                        borderRadius: BorderRadius.circular(4),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: isPicked ? p.sunken : Colors.transparent,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            tok,
                            style: isPicked
                                ? LedgerTokens.messageHighlight(p.ink)
                                : LedgerTokens.body(p.ink2),
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ],
            ),
          ),
          const SizedBox(height: LedgerTokens.space16),
          // Five slot rows
          Container(
            padding: const EdgeInsets.symmetric(horizontal: LedgerTokens.space16),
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
                          Expanded(
                            child: Text(
                              slotLabels[slot]!,
                              style: LedgerTokens.body(p.ink),
                            ),
                          ),
                          Text(
                            _picks[slot] != null
                                ? _picks[slot]!
                                : _skipped.contains(slot)
                                    ? s.t('teach_not_in_msg')
                                    : s.t('teach_tap_hint'),
                            style: _picks[slot] != null
                                ? LedgerTokens.strong(p.ink)
                                : LedgerTokens.small(p.ink3),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: LedgerTokens.space16),
          Text('This money', style: LedgerTokens.label(p.ink3)),
          const SizedBox(height: LedgerTokens.space8),
          Wrap(
            spacing: 8,
            children: [
              LedgerChip(
                label: 'Went out',
                selected: _kind == 'spend',
                onTap: () => setState(() {
                  _kind = 'spend';
                  _direction = 'out';
                }),
              ),
              LedgerChip(
                label: 'Came in',
                selected: _kind == 'income',
                onTap: () => setState(() {
                  _kind = 'income';
                  _direction = 'in';
                }),
              ),
              LedgerChip(
                label: 'Moved',
                selected: _kind == 'move',
                onTap: () => setState(() {
                  _kind = 'move';
                  _direction = 'out';
                }),
              ),
            ],
          ),
          if (widget.matchingEarlierCount > 0) ...[
            const SizedBox(height: LedgerTokens.space16),
            Text(
              '${widget.matchingEarlierCount} more messages from ${widget.sender} are written this way. They are counted only if their balances follow one another.',
              style: LedgerTokens.small(p.ink2),
            ),
          ],
          const SizedBox(height: LedgerTokens.space20),
          Row(
            children: [
              Expanded(
                child: LedgerButton(
                  label: s.t('not_now'),
                  kind: LedgerButtonKind.quiet,
                  expand: true,
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: LedgerButton(
                  label: saveLabel,
                  expand: true,
                  onPressed: hasAmount ? _save : null,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
