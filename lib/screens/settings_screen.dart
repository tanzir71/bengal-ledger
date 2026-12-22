import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import '../app/format.dart';
import '../app/ledger_store.dart';
import '../app/strings.dart';
import '../app/tokens.dart';
import '../data/models.dart';
import '../files/backup_service.dart';
import '../parsing/packs/packs.dart';
import '../platform/security_service.dart';
import '../widgets/parts.dart';

/// Screen 17: Settings — country, language, accounts, learned rules, deleted entries,
/// encrypted backup & restore, app lock, hide amounts.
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
    final s = st?.strings ?? const AppStrings('en');

    if (st == null) {
      return Scaffold(
        appBar: AppBar(title: Text(s.t('settings'))),
        body: const SizedBox.shrink(),
      );
    }

    return ListenableBuilder(
      listenable: st,
      builder: (context, _) {
        final s = st.strings;
        final pack = st.primaryPack;

        return Scaffold(
          appBar: AppBar(
            title: Text(s.t('settings'), style: LedgerTokens.title(p.ink)),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(
              LedgerTokens.space20,
              LedgerTokens.space8,
              LedgerTokens.space20,
              LedgerTokens.space28,
            ),
            children: [
              _SettingsRow(
                title: s.t('country'),
                value: '${pack.country} (${pack.currency})',
                onTap: onOpenCountry ?? () => _openCountryList(context, st),
              ),
              _SettingsRow(
                title: s.t('language'),
                value: st.lang == 'bn' ? 'বাংলা' : 'English',
                onTap: () => st.setLanguage(st.lang == 'bn' ? 'en' : 'bn'),
              ),
              const SizedBox(height: LedgerTokens.space16),
              SectionHead(title: s.t('accounts')),
              _SettingsRow(
                title: s.t('accounts'),
                value: LedgerFormat.digits(
                  '${st.activeAccounts.length}',
                  bangla: s.isBangla,
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => AccountsListScreen(
                      store: st,
                      onOpenAccount: onOpenAccount,
                    ),
                  ),
                ),
              ),
              _SettingsRow(
                title: s.t('learned_rules'),
                value: LedgerFormat.digits(
                  '${st.rules.length}',
                  bangla: s.isBangla,
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => LearnedRulesScreen(store: st),
                  ),
                ),
              ),
              _SettingsRow(
                title: s.t('deleted_entries'),
                value: LedgerFormat.digits(
                  '${st.deletedEntries.length}',
                  bangla: s.isBangla,
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => DeletedEntriesScreen(store: st),
                  ),
                ),
              ),
              if (onOpenPasteMessage != null || onOpenStatementImport != null) ...[
                const SizedBox(height: LedgerTokens.space16),
                SectionHead(title: s.t('other_ways_in')),
                if (onOpenPasteMessage != null)
                  _SettingsRow(
                    title: s.t('paste_message'),
                    onTap: onOpenPasteMessage!,
                  ),
                if (onOpenStatementImport != null)
                  _SettingsRow(
                    title: s.t('bring_statement'),
                    onTap: onOpenStatementImport!,
                  ),
                _SettingsRow(
                  title: s.t('share_from_messages'),
                  subtitle: 'Select a payment SMS in your messages app and share it to Bengal Ledger.',
                  onTap: () {},
                ),
              ],
              const SizedBox(height: LedgerTokens.space16),
              const SectionHead(title: 'Your data'),
              _SettingsRow(
                title: s.t('backup'),
                subtitle: 'Encrypted .bledger file on this phone',
                onTap: () => _showBackupDialog(context, st),
              ),
              _SettingsRow(
                title: s.t('restore'),
                subtitle: 'Replace this ledger from a .bledger file',
                onTap: () => _confirmAndRestore(context, st),
              ),
              LedgerSwitchRow(
                title: s.t('app_lock'),
                subtitle: s.t('biometric_lock'),
                value: st.appLockEnabled,
                onChanged: (v) => st.setAppLock(v),
              ),
              LedgerSwitchRow(
                title: s.t('hide_amounts'),
                value: st.hideAmounts,
                onChanged: (_) => st.toggleHideAmounts(),
              ),
              if (onOpenWhatAppCanDo != null) ...[
                const SizedBox(height: LedgerTokens.space16),
                _SettingsRow(
                  title: s.t('what_app_can_do'),
                  onTap: onOpenWhatAppCanDo!,
                ),
              ],
            ],
          ),
        );
      },
    );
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
            Text(st.strings.t('country'), style: LedgerTokens.title(p.ink)),
            const SizedBox(height: LedgerTokens.space12),
            for (final pack in PackRegistry.all)
              _SettingsRow(
                title: '${pack.country} (${pack.currency})',
                subtitle: pack.summary,
                value: pack.id == st.primaryPack.id ? '✓' : null,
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

  Future<void> _showBackupDialog(BuildContext context, LedgerStore st) async {
    final p = LedgerPalette.of(context);
    final s = st.strings;
    final ctrl = TextEditingController();
    final confirmCtrl = TextEditingController();

    final pass = await showDialog<String>(
      context: context,
      builder: (ctx) {
        String? error;
        return StatefulBuilder(
          builder: (ctx, setModal) => AlertDialog(
            backgroundColor: p.surface,
            title: Text(s.t('backup'), style: LedgerTokens.title(p.ink)),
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
                  decoration: const InputDecoration(labelText: 'Passphrase'),
                ),
                const SizedBox(height: LedgerTokens.space8),
                TextField(
                  controller: confirmCtrl,
                  obscureText: true,
                  decoration:
                      const InputDecoration(labelText: 'Confirm passphrase'),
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
                label: s.t('save'),
                onPressed: () {
                  if (ctrl.text.length < 4) {
                    setModal(() => error = 'Use at least 4 characters.');
                    return;
                  }
                  if (ctrl.text != confirmCtrl.text) {
                    setModal(() => error = 'Passphrases do not match.');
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

    if (pass == null || st.ldb == null || !context.mounted) return;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final ts = st.now.millisecondsSinceEpoch;
      final outPath = '${dir.path}/bengal_ledger_$ts.bledger';
      await BackupService.exportToFile(
        ldb: st.ldb!,
        passphrase: pass,
        outputPath: outPath,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Backup saved to $outPath')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Backup failed: $e')),
        );
      }
    }
  }

  Future<void> _confirmAndRestore(BuildContext context, LedgerStore st) async {
    final p = LedgerPalette.of(context);
    final s = st.strings;
    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        title: Text(s.t('restore'), style: LedgerTokens.title(p.ink)),
        content: Text(
          'Restoring replaces your current ledger with the backup. Your current database will be copied first.',
          style: LedgerTokens.body(p.ink2),
        ),
        actions: [
          LedgerButton(
            label: s.t('cancel'),
            kind: LedgerButtonKind.plain,
            onPressed: () => Navigator.pop(ctx, false),
          ),
          LedgerButton(
            label: s.t('continue_btn'),
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (proceed != true || st.ldb == null || !context.mounted) return;

    final picked = await FilePicker.pickFile(
      dialogTitle: s.t('restore'),
      type: FileType.any,
    );
    if (picked?.path == null || !context.mounted) return;

    final passCtrl = TextEditingController();
    final pass = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        title: Text('Enter passphrase', style: LedgerTokens.title(p.ink)),
        content: TextField(
          controller: passCtrl,
          obscureText: true,
          decoration: const InputDecoration(labelText: 'Passphrase'),
        ),
        actions: [
          LedgerButton(
            label: s.t('cancel'),
            kind: LedgerButtonKind.plain,
            onPressed: () => Navigator.pop(ctx),
          ),
          LedgerButton(
            label: s.t('restore'),
            onPressed: () => Navigator.pop(ctx, passCtrl.text),
          ),
        ],
      ),
    );
    if (pass == null || !context.mounted) return;

    try {
      await BackupService.restoreFromFile(
        ldb: st.ldb!,
        inputPath: picked!.path!,
        passphrase: pass,
      );
      await st.reload();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Ledger restored.')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e')),
        );
      }
    }
  }
}

