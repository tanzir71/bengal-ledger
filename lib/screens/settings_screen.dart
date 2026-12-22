import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/strings.dart';
import '../app/tokens.dart';
import '../data/models.dart';
import '../files/backup_service.dart';
import '../parsing/packs/packs.dart';
import '../parsing/template_reader.dart';
import '../platform/security_service.dart';
import '../widgets/parts.dart';

/// Screen 17: Settings. Privacy, your data, reading messages, other ways in,
/// display, and the line that says the app cannot go online.
class SettingsScreen extends StatelessWidget {
  final LedgerStore? store;
  final void Function(Account account)? onOpenAccount;
  final VoidCallback? onOpenCountry;
  final VoidCallback? onOpenPasteMessage;
  final VoidCallback? onOpenStatementImport;
  final VoidCallback? onOpenWhatAppCanDo;

  const SettingsScreen({
    super.key,
    this.store,
    this.onOpenAccount,
    this.onOpenCountry,
    this.onOpenPasteMessage,
    this.onOpenStatementImport,
    this.onOpenWhatAppCanDo,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final st = store;

    if (st == null) {
      const s = AppStrings('en');
      return Scaffold(
        appBar: AppBar(title: Text(s.t('settings'))),
        body: const SizedBox.shrink(),
      );
    }

    return ListenableBuilder(
      listenable: st,
      builder: (context, _) {
        final s = st.strings;
        final bn = s.isBangla;
        final pack = st.primaryPack;
        final deleted = st.deletedEntries.length;
        final learned = st.rules.length + _taught(st).length;
        final lastBackup = st.lastBackupAt;

        return Scaffold(
          backgroundColor: p.canvas,
          appBar: _backBar(context, s, s.t('settings')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(
              LedgerTokens.space20,
              0,
              LedgerTokens.space20,
              LedgerTokens.space28,
            ),
            children: [
              SectionHead(title: s.t('settings_privacy')),
              _SettingsRow(
                title: s.t('settings_lock'),
                subtitle: s.t('settings_lock_sub'),
                toggled: st.appLockEnabled,
                trailing: LedgerSwitch(value: st.appLockEnabled),
                onTap: () => _setLock(context, st, !st.appLockEnabled),
              ),
              _SettingsRow(
                title: s.t('settings_hide'),
                toggled: st.hideOnOpen,
                trailing: LedgerSwitch(value: st.hideOnOpen),
                onTap: () => st.setHideOnOpen(!st.hideOnOpen),
              ),
              const SizedBox(height: LedgerTokens.space12),
              SectionHead(title: s.t('settings_your_data')),
              _SettingsRow(
                title: s.t('settings_backup'),
                subtitle: lastBackup == null
                    ? s.t('settings_backup_never')
                    : s.format('settings_backup_sub', {
                        'date': LedgerFormat.shortMonthDay(
                          lastBackup,
                          bangla: bn,
                        ),
                      }),
                onTap: () => _backUp(context, st),
              ),
              _SettingsRow(
                title: s.t('settings_restore'),
                onTap: () => _restore(context, st),
              ),
              _SettingsRow(
                title: s.t('deleted_entries'),
                subtitle: deleted == 0
                    ? s.t('settings_deleted_none')
                    : s.format('settings_deleted_sub', {
                        'count': s.number(deleted),
                      }),
                onTap: () => _push(
                  context,
                  (_) => DeletedEntriesScreen(store: st),
                ),
              ),
              const SizedBox(height: LedgerTokens.space12),
              SectionHead(title: s.t('settings_reading')),
              _SettingsRow(
                title: s.t('accounts'),
                subtitle: _accountNames(st, s),
                onTap: () => _push(
                  context,
                  (_) => AccountsListScreen(
                    store: st,
                    onOpenAccount: onOpenAccount,
                  ),
                ),
              ),
              _SettingsRow(
                title: s.t('learned_rules'),
                subtitle: learned == 0
                    ? s.t('settings_learned_none')
                    : learned == 1
                        ? s.t('settings_learned_one')
                        : s.format('settings_learned_sub', {
                            'count': s.number(learned),
                          }),
                onTap: () => _push(
                  context,
                  (_) => LearnedRulesScreen(store: st),
                ),
              ),
              const SizedBox(height: LedgerTokens.space12),
              SectionHead(title: s.t('other_ways_in')),
              _SettingsRow(
                title: s.t('paste_message'),
                onTap: onOpenPasteMessage,
              ),
              _SettingsRow(
                title: s.t('bring_statement'),
                onTap: onOpenStatementImport,
              ),
              _SettingsRow(
                title: s.t('share_from_messages'),
                subtitle: s.t('share_how'),
                chevron: false,
              ),
              const SizedBox(height: LedgerTokens.space12),
              SectionHead(title: s.t('settings_display')),
              _SettingsRow(
                title: s.t('language'),
                chevron: false,
                tight: true,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    LedgerChip(
                      label: 'English',
                      selected: !bn,
                      onTap: () => st.setLanguage('en'),
                    ),
                    const SizedBox(width: LedgerTokens.space4),
                    LedgerChip(
                      label: 'বাংলা',
                      selected: bn,
                      onTap: () => st.setLanguage('bn'),
                    ),
                  ],
                ),
              ),
              _SettingsRow(
                title: s.t('settings_country_money'),
                subtitle:
                    '${pack.countryIn(bangla: bn)}, '
                    '${bn ? pack.moneyNameBn : pack.moneyName}',
                onTap: onOpenCountry ?? () => _openCountryList(context, st),
              ),
              _OfflineNote(text: s.t('settings_offline_note'), onTap: onOpenWhatAppCanDo),
            ],
          ),
        );
      },
    );
  }

  static List<StoredLayout> _taught(LedgerStore st) => st.layouts
      .where((l) =>
          l.origin == LayoutOrigin.taught || l.origin == LayoutOrigin.file)
      .toList();

  /// The accounts by name, cash last and in small letters.
  static String _accountNames(LedgerStore st, AppStrings s) {
    final names = <String>[
      for (final a in st.activeAccounts)
        if (a.type != AccountType.cash) a.name,
      if (st.activeAccounts.any((a) => a.type == AccountType.cash))
        s.t('cash_name').toLowerCase(),
    ];
    return names.isEmpty ? s.t('settings_learned_none') : names.join(', ');
  }

  static void _push(BuildContext context, WidgetBuilder builder) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: builder));
  }

  /// The lock is only switched on where the phone can ask for a fingerprint
  /// or a PIN. Otherwise the ledger could never be opened again.
  static Future<void> _setLock(
    BuildContext context,
    LedgerStore st,
    bool on,
  ) async {
    if (on && !await SecurityService.isDeviceLockSupported()) {
      if (context.mounted) _say(context, st.strings.t('settings_lock_none'));
      return;
    }
    await st.setAppLock(on);
  }

  void _openCountryList(BuildContext context, LedgerStore st) {
    final p = LedgerPalette.of(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.surface,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(LedgerTokens.space20),
          children: [
            Text(
              st.strings.t('settings_country_money'),
              style: LedgerTokens.title(p.ink),
            ),
            const SizedBox(height: LedgerTokens.space12),
            for (final pack in PackRegistry.all)
              _SettingsRow(
                title: pack.countryIn(bangla: st.strings.isBangla),
                subtitle: pack.summary,
                chevron: false,
                trailing: pack.id == st.primaryPack.id
                    ? Icon(Icons.check, color: p.ink, size: 20)
                    : null,
                onTap: () async {
                  await st.setPrimaryPack(pack);
                  if (ctx.mounted) Navigator.pop(ctx);
                },
              ),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------------
  // Backup and restore
  // -------------------------------------------------------------------

  /// Asks for a passphrase twice, then lets the user pick where the one
  /// locked file goes.
  static Future<void> _backUp(BuildContext context, LedgerStore st) async {
    final p = LedgerPalette.of(context);
    final s = st.strings;
    final ctrl = TextEditingController();
    final again = TextEditingController();

    final pass = await showDialog<String>(
      context: context,
      builder: (ctx) {
        String? error;
        return StatefulBuilder(
          builder: (ctx, setModal) => AlertDialog(
            backgroundColor: p.surface,
            title: Text(
              s.t('settings_backup'),
              style: LedgerTokens.title(p.ink),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.t('passphrase_warning'),
                  style: LedgerTokens.small(p.alert),
                ),
                const SizedBox(height: LedgerTokens.space12),
                TextField(
                  controller: ctrl,
                  obscureText: true,
                  decoration: InputDecoration(labelText: s.t('passphrase')),
                ),
                const SizedBox(height: LedgerTokens.space8),
                TextField(
                  controller: again,
                  obscureText: true,
                  decoration:
                      InputDecoration(labelText: s.t('passphrase_again')),
                ),
                if (error != null) ...[
                  const SizedBox(height: LedgerTokens.space8),
                  Text(error!, style: LedgerTokens.small(p.alert)),
                ],
              ],
            ),
            actions: [
              LedgerButton(
                label: s.t('cancel'),
                kind: LedgerButtonKind.plain,
                onPressed: () => Navigator.pop(ctx),
              ),
              LedgerButton(
                label: s.t('backup_save'),
                onPressed: () {
                  if (ctrl.text.length < 4) {
                    setModal(() => error = s.t('passphrase_short'));
                    return;
                  }
                  if (ctrl.text != again.text) {
                    setModal(() => error = s.t('passphrase_differ'));
                    return;
                  }
                  Navigator.pop(ctx, ctrl.text);
                },
              ),
            ],
          ),
        );
      },
    );

    final ldb = st.ldb;
    if (pass == null || ldb == null || !context.mounted) return;
    try {
      final bytes = await BackupService.exportBytes(
        ldb: ldb,
        passphrase: pass,
      );
      final day = st.now;
      final name = 'bengal-ledger-${day.year}-'
          '${day.month.toString().padLeft(2, '0')}-'
          '${day.day.toString().padLeft(2, '0')}.bledger';
      final saved = await FilePicker.saveFile(
        fileName: name,
        bytes: bytes,
        dialogTitle: s.t('settings_backup'),
      );
      if (saved == null) return;
      await st.noteBackupSaved();
      if (context.mounted) _say(context, s.t('backup_saved'));
    } catch (_) {
      if (context.mounted) _say(context, s.t('backup_not_saved'));
    }
  }

  /// Asks first, then takes a file and its passphrase. Nothing on the phone
  /// is touched until the file has opened in full.
  static Future<void> _restore(BuildContext context, LedgerStore st) async {
    final p = LedgerPalette.of(context);
    final s = st.strings;
    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        title: Text(
          s.t('restore_ask_title'),
          style: LedgerTokens.title(p.ink),
        ),
        content: Text(
          s.t('restore_ask_body'),
          style: LedgerTokens.body(p.ink2),
        ),
        actions: [
          LedgerButton(
            label: s.t('cancel'),
            kind: LedgerButtonKind.plain,
            onPressed: () => Navigator.pop(ctx, false),
          ),
          LedgerButton(
            label: s.t('restore_pick'),
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    final ldb = st.ldb;
    if (proceed != true || ldb == null || !context.mounted) return;

    final picked = await FilePicker.pickFile(
      dialogTitle: s.t('settings_restore'),
      type: FileType.any,
    );
    if (picked == null || !context.mounted) return;

    final passCtrl = TextEditingController();
    final pass = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        title: Text(
          s.t('restore_passphrase_title'),
          style: LedgerTokens.title(p.ink),
        ),
        content: TextField(
          controller: passCtrl,
          obscureText: true,
          decoration: InputDecoration(labelText: s.t('passphrase')),
        ),
        actions: [
          LedgerButton(
            label: s.t('cancel'),
            kind: LedgerButtonKind.plain,
            onPressed: () => Navigator.pop(ctx),
          ),
          LedgerButton(
            label: s.t('restore_btn'),
            onPressed: () => Navigator.pop(ctx, passCtrl.text),
          ),
        ],
      ),
    );
    if (pass == null || !context.mounted) return;

    try {
      final bytes = await picked.xFile.readAsBytes();
      await BackupService.restoreFromBytes(
        ldb: ldb,
        bytes: bytes,
        passphrase: pass,
      );
      await st.reload();
      if (context.mounted) _say(context, s.t('restore_done'));
    } on BackupPassphraseException {
      if (context.mounted) _say(context, s.t('restore_wrong_passphrase'));
    } catch (_) {
      if (context.mounted) _say(context, s.t('restore_not_read'));
    }
  }
}

