import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../data/models.dart';
import '../ledger/balance_check.dart';
import '../widgets/parts.dart';
import 'add_entry_screen.dart';

/// What an entry is called in the table of checks on 08 and in the sum on
/// 09, seen from [accountId]: "Chaldal", "Cashback", "From DBBL".
String checkEntryName(LedgerStore store, LedgerEntry e, int accountId) {
  final s = store.strings;
  Account? account(int? id) {
    if (id == null) return null;
    for (final a in store.accounts) {
      if (a.id == id) return a;
    }
    return null;
  }

  if (e.kind == EntryKind.move || e.kind == EntryKind.saving) {
    final from = account(e.accountId);
    final to = account(e.toAccountId);
    if (to != null && from != null) {
      return e.toAccountId == accountId
          ? s.format('check_from_account', {
              'account': store.accountLabel(from),
            })
          : s.format('check_to_account', {'account': store.accountLabel(to)});
    }
  }
  final category = s.category(e.category);
  if (e.kind == EntryKind.refund && category.isNotEmpty) return category;
  final party = store.partyLabel(e.party);
  if (party.isNotEmpty) return party;
  if (category.isNotEmpty) return category;
  return s.t('kind_${e.kind}');
}

/// The entry a message told of, on [accountId]. Null for a message that only
/// prints a balance.
LedgerEntry? checkMessageEntry(LedgerStore store, int messageId, int accountId) {
  final ids = store.entryIdsByMessage[messageId];
  if (ids == null || ids.isEmpty) return null;
  LedgerEntry? found;
  for (final e in store.entries) {
    if (!ids.contains(e.id)) continue;
    if (e.accountId == accountId || e.toAccountId == accountId) return e;
    found ??= e;
  }
  return found;
}

/// The name of the row of a message in the table of checks.
String checkMessageName(LedgerStore store, int messageId, int accountId) {
  final e = checkMessageEntry(store, messageId, accountId);
  return e == null
      ? store.strings.t('check_balance_message')
      : checkEntryName(store, e, accountId);
}