class _SettingsRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String? value;
  final VoidCallback onTap;

  const _SettingsRow({
    required this.title,
    this.subtitle,
    this.value,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    return InkWell(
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
                  Text(title, style: LedgerTokens.body(p.ink)),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(subtitle!, style: LedgerTokens.small(p.ink2)),
                  ],
                ],
              ),
            ),
            if (value != null) ...[
              const SizedBox(width: 8),
              Text(value!, style: LedgerTokens.small(p.ink2)),
            ],
            const SizedBox(width: 4),
            Icon(Icons.chevron_right, color: p.ink3, size: 20),
          ],
        ),
      ),
    );
  }
}

/// Accounts list sub-screen (built from shared parts per 05-design.md).
class AccountsListScreen extends StatelessWidget {
  final LedgerStore store;
  final void Function(Account account)? onOpenAccount;

  const AccountsListScreen({
    super.key,
    required this.store,
    this.onOpenAccount,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = store.strings;
    final pack = store.primaryPack;

    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: Text(s.t('accounts'), style: LedgerTokens.title(p.ink)),
        ),
        body: ListView(
          padding: const EdgeInsets.all(LedgerTokens.space20),
          children: [
            for (final acc in store.accounts)
              AccountRow(
                name: acc.type == AccountType.cash && s.isBangla
                    ? s.t('cash_name')
                    : acc.name,
                statusLine: '${acc.type} · ${acc.state}',
                balanceText: store.hideAmounts
                    ? '••••'
                    : LedgerFormat.money(
                        store.accountBalanceMinor(acc),
                        pack: pack,
                        banglaDigits: s.isBangla,
                      ),
                quieter: acc.state != AccountState.active,
                onTap: onOpenAccount != null ? () => onOpenAccount!(acc) : null,
              ),
          ],
        ),
      ),
    );
  }
}

