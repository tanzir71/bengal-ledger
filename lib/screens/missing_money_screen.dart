import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../data/models.dart';
import '../ledger/balance_check.dart';
import '../widgets/parts.dart';
import 'add_entry_screen.dart';

/// Screen 09: Missing money (the 5-line sum + 4 ways to answer).
class MissingMoneyScreen extends StatefulWidget {
  final LedgerStore store;
  final ComputedCheck check;

  const MissingMoneyScreen({
    super.key,
    required this.store,
    required this.check,
  });

  @override
  State<MissingMoneyScreen> createState() => _MissingMoneyScreenState();
}

class _MissingMoneyScreenState extends State<MissingMoneyScreen> {
  Future<void> _openPasteDialog(Account acc) async {
    final ctrl = TextEditingController();
    final s = widget.store.strings;
    final pasted = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('paste_message')),
        content: TextField(
          controller: ctrl,
          maxLines: 5,
          decoration: InputDecoration(hintText: s.t('paste_message')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('cancel'))),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: Text(s.t('save')),
          ),
        ],
      ),
    );
    if (pasted != null && pasted.trim().isNotEmpty) {
      final ok = await widget.store.ingestPastedMessage(
        body: pasted,
        accountHint: acc,
        occurredAtMs: widget.check.midAtMs,
      );
      if (ok && mounted) {
        Navigator.of(context).maybePop(true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final store = widget.store;
    final s = store.strings;
    final pack = store.primaryPack;
    final bn = s.isBangla;
    final hidden = store.hideAmounts;
    final c = widget.check;

    final acc = store.accounts.firstWhere((a) => a.id == c.accountId);
    final isOutflow = c.gapMinor > 0;
    final absGap = c.gapMinor.abs();
    final gapStr = LedgerFormat.money(absGap, pack: pack, banglaDigits: bn, hidden: hidden);
    final title = s.format(
      isOutflow ? 'missing_title_out' : 'missing_title_in',
      {'amount': gapStr, 'account': acc.name},
    );

    final fromDt = DateTime.fromMillisecondsSinceEpoch(c.fromAtMs);
    final toDt = DateTime.fromMillisecondsSinceEpoch(c.toAtMs);

    return Scaffold(
      appBar: AppBar(title: Text(acc.name)),
      body: ListView(
        padding: const EdgeInsets.all(LedgerTokens.sidePadding),
        children: [
          Text(title, style: LedgerTokens.title(p.ink)),
          const SizedBox(height: LedgerTokens.space16),

          // The sum in 5 lines inside a panel
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.surface,
              border: Border.all(color: p.line),
              borderRadius: BorderRadius.circular(LedgerTokens.radiusPanel),
            ),
            child: Column(
              children: [
                _sumLine(
                  p,
                  '${acc.name}, ${LedgerFormat.shortDate(fromDt, bangla: bn)}',
                  LedgerFormat.money(c.previousBalanceMinor, pack: pack, banglaDigits: bn, hidden: hidden),
                  p.ink,
                ),
                _sumLine(
                  p,
                  'Entries in between',
                  LedgerFormat.money(c.entriesDeltaMinor, pack: pack, signed: true, plusForPositive: true, banglaDigits: bn, hidden: hidden),
                  p.ink2,
                ),
                _sumLine(
                  p,
                  'Should be',
                  LedgerFormat.money(c.expectedMinor, pack: pack, banglaDigits: bn, hidden: hidden),
                  p.ink,
                ),
                _sumLine(
                  p,
                  '${acc.name} says, ${LedgerFormat.shortDate(toDt, bangla: bn)}',
                  LedgerFormat.money(c.statedMinor, pack: pack, banglaDigits: bn, hidden: hidden),
                  p.ink,
                ),
                const Divider(),
                _sumLine(
                  p,
                  s.t('not_explained'),
                  LedgerFormat.money(-c.gapMinor, pack: pack, signed: true, plusForPositive: true, banglaDigits: bn, hidden: hidden),
                  p.alert,
                  strong: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: LedgerTokens.space20),

          // 4 ways to answer
          LedgerButton(
            label: isOutflow ? s.t('answer_spent_it') : s.t('answer_someone_sent'),
            onPressed: () async {
              final res = await Navigator.of(context).push<bool>(
                MaterialPageRoute(
                  builder: (_) => AddEntryScreen(
                    store: store,
                    initialKind: isOutflow ? 'spend' : 'income',
                    initialAmountMinor: absGap,
                    initialDate: DateTime.fromMillisecondsSinceEpoch(c.midAtMs),
                    initialAccountId: acc.id,
                  ),
                ),
              );
              if (res == true && context.mounted) {
                Navigator.of(context).maybePop(true);
              }
            },
            expand: true,
          ),
          const SizedBox(height: LedgerTokens.space8),
          LedgerButton(
            label: s.t('answer_moved_it'),
            kind: LedgerButtonKind.quiet,
            onPressed: () async {
              final res = await Navigator.of(context).push<bool>(
                MaterialPageRoute(
                  builder: (_) => AddEntryScreen(
                    store: store,
                    initialKind: 'move',
                    initialAmountMinor: absGap,
                    initialDate: DateTime.fromMillisecondsSinceEpoch(c.midAtMs),
                    initialAccountId: acc.id,
                  ),
                ),
              );
              if (res == true && context.mounted) {
                Navigator.of(context).maybePop(true);
              }
            },
            expand: true,
          ),
          const SizedBox(height: LedgerTokens.space8),
          LedgerButton(
            label: s.t('answer_have_message'),
            kind: LedgerButtonKind.quiet,
            onPressed: () => _openPasteDialog(acc),
            expand: true,
          ),
          const SizedBox(height: LedgerTokens.space8),
          LedgerButton(
            label: s.t('answer_leave_unexplained'),
            kind: LedgerButtonKind.plain,
            onPressed: () async {
              await store.leaveGapUnexplained(c);
              if (context.mounted) Navigator.of(context).maybePop(true);
            },
            expand: true,
          ),
        ],
      ),
    );
  }

  Widget _sumLine(
    LedgerPalette p,
    String label,
    String value,
    Color valColor, {
    bool strong = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: strong ? LedgerTokens.strong(valColor) : LedgerTokens.body(p.ink2),
            ),
          ),
          Text(
            value,
            style: strong ? LedgerTokens.strong(valColor) : LedgerTokens.strong(valColor),
          ),
        ],
      ),
    );
  }
}
