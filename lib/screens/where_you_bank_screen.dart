import 'package:flutter/material.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../parsing/models.dart';
import '../parsing/packs/packs.dart';
import '../widgets/parts.dart';

/// Screen 24: Where you bank — country picker (A–Z), leftOut notes for the chosen
/// country, optional "Also read messages from" switches when opened from Settings.
class WhereYouBankScreen extends StatefulWidget {
  final LedgerStore store;
  final bool fromSettings;
  final VoidCallback? onContinue;

  const WhereYouBankScreen({
    super.key,
    required this.store,
    this.fromSettings = false,
    this.onContinue,
  });

  @override
  State<WhereYouBankScreen> createState() => _WhereYouBankScreenState();
}

class _WhereYouBankScreenState extends State<WhereYouBankScreen> {
  late String _selectedId;
  late Set<String> _extraPackIds;

  @override
  void initState() {
    super.initState();
    _selectedId = widget.store.primaryPack.id;
    _extraPackIds = widget.store.activePacks
        .map((p) => p.id)
        .where((id) => id != _selectedId)
        .toSet();
  }

  Future<void> _saveAndContinue() async {
    final chosen = PackRegistry.byId(_selectedId);
    final allActive = [
      chosen,
      for (final id in _extraPackIds)
        if (id != chosen.id) PackRegistry.byId(id),
    ];
    await widget.store.setPacks(primary: chosen, active: allActive);
    if (widget.onContinue != null) {
      widget.onContinue!();
    } else if (mounted) {
      Navigator.of(context).maybePop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = widget.store.strings;
    final packs = PackRegistry.all;
    final chosen = PackRegistry.byId(_selectedId);

    return Scaffold(
      appBar: AppBar(
        title: Text(s.t('country'), style: LedgerTokens.title(p.ink)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          LedgerTokens.space20,
          LedgerTokens.space8,
          LedgerTokens.space20,
          LedgerTokens.space28,
        ),
        children: [
          Text(s.t('where_you_bank_title'), style: LedgerTokens.title(p.ink)),
          const SizedBox(height: LedgerTokens.space8),
          Text(s.t('where_you_bank_sub'), style: LedgerTokens.body(p.ink2)),
          const SizedBox(height: LedgerTokens.space16),
          for (final CountryPack pack in packs)
            InkWell(
              onTap: () => setState(() {
                _selectedId = pack.id;
                _extraPackIds.remove(pack.id);
              }),
              child: Container(
                constraints: const BoxConstraints(minHeight: 56),
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: p.line)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${pack.country} (${pack.currency})',
                            style: LedgerTokens.strong(p.ink),
                          ),
                          const SizedBox(height: 2),
                          Text(pack.summary, style: LedgerTokens.small(p.ink2)),
                        ],
                      ),
                    ),
                    if (pack.id == _selectedId)
                      Icon(Icons.check, color: p.ink, size: 20),
                  ],
                ),
              ),
            ),
          const SizedBox(height: LedgerTokens.space20),
          Container(
            padding: const EdgeInsets.all(LedgerTokens.space16),
            decoration: BoxDecoration(
              color: p.surface,
              border: Border.all(color: p.line),
              borderRadius: BorderRadius.circular(LedgerTokens.radiusPanel),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'In ${chosen.country}',
                  style: LedgerTokens.strong(p.ink),
                ),
                const SizedBox(height: LedgerTokens.space8),
                for (int i = 0; i < chosen.leftOut.length; i++) ...[
                  Text(chosen.leftOut[i], style: LedgerTokens.small(p.ink2)),
                  if (i + 1 < chosen.leftOut.length)
                    const SizedBox(height: LedgerTokens.space8),
                ],
              ],
            ),
          ),
          if (widget.fromSettings) ...[
            const SizedBox(height: LedgerTokens.space20),
            SectionHead(title: s.t('also_read_from')),
            for (final pack in packs)
              if (pack.id != _selectedId)
                LedgerSwitchRow(
                  title: '${pack.country} (${pack.currency})',
                  subtitle: pack.summary,
                  value: _extraPackIds.contains(pack.id),
                  onChanged: (v) => setState(() {
                    if (v) {
                      _extraPackIds.add(pack.id);
                    } else {
                      _extraPackIds.remove(pack.id);
                    }
                  }),
                ),
          ],
          const SizedBox(height: LedgerTokens.space20),
          LedgerButton(
            label: s.t('continue_btn'),
            expand: true,
            onPressed: _saveAndContinue,
          ),
        ],
      ),
    );
  }
}
