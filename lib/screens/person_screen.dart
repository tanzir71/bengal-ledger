import 'package:flutter/material.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../data/models.dart';
import '../ledger/dues.dart';
import '../widgets/parts.dart';

/// Screen 12: Person detail (open dues, history, and "Write a reminder" copy).
class PersonScreen extends StatelessWidget {
  final LedgerStore store;
  final PersonActivity person;
  final ValueChanged<LedgerEntry> onOpenEntry;

  const PersonScreen({
    super.key,
    required this.store,
    required this.person,
    required this.onOpenEntry,
  });

  String buildReminderText() {
    final pack = store.primaryPack;
    final amt = LedgerFormat.money(person.openOwedToYouMinor, pack: pack);
    final matching = _matchingEntries();
    final lent = matching.where((e) => e.kind == EntryKind.lent).toList();
    final dateStr = lent.isNotEmpty
        ? _longDate(DateTime.fromMillisecondsSinceEpoch(lent.first.occurredAt))
        : _longDate(store.now);
    return 'Hi ${person.name}, a reminder about the $amt ${pack.currency == 'BDT' ? 'taka' : pack.currency} from $dateStr.';
  }

  List<LedgerEntry> _matchingEntries() {
    final lowerName = person.name.toLowerCase();
    return store.entries.where((e) {
      if (person.personId != null && e.personId == person.personId) return true;
      final p = (e.party ?? '').trim().toLowerCase();
      if (p == lowerName) return true;
      if (person.number != null && p == person.number!.toLowerCase()) return true;
      return false;
    }).toList();
  }

  String _longDate(DateTime dt) =>
      '${dt.day} ${LedgerFormat.monthFull(dt.month)}';

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = store.strings;
    final pack = store.primaryPack;
    final bn = s.isBangla;
    final hidden = store.hideAmounts;
    final history = _matchingEntries();
    final hasOwed = person.openOwedToYouMinor > 0;
    final hasOwe = person.openYouOweMinor > 0;
    final openAmt = hasOwed ? person.openOwedToYouMinor : person.openYouOweMinor;

    return Scaffold(
      appBar: AppBar(title: Text(person.name)),
      body: ListView(
        padding: const EdgeInsets.all(LedgerTokens.sidePadding),
        children: [
          if (person.number != null)
            Text(person.number!, style: LedgerTokens.small(p.ink3)),
          if (hasOwed || hasOwe) ...[
            const SizedBox(height: 8),
            Text(
              hasOwed ? s.t('owed_to_you') : s.t('you_owe'),
              style: LedgerTokens.small(p.ink2),
            ),
            const SizedBox(height: 4),
            Text(
              LedgerFormat.money(
                openAmt,
                pack: pack,
                showSign: true,
                banglaDigits: bn,
                hidden: hidden,
              ),
              style: LedgerTokens.total(p.ink),
            ),
            if (hasOwed) ...[
              const SizedBox(height: LedgerTokens.space12),
              LedgerButton(
                label: s.t('write_reminder'),
                kind: LedgerButtonKind.quiet,
                onPressed: () {
                  final text = buildReminderText();
                  showDialog<void>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text(s.t('write_reminder')),
                      content: SelectableText(text),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: Text(s.t('cancel')),
                        ),
                      ],
                    ),
                  );
                },
                expand: true,
              ),
            ],
          ],
          const SizedBox(height: LedgerTokens.space20),
          SectionHead(title: s.t('tab_entries')),
          for (final e in history)
            EntryRow(
              title: e.party ?? e.kind,
              subtitle: LedgerFormat.dayDate(
                DateTime.fromMillisecondsSinceEpoch(e.occurredAt),
                bangla: bn,
              ),
              amountText: LedgerFormat.money(
                e.amountMinor,
                pack: pack,
                plusForPositive:
                    e.kind == EntryKind.income || e.kind == EntryKind.paidBack,
                banglaDigits: bn,
                hidden: hidden,
              ),
              type: (e.kind == EntryKind.income || e.kind == EntryKind.paidBack)
                  ? EntryRowType.inFlow
                  : EntryRowType.outFlow,
              onTap: () => onOpenEntry(e),
            ),
        ],
      ),
    );
  }
}