void _say(BuildContext context, String line) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(line)));
}

/// The bar of a screen that was opened from another: an arrow back and the
/// screen's name in small.
PreferredSizeWidget _backBar(
  BuildContext context,
  AppStrings s,
  String title, {
  List<Widget>? actions,
}) {
  final p = LedgerPalette.of(context);
  return AppBar(
    automaticallyImplyLeading: false,
    leadingWidth: 56,
    leading: IconButton(
      tooltip: s.t('back'),
      icon: Icon(Icons.arrow_back, color: p.ink, size: 22),
      onPressed: () => Navigator.of(context).maybePop(),
    ),
    title: Text(title),
    actions: actions,
  );
}

/// One ruled row of Settings: a name, a line under it in small, and at the
/// right an arrow, a switch or a pair of chips.
class _SettingsRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final bool chevron;

  /// True or false for a row that is a switch, null for any other.
  final bool? toggled;

  /// A row whose right side is already 48 high.
  final bool tight;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const _SettingsRow({
    required this.title,
    this.subtitle,
    this.trailing,
    this.chevron = true,
    this.toggled,
    this.tight = false,
    this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final row = Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: EdgeInsets.symmetric(vertical: tight ? 0 : 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(title, style: LedgerTokens.body(p.ink)),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Text(subtitle!, style: LedgerTokens.small(p.ink2)),
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: LedgerTokens.space12),
            trailing!,
          ] else if (chevron && onTap != null) ...[
            const SizedBox(width: LedgerTokens.space8),
            Icon(Icons.chevron_right, color: p.ink2, size: 22),
          ],
        ],
      ),
    );
    if (onTap == null && onLongPress == null) return row;
    final tappable = InkWell(onTap: onTap, onLongPress: onLongPress, child: row);
    if (toggled == null) return tappable;
    return MergeSemantics(
      child: Semantics(toggled: toggled, child: tappable),
    );
  }
}

