import 'package:flutter/material.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../data/models.dart';
import '../widgets/parts.dart';

/// Screen 03: What it found after initial inbox scan.
class WhatItFoundScreen extends StatefulWidget {
  final LedgerStore store;
  final int bookedCount;
  final int reviewCount;
  final int skippedCount;
  final VoidCallback onContinue;

  const WhatItFoundScreen({
    super.key,
    required this.store,
    required this.bookedCount,
    required this.reviewCount,
    required this.skippedCount,
    required this.onContinue,
  });

  @override
  State<WhatItFoundScreen> createState() => _WhatItFoundScreenState();
}

class _WhatItFoundScreenState extends State<WhatItFoundScreen> {
  final _cashController = TextEditingController();
  final Map<int, bool> _enabled = {};

  @override
  void initState() {
    super.initState();
    for (final a in widget.store.accounts) {
      if (a.type != AccountType.cash && a.id != null) {
        _enabled[a.id!] = a.state == AccountState.active;
      }
    }
  }

  @override
  void dispose() {
    _cashController.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    final repos = widget.store.repos;
    if (repos != null) {
      for (final e in _enabled.entries) {
        await repos.accounts.updateState(
          e.key,
          e.value ? AccountState.active : AccountState.notMine,
        );
      }
      final cashText = _cashController.text.trim();
      if (cashText.isNotEmpty) {
        final minor = MoneyMinor.tryParse(cashText);
        if (minor != null) {
          final cash =
              await repos.accounts.ensureCashAccount(widget.store.primaryPack.currency);
          await repos.accounts.updateOpening(
            cash.id!,
            minor,
            openingAt: widget.store.now.millisecondsSinceEpoch,
          );
        }
      }
      await widget.store.reload();
    }
    widget.onContinue();
  }

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = widget.store.strings;
    final maxCount = [
      widget.bookedCount,
      widget.reviewCount,
      widget.skippedCount,
      1,
    ].reduce((a, b) => a > b ? a : b);

    final nonCash = widget.store.accounts
        .where((a) => a.type != AccountType.cash)
        .toList();

    return Scaffold(
      appBar: AppBar(title: Text(s.t('found_title'))),
      body: ListView(
        padding: const EdgeInsets.all(LedgerTokens.sidePadding),
        children: [
          SizeBarRow(
            label: s.t('tab_ledger'),
            fraction: widget.bookedCount / maxCount,
            amountText: '${widget.bookedCount}',
            barColor: p.ink,
          ),
          SizeBarRow(
            label: s.t('review'),
            fraction: widget.reviewCount / maxCount,
            amountText: '${widget.reviewCount}',
            barColor: p.ink2,
          ),
          SizeBarRow(
            label: s.t('first_run_skips'),
            fraction: widget.skippedCount / maxCount,
            amountText: '${widget.skippedCount}',
            barColor: p.barMuted,
          ),
          const SizedBox(height: LedgerTokens.space20),
          SectionHead(title: s.t('accounts')),
          for (final a in nonCash)
            Container(
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: p.line)),
              ),
              child: CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                activeColor: p.ink,
                checkColor: p.onInk,
                title: Text(a.name, style: LedgerTokens.strong(p.ink)),
                subtitle: a.mask != a.name
                    ? Text(a.mask, style: LedgerTokens.small(p.ink3))
                    : null,
                value: _enabled[a.id!] ?? true,
                onChanged: (v) => setState(() => _enabled[a.id!] = v ?? true),
              ),
            ),
          const SizedBox(height: LedgerTokens.space20),
          Text(s.t('found_cash_label'), style: LedgerTokens.smallStrong(p.ink)),
          const SizedBox(height: LedgerTokens.space8),
          TextField(
            controller: _cashController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              prefixText: '${widget.store.primaryPack.showSign} ',
              hintText: '0.00',
            ),
          ),
          const SizedBox(height: LedgerTokens.space28),
          LedgerButton(
            label: s.t('found_continue'),
            onPressed: _finish,
            expand: true,
          ),
        ],
      ),
    );
  }
}
