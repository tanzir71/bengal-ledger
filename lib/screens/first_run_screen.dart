import 'package:flutter/material.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../widgets/parts.dart';

/// Screen 01: First run.
class FirstRunScreen extends StatelessWidget {
  final LedgerStore store;
  final VoidCallback onAllowSms;
  final VoidCallback onCashOnly;
  final VoidCallback? onInspectPermissions;

  const FirstRunScreen({
    super.key,
    required this.store,
    required this.onAllowSms,
    required this.onCashOnly,
    this.onInspectPermissions,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = store.strings;

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(LedgerTokens.sidePadding),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const BrandMark(size: 36),
                LedgerChip(
                  label: store.lang == 'bn' ? 'English' : 'বাংলা',
                  selected: false,
                  onTap: () => store.setLanguage(store.lang == 'bn' ? 'en' : 'bn'),
                ),
              ],
            ),
            const SizedBox(height: LedgerTokens.space28),
            Text(s.t('app_name'), style: LedgerTokens.title(p.ink)),
            const SizedBox(height: LedgerTokens.space8),
            Text(s.t('first_run_tagline'), style: LedgerTokens.body(p.ink2)),
            const SizedBox(height: LedgerTokens.space28),
            _factRow(p, s.t('first_run_reads'), s.t('first_run_reads_val')),
            _factRow(p, s.t('first_run_skips'), s.t('first_run_skips_val')),
            _factRow(
              p,
              s.t('first_run_sends'),
              s.t('first_run_sends_val'),
              onTap: onInspectPermissions,
            ),
            const SizedBox(height: LedgerTokens.space28),
            LedgerButton(
              label: s.t('first_run_allow_sms'),
              onPressed: onAllowSms,
              expand: true,
            ),
            const SizedBox(height: LedgerTokens.space12),
            LedgerButton(
              label: s.t('first_run_cash_only'),
              kind: LedgerButtonKind.quiet,
              onPressed: onCashOnly,
              expand: true,
            ),
          ],
        ),
      ),
    );
  }

  Widget _factRow(
    LedgerPalette p,
    String title,
    String value, {
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p.line)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 84,
              child: Text(title, style: LedgerTokens.strong(p.ink)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(value, style: LedgerTokens.body(p.ink2)),
            ),
          ],
        ),
      ),
    );
  }
}
