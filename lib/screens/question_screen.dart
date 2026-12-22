import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/review_item.dart';
import '../app/strings.dart';
import '../app/tokens.dart';
import '../ledger/questions.dart';
import '../widgets/parts.dart';

/// Opens the phone's share sheet with a text the user sends themself. The
/// app sends nothing.
Future<void> _shareText(String text) async {
  try {
    await SharePlus.instance.share(ShareParams(text: text));
  } catch (_) {
    // No share sheet on this device. The answer is kept all the same.
  }
}

String _when(DateTime? at, String fallback, AppStrings s) {
  if (at == null) return fallback;
  final bn = s.isBangla;
  return '${LedgerFormat.dayDate(at, bangla: bn)}, '
      '${LedgerFormat.time12h(at, bangla: bn)}';
}

/// Builds the screen for one "worth a look" question from what the store
/// knows about it. Returns null when the question no longer has its entry.
Widget? questionScreenFor({
  required LedgerStore store,
  required QuestionView view,
  required int index,
  required int totalCount,
  required VoidCallback onFine,
  required VoidCallback onActed,
  VoidCallback? onLater,
}) {
  final s = store.strings;
  final bn = s.isBangla;
  final provider = view.account?.name ?? view.entry.party ?? '';
  DateTime at(int ms) => DateTime.fromMillisecondsSinceEpoch(ms);

  final twice = view.paidTwice;
  if (twice != null && view.other != null) {
    final first = view.other!;
    final second = view.entry;
    return PaidTwiceQuestionScreen(
      store: store,
      providerName: provider,
      party: twice.party,
      amountMinor: twice.amountMinor,
      minutesApart: twice.minutesApart,
      firstTimeLabel: '',
      firstTime: at(first.occurredAt),
      firstReference: first.reference ?? '',
      firstMessageBody: view.otherMessage?.body ?? '',
      firstSender: view.otherMessage?.sender,
      firstBalanceMinor: view.otherMessage?.statedBalanceMinor,
      secondTimeLabel: '',
      secondTime: at(second.occurredAt),
      secondReference: second.reference ?? '',
      secondMessageBody: view.entryMessage?.body ?? '',
      secondSender: view.entryMessage?.sender,
      secondBalanceMinor: view.entryMessage?.statedBalanceMinor,
      index: index,
      totalCount: totalCount,
      onTwoPayments: onFine,
      onByMistake: onActed,
      onLater: onLater,
      popWhenAnswered: false,
    );
  }

  final charge = view.chargeHigher;
  if (charge != null) {
    return ChargeHigherQuestionScreen(
      store: store,
      providerName: provider,
      finding: charge,
      reference: view.entry.reference ?? '',
      timeLabel: _when(at(view.entry.occurredAt), '', s),
      isCashOut: view.entry.kind == 'move',
      index: index,
      totalCount: totalCount,
      onFine: onFine,
      onWriteProvider: onActed,
      onLater: onLater,
      popWhenAnswered: false,
    );
  }

  final price = view.priceChanged;
  if (price != null) {
    final rows = view.history.length > 6
        ? view.history.sublist(view.history.length - 6)
        : view.history;
    return PriceChangedQuestionScreen(
      store: store,
      finding: price,
      history: [
        for (final e in rows)
          (
            label: LedgerFormat.monthYear(at(e.occurredAt), bangla: bn),
            amountMinor: e.amountMinor,
          ),
      ],
      index: index,
      totalCount: totalCount,
      onFine: onFine,
      onStopExpecting: onActed,
      onLater: onLater,
      popWhenAnswered: false,
    );
  }
  return null;
}

/// Screen 30: Paid twice, a "worth a look" item in Review.
class PaidTwiceQuestionScreen extends StatelessWidget {
  final LedgerStore store;
  final String providerName;
  final String party;
  final int amountMinor;
  final int minutesApart;
  final String firstTimeLabel;
  final DateTime? firstTime;
  final String firstReference;
  final String firstMessageBody;
  final String? firstSender;
  final int? firstBalanceMinor;
  final String secondTimeLabel;
  final DateTime? secondTime;
  final String secondReference;
  final String secondMessageBody;
  final String? secondSender;
  final int? secondBalanceMinor;
  final int index;
  final int totalCount;
  final VoidCallback? onTwoPayments;
  final VoidCallback? onByMistake;
  final VoidCallback? onLater;
  final bool popWhenAnswered;

