import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../data/models.dart';
import '../ledger/balance_history.dart';
import '../ledger/pairing.dart';
import '../ledger/totals.dart';
import '../widgets/parts.dart';

/// Screen 07: Entry detail with "What it changed", original message panel(s),
/// and safe editing that never erases the linked message (fixes Fault 1 in UI).
class EntryDetailScreen extends StatefulWidget {
  final LedgerStore store;
  final int entryId;

  const EntryDetailScreen({
    super.key,
    required this.store,
    required this.entryId,
  });

  @override
  State<EntryDetailScreen> createState() => _EntryDetailScreenState();
}

class _EntryDetailScreenState extends State<EntryDetailScreen> {
  Future<void> _editEntry(LedgerEntry entry) async {
    final partyCtrl = TextEditingController(text: entry.party ?? '');
    final noteCtrl = TextEditingController(text: entry.note ?? '');
    String selectedCat = entry.category ?? 'Other';
    String selectedPurse = entry.purse;
    final s = widget.store.strings;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                LedgerTokens.sidePadding,
                16,
                LedgerTokens.sidePadding,
                MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(s.t('edit'), style: LedgerTokens.title(LedgerPalette.of(ctx).ink)),
                    const SizedBox(height: 12),
                    TextField(
                      controller: partyCtrl,
                      decoration: InputDecoration(labelText: s.t('party_label')),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: noteCtrl,
                      decoration: InputDecoration(labelText: s.t('note_label')),
                    ),
                    if (entry.kind == EntryKind.spend) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final cat in kStartingCategories)
                            LedgerChip(
                              label: cat,
                              selected: selectedCat == cat,
                              onTap: () => setModalState(() => selectedCat = cat),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      children: [
                        LedgerChip(
                          label: s.t('purse_personal'),
                          selected: selectedPurse == Purse.personal,
                          onTap: () => setModalState(() => selectedPurse = Purse.personal),
                        ),
                        LedgerChip(
                          label: s.t('purse_work'),
                          selected: selectedPurse == Purse.work,
                          onTap: () => setModalState(() => selectedPurse = Purse.work),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    LedgerButton(
                      label: s.t('save'),
                      onPressed: () => Navigator.pop(ctx, true),
                      expand: true,
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (saved == true) {
      await widget.store.repos?.entries.updateFields(
        entry.id!,
        party: partyCtrl.text.trim(),
        note: noteCtrl.text.trim().isEmpty ? null : noteCtrl.text.trim(),
        category: entry.kind == EntryKind.spend ? selectedCat : entry.category,
        purse: selectedPurse,
        updatedAt: widget.store.now.millisecondsSinceEpoch,
      );
      await widget.store.reload();
      if (mounted) setState(() {});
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

    final entry = store.entries.cast<LedgerEntry?>().firstWhere(
          (e) => e?.id == widget.entryId,
          orElse: () => null,
        );
    if (entry == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: Text(s.t('entry_deleted'))),
      );
    }

    final messages = store.messagesForEntry(entry.id!);
    final accById = {for (final a in store.accounts) a.id!: a};
    final fromAcc = entry.accountId != null ? accById[entry.accountId!] : null;
    final toAcc = entry.toAccountId != null ? accById[entry.toAccountId!] : null;
    final dt = DateTime.fromMillisecondsSinceEpoch(entry.occurredAt);

    final balAfterMap = BalanceHistoryEngine.balanceAfterEachEntry(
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
                party: e.party,
                category: e.category,
                occurredAtMs: e.occurredAt,
                source: e.source,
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

    final splitAmt = LedgerFormat.splitMoney(
      entry.amountMinor,
      pack: pack,
      showSign: true,
      banglaDigits: bn,
      hidden: hidden,
    );

    final feeSharePct = (entry.feeMinor > 0 && entry.amountMinor > 0)
        ? ((entry.feeMinor * 1000) ~/ entry.amountMinor) / 10.0
        : null;

    return Scaffold(
      appBar: AppBar(
        title: Text(_kindLabel(entry.kind, s)),
        actions: [
          TextButton(
            onPressed: () => _editEntry(entry),
            child: Text(s.t('edit'), style: LedgerTokens.strong(p.ink)),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(LedgerTokens.sidePadding),
        children: [
          SplitMoneyText(
            prefix: splitAmt.prefix,
            whole: splitAmt.whole,
            decimal: splitAmt.decimal,
            style: LedgerTokens.total(p.ink),
          ),
          if (entry.feeMinor > 0) ...[
            const SizedBox(height: 4),
            Text(
              '${s.t('charges_label')}: ${LedgerFormat.money(entry.feeMinor, pack: pack, banglaDigits: bn, hidden: hidden)}'
              '${feeSharePct != null ? ' (${feeSharePct.toStringAsFixed(1)}%)' : ''}',
              style: LedgerTokens.small(p.ink2),
            ),
          ],

          // What it changed
          const SizedBox(height: LedgerTokens.space20),
          SectionHead(title: s.t('what_it_changed')),
          if (fromAcc != null)
            _changedRow(
              p: p,
              account: fromAcc,
              deltaMinor: entryDeltaForAccount(
                EntryRecord(
                  id: entry.id!,
                  kind: entry.kind,
                  amountMinor: entry.amountMinor,
                  feeMinor: entry.feeMinor,
                  currency: entry.currency,
                  accountId: entry.accountId,
                  toAccountId: entry.toAccountId,
                  occurredAtMs: entry.occurredAt,
                  source: entry.source,
                ),
                fromAcc.id!,
                accountType: fromAcc.type,
              ),
              afterMinor: balAfterMap[entry.id!],
              matchesSms: messages.any((m) =>
                  m.accountId == fromAcc.id && m.statedBalanceMinor != null),
              pack: pack,
              bn: bn,
              hidden: hidden,
              cashName: s.t('cash_name'),
            ),
          if (toAcc != null && toAcc.id != fromAcc?.id)
            _changedRow(
              p: p,
              account: toAcc,
              deltaMinor: entry.amountMinor,
              afterMinor: null,
              matchesSms: messages.any((m) =>
                  m.accountId == toAcc.id && m.statedBalanceMinor != null),
              pack: pack,
              bn: bn,
              hidden: hidden,
              cashName: s.t('cash_name'),
            ),

          // Facts
          const SizedBox(height: LedgerTokens.space16),
          _fact(p, s.t('date_label'),
              '${LedgerFormat.dayDate(dt, bangla: bn)}, ${LedgerFormat.time12h(dt, bangla: bn)}'),
          if (entry.party != null && entry.party!.isNotEmpty)
            _fact(p, s.t('party_label'), entry.party!),
          if (entry.category != null && entry.category!.isNotEmpty)
            _fact(p, s.t('category_label'), entry.category!),
          if (entry.reference != null && entry.reference!.isNotEmpty)
            _fact(p, 'Reference', entry.reference!),
          if (entry.note != null && entry.note!.isNotEmpty)
            _fact(p, s.t('note_label'), entry.note!),

          // Original message(s) — always preserved!
          if (messages.isNotEmpty) ...[
            const SizedBox(height: LedgerTokens.space20),
            SectionHead(title: s.t('original_message')),
            for (final msg in messages) ...[
              MessagePanel(
                sender: msg.sender,
                timeText:
                    '${LedgerFormat.dayDate(DateTime.fromMillisecondsSinceEpoch(msg.receivedAt), bangla: bn)}, ${LedgerFormat.time12h(DateTime.fromMillisecondsSinceEpoch(msg.receivedAt), bangla: bn)}',
                body: msg.body,
                highlightTerms: [
                  LedgerFormat.money(entry.amountMinor, pack: pack),
                  if (entry.party != null) entry.party!,
                  if (entry.reference != null) entry.reference!,
                ],
              ),
              const SizedBox(height: 12),
            ],
          ],
        ],
      ),
    );
  }

  Widget _changedRow({
    required LedgerPalette p,
    required Account account,
    required int deltaMinor,
    required int? afterMinor,
    required bool matchesSms,
    required dynamic pack,
    required bool bn,
    required bool hidden,
    required String cashName,
  }) {
    final name = account.type == AccountType.cash ? cashName : account.name;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
      child: Row(
        children: [
          Expanded(child: Text(name, style: LedgerTokens.strong(p.ink))),
          Text(
            LedgerFormat.money(
              deltaMinor,
              pack: pack,
              signed: true,
              plusForPositive: true,
              banglaDigits: bn,
              hidden: hidden,
            ),
            style: LedgerTokens.strong(deltaMinor >= 0 ? p.inColor : p.ink),
          ),
          if (afterMinor != null) ...[
            const SizedBox(width: 12),
            Text(
              LedgerFormat.money(afterMinor, pack: pack, banglaDigits: bn, hidden: hidden),
              style: LedgerTokens.small(p.ink2),
            ),
          ],
          if (matchesSms) ...[
            const SizedBox(width: 6),
            Icon(Icons.check, size: 16, color: p.inColor),
          ],
        ],
      ),
    );
  }

  Widget _fact(LedgerPalette p, String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
      child: Row(
        children: [
          Expanded(child: Text(label, style: LedgerTokens.small(p.ink2))),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: LedgerTokens.body(p.ink),
            ),
          ),
        ],
      ),
    );
  }

  String _kindLabel(String kind, dynamic s) {
    return switch (kind) {
      EntryKind.income => s.t('kind_income'),
      EntryKind.move => s.t('kind_move'),
      EntryKind.saving => s.t('kind_saving'),
      EntryKind.refund => s.t('kind_refund'),
      EntryKind.lent => s.t('kind_lent'),
      EntryKind.paidBack => s.t('kind_paid_back'),
      EntryKind.borrowed => s.t('kind_borrowed'),
      EntryKind.repaid => s.t('kind_repaid'),
      _ => s.t('kind_spend'),
    };
  }
}