/// Learned rules and taught layouts sub-screen (per 05-design.md).
class LearnedRulesScreen extends StatelessWidget {
  final LedgerStore store;

  const LearnedRulesScreen({super.key, required this.store});

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = store.strings;

    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final taught = store.layouts
            .where((l) =>
                l.origin == LayoutOrigin.taught || l.origin == LayoutOrigin.file)
            .toList();

        return Scaffold(
          appBar: AppBar(
            title: Text(s.t('learned_rules'), style: LedgerTokens.title(p.ink)),
          ),
          body: ListView(
            padding: const EdgeInsets.all(LedgerTokens.space20),
            children: [
              if (taught.isNotEmpty) ...[
                const SectionHead(title: 'Taught layouts'),
                for (final l in taught)
                  InkWell(
                    onLongPress: () => _showLayoutActions(context, l),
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
                                  l.sender.isNotEmpty ? l.sender : l.provider,
                                  style: LedgerTokens.strong(p.ink),
                                ),
                                if (l.safeCopy != null)
                                  Text(
                                    l.safeCopy!,
                                    style: LedgerTokens.small(p.ink2),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                const SizedBox(height: 2),
                                Text(
                                  l.state == LayoutState.proved
                                      ? 'Counted by itself'
                                      : l.state == LayoutState.off
                                          ? 'Switched off'
                                          : 'Asks first, ${l.agreed} of 3',
                                  style: LedgerTokens.label(p.ink3),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: s.t('delete'),
                            icon: Icon(Icons.delete_outline, color: p.alert),
                            onPressed:
                                l.id != null ? () => store.deleteLayout(l.id!) : null,
                          ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: LedgerTokens.space16),
              ],
              if (store.rules.isEmpty && taught.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    'No saved rules yet. Rules are added when you choose "Remember for next time" in Review.',
                    textAlign: TextAlign.center,
                    style: LedgerTokens.body(p.ink2),
                  ),
                )
              else
                for (final rule in store.rules)
                  Container(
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
                              Text(
                                rule.party ??
                                    rule.sender ??
                                    rule.provider ??
                                    'Rule',
                                style: LedgerTokens.strong(p.ink),
                              ),
                              Text(
                                '${rule.kind ?? ''} ${rule.category ?? ''}'.trim(),
                                style: LedgerTokens.small(p.ink2),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: s.t('delete'),
                          icon: Icon(Icons.delete_outline, color: p.alert),
                          onPressed: rule.id != null
                              ? () => store.deleteRule(rule.id!)
                              : null,
                        ),
                      ],
                    ),
                  ),
              const SizedBox(height: LedgerTokens.space16),
              _SettingsRow(
                title: s.t('bring_in_layout'),
                subtitle: 'Import a .blpack layout file (starts as proving)',
                onTap: () => _importBlpack(context),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showLayoutActions(BuildContext context, StoredLayout l) {
    final p = LedgerPalette.of(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.surface,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                l.state == LayoutState.off ? 'Switch on' : 'Switch off',
                style: LedgerTokens.body(p.ink),
              ),
              onTap: () async {
                if (l.id != null) {
                  await store.setLayoutState(
                    l.id!,
                    l.state == LayoutState.off
                        ? LayoutState.proving
                        : LayoutState.off,
                  );
                }
                if (ctx.mounted) Navigator.pop(ctx);
              },
            ),
            ListTile(
              title: Text('Remove', style: LedgerTokens.body(p.alert)),
              onTap: () async {
                if (l.id != null) await store.deleteLayout(l.id!);
                if (ctx.mounted) Navigator.pop(ctx);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _importBlpack(BuildContext context) async {
    final picked = await FilePicker.pickFile(
      dialogTitle: store.strings.t('bring_in_layout'),
      type: FileType.any,
    );
    if (picked?.path == null || !context.mounted) return;
    try {
      final raw = await picked!.xFile.readAsString();
      await store.importBlpackJson(raw);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Layout imported as proving.')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e')),
        );
      }
    }
  }
}

