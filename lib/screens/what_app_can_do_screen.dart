import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/strings.dart';
import '../app/tokens.dart';
import '../platform/proof_source.dart';
import '../widgets/parts.dart';

/// Screen 28: What this app can do. It asks Android for this app's own
/// permission list each time it opens, and shows the counters in `settings`,
/// the version and the fingerprint of the signing key.
class WhatAppCanDoScreen extends StatefulWidget {
  final LedgerStore store;
  final ProofSource proofSource;

  const WhatAppCanDoScreen({
    super.key,
    required this.store,
    this.proofSource = const AndroidProofSource(),
  });

  /// The permissions the screen names in plain words, in the order drawn.
  /// Any other name Android lists is shown as it is.
  static const List<(String, String)> knownPermissions = [
    (AppProofData.internetPermission, 'use_internet'),
    ('android.permission.READ_SMS', 'read_sms'),
    ('android.permission.SEND_SMS', 'send_sms'),
    ('android.permission.READ_CONTACTS', 'contacts'),
    ('android.permission.USE_BIOMETRIC', 'biometric_lock'),
  ];

  /// The text behind "Share this list": every name exactly as Android gave it.
  static String shareText({
    required AppStrings s,
    required AppProofData proof,
    required int messagesRead,
    required int messagesKept,
    required int messagesNotKept,
  }) {
    String n(int v) => LedgerFormat.digits('$v', bangla: s.isBangla);
    final buf = StringBuffer()
      ..writeln('${s.t('app_name')} ${proof.versionName}'.trim())
      ..writeln(s.t(proof.hasInternetPermission
          ? 'test_can_use_internet'
          : 'cannot_use_internet'))
      ..writeln();
    for (final (name, key) in knownPermissions) {
      final has = proof.requestedPermissions.contains(name);
      buf.writeln('${s.t(key)}: ${s.t(has ? 'yes' : 'no')}');
    }
    buf
      ..writeln()
      ..writeln('${s.t('requested_permissions')}:');
    for (final perm in proof.requestedPermissions) {
      buf.writeln(perm);
    }
    buf
      ..writeln()
      ..writeln('${s.t('messages_read')}: ${n(messagesRead)}')
      ..writeln('${s.t('messages_kept')}: ${n(messagesKept)}')
      ..writeln('${s.t('messages_not_kept')}: ${n(messagesNotKept)}')
      ..writeln()
      ..write('${s.t('signed_with')}: '
          '${proof.hasSignature ? proof.signingSha256 : s.t('not_available')}');
    return buf.toString();
  }

  @override
  State<WhatAppCanDoScreen> createState() => _WhatAppCanDoScreenState();
}

