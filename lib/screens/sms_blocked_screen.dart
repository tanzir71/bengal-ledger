import 'package:flutter/material.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../platform/sms_access.dart';
import '../widgets/parts.dart';

/// Screen 02: SMS blocked. Shown only when Android refuses SMS for good,
/// which it does for apps installed from outside the Play Store. Three steps
/// and a button to this app's settings page. It checks again on return.
class SmsBlockedScreen extends StatefulWidget {
  final LedgerStore store;
  final VoidCallback onGranted;
  final VoidCallback onCashOnly;
  final VoidCallback? onBack;
  final VoidCallback? onPasteMessage;
  final VoidCallback? onBringStatement;

  const SmsBlockedScreen({
    super.key,
    required this.store,
    required this.onGranted,
    required this.onCashOnly,
    this.onBack,
    this.onPasteMessage,
    this.onBringStatement,
  });

  @override
  State<SmsBlockedScreen> createState() => _SmsBlockedScreenState();
}

class _SmsBlockedScreenState extends State<SmsBlockedScreen>
    with WidgetsBindingObserver {
  // True once the app has really been left, as for the settings page.
  // Android's own question only covers the app and does not count.
  bool _wasAway = false;
  bool _checking = false;

  SmsAccess get _access => widget.store.smsAccess;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _wasAway = true;
    } else if (state == AppLifecycleState.resumed && _wasAway) {
      _wasAway = false;
      _checkAgain();
    }
  }

  /// Step three: back from the settings page, Android asks one more time.
  Future<void> _checkAgain() async {
    if (_checking) return;
    _checking = true;
    try {
      var now = await _access.state();
      if (now != SmsAccessState.granted) now = await _access.ask();
      if (now == SmsAccessState.granted && mounted) widget.onGranted();
    } finally {
      _checking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = widget.store.strings;
    final hasOtherWays =
        widget.onPasteMessage != null || widget.onBringStatement != null;

    return Scaffold(
      backgroundColor: p.canvas,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leadingWidth: 56,
        leading: IconButton(
          tooltip: s.t('back'),
          icon: Icon(Icons.arrow_back, color: p.ink, size: 22),
          onPressed:
              widget.onBack ?? () => Navigator.of(context).maybePop(),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          LedgerTokens.sidePadding,
          LedgerTokens.space20,
          LedgerTokens.sidePadding,
          LedgerTokens.space20,
        ),
        children: [
          Semantics(
            header: true,
            child: Text(
              s.t('sms_blocked_title'),
              style: LedgerTokens.title(p.ink),
            ),
          ),
          const SizedBox(height: LedgerTokens.space8),
          Text(s.t('sms_blocked_body'), style: LedgerTokens.body(p.ink2)),
          const SizedBox(height: LedgerTokens.space20),
          _step(p, s.number(1), s.t('sms_blocked_step1'),
              s.t('sms_blocked_step1_note')),
          _step(p, s.number(2), s.t('sms_blocked_step2'),
              s.t('sms_blocked_step2_note')),
          _step(p, s.number(3), s.t('sms_blocked_step3'),
              s.t('sms_blocked_step3_note')),
          const SizedBox(height: LedgerTokens.space16),
          Text(s.t('sms_blocked_note'), style: LedgerTokens.small(p.ink3)),
          if (hasOtherWays) ...[
            const SizedBox(height: LedgerTokens.space20),
            SectionHead(title: s.t('other_ways_in')),
            if (widget.onPasteMessage != null)
              _way(p, s.t('paste_message'), null, widget.onPasteMessage),
            if (widget.onBringStatement != null)
              _way(p, s.t('bring_statement'), null, widget.onBringStatement),
            _way(p, s.t('share_from_messages'), s.t('share_how'), null),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            LedgerTokens.sidePadding,
            LedgerTokens.space8,
            LedgerTokens.sidePadding,
            LedgerTokens.space12,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              LedgerButton(
                label: s.t('sms_blocked_open_settings'),
                onPressed: () => _access.openSettings(),
                expand: true,
              ),
              LedgerButton(
                label: s.t('first_run_cash_only'),
                kind: LedgerButtonKind.plain,
                onPressed: widget.onCashOnly,
                expand: true,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _step(LedgerPalette p, String number, String text, String note) {
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: LedgerTokens.space12),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p.line)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 36,
              child: Text(number, style: LedgerTokens.strong(p.ink)),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(text, style: LedgerTokens.strong(p.ink)),
                  const SizedBox(height: 2),
                  Text(note, style: LedgerTokens.small(p.ink3)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _way(LedgerPalette p, String title, String? note, VoidCallback? onTap) {
    return MergeSemantics(
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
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
                    Text(title, style: LedgerTokens.strong(p.ink)),
                    if (note != null) ...[
                      const SizedBox(height: 2),
                      Text(note, style: LedgerTokens.small(p.ink3)),
                    ],
                  ],
                ),
              ),
              if (onTap != null)
                Icon(Icons.chevron_right, color: p.ink2, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}
