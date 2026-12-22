import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import '../app/ledger_store.dart';
import '../app/tokens.dart';
import '../widgets/parts.dart';

/// Screen 02: SMS blocked (when Android restricts SMS access for sideloaded apps).
class SmsBlockedScreen extends StatefulWidget {
  final LedgerStore store;
  final VoidCallback onGranted;
  final VoidCallback onCashOnly;
  final VoidCallback? onPasteMessage;
  final VoidCallback? onBringStatement;

  const SmsBlockedScreen({
    super.key,
    required this.store,
    required this.onGranted,
    required this.onCashOnly,
    this.onPasteMessage,
    this.onBringStatement,
  });

  @override
  State<SmsBlockedScreen> createState() => _SmsBlockedScreenState();
}

class _SmsBlockedScreenState extends State<SmsBlockedScreen>
    with WidgetsBindingObserver {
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
    if (state == AppLifecycleState.resumed) {
      _recheckPermission();
    }
  }

  Future<void> _recheckPermission() async {
    final status = await Permission.sms.status;
    if (status.isGranted && mounted) {
      widget.onGranted();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = widget.store.strings;

    return Scaffold(
      appBar: AppBar(title: Text(s.t('app_name'))),
      body: ListView(
        padding: const EdgeInsets.all(LedgerTokens.sidePadding),
        children: [
          Text(s.t('sms_blocked_title'), style: LedgerTokens.title(p.ink)),
          const SizedBox(height: LedgerTokens.space20),
          _step(p, '1', s.t('sms_blocked_step1')),
          _step(p, '2', s.t('sms_blocked_step2')),
          _step(p, '3', s.t('sms_blocked_step3')),
          const SizedBox(height: LedgerTokens.space20),
          LedgerButton(
            label: s.t('sms_blocked_open_settings'),
            onPressed: () => openAppSettings(),
            expand: true,
          ),
          const SizedBox(height: LedgerTokens.space12),
          LedgerButton(
            label: s.t('first_run_cash_only'),
            kind: LedgerButtonKind.quiet,
            onPressed: widget.onCashOnly,
            expand: true,
          ),
          if (widget.onPasteMessage != null || widget.onBringStatement != null) ...[
            const SizedBox(height: LedgerTokens.space20),
            SectionHead(title: s.t('other_ways_in')),
            if (widget.onPasteMessage != null)
              _altRow(p, s.t('paste_message'), widget.onPasteMessage!),
            if (widget.onBringStatement != null)
              _altRow(p, s.t('bring_statement'), widget.onBringStatement!),
            _altRow(p, s.t('share_from_messages'), null),
          ],
        ],
      ),
    );
  }

  Widget _step(LedgerPalette p, String num, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 28, child: Text(num, style: LedgerTokens.strong(p.ink))),
          Expanded(child: Text(text, style: LedgerTokens.body(p.ink2))),
        ],
      ),
    );
  }

  Widget _altRow(LedgerPalette p, String title, VoidCallback? onTap) {
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
        child: Row(
          children: [
            Expanded(child: Text(title, style: LedgerTokens.body(p.ink))),
            if (onTap != null) Icon(Icons.chevron_right, color: p.ink3, size: 20),
          ],
        ),
      ),
    );
  }
}
