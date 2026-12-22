import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../ledger/not_confirmed.dart';
import '../widgets/parts.dart';

/// Screen 26: Not confirmed — explains why an incoming message is held with the
/// exact balance sum and optional phone-number sender warning. Never uses
/// forbidden words ("fake", "scam", "fraud").
class NotConfirmedScreen extends StatelessWidget {
  final LedgerStore store;
  final String accountName;
  final String party;
  final int amountMinor;
  final int lastBalanceMinor;
  final DateTime lastBalanceDate;
  final int shouldPrintMinor;
  final int printsMinor;
  final String sender;
  final String messageBody;
  final List<String> reasons;
  final VoidCallback? onNeverCame;
  final VoidCallback? onIsInBalance;

  const NotConfirmedScreen({
    super.key,
    required this.store,
    required this.accountName,
    required this.party,
    required this.amountMinor,
    required this.lastBalanceMinor,
    required this.lastBalanceDate,
    required this.shouldPrintMinor,
    required this.printsMinor,
    required this.sender,
    required this.messageBody,
    required this.reasons,
    this.onNeverCame,
    this.onIsInBalance,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = store.strings;
    final pack = store.primaryPack;
    final bn = s.isBangla;

    String fmt(int m, {bool plus = false}) => LedgerFormat.money(
          m,
          pack: pack,
          plusForPositive: plus,
          banglaDigits: bn,
        );

    final isPhoneSender =
        reasons.contains(NotConfirmedReason.senderIsPhoneNumber);
    final dateStr = LedgerFormat.shortDate(lastBalanceDate, bangla: bn);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Close',
          icon: Icon(Icons.close, color: p.ink),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(accountName, style: LedgerTokens.title(p.ink)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          LedgerTokens.space20,
          LedgerTokens.space8,
          LedgerTokens.space20,
          LedgerTokens.space28,
        ),
        children: [
          Text(
            '${fmt(amountMinor)} from $party is not confirmed',
            style: LedgerTokens.title(p.ink),
          ),
          const SizedBox(height: LedgerTokens.space8),
          Text(
            s.format('not_confirmed_body', {'account': accountName}),
            style: LedgerTokens.body(p.ink2),
          ),
          const SizedBox(height: LedgerTokens.space16),
          // Balance sum panel
          Container(
            padding: const EdgeInsets.all(LedgerTokens.space16),
            decoration: BoxDecoration(
              color: p.surface,
              border: Border.all(color: p.lineStrong),
              borderRadius: BorderRadius.circular(LedgerTokens.radiusPanel),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SumRow(
                  label: '$accountName balance, $dateStr',
                  value: fmt(lastBalanceMinor),
                  valueColor: p.ink,
                ),
                _SumRow(
                  label: 'This message adds',
                  value: fmt(amountMinor, plus: true),
                  valueColor: p.inColor,
                ),
                _SumRow(
                  label: 'So it should print',
                  value: fmt(shouldPrintMinor),
                  valueColor: p.ink,
                ),
                _SumRow(
                  label: 'It prints',
                  value: fmt(printsMinor),
                  valueColor: p.alert,
                  last: !isPhoneSender,
                ),
                if (isPhoneSender)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      s.format('not_confirmed_phone', {'account': accountName}),
                      style: LedgerTokens.smallStrong(p.alert),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: LedgerTokens.space16),
          // Original message panel
          Container(
            padding: const EdgeInsets.all(LedgerTokens.space16),
            decoration: BoxDecoration(
              color: p.sunken,
              borderRadius: BorderRadius.circular(LedgerTokens.radiusPanel),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(sender, style: LedgerTokens.label(p.ink3)),
                const SizedBox(height: 6),
                Text(messageBody, style: LedgerTokens.small(p.ink)),
              ],
            ),
          ),
          const SizedBox(height: LedgerTokens.space16),
          Text(
            'Open $accountName and look at your balance before you send anything back or hand over goods.',
            style: LedgerTokens.body(p.ink2),
          ),
          const SizedBox(height: LedgerTokens.space20),
          Row(
            children: [
              Expanded(
                child: LedgerButton(
                  label: s.t('it_never_came'),
                  kind: LedgerButtonKind.quiet,
                  expand: true,
                  onPressed: () {
                    onNeverCame?.call();
                    Navigator.of(context).maybePop(false);
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: LedgerButton(
                  label: s.t('it_is_in_balance'),
                  expand: true,
                  onPressed: () {
                    onIsInBalance?.call();
                    Navigator.of(context).maybePop(true);
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SumRow extends StatelessWidget {
  final String label;
  final String value;
  final Color valueColor;
  final bool last;

  const _SumRow({
    required this.label,
    required this.value,
    required this.valueColor,
    this.last = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: last ? null : Border(bottom: BorderSide(color: p.line)),
      ),
      child: Row(
        children: [
          Expanded(child: Text(label, style: LedgerTokens.small(p.ink2))),
          Text(value, style: LedgerTokens.strong(valueColor)),
        ],
      ),
    );
  }
}
