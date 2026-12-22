import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../data/models.dart';
import '../ledger/dues.dart';
import '../ledger/totals.dart';
import '../widgets/parts.dart';

/// Screen 11: People & open dues.
class PeopleScreen extends StatelessWidget {
  final LedgerStore store;
  final ValueChanged<PersonActivity> onOpenPerson;
  final VoidCallback onOpenComingUp;

  const PeopleScreen({
    super.key,
    required this.store,
    required this.onOpenPerson,
    required this.onOpenComingUp,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = store.strings;
    final pack = store.primaryPack;
    final bn = s.isBangla;
    final hidden = store.hideAmounts;

    final creditOwed = <String, int>{};
    for (final a in store.activeAccounts) {
      if (a.type == AccountType.credit && a.currency == pack.currency) {
        final owed = store.accountBalanceMinor(a);
        if (owed > 0) creditOwed[a.name] = owed;
      }
    }

    final dues = DuesEngine.compute(
      entries: store.entries
          .map((e) => EntryRecord(
                id: e.id!,
                kind: e.kind,
                amountMinor: e.amountMinor,
                feeMinor: e.feeMinor,
                currency: e.currency,
                accountId: e.accountId,
                toAccountId: e.toAccountId,
                personId: e.personId,
                party: e.party,
                category: e.category,
                occurredAtMs: e.occurredAt,
                source: e.source,
              ))
          .toList(),
      people: store.people
          .map((pr) => PersonRecord(id: pr.id!, name: pr.name, number: pr.number))
          .toList(),
      currency: pack.currency,
      now: store.now,
      creditProviderOwedMinor: creditOwed,
    );

    final netLabel = dues.netMinor >= 0 ? s.t('owed_to_you') : s.t('you_owe_net');
    final splitNet = LedgerFormat.splitMoney(
      dues.netMinor.abs(),
      pack: pack,
      showSign: true,
      banglaDigits: bn,
      hidden: hidden,
    );

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(LedgerTokens.sidePadding),
        children: [
          Row(
            children: [
              Expanded(child: Text(s.t('tab_people'), style: LedgerTokens.title(p.ink))),
              LedgerChip(
                label: s.t('coming_up'),
                selected: false,
                onTap: onOpenComingUp,
              ),
            ],
          ),
          const SizedBox(height: LedgerTokens.space16),
          Text(netLabel, style: LedgerTokens.small(p.ink2)),
          const SizedBox(height: 4),
          SplitMoneyText(
            prefix: splitNet.prefix,
            whole: splitNet.whole,
            decimal: splitNet.decimal,
            style: LedgerTokens.total(p.ink),
          ),

          if (dues.openDues.isNotEmpty) ...[
            const SizedBox(height: LedgerTokens.space20),
            SectionHead(title: s.t('open_dues')),
            for (final d in dues.openDues)
              EntryRow(
                title: d.party,
                subtitle: d.isProvider
                    ? s.t('you_owe')
                    : '${d.isOwedToYou ? s.t('owed_to_you') : s.t('you_owe')} · ${d.ageDays} days',
                amountText: LedgerFormat.money(
                  d.amountMinor,
                  pack: pack,
                  plusForPositive: d.isOwedToYou,
                  banglaDigits: bn,
                  hidden: hidden,
                ),
                type: d.isOwedToYou ? EntryRowType.inFlow : EntryRowType.outFlow,
                onTap: () {
                  final match = dues.everyone.cast<PersonActivity?>().firstWhere(
                        (e) => e?.name == d.party,
                        orElse: () => PersonActivity(
                          personId: d.personId,
                          name: d.party,
                          number: d.number,
                          youPaidMinor: 0,
                          youGotMinor: 0,
                          openOwedToYouMinor: d.isOwedToYou ? d.amountMinor : 0,
                          openYouOweMinor: d.isOwedToYou ? 0 : d.amountMinor,
                        ),
                      );
                  if (match != null) onOpenPerson(match);
                },
              ),
          ],

          if (dues.everyone.isNotEmpty) ...[
            const SizedBox(height: LedgerTokens.space20),
            SectionHead(title: s.t('everyone')),
            for (final person in dues.everyone)
              EntryRow(
                title: person.name,
                subtitle:
                    '${s.t('you_paid')} ${LedgerFormat.money(person.youPaidMinor, pack: pack, banglaDigits: bn, hidden: hidden)} · ${s.t('you_got')} ${LedgerFormat.money(person.youGotMinor, pack: pack, banglaDigits: bn, hidden: hidden)}',
                amountText: LedgerFormat.money(
                  person.totalVolumeMinor,
                  pack: pack,
                  banglaDigits: bn,
                  hidden: hidden,
                ),
                type: EntryRowType.moved,
                onTap: () => onOpenPerson(person),
              ),
          ],
        ],
      ),
    );
  }
}