class _WhatAppCanDoScreenState extends State<WhatAppCanDoScreen> {
  bool _loaded = false;
  AppProofData? _proof;
  int _messagesRead = 0;
  int _messagesKept = 0;
  int _messagesNotKept = 0;
  bool _showFullSignature = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final proof = await widget.proofSource.readProof();
    final settings = widget.store.repos?.settings;
    final read = await settings?.getInt('messages_read') ?? 0;
    final kept = await settings?.getInt('messages_kept') ?? 0;
    final notKept = await settings?.getInt('messages_not_kept') ?? 0;
    if (!mounted) return;
    setState(() {
      _loaded = true;
      _proof = proof;
      _messagesRead = read;
      _messagesKept = kept;
      _messagesNotKept = notKept;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = widget.store.strings;
    final proof = _proof;

    final appBar = LedgerCloseBar(
      back: true,
      title: s.t('what_app_can_do'),
      closeLabel: s.t('back'),
    );

    if (!_loaded) {
      return Scaffold(appBar: appBar, body: const SizedBox.shrink());
    }

    String num(int n) => LedgerFormat.digits('$n', bangla: s.isBangla);

    final countsPanel = _Panel(
      rows: [
        _ProofRow(label: s.t('messages_read'), value: num(_messagesRead)),
        _ProofRow(label: s.t('messages_kept'), value: num(_messagesKept)),
        _ProofRow(
          label: s.t('messages_not_kept'),
          value: num(_messagesNotKept),
        ),
      ],
    );

    if (proof == null) {
      // Not drawn in 05: Android gave no list. Say so, and claim nothing.
      return Scaffold(
        appBar: appBar,
        body: ListView(
          padding: _pagePadding,
          children: [
            Text(s.t('proof_unavailable'), style: LedgerTokens.title(p.ink)),
            const SizedBox(height: LedgerTokens.space8),
            Text(
              s.t('proof_unavailable_note'),
              style: LedgerTokens.small(p.ink2),
            ),
            const SizedBox(height: LedgerTokens.space20),
            Text(s.t('on_this_phone'), style: LedgerTokens.small(p.ink2)),
            const SizedBox(height: LedgerTokens.space8),
            countsPanel,
          ],
        ),
      );
    }

    final hasInternet = proof.hasInternetPermission;
    final known = {
      for (final (name, _) in WhatAppCanDoScreen.knownPermissions) name,
    };
    final others = proof.requestedPermissions
        .where((perm) => !known.contains(perm))
        .toList();

    return Scaffold(
      appBar: appBar,
      body: ListView(
        padding: _pagePadding,
        children: [
          Text(
            s.t(hasInternet ? 'test_can_use_internet' : 'cannot_use_internet'),
            style: LedgerTokens.title(p.ink),
          ),
          const SizedBox(height: LedgerTokens.space8),
          Text(s.t('proof_note'), style: LedgerTokens.small(p.ink2)),
          const SizedBox(height: LedgerTokens.space12),
          _Panel(
            rows: [
              for (final (name, key) in WhatAppCanDoScreen.knownPermissions)
                _ProofRow(
                  label: s.t(key),
                  value: s.t(
                    proof.requestedPermissions.contains(name) ? 'yes' : 'no',
                  ),
                  valueColor: name == AppProofData.internetPermission
                      ? (hasInternet ? p.alert : p.inColor)
                      : null,
                ),
              // A name the app has no plain words for is shown as Android
              // gave it. It is never hidden.
              for (final perm in others)
                _ProofRow(label: perm, value: s.t('yes'), rawName: true),
            ],
          ),
          const SizedBox(height: LedgerTokens.space20),
          Text(s.t('on_this_phone'), style: LedgerTokens.small(p.ink2)),
          const SizedBox(height: LedgerTokens.space8),
          countsPanel,
          const SizedBox(height: LedgerTokens.space20),
          Text(s.t('this_build'), style: LedgerTokens.small(p.ink2)),
          const SizedBox(height: LedgerTokens.space8),
          _Panel(
            rows: [
              _ProofRow(
                label: s.t('version'),
                value: proof.versionName.isEmpty
                    ? s.t('not_available')
                    : proof.versionName,
              ),
              _ProofRow(
                label: s.t('signed_with'),
                value: !proof.hasSignature
                    ? s.t('not_available')
                    : (_showFullSignature
                        ? proof.signingSha256
                        : proof.shortSignature),
                onTap: proof.hasSignature
                    ? () => setState(
                          () => _showFullSignature = !_showFullSignature,
                        )
                    : null,
              ),
            ],
          ),
          const SizedBox(height: LedgerTokens.space8),
          Text(s.t('compare_signature'), style: LedgerTokens.small(p.ink2)),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            LedgerTokens.sidePadding,
            LedgerTokens.space8,
            LedgerTokens.sidePadding,
            LedgerTokens.space28,
          ),
          child: LedgerButton(
            label: s.t('share_this_list'),
            kind: LedgerButtonKind.quiet,
            expand: true,
            onPressed: () async {
              final text = WhatAppCanDoScreen.shareText(
                s: s,
                proof: proof,
                messagesRead: _messagesRead,
                messagesKept: _messagesKept,
                messagesNotKept: _messagesNotKept,
              );
              try {
                await SharePlus.instance.share(ShareParams(text: text));
              } catch (_) {
                // No share sheet on this device. Nothing is sent either way.
              }
            },
          ),
        ),
      ),
    );
  }

  static const EdgeInsets _pagePadding = EdgeInsets.fromLTRB(
    LedgerTokens.sidePadding,
    LedgerTokens.space8,
    LedgerTokens.sidePadding,
    LedgerTokens.space28,
  );
}

class _Panel extends StatelessWidget {
  final List<_ProofRow> rows;

  const _Panel({required this.rows});

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: LedgerTokens.space16),
      decoration: BoxDecoration(
        color: p.surface,
        border: Border.all(color: p.line),
        borderRadius: BorderRadius.circular(LedgerTokens.radiusPanel),
      ),
      child: Column(
        children: [
          for (int i = 0; i < rows.length; i++)
            DecoratedBox(
              decoration: BoxDecoration(
                border: i == rows.length - 1
                    ? null
                    : Border(bottom: BorderSide(color: p.line)),
              ),
              child: rows[i],
            ),
        ],
      ),
    );
  }
}

class _ProofRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final bool rawName;
  final VoidCallback? onTap;

  const _ProofRow({
    required this.label,
    required this.value,
    this.valueColor,
    this.rawName = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    // A line that only says something is 40 high, as drawn. One that can be
    // tapped keeps 48.
    final row = ConstrainedBox(
      constraints: BoxConstraints(minHeight: onTap == null ? 40 : 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                label,
                style:
                    rawName ? LedgerTokens.small(p.ink) : LedgerTokens.body(p.ink),
              ),
            ),
            const SizedBox(width: 12),
            // The value keeps to the right edge. A long one, such as the
            // whole signature, wraps inside its own width.
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 200),
              child: Text(
                value,
                textAlign: TextAlign.right,
                style: LedgerTokens.strong(valueColor ?? p.ink),
              ),
            ),
          ],
        ),
      ),
    );
    if (onTap == null) return row;
    return InkWell(onTap: onTap, child: row);
  }
}
