import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/review_item.dart';
import '../app/tokens.dart';
import '../ledger/not_confirmed.dart';
import '../widgets/parts.dart';

/// Screen 26: Not confirmed. Shows why money that a message says came in is
/// held, with the sum, and asks the user which it was.
class NotConfirmedScreen extends StatelessWidget {
  final LedgerStore store;
  final String accountName;
  final String party;
  final int amountMinor;
  final int lastBalanceMinor;
  final DateTime lastBalanceDate;

  /// Null when the message prints no balance.
  final int? shouldPrintMinor;
  final int? printsMinor;
  final String sender;
  final String messageBody;
  final DateTime? messageTime;
  final List<String> reasons;
  final VoidCallback? onNeverCame;
  final VoidCallback? onIsInBalance;

  /// Shown as a quiet action in the top bar when more items wait in Review.
  final VoidCallback? onLater;

  /// Review keeps the screen open and moves to its next item by itself.
  final bool popWhenAnswered;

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
    this.messageTime,
    required this.reasons,
    this.onNeverCame,
    this.onIsInBalance,
    this.onLater,
    this.popWhenAnswered = true,
  });

  factory NotConfirmedScreen.forHeld({
    Key? key,
    required LedgerStore store,
    required HeldMessageView view,
    VoidCallback? onNeverCame,
    VoidCallback? onIsInBalance,
    VoidCallback? onLater,
    bool popWhenAnswered = true,
  }) {
    return NotConfirmedScreen(
      key: key,
      store: store,
      accountName: view.account.name,
      party: view.party,
      amountMinor: view.amountMinor,
      lastBalanceMinor: view.balanceBeforeMinor,
      lastBalanceDate: view.balanceBeforeDate,
      shouldPrintMinor: view.shouldPrintMinor,
      printsMinor: view.printsMinor,
      sender: view.message.sender,
      messageBody: view.message.body,
      messageTime:
          DateTime.fromMillisecondsSinceEpoch(view.message.receivedAt),
      reasons: [
        if (view.senderIsPhoneNumber) NotConfirmedReason.senderIsPhoneNumber,
        if (view.balanceDoesNotFollow) NotConfirmedReason.balanceDoesNotFollow,
      ],
      onNeverCame: onNeverCame,
      onIsInBalance: onIsInBalance,
      onLater: onLater,
      popWhenAnswered: popWhenAnswered,
    );
  }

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
    final balanceOff =
        reasons.contains(NotConfirmedReason.balanceDoesNotFollow);
    final dateStr = LedgerFormat.shortDate(lastBalanceDate, bangla: bn);
    final timeText = messageTime == null
        ? ''
        : '${LedgerFormat.dayDate(messageTime!, bangla: bn)}, '
            '${LedgerFormat.time12h(messageTime!, bangla: bn)}';
    // The plain figures, as the message itself writes them.
    final highlights = <String>[
      LedgerFormat.money(amountMinor, pack: pack),
      if (printsMinor != null) LedgerFormat.money(printsMinor!, pack: pack),
    ];

    return Scaffold(
      appBar: LedgerCloseBar(
        title: accountName,
        closeLabel: s.t('close'),
        actionLabel: onLater == null ? null : s.t('later'),
        onAction: onLater,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          LedgerTokens.sidePadding,
          LedgerTokens.space8,
          LedgerTokens.sidePadding,
          LedgerTokens.space20,
        ),
        children: [
          Text(
            s.format('not_confirmed_title', {
              'amount': fmt(amountMinor),
              'party': party,
            }),
            style: LedgerTokens.title(p.ink),
          ),
          const SizedBox(height: LedgerTokens.space8),
          Text(
            s.format(
              balanceOff || !isPhoneSender
                  ? 'not_confirmed_body'
                  : 'not_confirmed_body_phone',
              {'account': accountName},
            ),
            style: LedgerTokens.small(p.ink2),
          ),
          const SizedBox(height: LedgerTokens.space16),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: LedgerTokens.space16,
              vertical: LedgerTokens.space4,
            ),
            decoration: BoxDecoration(
              color: p.surface,
              border: Border.all(color: p.line),
              borderRadius: BorderRadius.circular(LedgerTokens.radiusPanel),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SumRow(
                  label: s.format('account_balance_on', {
                    'account': accountName,
                    'date': dateStr,
                  }),
                  value: fmt(lastBalanceMinor),
                  valueColor: p.ink,
                ),
                _SumRow(
                  label: s.t('this_message_adds'),
                  value: fmt(amountMinor, plus: true),
                  valueColor: p.inColor,
                  last: printsMinor == null && !isPhoneSender,
                ),
                if (shouldPrintMinor != null && printsMinor != null) ...[
                  _SumRow(
                    label: s.t('so_it_should_print'),
                    value: fmt(shouldPrintMinor!),
                    valueColor: p.ink,
                  ),
                  _SumRow(
                    label: s.t('it_prints'),
                    value: fmt(printsMinor!),
                    valueColor: balanceOff ? p.alert : p.ink,
                    last: !isPhoneSender,
                  ),
                ],
                if (isPhoneSender)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      s.format('not_confirmed_phone', {'account': accountName}),
                      style: LedgerTokens.strong(p.alert),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: LedgerTokens.space12),
          MessagePanel(
            sender: sender,
            timeText: timeText,
            body: messageBody,
            highlightTerms: highlights,
          ),
          const SizedBox(height: LedgerTokens.space12),
          Text(
            s.format('not_confirmed_advice', {'account': accountName}),
            style: LedgerTokens.small(p.ink2),
          ),
        ],
      ),
      bottomNavigationBar: BottomActions(
        quietLabel: s.t('it_never_came'),
        onQuiet: () {
          onNeverCame?.call();
          if (popWhenAnswered) Navigator.of(context).maybePop(false);
        },
        primaryLabel: s.t('it_is_in_balance'),
        onPrimary: () {
          onIsInBalance?.call();
          if (popWhenAnswered) Navigator.of(context).maybePop(true);
        },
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
      constraints: const BoxConstraints(minHeight: 40),
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: last ? null : Border(bottom: BorderSide(color: p.line)),
      ),
      child: Row(
        children: [
          Expanded(child: Text(label, style: LedgerTokens.body(p.ink2))),
          const SizedBox(width: 12),
          Text(
            value,
            style: LedgerTokens.strong(valueColor).copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