  const PaidTwiceQuestionScreen({
    super.key,
    required this.store,
    required this.providerName,
    required this.party,
    required this.amountMinor,
    required this.minutesApart,
    required this.firstTimeLabel,
    this.firstTime,
    required this.firstReference,
    required this.firstMessageBody,
    this.firstSender,
    this.firstBalanceMinor,
    required this.secondTimeLabel,
    this.secondTime,
    required this.secondReference,
    required this.secondMessageBody,
    this.secondSender,
    this.secondBalanceMinor,
    this.index = 1,
    this.totalCount = 1,
    this.onTwoPayments,
    this.onByMistake,
    this.onLater,
    this.popWhenAnswered = true,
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
    // As the messages write them, so that they can be picked out in bold.
    String plain(int minor) => LedgerFormat.money(minor, pack: pack);
    final firstWhen = _when(firstTime, firstTimeLabel, s);
    final secondWhen = _when(secondTime, secondTimeLabel, s);

    return Scaffold(
      appBar: LedgerCloseBar(
        title: s.t('review'),
        closeLabel: s.t('close'),
        trailing: s.format('review_of', {
          'index': LedgerFormat.digits('$index', bangla: s.isBangla),
          'total': LedgerFormat.digits('$totalCount', bangla: s.isBangla),
        }),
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
            s.format('paid_twice_title', {'party': party}),
            style: LedgerTokens.title(p.ink),
          ),
          const SizedBox(height: LedgerTokens.space8),
          Text(
            s.format('paid_twice_body', {
              'amount': amtStr,
              'gap': s.minutes(minutesApart),
              'account': providerName,
            }),
            style: LedgerTokens.small(p.ink2),
          ),
          const SizedBox(height: LedgerTokens.space12),
          MessagePanel(
            sender: firstSender ?? providerName,
            timeText: firstWhen,
            body: firstMessageBody,
            highlightTerms: [
              plain(amountMinor),
              party,
              if (firstBalanceMinor != null) plain(firstBalanceMinor!),
              firstReference,
            ],
          ),
          const SizedBox(height: LedgerTokens.space8),
          MessagePanel(
            sender: secondSender ?? providerName,
            timeText: secondWhen,
            body: secondMessageBody,
            highlightTerms: [
              plain(amountMinor),
              party,
              if (secondBalanceMinor != null) plain(secondBalanceMinor!),
              secondReference,
            ],
          ),
          const SizedBox(height: LedgerTokens.space12),
          Text(
            s.format('paid_twice_note', {'account': providerName}),
            style: LedgerTokens.small(p.ink2),
          ),
        ],
      ),
      bottomNavigationBar: BottomActions(
        quietLabel: s.t('no_two_payments'),
        onQuiet: () {
          onTwoPayments?.call();
          if (popWhenAnswered) Navigator.of(context).maybePop(false);
        },
        primaryLabel: s.t('yes_by_mistake'),
        onPrimary: () async {
          final text = s.format('provider_paid_twice_text', {
            'provider': providerName,
            'amount': amtStr,
            'party': party,
            'ref1': firstReference,
            'time1': firstWhen,
            'ref2': secondReference,
            'time2': secondWhen,
          });
          final navigator = Navigator.of(context);
          onByMistake?.call();
          await _shareText(text);
          if (popWhenAnswered) navigator.maybePop(true);
        },
      ),
    );
  }
}

/// Not drawn: a charge above the usual one, laid out as screen 30.
class ChargeHigherQuestionScreen extends StatelessWidget {
  final LedgerStore store;
  final String providerName;
  final ChargeHigherFinding finding;
  final String reference;
  final String timeLabel;
  final bool isCashOut;
  final int index;
  final int totalCount;
  final VoidCallback? onFine;
  final VoidCallback? onWriteProvider;
  final VoidCallback? onLater;
  final bool popWhenAnswered;