/// The foot of Settings: the app cannot go online. A tap opens the screen
/// that proves it.
class _OfflineNote extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;

  const _OfflineNote({required this.text, this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: LedgerTokens.space16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.wifi_off, color: p.ink3, size: 20),
              const SizedBox(width: LedgerTokens.space8),
              Expanded(
                child: Text(text, style: LedgerTokens.small(p.ink3)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Accounts, not drawn: the account rows of Home, every account the app
/// knows, with what kind each is.
class AccountsListScreen extends StatelessWidget {
  final LedgerStore store;
  final void Function(Account account)? onOpenAccount;

  const AccountsListScreen({
    super.key,
    required this.store,
    this.onOpenAccount,
  });

  static String _kind(Account a, AppStrings s) {
    final type = switch (a.type) {
      AccountType.wallet => s.t('account_wallet'),
      AccountType.cash => s.t('account_cash'),
      AccountType.savings => s.t('account_savings'),
      AccountType.credit => s.t('account_credit'),
      _ => s.t('account_bank'),
    };
    final state = switch (a.state) {
      AccountState.notMine => s.t('account_not_mine'),
      AccountState.closed => s.t('account_closed'),
      AccountState.asked => s.t('account_asked'),
      _ => null,
    };
    return state == null ? type : '$type, ${state.toLowerCase()}';
  }

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);

    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final s = store.strings;
        final pack = store.primaryPack;
        return Scaffold(
          backgroundColor: p.canvas,
          appBar: _backBar(context, s, s.t('accounts')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(
              LedgerTokens.space20,
              0,
              LedgerTokens.space20,
              LedgerTokens.space28,
            ),
            children: [
              for (final acc in store.accounts)
                AccountRow(
                  name: acc.type == AccountType.cash && s.isBangla
                      ? s.t('cash_name')
                      : acc.name,
                  statusLine: _kind(acc, s),
                  balanceText: acc.state != AccountState.active
                      ? ''
                      : store.hideAmounts
                          ? '••••'
                          : LedgerFormat.money(
                              store.accountBalanceMinor(acc),
                              pack: pack,
                              banglaDigits: s.isBangla,
                            ),
                  quieter: acc.state != AccountState.active,
                  onTap: onOpenAccount != null &&
                          acc.state == AccountState.active
                      ? () => onOpenAccount!(acc)
                      : null,
                ),
            ],
          ),
        );
      },
    );
  }
}

