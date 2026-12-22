import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../ledger/questions.dart';
import '../widgets/parts.dart';

/// Screen 30: Paid twice (a "Worth a look" Review question), plus its two
/// undrawn siblings: Charge higher and Price changed (per 05-design.md).
class PaidTwiceQuestionScreen extends StatelessWidget {
  final LedgerStore store;
  final String providerName;
  final String party;
  final int amountMinor;
  final int minutesApart;
  final String firstTimeLabel;
  final String firstReference;
  final String firstMessageBody;
  final String secondTimeLabel;
  final String secondReference;
  final String secondMessageBody;
  final int index;
  final int totalCount;
  final VoidCallback? onTwoPayments;
  final VoidCallback? onByMistake;

  const PaidTwiceQuestionScreen({
    super.key,
    required this.store,
    required this.providerName,
    required this.party,
    required this.amountMinor,
    required this.minutesApart,
    required this.firstTimeLabel,
    required this.firstReference,
    required this.firstMessageBody,
    required this.secondTimeLabel,
    required this.secondReference,
    required this.secondMessageBody,
    this.index = 1,
    this.totalCount = 1,
    this.onTwoPayments,
    this.onByMistake,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = store.strings;
    final pack = store.primaryPack;
    final amtStr = LedgerFormat.money(
      amountMinor,
      pack: pack,
      banglaDigits: s.isBangla,
    );

    final minsText = minutesApart == 1 ? 'one minute' : '$minutesApart minutes';

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Close',
          icon: Icon(Icons.close, color: p.ink),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(s.t('review'), style: LedgerTokens.title(p.ink)),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: LedgerTokens.space20),
            child: Center(
              child: Text(
                '$index of $totalCount',
                style: LedgerTokens.small(p.ink2),
              ),
            ),
          ),
        ],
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
            'Did you pay $party twice?',
            style: LedgerTokens.title(p.ink),
          ),
          const SizedBox(height: LedgerTokens.space8),
          Text(
            'Two payments of $amtStr, $minsText apart. Both left your $providerName.',
            style: LedgerTokens.body(p.ink2),
          ),
          const SizedBox(height: LedgerTokens.space16),
          _MessageBox(timeLabel: firstTimeLabel, body: firstMessageBody),
          const SizedBox(height: LedgerTokens.space12),
          _MessageBox(timeLabel: secondTimeLabel, body: secondMessageBody),
          const SizedBox(height: LedgerTokens.space16),
          Text(
            'If it was a mistake, the app writes the message to $providerName and you send it. The app sends nothing itself.',
            style: LedgerTokens.small(p.ink2),
          ),
          const SizedBox(height: LedgerTokens.space20),
          Row(
            children: [
              Expanded(
                child: LedgerButton(
                  label: s.t('no_two_payments'),
                  kind: LedgerButtonKind.quiet,
                  expand: true,
                  onPressed: () {
                    onTwoPayments?.call();
                    Navigator.of(context).maybePop(false);
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: LedgerButton(
                  label: s.t('yes_by_mistake'),
                  expand: true,
                  onPressed: () async {
                    final msg = QuestionEngine.buildPaidTwiceProviderMessage(
                      providerName: providerName,
                      party: party,
                      formattedAmount: amtStr,
                      firstReference: firstReference,
                      firstTime: firstTimeLabel,
                      secondReference: secondReference,
                      secondTime: secondTimeLabel,
                    );
                    onByMistake?.call();
                    try {
                      await SharePlus.instance.share(ShareParams(text: msg));
                    } catch (_) {}
                    if (context.mounted) Navigator.of(context).maybePop(true);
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

/// Undrawn sibling 1: Charge higher than usual (built from shared parts per 05-design.md).
class ChargeHigherQuestionScreen extends StatelessWidget {
  final LedgerStore store;
  final String providerName;
  final ChargeHigherFinding finding;
  final String reference;
  final String timeLabel;
  final VoidCallback? onFine;
  final VoidCallback? onWriteProvider;

  const ChargeHigherQuestionScreen({
    super.key,
    required this.store,
    required this.providerName,
    required this.finding,
    required this.reference,
    required this.timeLabel,
    this.onFine,
    this.onWriteProvider,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = store.strings;
    final pack = store.primaryPack;
    String fmt(int m) => LedgerFormat.money(m, pack: pack, banglaDigits: s.isBangla);

    return Scaffold(
      appBar: AppBar(title: Text(s.t('review'), style: LedgerTokens.title(p.ink))),
      body: ListView(
        padding: const EdgeInsets.all(LedgerTokens.space20),
        children: [
          Text(
            'This cash out cost more than usual',
            style: LedgerTokens.title(p.ink),
          ),
          const SizedBox(height: LedgerTokens.space16),
          Container(
            padding: const EdgeInsets.all(LedgerTokens.space16),
            decoration: BoxDecoration(
              color: p.surface,
              border: Border.all(color: p.lineStrong),
              borderRadius: BorderRadius.circular(LedgerTokens.radiusPanel),
            ),
            child: Column(
              children: [
                _KvRow('This charge', fmt(finding.thisFeeMinor)),
                _KvRow(
                  'Usual for ${fmt(finding.amountMinor)}',
                  fmt(finding.usualFeeMinor),
                ),
                _KvRow(
                  'More than usual',
                  fmt(finding.moreThanUsualMinor),
                  valueColor: p.alert,
                  last: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: LedgerTokens.space20),
          Row(
            children: [
              Expanded(
                child: LedgerButton(
                  label: s.t('it_is_fine'),
                  kind: LedgerButtonKind.quiet,
                  expand: true,
                  onPressed: () {
                    onFine?.call();
                    Navigator.of(context).maybePop(false);
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: LedgerButton(
                  label: s.t('write_to_provider'),
                  expand: true,
                  onPressed: () async {
                    final text = QuestionEngine.buildChargeHigherProviderMessage(
                      providerName: providerName,
                      formattedAmount: fmt(finding.amountMinor),
                      formattedCharge: fmt(finding.thisFeeMinor),
                      reference: reference,
                      time: timeLabel,
                    );
                    onWriteProvider?.call();
                    try {
                      await SharePlus.instance.share(ShareParams(text: text));
                    } catch (_) {}
                    if (context.mounted) Navigator.of(context).maybePop(true);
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

/// Undrawn sibling 2: Repeating bill price changed (built from shared parts per 05-design.md).
class PriceChangedQuestionScreen extends StatelessWidget {
  final LedgerStore store;
  final PriceChangedFinding finding;
  final List<({String label, int amountMinor})> history;
  final VoidCallback? onFine;
  final VoidCallback? onStopExpecting;

  const PriceChangedQuestionScreen({
    super.key,
    required this.store,
    required this.finding,
    required this.history,
    this.onFine,
    this.onStopExpecting,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = store.strings;
    final pack = store.primaryPack;
    String fmt(int m) => LedgerFormat.money(m, pack: pack, banglaDigits: s.isBangla);
    final maxAmt = history.fold<int>(1, (m, r) => r.amountMinor > m ? r.amountMinor : m);

    return Scaffold(
      appBar: AppBar(title: Text(s.t('review'), style: LedgerTokens.title(p.ink))),
      body: ListView(
        padding: const EdgeInsets.all(LedgerTokens.space20),
        children: [
          Text(
            '${finding.party} went from ${fmt(finding.wasMinor)} to ${fmt(finding.nowMinor)}',
            style: LedgerTokens.title(p.ink),
          ),
          const SizedBox(height: LedgerTokens.space16),
          for (final h in history.take(6))
            SizeBarRow(
              label: h.label,
              fraction: h.amountMinor / maxAmt,
              amountText: fmt(h.amountMinor),
            ),
          const SizedBox(height: LedgerTokens.space20),
          Row(
            children: [
              Expanded(
                child: LedgerButton(
                  label: s.t('it_is_fine'),
                  kind: LedgerButtonKind.quiet,
                  expand: true,
                  onPressed: () {
                    onFine?.call();
                    Navigator.of(context).maybePop(false);
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: LedgerButton(
                  label: s.t('stop_expecting_it'),
                  expand: true,
                  onPressed: () {
                    onStopExpecting?.call();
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

class _MessageBox extends StatelessWidget {
  final String timeLabel;
  final String body;
  const _MessageBox({required this.timeLabel, required this.body});

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(LedgerTokens.space16),
      decoration: BoxDecoration(
        color: p.sunken,
        borderRadius: BorderRadius.circular(LedgerTokens.radiusPanel),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(timeLabel, style: LedgerTokens.label(p.ink3)),
          const SizedBox(height: 6),
          Text(body, style: LedgerTokens.small(p.ink)),
        ],
      ),
    );
  }
}

class _KvRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final bool last;
  const _KvRow(this.label, this.value, {this.valueColor, this.last = false});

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
          Text(value, style: LedgerTokens.strong(valueColor ?? p.ink)),
        ],
      ),
    );
  }
}