/// Screen 09: Missing money. The sum in five lines, then four ways to
/// answer. When money arrived instead of left, the words say so.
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
  bool _busy = false;

  /// "I have the message": the pasted text goes through the reader, with
  /// this account and the middle of the gap to place it by.
  Future<void> _openPaste(Account acc) async {
    final s = widget.store.strings;
    final p = LedgerPalette.of(context);
    String typed = '';
    final pasted = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: p.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(LedgerTokens.radiusSheet),
        ),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          left: LedgerTokens.sidePadding,
          right: LedgerTokens.sidePadding,
          top: LedgerTokens.space20,
          bottom: MediaQuery.of(ctx).viewInsets.bottom + LedgerTokens.space12,
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(s.t('paste_message'), style: LedgerTokens.title(p.ink)),
              const SizedBox(height: LedgerTokens.space12),
              TextField(
                autofocus: true,
                minLines: 4,
                maxLines: 8,
                style: LedgerTokens.body(p.ink),
                decoration: InputDecoration(hintText: s.t('paste_hint')),
                onChanged: (v) => typed = v,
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
                      label: s.t('paste_read'),
                      expand: true,
                      onPressed: () => Navigator.pop(ctx, typed),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (pasted == null || pasted.trim().isEmpty) return;
    final ok = await widget.store.ingestPastedMessage(
      body: pasted,
      accountHint: acc,
      occurredAtMs: widget.check.midAtMs,
    );
    if (ok && mounted) Navigator.of(context).maybePop(true);
  }

  Future<void> _openAdd(Account acc, String kind) async {
    final c = widget.check;
    final res = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => AddEntryScreen(
          store: widget.store,
          initialKind: kind,
          initialAmountMinor: c.gapMinor.abs(),
          initialDate: DateTime.fromMillisecondsSinceEpoch(c.midAtMs),
          initialAccountId: acc.id,
        ),
      ),
    );
    if (res == true && mounted) Navigator.of(context).maybePop(true);
  }

  Future<void> _leave() async {
    if (_busy) return;
    setState(() => _busy = true);
    final navigator = Navigator.of(context);
    await widget.store.leaveGapUnexplained(widget.check);
    if (mounted) setState(() => _busy = false);
    navigator.maybePop(true);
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

    final acc = store.accounts.cast<Account?>().firstWhere(
          (a) => a?.id == c.accountId,
          orElse: () => null,
        );
    if (acc == null) {
      return Scaffold(
        appBar: LedgerCloseBar(title: '', closeLabel: s.t('close')),
        body: Padding(
          padding: const EdgeInsets.all(LedgerTokens.sidePadding),
          child: Text(s.t('account_gone'), style: LedgerTokens.body(p.ink2)),
        ),
      );
    }
    final name = store.accountLabel(acc);

    String money(int minor, {bool change = false}) => LedgerFormat.money(
          minor,
          pack: pack,
          signed: change,
          plusForPositive: change,
          banglaDigits: bn,
          hidden: hidden,
        );
    String day(int ms) => LedgerFormat.shortDate(
          DateTime.fromMillisecondsSinceEpoch(ms),
          bangla: bn,
        );

    final left = c.gapMinor > 0;
    final gap = money(c.gapMinor.abs());
    final title = s.format(
      left ? 'missing_title_out' : 'missing_title_in',
      {'amount': gap, 'account': name},
    );

    // The entries the sum counted between the two balances: the one the
    // later message told of, and any written by hand in between.
    final fromIds = store.entryIdsByMessage[c.fromMessageId] ?? const <int>{};
    final toIds = store.entryIdsByMessage[c.toMessageId] ?? const <int>{};
    final printed = <int>{
      for (final m in store.messages)
        if (m.accountId == acc.id && m.statedBalanceMinor != null)
          ...?store.entryIdsByMessage[m.id],
    };
    final between = [
      for (final e in store.entries)
        if ((e.accountId == acc.id || e.toAccountId == acc.id) &&
            !fromIds.contains(e.id) &&
            (toIds.contains(e.id) ||
                (e.occurredAt > c.fromAtMs &&
                    e.occurredAt <= c.toAtMs &&
                    !printed.contains(e.id))))
          e,
    ];
    final String betweenLabel;
    if (between.length == 1) {
      final e = between.single;
      betweenLabel = s.format('sum_entry_line', {
            'name': checkEntryName(store, e, acc.id!),
            'date': day(e.occurredAt),
          }) +
          (e.feeMinor > 0 ? s.t('sum_with_charge') : '');
    } else if (between.isEmpty) {
      betweenLabel = s.t('sum_no_entries');
    } else {
      betweenLabel = s.format('sum_entries_between', {
        'count': LedgerFormat.digits('${between.length}', bangla: bn),
      });
    }

    final lines = <(String, String, bool)>[
      (
        s.format('sum_after', {
          'name': checkMessageName(store, c.fromMessageId, acc.id!),
          'date': day(c.fromAtMs),
        }),
        money(c.previousBalanceMinor),
        false,
      ),
      (betweenLabel, money(c.entriesDeltaMinor, change: true), false),
      (s.t('checks_should_be'), money(c.expectedMinor), false),
      (s.format('account_says', {'account': name}), money(c.statedMinor), false),
      (s.t(left ? 'sum_missing' : 'sum_arrived'), gap, true),
    ];

    return Scaffold(
      appBar: LedgerCloseBar(title: name, closeLabel: s.t('close')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          LedgerTokens.sidePadding,
          LedgerTokens.space12,
          LedgerTokens.sidePadding,
          LedgerTokens.space28,
        ),
        children: [
          Text(title, style: LedgerTokens.title(p.ink)),
          const SizedBox(height: 18),

          // The sum, in five lines.
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            decoration: BoxDecoration(
              color: p.surface,
              border: Border.all(color: p.line),
              borderRadius: BorderRadius.circular(LedgerTokens.radiusPanel),
            ),
            child: Column(
              children: [
                for (int i = 0; i < lines.length; i++)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      border: i == lines.length - 1
                          ? null
                          : Border(bottom: BorderSide(color: p.line)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            lines[i].$1,
                            style: lines[i].$3
                                ? LedgerTokens.strong(p.alert)
                                : LedgerTokens.body(p.ink2),
                          ),
                        ),
                        const SizedBox(width: LedgerTokens.space12),
                        Text(
                          lines[i].$2,
                          style: LedgerTokens.strong(
                            lines[i].$3 ? p.alert : p.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: LedgerTokens.space28),
          Text(s.t('what_happened'), style: LedgerTokens.strong(p.ink)),
          const SizedBox(height: LedgerTokens.space4),

          // Four ways to answer.
          _answer(
            p,
            icon: Icons.edit_outlined,
            title: s.t(left ? 'answer_spent_it' : 'answer_someone_sent'),
            subtitle: s.t(left ? 'answer_spent_sub' : 'answer_sent_sub'),
            onTap: () => _openAdd(acc, left ? 'spend' : 'income'),
          ),
          _answer(
            p,
            icon: Icons.swap_horiz,
            title: s.t('answer_moved_it'),
            subtitle: s.t(left ? 'answer_moved_sub' : 'answer_moved_in_sub'),
            onTap: () => _openAdd(acc, 'move'),
          ),
          _answer(
            p,
            icon: Icons.chat_outlined,
            title: s.t('answer_have_message'),
            subtitle: s.t('answer_message_sub'),
            onTap: () => _openPaste(acc),
          ),
          _answer(
            p,
            icon: Icons.check,
            title: s.t('answer_leave_it'),
            subtitle: s.t('answer_leave_sub'),
            onTap: _leave,
          ),
        ],
      ),
    );
  }

  Widget _answer(
    LedgerPalette p, {
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 64),
        padding: const EdgeInsets.only(top: 12, bottom: 12),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p.line)),
        ),
        child: Row(
          children: [
            Icon(icon, size: 22, color: p.ink2),
            const SizedBox(width: LedgerTokens.space12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: LedgerTokens.strong(p.ink)),
                  Text(subtitle, style: LedgerTokens.small(p.ink3)),
                ],
              ),
            ),
            const SizedBox(width: LedgerTokens.space8),
            Icon(Icons.chevron_right, size: 22, color: p.ink3),
          ],
        ),
      ),
    );
  }
}
