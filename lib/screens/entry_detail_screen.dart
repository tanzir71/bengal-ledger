import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../data/models.dart';
import '../ledger/balance_history.dart';
import '../ledger/pairing.dart';
import '../ledger/totals.dart';
import '../parsing/models.dart';
import '../widgets/parts.dart';
import 'ledger_screen.dart' show showSplitSheet;

/// Screen 07: one entry. Its kind in plain words, the amount, the charge and
/// its share; every account it touched with the change and the balance
/// after; the facts; and the message behind it, always. Edit keeps the
/// message. A transfer told by two messages shows both.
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
                    Text(
                      s.t('edit'),
                      style: LedgerTokens.title(LedgerPalette.of(ctx).ink),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: partyCtrl,
                      decoration:
                          InputDecoration(labelText: s.t('party_label')),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: noteCtrl,
                      decoration: InputDecoration(labelText: s.t('note_label')),
                    ),
                    if (entry.kind == EntryKind.spend) ...[
                      const SizedBox(height: 12),
                      ChipGroup(
                        children: [
                          for (final cat in kStartingCategories)
                            LedgerChip(
                              label: s.category(cat),
                              selected: selectedCat == cat,
                              onTap: () =>
                                  setModalState(() => selectedCat = cat),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    ChipGroup(
                      children: [
                        LedgerChip(
                          label: s.t('purse_personal'),
                          selected: selectedPurse == Purse.personal,
                          onTap: () => setModalState(
                            () => selectedPurse = Purse.personal,
                          ),
                        ),
                        LedgerChip(
                          label: s.t('purse_work'),
                          selected: selectedPurse == Purse.work,
                          onTap: () =>
                              setModalState(() => selectedPurse = Purse.work),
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

  Future<void> _delete(LedgerEntry entry) async {
    final store = widget.store;
    final navigator = Navigator.of(context);
    await store.repos?.entries.softDelete(
      entry.id!,
      deletedAt: store.now.millisecondsSinceEpoch,
    );
    await store.reload();
    navigator.maybePop();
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
        appBar: LedgerCloseBar(
          back: true,
          title: '',
          closeLabel: s.t('back'),
        ),
        body: Padding(
          padding: const EdgeInsets.all(LedgerTokens.sidePadding),
          child: Text(s.t('entry_deleted'), style: LedgerTokens.body(p.ink2)),
        ),
      );
    }

    String money(int minor, {bool change = false}) => LedgerFormat.money(
          minor,
          pack: pack,
          signed: change,
          plusForPositive: change,
          banglaDigits: bn,
          hidden: hidden,
        );

    final messages = store.messagesForEntry(entry.id!);
    final readings = [for (final m in messages) store.readingFor(m)];
    final accById = {for (final a in store.accounts) a.id!: a};
    final fromAcc = entry.accountId != null ? accById[entry.accountId!] : null;
    final toAcc =
        entry.toAccountId != null ? accById[entry.toAccountId!] : null;
    final dt = DateTime.fromMillisecondsSinceEpoch(entry.occurredAt);
    final when = '${LedgerFormat.dayDate(dt, bangla: bn)}, '
        '${LedgerFormat.time12h(dt, bangla: bn)}';

    final entryRecords = [
      for (final e in store.entries)
        EntryRecord(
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
        ),
    ];
    final balanceMessages = [
      for (final m in store.messages)
        if (m.accountId != null && m.statedBalanceMinor != null)
          BalanceMessageRecord(
            id: m.id!,
            accountId: m.accountId!,
            receivedAtMs: m.receivedAt,
            statedBalanceMinor: m.statedBalanceMinor!,
            state: m.state,
          ),
    ];
    AccountInfo info(Account a) => AccountInfo(
          id: a.id!,
          name: a.name,
          type: a.type,
          currency: a.currency,
          state: a.state,
          openingMinor: a.openingMinor,
          openingAtMs: a.openingAt,
          purse: a.purse,
          balanceStepMinor: a.balanceStepMinor,
        );
    final self = entryRecords.firstWhere((e) => e.id == entry.id);

    // Every account the entry touched: the change, and the balance after.
    final touched = <({Account account, int delta, int? after, bool matches})>[];
    for (final acc in [
      if (fromAcc != null) fromAcc,
      if (toAcc != null && toAcc.id != fromAcc?.id) toAcc,
    ]) {
      final steps = BalanceHistoryEngine.buildAccountSteps(
        account: info(acc),
        allEntries: entryRecords,
        allMessages: balanceMessages,
        entryIdsByMessage: store.entryIdsByMessage,
      );
      final after = steps.isEmpty
          ? null
          : BalanceHistoryEngine.balanceAt(steps, entry.occurredAt);
      touched.add((
        account: acc,
        delta: entryDeltaForAccount(self, acc.id!, accountType: acc.type),
        after: after,
        // A green check: the message prints this very balance.
        matches: after != null &&
            messages.any((m) =>
                m.accountId == acc.id && m.statedBalanceMinor == after),
      ));
    }

    final splitAmt = LedgerFormat.splitMoney(
      entry.amountMinor,
      pack: pack,
      showSign: true,
      banglaDigits: bn,
      hidden: hidden,
    );

    // The charge as a share of the amount, in hundredths of a percent.
    String? share;
    if (entry.feeMinor > 0 && entry.amountMinor > 0) {
      final bp = (entry.feeMinor * 10000 + entry.amountMinor ~/ 2) ~/
          entry.amountMinor;
      share = LedgerFormat.digits(
        '${bp ~/ 100}.${(bp % 100).toString().padLeft(2, '0')}',
        bangla: bn,
      );
    }

    final toCash = readings.any((r) => r?.isToCash ?? false) ||
        (entry.kind == EntryKind.move && toAcc?.type == AccountType.cash);
    final fromCash = readings.any((r) => r?.isFromCash ?? false) ||
        (entry.kind == EntryKind.move && fromAcc?.type == AccountType.cash);
    final kindLine = switch (entry.kind) {
      EntryKind.move => toCash
          ? s.t('entry_line_cash_out')
          : (fromCash ? s.t('entry_line_cash_in') : s.t('entry_line_move')),
      EntryKind.income => s.t('entry_line_income'),
      EntryKind.saving => s.t('entry_line_saving'),
      EntryKind.refund => s.t('entry_line_refund'),
      EntryKind.lent => s.t('entry_line_lent'),
      EntryKind.paidBack => s.t('entry_line_paid_back'),
      EntryKind.borrowed => s.t('entry_line_borrowed'),
      EntryKind.repaid => s.t('entry_line_repaid'),
      _ => s.t('entry_line_spend'),
    };

    // What of it counts as spending: all of a payment, the charge of a move.
    final int? spending = switch (entry.kind) {
      EntryKind.spend => entry.amountMinor + entry.feeMinor,
      _ => entry.feeMinor > 0 ? entry.feeMinor : null,
    };

    final party = store.partyLabel(entry.party);
    // The name the ledger gives the far side of a move between the user's
    // own accounts is not a party.
    final showParty = party.isNotEmpty &&
        !(entry.party ?? '').startsWith(kOwnPartyPrefix);
    final category = s.category(entry.category);
    final canSplit = entry.amountMinor > 1;

    return Scaffold(
      appBar: LedgerCloseBar(
        back: true,
        title: when,
        closeLabel: s.t('back'),
        icons: [
          PopupMenuButton<String>(
            tooltip: s.t('more_actions'),
            icon: Icon(Icons.more_horiz, size: 20, color: p.ink),
            onSelected: (_) => _delete(entry),
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'delete',
                child:
                    Text(s.t('delete'), style: LedgerTokens.body(p.alert)),
              ),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          LedgerTokens.sidePadding,
          LedgerTokens.space4,
          LedgerTokens.sidePadding,
          LedgerTokens.space20,
        ),
        children: [
          Text(kindLine, style: LedgerTokens.small(p.ink2)),
          SplitMoneyText(
            prefix: splitAmt.prefix,
            whole: splitAmt.whole,
            decimal: splitAmt.decimal,
            style: LedgerTokens.total(p.ink),
          ),
          if (share != null)
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: s.format('entry_charge', {
                      'amount': money(entry.feeMinor),
                    }),
                    style: LedgerTokens.small(p.ink),
                  ),
                  TextSpan(
                    text: s.format('entry_charge_share', {'percent': share}),
                    style: LedgerTokens.small(p.ink2),
                  ),
                ],
              ),
            ),

          // What it changed.
          if (touched.isNotEmpty) ...[
            const SizedBox(height: LedgerTokens.space20),
            Container(
              height: 32,
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: p.lineStrong)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      s.t('what_it_changed'),
                      style: LedgerTokens.label(p.ink2),
                    ),
                  ),
                  SizedBox(
                    width: 100,
                    child: Text(
                      s.t('col_change'),
                      textAlign: TextAlign.right,
                      style: LedgerTokens.label(p.ink2),
                    ),
                  ),
                  SizedBox(
                    width: 100,
                    child: Text(
                      s.t('col_balance_after'),
                      textAlign: TextAlign.right,
                      style: LedgerTokens.label(p.ink2),
                    ),
                  ),
                  const SizedBox(width: 28),
                ],
              ),
            ),
            for (final row in touched)
              Container(
                constraints: const BoxConstraints(minHeight: 40),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: p.line)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        store.accountLabel(row.account),
                        style: LedgerTokens.strong(p.ink),
                      ),
                    ),
                    SizedBox(
                      width: 100,
                      child: Text(
                        money(row.delta, change: true),
                        textAlign: TextAlign.right,
                        style: LedgerTokens.strong(p.ink),
                      ),
                    ),
                    SizedBox(
                      width: 100,
                      child: Text(
                        row.after == null ? '' : money(row.after!),
                        textAlign: TextAlign.right,
                        style: LedgerTokens.small(p.ink2),
                      ),
                    ),
                    SizedBox(
                      width: 28,
                      child: row.matches
                          ? Align(
                              alignment: Alignment.centerRight,
                              child: Icon(
                                Icons.check,
                                size: 18,
                                color: p.inColor,
                                semanticLabel: s.t('all_match'),
                              ),
                            )
                          : null,
                    ),
                  ],
                ),
              ),
          ],

          // The facts.
          const SizedBox(height: LedgerTokens.space20),
          if (spending != null)
            _fact(p, s.t('counts_as_spending'), money(spending)),
          if (showParty)
            _fact(
              p,
              toCash ? s.t('fact_agent') : s.t('party_label'),
              party,
            ),
          if (category.isNotEmpty) _fact(p, s.t('category_label'), category),
          if (entry.reference != null && entry.reference!.isNotEmpty)
            _fact(p, s.t('transaction_id'), entry.reference!),
          _fact(
            p,
            s.t('note_label'),
            (entry.note ?? '').isEmpty ? s.t('add_a_note') : entry.note!,
            quiet: (entry.note ?? '').isEmpty,
            onTap: () => _editEntry(entry),
          ),

          // The message, always.
          SectionHead(title: s.t('the_message')),
          if (messages.isEmpty)
            Text(s.t('entry_by_hand'), style: LedgerTokens.small(p.ink2))
          else ...[
            for (int i = 0; i < messages.length; i++) ...[
              if (i > 0) const SizedBox(height: LedgerTokens.space12),
              MessagePanel(
                sender: messages[i].sender,
                timeText: LedgerFormat.time12h(
                  DateTime.fromMillisecondsSinceEpoch(messages[i].receivedAt),
                  bangla: bn,
                ),
                body: messages[i].body,
                highlightTerms: _highlights(
                  readings[i],
                  entry,
                  pack,
                  messages[i].statedBalanceMinor,
                ),
              ),
            ],
            const SizedBox(height: LedgerTokens.space8),
            Text(s.t('bold_parts_note'), style: LedgerTokens.small(p.ink2)),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            LedgerTokens.sidePadding,
            LedgerTokens.space8,
            LedgerTokens.sidePadding,
            LedgerTokens.space12,
          ),
          child: Row(
            children: [
              if (canSplit) ...[
                Expanded(
                  child: LedgerButton(
                    label: s.t('split'),
                    kind: LedgerButtonKind.quiet,
                    expand: true,
                    onPressed: () {
                      // The parts take the place of this entry.
                      final navigator = Navigator.of(context);
                      showSplitSheet(context, store, entry);
                      void leave() {
                        if (!store.entries.any((e) => e.id == entry.id)) {
                          store.removeListener(leave);
                          navigator.maybePop();
                        }
                      }

                      store.addListener(leave);
                    },
                  ),
                ),
                const SizedBox(width: LedgerTokens.space8),
              ],
              Expanded(
                child: LedgerButton(
                  label: s.t('edit'),
                  kind: LedgerButtonKind.quiet,
                  expand: true,
                  onPressed: () => _editEntry(entry),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The parts of the message the reader used, to be written in bold.
  List<String> _highlights(
    Reading? reading,
    LedgerEntry entry,
    CountryPack pack,
    int? printedBalance,
  ) {
    final terms = <String>[];
    void figure(int? minor) {
      if (minor == null) return;
      final latin = LedgerFormat.money(minor, pack: pack);
      terms
        ..add(latin)
        ..add(LedgerFormat.toBanglaDigits(latin));
    }

    figure(reading?.amountMinor ?? entry.amountMinor);
    figure(reading?.balanceMinor ?? printedBalance);
    final fee = reading?.feeMinor ?? entry.feeMinor;
    if (fee > 0) figure(fee);
    for (final word in [
      reading?.party ?? entry.party,
      reading?.reference ?? entry.reference,
    ]) {
      if (word != null && word.trim().length > 1) terms.add(word.trim());
    }
    return terms;
  }

  Widget _fact(
    LedgerPalette p,
    String label,
    String value, {
    bool quiet = false,
    VoidCallback? onTap,
  }) {
    final row = Container(
      constraints: BoxConstraints(minHeight: onTap == null ? 40 : 48),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.line)),
      ),
      child: Row(
        children: [
          Text(label, style: LedgerTokens.body(p.ink2)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: LedgerTokens.body(quiet ? p.ink3 : p.ink),
            ),
          ),
        ],
      ),
    );
    return onTap == null ? row : InkWell(onTap: onTap, child: row);
  }
}
