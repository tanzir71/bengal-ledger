import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/strings.dart';
import '../app/tokens.dart';
import '../data/inbox_sync.dart';
import '../data/models.dart';
import '../widgets/parts.dart';

/// Screen 03: What it found. While the inbox is read the same screen shows
/// the numbers climbing. Then the accounts it found, ticked, and one field
/// for the cash in hand.
class WhatItFoundScreen extends StatefulWidget {
  final LedgerStore store;
  final VoidCallback onContinue;

  /// The counts to show. Left out, they are the store's own, live.
  final SyncReport? report;

  const WhatItFoundScreen({
    super.key,
    required this.store,
    required this.onContinue,
    this.report,
  });

  @override
  State<WhatItFoundScreen> createState() => _WhatItFoundScreenState();
}

class _WhatItFoundScreenState extends State<WhatItFoundScreen> {
  final _cash = TextEditingController();
  final Set<int> _unticked = {};
  final Map<int, String> _names = {};
  bool _saving = false;

  LedgerStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    _store.addListener(_onStore);
  }

  @override
  void didUpdateWidget(WhatItFoundScreen old) {
    super.didUpdateWidget(old);
    if (old.store != widget.store) {
      old.store.removeListener(_onStore);
      widget.store.addListener(_onStore);
    }
  }

  @override
  void dispose() {
    _store.removeListener(_onStore);
    _cash.dispose();
    super.dispose();
  }

  void _onStore() {
    if (mounted) setState(() {});
  }

  int? get _cashMinor {
    final text = LedgerFormat.toLatinDigits(_cash.text).trim();
    if (text.isEmpty) return null;
    final minor = MoneyMinor.tryParse(text);
    return minor == null || minor < 0 ? null : minor;
  }

  Future<void> _finish() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await _store.settleFirstRun(
        notMine: _unticked,
        names: _names,
        cashMinor: _cashMinor,
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    widget.onContinue();
  }

  Future<void> _rename(Account account) async {
    final s = _store.strings;
    final p = LedgerPalette.of(context);
    final field =
        TextEditingController(text: _names[account.id!] ?? account.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        title: Text(s.t('rename'), style: LedgerTokens.title(p.ink)),
        content: TextField(
          controller: field,
          autofocus: true,
          style: LedgerTokens.body(p.ink),
          decoration: InputDecoration(labelText: s.t('account_name')),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          LedgerButton(
            label: s.t('cancel'),
            kind: LedgerButtonKind.plain,
            onPressed: () => Navigator.pop(ctx),
          ),
          LedgerButton(
            label: s.t('save'),
            onPressed: () => Navigator.pop(ctx, field.text),
          ),
        ],
      ),
    );
    if (name != null && name.trim().isNotEmpty && mounted) {
      setState(() => _names[account.id!] = name.trim());
    }
  }

  String _sub(AppStrings s, Account a) {
    final bn = s.isBangla;
    final last = _store.lastBalanceMessage(a.id!);
    String? date;
    if (last != null) {
      final at = DateTime.fromMillisecondsSinceEpoch(last.receivedAt);
      final now = _store.now;
      final today =
          at.year == now.year && at.month == now.month && at.day == now.day;
      date = today
          ? s.format('today_at', {'time': LedgerFormat.time12h(at, bangla: bn)})
          : LedgerFormat.shortDate(at, bangla: bn);
    }
    if (a.type == AccountType.wallet) {
      return date == null
          ? s.t('found_sub_wallet_plain')
          : s.format('found_sub_wallet', {'date': date});
    }
    final digits = RegExp(r'(\d{2,})\D*$').firstMatch(a.mask)?.group(1);
    if (digits == null) {
      return date == null
          ? s.t('found_sub_account_plain')
          : s.format('found_sub_account', {'date': date});
    }
    final mask = LedgerFormat.digits(
      digits.length > 4 ? digits.substring(digits.length - 4) : digits,
      bangla: bn,
    );
    return date == null
        ? s.format('found_sub_bank_plain', {'mask': mask})
        : s.format('found_sub_bank', {'mask': mask, 'date': date});
  }

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = _store.strings;
    final bn = s.isBangla;
    final pack = _store.primaryPack;
    final reading = widget.report == null && _store.readingInbox;
    final report = widget.report ?? _store.readingSoFar;

    // Two messages that tell of one move between the user's own accounts
    // make one entry. Both were payments read.
    final payments = report.bookedCount + report.joinedTransfers;
    final toCheck = report.reviewCount + report.questionCount;
    final skipped = report.ignoredCount + report.noticeCount;
    final read = report.readCount;
    // As drawn: each bar is its share of everything that was read.
    final scale = read > 0 ? read : 1;
    String count(int n) =>
        LedgerFormat.count(n, grouping: pack.grouping, bangla: bn);

    final accounts = reading
        ? const <Account>[]
        : _store.accounts
            .where((a) =>
                a.type != AccountType.cash &&
                a.state == AccountState.active &&
                a.id != null)
            .toList();

    return Scaffold(
      backgroundColor: p.canvas,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            LedgerTokens.sidePadding,
            LedgerTokens.space28,
            LedgerTokens.sidePadding,
            LedgerTokens.space20,
          ),
          children: [
            Semantics(
              header: true,
              liveRegion: reading,
              child: Text(
                read == 1
                    ? s.t('found_title_one')
                    : s.format('found_title', {'count': count(read)}),
                style: LedgerTokens.title(p.ink),
              ),
            ),
            const SizedBox(height: LedgerTokens.space12),
            SizeBarRow(
              label: s.t('found_payments'),
              labelWidth: 124,
              fraction: payments / scale,
              amountText: count(payments),
              barColor: p.ink,
            ),
            SizeBarRow(
              label: s.t('found_to_check'),
              labelWidth: 124,
              fraction: toCheck / scale,
              amountText: count(toCheck),
              barColor: p.alert,
            ),
            SizeBarRow(
              label: s.t('found_skipped'),
              labelWidth: 124,
              fraction: skipped / scale,
              amountText: count(skipped),
              barColor: p.barMuted,
            ),
            if (accounts.isNotEmpty) ...[
              const SizedBox(height: LedgerTokens.space20),
              Text(s.t('found_accounts'), style: LedgerTokens.strong(p.ink)),
              const SizedBox(height: LedgerTokens.space4),
              for (final a in accounts) _accountRow(p, s, a),
            ],
            if (!reading) ...[
              const SizedBox(height: LedgerTokens.space28),
              Text(s.t('found_cash_title'), style: LedgerTokens.strong(p.ink)),
              const SizedBox(height: LedgerTokens.space12),
              _cashField(p, s),
              const SizedBox(height: LedgerTokens.space8),
              Text(s.t('found_cash_note'), style: LedgerTokens.small(p.ink3)),
            ],
          ],
        ),
      ),
      bottomNavigationBar: BottomActions(
        primaryLabel: s.t('found_continue'),
        onPrimary: reading || _saving ? null : _finish,
      ),
    );
  }

  Widget _accountRow(LedgerPalette p, AppStrings s, Account a) {
    final ticked = !_unticked.contains(a.id);
    final name = _names[a.id!] ?? a.name;
    final balance = LedgerFormat.money(
      _store.accountBalanceMinor(a),
      pack: _store.primaryPack,
      banglaDigits: s.isBangla,
    );
    return Container(
      constraints: const BoxConstraints(minHeight: 62),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.line)),
      ),
      child: Row(
        children: [
          Semantics(
            checked: ticked,
            label: name,
            child: InkWell(
              onTap: () => setState(() {
                if (ticked) {
                  _unticked.add(a.id!);
                } else {
                  _unticked.remove(a.id);
                }
              }),
              child: SizedBox(
                width: 32,
                height: 48,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: ticked ? p.ink : p.surface,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: ticked ? p.ink : p.lineStrong,
                      ),
                    ),
                    child: ticked
                        ? Icon(Icons.check, size: 16, color: p.onInk)
                        : null,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: InkWell(
              onTap: () => _rename(a),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(name, style: LedgerTokens.strong(p.ink)),
                          const SizedBox(height: 2),
                          Text(_sub(s, a), style: LedgerTokens.small(p.ink3)),
                        ],
                      ),
                    ),
                    const SizedBox(width: LedgerTokens.space12),
                    Text(
                      balance,
                      style: LedgerTokens.strong(ticked ? p.ink : p.ink3),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _cashField(LedgerPalette p, AppStrings s) {
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: p.surface,
        border: Border.all(color: p.ink),
        borderRadius: BorderRadius.circular(LedgerTokens.radiusControl),
      ),
      child: MergeSemantics(
        child: Row(
        children: [
          Text(s.t('found_cash_label'), style: LedgerTokens.body(p.ink2)),
          const SizedBox(width: LedgerTokens.space12),
          Expanded(
            child: TextField(
              controller: _cash,
              textAlign: TextAlign.right,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              style: LedgerTokens.body(p.ink),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                hintText:
                    '${_store.primaryPack.showSign}${LedgerFormat.digits('0.00', bangla: s.isBangla)}',
                hintStyle: LedgerTokens.body(p.ink3),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
        ],
        ),
      ),
    );
  }
}
