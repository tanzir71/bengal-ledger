import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../data/inbox_sync.dart';
import '../data/models.dart';
import '../ledger/pairing.dart';
import '../parsing/message_reader.dart';
import '../parsing/models.dart';
import '../platform/inbox_source.dart';
import '../widgets/parts.dart';

/// Screen 05: Review (one message at a time).
class ReviewScreen extends StatefulWidget {
  final LedgerStore store;
  final VoidCallback? onDone;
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
  int _skipOffset = 0;
  String _selectedKind = EntryKind.spend;
  String? _selectedCategory = 'Other';
  int? _selectedAccountId;
  bool _remember = true;
  final _partyController = TextEditingController();
  int? _loadedMessageId;

  @override
  void dispose() {
    _partyController.dispose();
    super.dispose();
  }

  void _loadDefaultsFor(LedgerMessage msg, Reading reading) {
    if (_loadedMessageId == msg.id) return;
    _loadedMessageId = msg.id;
    _selectedKind = reading.kind ?? EntryKind.spend;
    _selectedCategory = reading.categoryHint ?? 'Other';
    _selectedAccountId = msg.accountId ??
        (widget.store.activeAccounts.isNotEmpty
            ? widget.store.activeAccounts.first.id
            : null);
    _partyController.text = reading.party ?? msg.sender;
    _remember = true;
  }