  const ChargeHigherQuestionScreen({
    super.key,
    required this.store,
    required this.providerName,
    required this.finding,
    required this.reference,
    required this.timeLabel,
    this.isCashOut = true,
    this.index = 1,
    this.totalCount = 1,
    this.onFine,
    this.onWriteProvider,
    this.onLater,
    this.popWhenAnswered = true,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = store.strings;
    final pack = store.primaryPack;
    String fmt(int m) =>
        LedgerFormat.money(m, pack: pack, banglaDigits: s.isBangla);

    return Scaffold(
      appBar: LedgerCloseBar(
        title: s.t('review'),
        closeLabel: s.t('close'),
        trailing: s.format('review_of', {
          'index': LedgerFormat.digits('$index', bangla: s.isBangla),
          'total': LedgerFormat.digits('$totalCount', bangla: s.isBangla),
        }),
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
            s.t(isCashOut ? 'charge_higher_title' : 'charge_higher_title_other'),
            style: LedgerTokens.title(p.ink),
          ),
          const SizedBox(height: LedgerTokens.space12),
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
              children: [
                _KvRow(s.t('this_charge'), fmt(finding.thisFeeMinor)),
                _KvRow(
                  s.format('usual_for', {'amount': fmt(finding.amountMinor)}),
                  fmt(finding.usualFeeMinor),
                ),
                _KvRow(
                  s.t('more_than_usual'),
                  fmt(finding.moreThanUsualMinor),
                  valueColor: p.alert,
                  last: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: LedgerTokens.space12),
          Text(
            s.format('charge_higher_note', {'account': providerName}),
            style: LedgerTokens.small(p.ink2),
          ),
        ],
      ),
      bottomNavigationBar: BottomActions(
        quietLabel: s.t('it_is_fine'),
        onQuiet: () {
          onFine?.call();
          if (popWhenAnswered) Navigator.of(context).maybePop(false);
        },
        primaryLabel: s.t('write_to_provider'),
        onPrimary: () async {
          final text = s.format('provider_charge_text', {
            'provider': providerName,
            'amount': fmt(finding.amountMinor),
            'charge': fmt(finding.thisFeeMinor),
            'ref': reference,
            'time': timeLabel,
          });
          final navigator = Navigator.of(context);
          onWriteProvider?.call();
          await _shareText(text);
          if (popWhenAnswered) navigator.maybePop(true);
        },
      ),
    );
  }
}

/// Not drawn: a repeating bill that changed its price, laid out as screen 30.
class PriceChangedQuestionScreen extends StatelessWidget {
  final LedgerStore store;
  final PriceChangedFinding finding;
  final List<({String label, int amountMinor})> history;
  final int index;
  final int totalCount;
  final VoidCallback? onFine;
  final VoidCallback? onStopExpecting;
  final VoidCallback? onLater;
  final bool popWhenAnswered;

  const PriceChangedQuestionScreen({
    super.key,
    required this.store,
    required this.finding,
    required this.history,
    this.index = 1,
    this.totalCount = 1,
    this.onFine,
    this.onStopExpecting,
    this.onLater,
    this.popWhenAnswered = true,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = store.strings;
    final pack = store.primaryPack;
    String fmt(int m) =>
        LedgerFormat.money(m, pack: pack, banglaDigits: s.isBangla);
    final rows = history.length > 6
        ? history.sublist(history.length - 6)
        : history;
    final maxAmt =
        rows.fold<int>(1, (m, r) => r.amountMinor > m ? r.amountMinor : m);

    return Scaffold(
      appBar: LedgerCloseBar(
        title: s.t('review'),
        closeLabel: s.t('close'),
        trailing: s.format('review_of', {
          'index': LedgerFormat.digits('$index', bangla: s.isBangla),
          'total': LedgerFormat.digits('$totalCount', bangla: s.isBangla),
        }),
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
            s.format('price_changed_title', {
              'party': finding.party,
              'was': fmt(finding.wasMinor),
              'now': fmt(finding.nowMinor),
            }),
            style: LedgerTokens.title(p.ink),
          ),
          const SizedBox(height: LedgerTokens.space8),
          Text(
            s.format('price_changed_note', {
              'count': LedgerFormat.digits(
                '${finding.months}',
                bangla: s.isBangla,
              ),
            }),
            style: LedgerTokens.small(p.ink2),
          ),
          const SizedBox(height: LedgerTokens.space12),
          for (final h in rows)
            SizeBarRow(
              label: h.label,
              // A share of the widest bar, for drawing only.
              fraction: h.amountMinor / maxAmt,
              amountText: fmt(h.amountMinor),
            ),
        ],
      ),
      bottomNavigationBar: BottomActions(
        quietLabel: s.t('it_is_fine'),
        onQuiet: () {
          onFine?.call();
          if (popWhenAnswered) Navigator.of(context).maybePop(false);
        },
        primaryLabel: s.t('stop_expecting_it'),
        onPrimary: () {
          onStopExpecting?.call();
          if (popWhenAnswered) Navigator.of(context).maybePop(true);
        },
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
            style: LedgerTokens.strong(valueColor ?? p.ink).copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
