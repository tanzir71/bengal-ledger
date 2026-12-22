import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../data/models.dart';
import '../ledger/pairing.dart';
import '../widgets/parts.dart';

/// Screen 10: Add an entry (own number pad, 5 kinds: Spent, Got, Moved, Lent, Parcel;
/// every kind has a Date field; default account is Cash).
class AddEntryScreen extends StatefulWidget {
  final LedgerStore store;
  final String? initialKind; // spend | income | move | lent | parcel
  final int? initialAmountMinor;
  final DateTime? initialDate;
  final int? initialAccountId;

  const AddEntryScreen({
    super.key,
    required this.store,
    this.initialKind,
    this.initialAmountMinor,
    this.initialDate,
    this.initialAccountId,
  });

  @override
  State<AddEntryScreen> createState() => _AddEntryScreenState();
}

class _AddEntryScreenState extends State<AddEntryScreen> {
  String _mode = 'spend'; // spend | income | move | lent | parcel
  String _rawAmount = '';
  bool _iOweThem = false;
  late DateTime _selectedDate;
  int? _accountId;
  int? _toAccountId;
  String _category = 'Groceries';
  final _partyCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _mode = widget.initialKind ?? 'spend';
    _selectedDate = widget.initialDate ?? widget.store.now;
    if (widget.initialAmountMinor != null && widget.initialAmountMinor! > 0) {
      _rawAmount = MoneyMinor.formatPlain(widget.initialAmountMinor!);
    }
    final accs = widget.store.activeAccounts;
    final cash = accs.where((a) => a.type == AccountType.cash);
    _accountId = widget.initialAccountId ??
        (cash.isNotEmpty
            ? cash.first.id
            : (accs.isNotEmpty ? accs.first.id : null));
    final nonCash = accs.where((a) => a.id != _accountId);
    _toAccountId = nonCash.isNotEmpty ? nonCash.first.id : _accountId;
  }

  @override
  void dispose() {
    _partyCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _tapKey(String k) {
    setState(() {
      if (k == 'back') {
        if (_rawAmount.isNotEmpty) {
          _rawAmount = _rawAmount.substring(0, _rawAmount.length - 1);
        }
        return;
      }
      if (k == '.') {
        if (_rawAmount.contains('.')) return;
        _rawAmount = _rawAmount.isEmpty ? '0.' : '$_rawAmount.';
        return;
      }
      if (_rawAmount.contains('.')) {
        final decimals = _rawAmount.split('.')[1];
        if (decimals.length >= 2) return;
      }
      if (_rawAmount.length >= 12) return;
      _rawAmount = '$_rawAmount$k';
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedDate = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _selectedDate.hour,
          _selectedDate.minute,
        );
      });
    }
  }

  Future<void> _save() async {
    final amountMinor = MoneyMinor.tryParse(_rawAmount);
    if (amountMinor == null || amountMinor <= 0) return;

    final repos = widget.store.repos;
    if (repos == null) return;

    final nowMs = widget.store.now.millisecondsSinceEpoch;
    final occurredAt = _selectedDate.millisecondsSinceEpoch;
    final currency = widget.store.primaryPack.currency;
    final cash = await repos.accounts.ensureCashAccount(currency);
    final accId = _accountId ?? cash.id!;
    final party = _partyCtrl.text.trim();
    final note = _noteCtrl.text.trim();

    if (_mode == 'parcel') {
      await repos.plans.insert(Plan(
        party: party.isEmpty ? 'Parcel' : party,
        category: 'Shopping',
        kind: EntryKind.spend,
        amountMinor: amountMinor,
        rhythm: 'once',
        nextAt: occurredAt,
        state: PlanState.active,
        source: PlanSource.hand,
      ));
    } else {
      final entryKind = switch (_mode) {
        'income' => EntryKind.income,
        'move' => EntryKind.move,
        'lent' => _iOweThem ? EntryKind.borrowed : EntryKind.lent,
        _ => EntryKind.spend,
      };
      await repos.entries.insert(LedgerEntry(
        kind: entryKind,
        amountMinor: amountMinor,
        currency: currency,
        accountId: accId,
        toAccountId: _mode == 'move' ? _toAccountId : null,
        party: party.isEmpty ? null : party,
        category: _mode == 'spend' ? _category : null,
        occurredAt: occurredAt,
        note: note.isEmpty ? null : note,
        source: EntrySource.hand,
        createdAt: nowMs,
        updatedAt: nowMs,
      ));
    }

    await widget.store.reload();
    if (mounted) Navigator.of(context).maybePop(true);
  }

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final store = widget.store;
    final s = store.strings;
    final pack = store.primaryPack;
    final bn = s.isBangla;
    final accounts = store.activeAccounts;
    final canSave = (MoneyMinor.tryParse(_rawAmount) ?? 0) > 0;

    return Scaffold(
      appBar: AppBar(title: Text(s.t('add_entry'))),
      body: ListView(
        padding: const EdgeInsets.all(LedgerTokens.sidePadding),
        children: [
          // Kind selector
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final k in const [
                ('spend', 'kind_spend'),
                ('income', 'kind_income'),
                ('move', 'kind_move'),
                ('lent', 'kind_lent'),
                ('parcel', 'kind_parcel'),
              ])
                LedgerChip(
                  label: s.t(k.$2),
                  selected: _mode == k.$1,
                  onTap: () => setState(() => _mode = k.$1),
                ),
            ],
          ),
          const SizedBox(height: LedgerTokens.space16),

          // Amount display
          Text(
            '${pack.showSign}${LedgerFormat.hairSpace}${_rawAmount.isEmpty ? '0' : _rawAmount}',
            style: LedgerTokens.total(p.ink),
          ),
          const SizedBox(height: LedgerTokens.space12),

          if (_mode == 'lent')
            LedgerSwitchRow(
              title: s.t('i_owe_them'),
              value: _iOweThem,
              onChanged: (v) => setState(() => _iOweThem = v),
            ),

          // Date row (present on EVERY kind — fixes Fault 8!)
          InkWell(
            onTap: _pickDate,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
              child: Row(
                children: [
                  Expanded(child: Text(s.t('date_label'), style: LedgerTokens.small(p.ink2))),
                  Text(
                    LedgerFormat.dayDate(_selectedDate, bangla: bn),
                    style: LedgerTokens.strong(p.ink),
                  ),
                ],
              ),
            ),
          ),

          // Account selector(s)
          if (_mode != 'parcel' && accounts.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              _mode == 'move' ? s.t('from_account') : s.t('account_label'),
              style: LedgerTokens.smallStrong(p.ink2),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final a in accounts)
                  LedgerChip(
                    label: a.type == AccountType.cash ? s.t('cash_name') : a.name,
                    selected: _accountId == a.id,
                    onTap: () => setState(() => _accountId = a.id),
                  ),
              ],
            ),
          ],

          if (_mode == 'move' && accounts.length > 1) ...[
            const SizedBox(height: 12),
            Text(s.t('to_account'), style: LedgerTokens.smallStrong(p.ink2)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final a in accounts)
                  LedgerChip(
                    label: a.type == AccountType.cash ? s.t('cash_name') : a.name,
                    selected: _toAccountId == a.id,
                    onTap: () => setState(() => _toAccountId = a.id),
                  ),
              ],
            ),
          ],

          const SizedBox(height: 12),
          TextField(
            controller: _partyCtrl,
            decoration: InputDecoration(labelText: s.t('party_label')),
          ),

          if (_mode == 'spend') ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final cat in kStartingCategories)
                  LedgerChip(
                    label: cat,
                    selected: _category == cat,
                    onTap: () => setState(() => _category = cat),
                  ),
              ],
            ),
          ],

          const SizedBox(height: 12),
          TextField(
            controller: _noteCtrl,
            decoration: InputDecoration(labelText: s.t('note_label')),
          ),
          const SizedBox(height: LedgerTokens.space16),

          // Own number pad
          _buildKeypad(p),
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
          child: LedgerButton(
            label: s.t('save'),
            onPressed: canSave ? _save : null,
            expand: true,
          ),
        ),
      ),
    );
  }

  Widget _buildKeypad(LedgerPalette p) {
    const rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['.', '0', 'back'],
    ];
    return Column(
      children: [
        for (final row in rows)
          Row(
            children: [
              for (final key in row)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Material(
                      color: p.surface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(LedgerTokens.radiusControl),
                        side: BorderSide(color: p.line),
                      ),
                      child: InkWell(
                        onTap: () => _tapKey(key),
                        borderRadius: BorderRadius.circular(LedgerTokens.radiusControl),
                        child: SizedBox(
                          height: 48,
                          child: Center(
                            child: key == 'back'
                                ? Icon(Icons.backspace_outlined, size: 20, color: p.ink)
                                : Text(key, style: LedgerTokens.title(p.ink)),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