  Future<void> _saveCurrent(LedgerMessage msg, Reading reading) async {
    final repos = widget.store.repos;
    if (repos == null) return;

    final sync = InboxSyncService(
      repos: repos,
      inboxSource: FakeInboxSource(const []),
      reader: MessageReader(
        primaryPack: widget.store.primaryPack,
        activePacks: widget.store.activePacks,
      ),
    );

    final party = _partyController.text.trim().isEmpty
        ? (reading.party ?? msg.sender)
        : _partyController.text.trim();

    await sync.answerReviewMessage(
      messageId: msg.id!,
      kind: _selectedKind,
      amountMinor: reading.amountMinor ?? 0,
      feeMinor: reading.feeMinor,
      currency: reading.currency ?? widget.store.primaryPack.currency,
      accountId: _selectedAccountId ?? msg.accountId,
      party: party,
      category: _selectedKind == EntryKind.spend ? _selectedCategory : null,
      rememberRule: _remember,
      nowMs: widget.store.now.millisecondsSinceEpoch,
    );

    _loadedMessageId = null;
    await widget.store.reload();
    if (mounted) {
      setState(() {
        if (_skipOffset >= widget.store.reviewMessages.length) {
          _skipOffset = 0;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final store = widget.store;
    final s = store.strings;
    final bn = s.isBangla;
    final items = store.reviewMessages;

    if (items.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(s.t('review'))),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(LedgerTokens.sidePadding),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.check_circle_outline, size: 40, color: p.inColor),
                const SizedBox(height: 12),
                Text(s.t('all_clear'), style: LedgerTokens.title(p.ink)),
                const SizedBox(height: 20),
                LedgerButton(
                  label: s.t('tab_home'),
                  kind: LedgerButtonKind.quiet,
                  onPressed: () {
                    if (widget.onDone != null) {
                      widget.onDone!();
                    } else {
                      Navigator.of(context).maybePop();
                    }
                  },
                ),
              ],
            ),
          ),
        ),
      );
    }

    final idx = _skipOffset % items.length;
    final msg = items[idx];
    final reader = MessageReader(
      primaryPack: store.primaryPack,
      activePacks: store.activePacks,
    );
    final reading = reader.read(
      sender: msg.sender,
      body: msg.body,
      receivedAtMs: msg.receivedAt,
    );
    _loadDefaultsFor(msg, reading);

    final dt = DateTime.fromMillisecondsSinceEpoch(msg.receivedAt);
    final highlightTerms = <String>[
      if (reading.amountMinor != null)
        LedgerFormat.money(reading.amountMinor!, pack: store.primaryPack),
      if (reading.balanceMinor != null)
        LedgerFormat.money(reading.balanceMinor!, pack: store.primaryPack),
      if (reading.party != null) reading.party!,
    ];

    final questionTitle = switch (reading.ask) {
      AskReason.whoseAccount => s.t('ask_whose_account'),
      AskReason.whoOrWhere => s.t('ask_who_or_where'),
      AskReason.sameMoney => s.t('ask_same_money'),
      AskReason.isThisRight => s.t('ask_is_this_right'),
      _ => s.t('ask_what_for'),
    };

    return Scaffold(
      appBar: AppBar(
        title: Text(s.t('review')),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Text(
                '${idx + 1} / ${items.length}',
                style: LedgerTokens.small(p.ink3),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(LedgerTokens.sidePadding),
        children: [
          MessagePanel(
            sender: msg.sender,
            timeText:
                '${LedgerFormat.dayDate(dt, bangla: bn)}, ${LedgerFormat.time12h(dt, bangla: bn)}',
            body: msg.body,
            highlightTerms: highlightTerms,
          ),
          const SizedBox(height: LedgerTokens.space20),
          Text(questionTitle, style: LedgerTokens.title(p.ink)),
          const SizedBox(height: LedgerTokens.space12),

          if (reading.ask == AskReason.whoseAccount && store.activeAccounts.isNotEmpty) ...[
            Text(s.t('account_label'), style: LedgerTokens.smallStrong(p.ink2)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final acc in store.activeAccounts)
                  LedgerChip(
                    label: acc.name,
                    selected: _selectedAccountId == acc.id,
                    onTap: () => setState(() => _selectedAccountId = acc.id),
                  ),
              ],
            ),
            const SizedBox(height: LedgerTokens.space16),
          ],

          // Kind chips
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final k in const [
                (EntryKind.spend, 'kind_spend'),
                (EntryKind.income, 'kind_income'),
                (EntryKind.move, 'kind_move'),
                (EntryKind.saving, 'kind_saving'),
                (EntryKind.lent, 'kind_lent'),
                (EntryKind.paidBack, 'kind_paid_back'),
              ])
                LedgerChip(
                  label: s.t(k.$2),
                  selected: _selectedKind == k.$1,
                  onTap: () => setState(() => _selectedKind = k.$1),
                ),
            ],
          ),
          const SizedBox(height: LedgerTokens.space16),

          TextField(
            controller: _partyController,
            decoration: InputDecoration(labelText: s.t('party_label')),
          ),

          if (_selectedKind == EntryKind.spend) ...[
            const SizedBox(height: LedgerTokens.space12),
            Text(s.t('category_label'), style: LedgerTokens.smallStrong(p.ink2)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final cat in kStartingCategories)
                  LedgerChip(
                    label: cat,
                    selected: _selectedCategory == cat,
                    onTap: () => setState(() => _selectedCategory = cat),
                  ),
              ],
            ),
          ],

          const SizedBox(height: LedgerTokens.space12),
          LedgerSwitchRow(
            title: s.t('remember_choice'),
            value: _remember,
            onChanged: (v) => setState(() => _remember = v),
          ),

          if (widget.onTeachMessage != null) ...[
            const SizedBox(height: LedgerTokens.space8),
            LedgerButton(
              label: s.t('teach_title'),
              kind: LedgerButtonKind.plain,
              onPressed: () => widget.onTeachMessage!(msg),
            ),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(
            LedgerTokens.sidePadding,
            10,
            LedgerTokens.sidePadding,
            12,
          ),
          decoration: BoxDecoration(
            color: p.canvas,
            border: Border(top: BorderSide(color: p.line)),
          ),
          child: Row(
            children: [
              Expanded(
                child: LedgerButton(
                  label: s.t('later'),
                  kind: LedgerButtonKind.quiet,
                  onPressed: () {
                    setState(() {
                      _loadedMessageId = null;
                      _skipOffset = (_skipOffset + 1) % items.length;
                    });
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: LedgerButton(
                  label: s.format('save_and_next', {'left': '${items.length}'}),
                  onPressed: () => _saveCurrent(msg, reading),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
