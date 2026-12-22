import 'package:flutter/material.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../platform/sms_access.dart';
import '../widgets/parts.dart';
import 'sms_blocked_screen.dart';
import 'what_it_found_screen.dart';
import 'where_you_bank_screen.dart';

/// Screen 01: First run. The mark, one sentence, and three ruled facts.
class FirstRunScreen extends StatelessWidget {
  final LedgerStore store;
  final VoidCallback onAllowSms;
  final VoidCallback onCashOnly;

  /// Opens screen 28 from the "Sends" fact.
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
    final wallets = store.primaryPack.walletNames.take(2).join(', ');
    final reads = wallets.isEmpty
        ? s.t('first_run_reads_val_plain')
        : s.format('first_run_reads_val', {'wallets': wallets});

    return Scaffold(
      backgroundColor: p.canvas,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: LedgerTokens.sidePadding,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight),
                    child: IntrinsicHeight(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: LedgerTokens.space8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: LedgerChip(
                              label: store.lang == 'bn' ? 'English' : 'বাংলা',
                              selected: false,
                              onTap: () => store.setLanguage(
                                store.lang == 'bn' ? 'en' : 'bn',
                              ),
                            ),
                          ),
                          const Spacer(flex: 2),
                          const BrandMark(size: 56),
                          const SizedBox(height: LedgerTokens.space28),
                          Semantics(
                            header: true,
                            child: Text(
                              s.t('first_run_title'),
                              style: LedgerTokens.total(p.ink),
                            ),
                          ),
                          const SizedBox(height: LedgerTokens.space16),
                          Text(
                            s.t('first_run_tagline'),
                            style: LedgerTokens.body(p.ink2),
                          ),
                          const SizedBox(height: LedgerTokens.space28),
                          _fact(p, s.t('first_run_reads'), reads),
                          _fact(
                            p,
                            s.t('first_run_skips'),
                            s.t('first_run_skips_val'),
                          ),
                          _fact(
                            p,
                            s.t('first_run_sends'),
                            s.t('first_run_sends_val'),
                            onTap: onInspectPermissions,
                          ),
                          const Spacer(flex: 3),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                LedgerTokens.sidePadding,
                LedgerTokens.space8,
                LedgerTokens.sidePadding,
                LedgerTokens.space12,
              ),
              child: Column(
                children: [
                  LedgerButton(
                    label: s.t('first_run_allow_sms'),
                    onPressed: onAllowSms,
                    expand: true,
                  ),
                  LedgerButton(
                    label: s.t('first_run_cash_only'),
                    kind: LedgerButtonKind.plain,
                    onPressed: onCashOnly,
                    expand: true,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fact(
    LedgerPalette p,
    String title,
    String value, {
    VoidCallback? onTap,
  }) {
    return MergeSemantics(
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(vertical: LedgerTokens.space12),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: p.line)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 76,
                child: Text(title, style: LedgerTokens.body(p.ink3)),
              ),
              Expanded(
                child: Text(value, style: LedgerTokens.body(p.ink)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _Step { intro, country, blocked, found }

/// The way in on a new phone: 01, then 24, then Android's own question, then
/// 03 while the inbox is read. Screen 02 stands in when Android refuses SMS
/// for good. "Start with cash only" skips the question and the reading.
class FirstRunFlow extends StatefulWidget {
  final LedgerStore store;

  /// Opens screen 28.
  final VoidCallback? onOpenProof;
  final Future<void> Function()? onPasteMessage;
  final Future<void> Function()? onBringStatement;

  const FirstRunFlow({
    super.key,
    required this.store,
    this.onOpenProof,
    this.onPasteMessage,
    this.onBringStatement,
  });

  @override
  State<FirstRunFlow> createState() => _FirstRunFlowState();
}

class _FirstRunFlowState extends State<FirstRunFlow> {
  _Step _step = _Step.intro;
  bool _wantsSms = true;
  bool _busy = false;

  LedgerStore get _store => widget.store;

  void _go(_Step step) {
    if (mounted) setState(() => _step = step);
  }

  Future<void> _afterCountry() async {
    if (_busy) return;
    if (!_wantsSms) {
      await _store.finishFirstRun();
      return;
    }
    _busy = true;
    try {
      final answer = await _store.smsAccess.ask();
      switch (answer) {
        case SmsAccessState.granted:
          _startReading();
        case SmsAccessState.blockedForGood:
          _go(_Step.blocked);
        case SmsAccessState.denied:
          // Android can still ask. Back to the start, where the user can
          // try again or go on with cash only.
          _go(_Step.intro);
      }
    } finally {
      _busy = false;
    }
  }

  void _startReading() {
    _go(_Step.found);
    // Not awaited: screen 03 shows the counts while they climb.
    _store.readInbox();
  }

  /// Another way in, from screen 02. Once it has brought something, the
  /// ledger has begun and the first run is over.
  VoidCallback? _otherWay(Future<void> Function()? way) {
    if (way == null) return null;
    return () async {
      await way();
      if (_store.messages.isNotEmpty || _store.entries.isNotEmpty) {
        await _store.finishFirstRun();
      }
    };
  }

  @override
  Widget build(BuildContext context) {
    switch (_step) {
      case _Step.intro:
        return FirstRunScreen(
          store: _store,
          onAllowSms: () {
            _wantsSms = true;
            _go(_Step.country);
          },
          onCashOnly: () {
            _wantsSms = false;
            _go(_Step.country);
          },
          onInspectPermissions: widget.onOpenProof,
        );
      case _Step.country:
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _go(_Step.intro);
          },
          child: WhereYouBankScreen(
            store: _store,
            onBack: () => _go(_Step.intro),
            onContinue: _afterCountry,
          ),
        );
      case _Step.blocked:
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _go(_Step.intro);
          },
          child: SmsBlockedScreen(
            store: _store,
            onBack: () => _go(_Step.intro),
            onGranted: _startReading,
            onCashOnly: () => _store.finishFirstRun(),
            onPasteMessage: _otherWay(widget.onPasteMessage),
            onBringStatement: _otherWay(widget.onBringStatement),
          ),
        );
      case _Step.found:
        return WhatItFoundScreen(
          store: _store,
          onContinue: () => _store.finishFirstRun(),
        );
    }
  }
}
