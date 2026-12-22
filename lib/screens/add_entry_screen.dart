import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../data/models.dart';
import '../ledger/pairing.dart';
import '../widgets/parts.dart';

/// Screen 10: Add. The app's own number pad, five kinds (Spent, Got, Moved,
/// Lent, Parcel), and rows that change with the kind. Every kind has a
/// date. The account is cash unless the user says otherwise.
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
  bool _datePicked = false;
  int? _accountId;
  int? _toAccountId;
  String? _category;
  String _party = '';

  @override
  void initState() {
    super.initState();
    _mode = widget.initialKind ?? 'spend';
    _selectedDate = widget.initialDate ?? widget.store.now;
    _datePicked = widget.initialDate != null;
    final first = widget.initialAmountMinor;
    if (first != null && first > 0) {
      final plain = MoneyMinor.formatPlain(first);
      _rawAmount =
          plain.endsWith('.00') ? plain.substring(0, plain.length - 3) : plain;
    }
    final accs = widget.store.activeAccounts;
    final cash = accs.where((a) => a.type == AccountType.cash);
    _accountId = widget.initialAccountId ??
        (cash.isNotEmpty
            ? cash.first.id
            : (accs.isNotEmpty ? accs.first.id : null));
    final others = accs.where((a) => a.id != _accountId);
    _toAccountId = others.isNotEmpty ? others.first.id : _accountId;
  }

  /// A parcel is paid for when it comes: two days from now unless told.
  DateTime get _date => _mode == 'parcel' && !_datePicked
      ? _selectedDate.add(const Duration(days: 2))
      : _selectedDate;

  String get _categoryOrDefault =>
      _category ?? (_mode == 'parcel' ? 'Shopping' : 'Groceries');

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
      _rawAmount = _rawAmount == '0' ? k : '$_rawAmount$k';
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null && mounted) {
      setState(() {
        _datePicked = true;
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

  /// The names the user has dealt with most, for one tap.
  List<String> _knownNames() {
    final store = widget.store;
    final counts = <String, int>{};
    for (final e in store.entries) {
      final stored = e.party ?? '';
      if (stored.startsWith(kOwnPartyPrefix) || stored == kGapParty) continue;
      final name = store.partyLabel(stored);
      if (name.isEmpty) continue;
      if (RegExp(r'\d').hasMatch(name)) continue;
      counts[name] = (counts[name] ?? 0) + 1;
    }
    final names = counts.keys.toList()
      ..sort((a, b) {
        final byCount = counts[b]!.compareTo(counts[a]!);
        return byCount != 0 ? byCount : a.compareTo(b);
      });
    return names.take(6).toList();
  }

  Future<void> _pickParty(String title) async {
    final s = widget.store.strings;
    final names = _knownNames();
    String typed = _party;
    final chosen = await showModalBottomSheet<String>(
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
                  initialValue: _party,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(hintText: s.t('add_a_name')),
                  onChanged: (v) => typed = v,
                  onFieldSubmitted: (v) => Navigator.pop(ctx, v),
                ),
                if (names.isNotEmpty) ...[
                  const SizedBox(height: LedgerTokens.space8),
                  ChipGroup(
                    children: [
                      for (final name in names)
                        LedgerChip(
                          label: name,
                          selected: false,
                          onTap: () => Navigator.pop(ctx, name),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: LedgerTokens.space12),
                LedgerButton(
                  label: s.t('done'),
                  expand: true,
                  onPressed: () => Navigator.pop(ctx, typed),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (chosen != null && mounted) setState(() => _party = chosen.trim());
  }

  /// One sheet of chips: tap one and it closes.
  Future<T?> _pickOne<T>(
    String title,
    List<(T, String)> choices,
    T? current,
  ) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final p = LedgerPalette.of(ctx);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              LedgerTokens.sidePadding,
              LedgerTokens.space16,
              LedgerTokens.sidePadding,
              LedgerTokens.space16,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: LedgerTokens.title(p.ink)),
                const SizedBox(height: LedgerTokens.space8),
                ChipGroup(
                  children: [
                    for (final (value, label) in choices)
                      LedgerChip(
                        label: label,
                        selected: value == current,
                        onTap: () => Navigator.pop(ctx, value),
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

  Future<void> _pickCategory() async {
    final s = widget.store.strings;
    final picked = await _pickOne<String>(
      s.t('add_row_for'),
      [for (final c in kStartingCategories) (c, s.category(c))],
      _categoryOrDefault,
    );
    if (picked != null && mounted) setState(() => _category = picked);
  }

  Future<void> _pickAccount(String title, {required bool to}) async {
    final store = widget.store;
    final picked = await _pickOne<int>(
      title,
      [for (final a in store.activeAccounts) (a.id!, store.accountLabel(a))],
      to ? _toAccountId : _accountId,
    );
    if (picked != null && mounted) {
      setState(() => to ? _toAccountId = picked : _accountId = picked);
    }
  }

  Future<void> _save() async {
    final amountMinor = MoneyMinor.tryParse(_rawAmount);
    if (amountMinor == null || amountMinor <= 0) return;

    final store = widget.store;
    final repos = store.repos;
    if (repos == null) return;

    final nowMs = store.now.millisecondsSinceEpoch;
    final occurredAt = _date.millisecondsSinceEpoch;
    final currency = store.primaryPack.currency;
    final cash = await repos.accounts.ensureCashAccount(currency);
    final accId = _accountId ?? cash.id!;
    final party = _party.trim();

    if (_mode == 'parcel') {
      await repos.plans.insert(Plan(
        party: party.isEmpty ? store.strings.t('kind_parcel') : party,
        category: _categoryOrDefault,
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
        category: _mode == 'spend' ? _categoryOrDefault : null,
        occurredAt: occurredAt,
        source: EntrySource.hand,
        createdAt: nowMs,
        updatedAt: nowMs,
      ));
    }

    await store.reload();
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

    String accountName(int? id) {
      for (final a in accounts) {
        if (a.id == id) return store.accountLabel(a);
      }
      return s.t('cash_name');
    }

    // The amount as typed, grouped the way the country writes money.
    final dot = _rawAmount.indexOf('.');
    final whole = dot < 0 ? _rawAmount : _rawAmount.substring(0, dot);
    final typedAmount = LedgerFormat.money(
          (int.tryParse(whole) ?? 0) * 100,
          pack: pack,
          wholeOnly: true,
          banglaDigits: bn,
        ) +
        (dot < 0
            ? ''
            : LedgerFormat.digits(_rawAmount.substring(dot), bangla: bn));

    final date = LedgerFormat.dayDate(_date, bangla: bn);
    final label = switch (_mode) {
      'income' => s.t('kind_income'),
      'move' => s.t('kind_move'),
      'lent' => _iOweThem ? s.t('add_label_borrowed') : s.t('kind_lent'),
      'parcel' => s.t('add_label_parcel'),
      _ => s.t('kind_spend'),
    };

    Widget partyRow(String rowLabel) => _row(
          p,
          rowLabel,
          _party.isEmpty ? s.t('add_a_name') : _party,
          quiet: _party.isEmpty,
          onTap: () => _pickParty(rowLabel),
        );
    Widget dateRow(String rowLabel) => _row(p, rowLabel, date, onTap: _pickDate);
    Widget accountRow(String rowLabel, {bool to = false}) => _row(
          p,
          rowLabel,
          accountName(to ? _toAccountId : _accountId),
          onTap: () => _pickAccount(rowLabel, to: to),
        );
    Widget categoryRow() => _row(
          p,
          s.t('add_row_for'),
          s.category(_categoryOrDefault),
          onTap: _pickCategory,
        );

    final rows = switch (_mode) {
      'income' => [
          partyRow(s.t('add_row_from_whom')),
          accountRow(s.t('add_row_into')),
          dateRow(s.t('date_label')),
        ],
      'move' => [
          accountRow(s.t('add_row_from')),
          accountRow(s.t('add_row_to'), to: true),
          dateRow(s.t('date_label')),
        ],
      'lent' => [
          partyRow(
            _iOweThem ? s.t('add_row_from_whom') : s.t('add_row_to_whom'),
          ),
          accountRow(_iOweThem ? s.t('add_row_into') : s.t('add_row_from')),
          dateRow(s.t('date_label')),
          LedgerSwitchRow(
            title: s.t('i_owe_them'),
            value: _iOweThem,
            onChanged: (v) => setState(() => _iOweThem = v),
          ),
        ],
      'parcel' => [
          partyRow(s.t('add_row_from_whom')),
          dateRow(s.t('add_row_arrives')),
          categoryRow(),
        ],
      _ => [
          partyRow(s.t('add_row_paid_to')),
          categoryRow(),
          accountRow(s.t('add_row_from')),
          dateRow(s.t('date_label')),
        ],
    };

    return Scaffold(
      appBar: LedgerCloseBar(title: s.t('add_title'), closeLabel: s.t('close')),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(
                horizontal: LedgerTokens.sidePadding,
              ),
              children: [
                ChipGroup(
                  children: [
                    for (final (mode, key) in const [
                      ('spend', 'kind_spend'),
                      ('income', 'kind_income'),
                      ('move', 'kind_move'),
                      ('lent', 'kind_lent'),
                      ('parcel', 'kind_parcel'),
                    ])
                      LedgerChip(
                        label: s.t(key),
                        selected: _mode == mode,
                        onTap: () => setState(() => _mode = mode),
                      ),
                  ],
                ),
                const SizedBox(height: LedgerTokens.space20),
                Text(label, style: LedgerTokens.small(p.ink2)),
                Text(
                  '${pack.showSign}${LedgerFormat.hairSpace}$typedAmount',
                  style: LedgerTokens.total(p.ink),
                ),
                const SizedBox(height: LedgerTokens.space20),
                ...rows,
                if (_mode == 'parcel') ...[
                  const SizedBox(height: LedgerTokens.space12),
                  Text(
                    s.t('add_parcel_note'),
                    style: LedgerTokens.small(p.ink2),
                  ),
                ],
                const SizedBox(height: LedgerTokens.space16),
              ],
            ),
          ),
          Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: p.line)),
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: LedgerTokens.space4),
                  _buildKeypad(p, bn),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      LedgerTokens.sidePadding,
                      LedgerTokens.space8,
                      LedgerTokens.sidePadding,
                      LedgerTokens.space12,
                    ),
                    child: LedgerButton(
                      label: _mode == 'parcel'
                          ? s.t('save_parcel')
                          : s.t('save'),
                      onPressed: canSave ? _save : null,
                      expand: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// A fact of the entry: its name, what it is now, and a mark that it opens.
  Widget _row(
    LedgerPalette p,
    String label,
    String value, {
    bool quiet = false,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p.line)),
        ),
        child: Row(
          children: [
            Text(label, style: LedgerTokens.body(p.ink2)),
            const SizedBox(width: LedgerTokens.space12),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: quiet
                    ? LedgerTokens.body(p.ink3)
                    : LedgerTokens.strong(p.ink),
              ),
            ),
            const SizedBox(width: LedgerTokens.space8),
            Icon(Icons.expand_more, size: 20, color: p.ink3),
          ],
        ),
      ),
    );
  }

  Widget _buildKeypad(LedgerPalette p, bool bn) {
    const rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['.', '0', 'back'],
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final row in rows)
          Row(
            children: [
              for (final key in row)
                Expanded(
                  child: InkWell(
                    onTap: () => _tapKey(key),
                    child: SizedBox(
                      height: 56,
                      child: Center(
                        child: key == 'back'
                            ? Icon(
                                Icons.backspace_outlined,
                                size: 22,
                                color: p.ink,
                                semanticLabel:
                                    widget.store.strings.t('pad_delete'),
                              )
                            : Text(
                                LedgerFormat.digits(key, bangla: bn),
                                style: LedgerTokens.title(p.ink),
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