/// What it has learned, not drawn: the layouts the user taught and the
/// answers the app remembers. Hold a row for what can be done with it.
class LearnedRulesScreen extends StatelessWidget {
  final LedgerStore store;

  const LearnedRulesScreen({super.key, required this.store});

  static String layoutState(StoredLayout l, AppStrings s) {
    if (l.state == LayoutState.off) return s.t('layout_off');
    if (l.state == LayoutState.proved || l.state == LayoutState.tested) {
      return s.t('layout_counts');
    }
    return s.format('layout_asks_first', {'agreed': s.number(l.agreed)});
  }

  static String _ruleLine(LedgerRule rule, AppStrings s) {
    final kind = rule.kind == null ? null : s.t('kind_${rule.kind}');
    final parts = <String>[
      if (kind != null && !kind.startsWith('kind_')) kind,
      if (rule.category != null && rule.category!.isNotEmpty)
        s.category(rule.category),
    ];
    return parts.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);

    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final s = store.strings;
        final taught = SettingsScreen._taught(store);
        final rules = store.rules;

        return Scaffold(
          backgroundColor: p.canvas,
          appBar: _backBar(context, s, s.t('learned_rules')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(
              LedgerTokens.space20,
              0,
              LedgerTokens.space20,
              LedgerTokens.space28,
            ),
            children: [
              if (taught.isEmpty && rules.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: LedgerTokens.space20,
                  ),
                  child: Text(
                    s.t('learned_none'),
                    style: LedgerTokens.body(p.ink2),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(top: LedgerTokens.space8),
                  child: Text(
                    s.t('learned_hold'),
                    style: LedgerTokens.small(p.ink2),
                  ),
                ),
              if (taught.isNotEmpty) ...[
                SectionHead(title: s.t('taught_layouts')),
                for (final l in taught)
                  _LayoutRow(
                    layout: l,
                    stateLine: layoutState(l, s),
                    onHold: () => _layoutActions(context, l),
                  ),
              ],
              if (rules.isNotEmpty) ...[
                const SizedBox(height: LedgerTokens.space12),
                SectionHead(title: s.t('answers_remembered')),
                for (final rule in rules)
                  _SettingsRow(
                    title: rule.party ??
                        rule.sender ??
                        rule.provider ??
                        s.t('learned_rules'),
                    subtitle: _ruleLine(rule, s),
                    chevron: false,
                    onLongPress: rule.id == null
                        ? null
                        : () => _ruleActions(context, rule),
                  ),
              ],
              const SizedBox(height: LedgerTokens.space12),
              _SettingsRow(
                title: s.t('bring_in_layout'),
                subtitle: s.t('bring_in_layout_sub'),
                onTap: () => _bringIn(context),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _action(
    BuildContext ctx,
    String label,
    Future<void> Function() run, {
    bool alert = false,
  }) {
    final p = LedgerPalette.of(ctx);
    return InkWell(
      onTap: () async {
        Navigator.pop(ctx);
        await run();
      },
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(
          horizontal: LedgerTokens.space20,
        ),
        child: Text(
          label,
          style: LedgerTokens.body(alert ? p.alert : p.ink),
        ),
      ),
    );
  }

  void _layoutActions(BuildContext context, StoredLayout l) {
    final p = LedgerPalette.of(context);
    final s = store.strings;
    final id = l.id;
    if (id == null) return;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.surface,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: LedgerTokens.space8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _action(ctx, s.t('layout_share'), () => _share(l)),
              _action(
                ctx,
                l.state == LayoutState.off
                    ? s.t('layout_switch_on')
                    : s.t('layout_switch_off'),
                // A layout that is switched on again starts to prove itself
                // again.
                () => store.setLayoutState(
                  id,
                  l.state == LayoutState.off
                      ? LayoutState.proving
                      : LayoutState.off,
                ),
              ),
              _action(
                ctx,
                s.t('remove'),
                () => store.deleteLayout(id),
                alert: true,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _ruleActions(BuildContext context, LedgerRule rule) {
    final p = LedgerPalette.of(context);
    final s = store.strings;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.surface,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: LedgerTokens.space8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _action(
                ctx,
                s.t('remove'),
                () => store.deleteRule(rule.id!),
                alert: true,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// A taught layout as a file another phone can bring in. It holds the
  /// layout's shape and its safe copy, never a message.
  Future<void> _share(StoredLayout l) async {
    final sender = l.sender.isNotEmpty ? l.sender : l.provider;
    final layout = TemplateLayout(
      id: l.id,
      country: l.country,
      sender: sender,
      template: l.template,
      kind: l.kind,
      direction: l.direction,
      origin: l.origin,
      state: l.state,
      agreed: l.agreed,
      safeCopy: l.safeCopy ?? l.template,
    );
    final safeName = sender
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    await SharePlus.instance.share(ShareParams(
      files: [
        XFile.fromData(
          utf8.encode(layout.toBlpackJson()),
          mimeType: 'application/json',
        ),
      ],
      fileNameOverrides: ['${safeName.isEmpty ? 'layout' : safeName}.blpack'],
    ));
  }

  Future<void> _bringIn(BuildContext context) async {
    final s = store.strings;
    final picked = await FilePicker.pickFile(
      dialogTitle: s.t('bring_in_layout'),
      type: FileType.any,
    );
    if (picked == null || !context.mounted) return;
    try {
      final raw = await picked.xFile.readAsString();
      await store.importBlpackJson(raw);
      if (context.mounted) _say(context, s.t('layout_brought'));
    } catch (_) {
      if (context.mounted) _say(context, s.t('layout_not_read'));
    }
  }
}

/// A taught layout: the sender, the safe copy in small, and how far it has
/// proved itself.
class _LayoutRow extends StatelessWidget {
  final StoredLayout layout;
  final String stateLine;
  final VoidCallback onHold;

  const _LayoutRow({
    required this.layout,
    required this.stateLine,
    required this.onHold,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final off = layout.state == LayoutState.off;
    return InkWell(
      onLongPress: onHold,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p.line)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              layout.sender.isNotEmpty ? layout.sender : layout.provider,
              style: LedgerTokens.strong(off ? p.ink2 : p.ink),
            ),
            if (layout.safeCopy != null && layout.safeCopy!.isNotEmpty)
              Text(
                layout.safeCopy!,
                style: LedgerTokens.small(p.ink2),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            const SizedBox(height: LedgerTokens.space4),
            Text(stateLine, style: LedgerTokens.label(p.ink2)),
          ],
        ),
      ),
    );
  }
}

/// Deleted entries, not drawn: each can be put back, and "Clear deleted"
/// asks first.
class DeletedEntriesScreen extends StatelessWidget {
  final LedgerStore store;

  const DeletedEntriesScreen({super.key, required this.store});

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);

    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final s = store.strings;
        final pack = store.primaryPack;
        final deleted = store.deletedEntries;
        return Scaffold(
          backgroundColor: p.canvas,
          appBar: _backBar(context, s, s.t('deleted_entries')),
          bottomNavigationBar: deleted.isEmpty
              ? null
              : BottomActions(
                  primaryLabel: s.t('clear_deleted'),
                  onPrimary: () => _confirmClear(context),
                ),
          body: deleted.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(LedgerTokens.space20),
                  child: Text(
                    s.t('settings_deleted_none'),
                    style: LedgerTokens.body(p.ink2),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(
                    LedgerTokens.space20,
                    0,
                    LedgerTokens.space20,
                    LedgerTokens.space20,
                  ),
                  children: [
                    for (final e in deleted)
                      Container(
                        constraints: const BoxConstraints(minHeight: 56),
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
                                    e.party ??
                                        (e.category == null
                                            ? s.t('kind_${e.kind}')
                                            : s.category(e.category)),
                                    style: LedgerTokens.strong(p.ink),
                                  ),
                                  Text(
                                    '${LedgerFormat.shortMonthDay(
                                      DateTime.fromMillisecondsSinceEpoch(
                                        e.occurredAt,
                                      ),
                                      bangla: s.isBangla,
                                    )}, ${store.hideAmounts ? '••••' : LedgerFormat.money(
                                        e.amountMinor,
                                        pack: pack,
                                        banglaDigits: s.isBangla,
                                      )}',
                                    style: LedgerTokens.small(p.ink2),
                                  ),
                                ],
                              ),
                            ),
                            LedgerButton(
                              label: s.t('restore_entry'),
                              kind: LedgerButtonKind.quiet,
                              onPressed: e.id != null
                                  ? () => store.restoreDeletedEntry(e.id!)
                                  : null,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        );
      },
    );
  }

  Future<void> _confirmClear(BuildContext context) async {
    final p = LedgerPalette.of(context);
    final s = store.strings;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        title: Text(
          '${s.t('clear_deleted')}?',
          style: LedgerTokens.title(p.ink),
        ),
        content: Text(
          s.t('clear_deleted_ask'),
          style: LedgerTokens.body(p.ink2),
        ),
        actions: [
          LedgerButton(
            label: s.t('cancel'),
            kind: LedgerButtonKind.plain,
            onPressed: () => Navigator.pop(ctx, false),
          ),
          LedgerButton(
            label: s.t('clear_deleted'),
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (ok == true) {
      await store.clearDeletedEntries();
    }
  }
}

/// The lock screen: the mark, one line and one button.
class LockScreen extends StatelessWidget {
  final LedgerStore store;
  const LockScreen({super.key, required this.store});

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = store.strings;
    return Scaffold(
      backgroundColor: p.canvas,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(LedgerTokens.space28),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const BrandMark(size: 56),
              const SizedBox(height: LedgerTokens.space20),
              Text(
                s.t('locked_title'),
                textAlign: TextAlign.center,
                style: LedgerTokens.title(p.ink),
              ),
              const SizedBox(height: LedgerTokens.space28),
              LedgerButton(
                label: s.t('unlock'),
                expand: true,
                onPressed: () async {
                  final ok = await SecurityService.authenticate(
                    reason: s.t('unlock_reason'),
                  );
                  if (ok) {
                    await store.unlockApp();
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