/// Deleted entries sub-screen with Restore per entry and Clear deleted (asks first).
class DeletedEntriesScreen extends StatelessWidget {
  final LedgerStore store;

  const DeletedEntriesScreen({super.key, required this.store});

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = store.strings;
    final pack = store.primaryPack;

    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final deleted = store.deletedEntries;
        return Scaffold(
          appBar: AppBar(
            title: Text(s.t('deleted_entries'), style: LedgerTokens.title(p.ink)),
            actions: [
              if (deleted.isNotEmpty)
                TextButton(
                  onPressed: () => _confirmClear(context),
                  child: Text(
                    s.t('clear_deleted'),
                    style: LedgerTokens.smallStrong(p.alert),
                  ),
                ),
            ],
          ),
          body: deleted.isEmpty
              ? Center(
                  child: Text(
                    'No deleted entries.',
                    style: LedgerTokens.body(p.ink2),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(LedgerTokens.space20),
                  children: [
                    for (final e in deleted)
                      Container(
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
                                    e.party ?? e.category ?? e.kind,
                                    style: LedgerTokens.strong(p.ink),
                                  ),
                                  Text(
                                    LedgerFormat.money(
                                      e.amountMinor,
                                      pack: pack,
                                      banglaDigits: s.isBangla,
                                    ),
                                    style: LedgerTokens.small(p.ink2),
                                  ),
                                ],
                              ),
                            ),
                            LedgerButton(
                              label: 'Restore',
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
        title: Text(s.t('clear_deleted'), style: LedgerTokens.title(p.ink)),
        content: Text(
          'This removes deleted entries and clears their message text. Deleted messages will still not come back on future reads.',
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

/// Lock screen: BrandMark and one button (per 05-design.md).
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
              Text(s.t('app_name'), style: LedgerTokens.title(p.ink)),
              const SizedBox(height: LedgerTokens.space28),
              LedgerButton(
                label: 'Unlock',
                expand: true,
                onPressed: () async {
                  final ok = await SecurityService.authenticate(
                    reason: 'Unlock Bengal Ledger',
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
