import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'app/ledger_store.dart';
import 'app/shell.dart';
import 'app/theme.dart';
import 'app/tokens.dart';
import 'data/models.dart';
import 'ledger/balance_check.dart';
import 'ledger/reports.dart';
import 'ledger/totals.dart';
import 'platform/incoming_source.dart';
import 'platform/proof_source.dart';
import 'screens/account_screen.dart';
import 'screens/add_entry_screen.dart';
import 'screens/coming_up_screen.dart';
import 'screens/entry_detail_screen.dart';
import 'screens/first_run_screen.dart';
import 'screens/home_screen.dart';
import 'screens/ledger_screen.dart';
import 'screens/missing_money_screen.dart';
import 'screens/not_confirmed_screen.dart';
import 'screens/people_screen.dart';
import 'screens/person_screen.dart';
import 'screens/reports_screen.dart';
import 'screens/review_screen.dart';
import 'screens/search_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/statement_import_screen.dart';
import 'screens/statement_screen.dart';
import 'screens/what_app_can_do_screen.dart';
import 'screens/where_you_bank_screen.dart';
import 'screens/year_screen.dart';
import 'widgets/parts.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('en_US', null);
  final store = LedgerStore();
  await store.init(demo: kDemoMode);
  runApp(BengalLedgerApp(store: store));
}

class BengalLedgerApp extends StatefulWidget {
  final LedgerStore? store;

  /// What Android hands over when the app is opened from outside.
  final IncomingSource incoming;

  /// Where screen 28 gets its proof. Left out, it asks Android, and the demo
  /// shows the three permissions of the release build.
  final ProofSource? proofSource;

  /// The time, for the lock. Tests give their own.
  final DateTime Function() clock;

  /// Where an old ledger that this version could not read is saved. Left
  /// out, the phone asks where. True when the file was written.
  final Future<bool> Function(String name, Uint8List bytes)? saveOldLedger;

  /// How long the app may be away before it asks to be unlocked again.
  static const Duration lockAfter = Duration(minutes: 1);

  const BengalLedgerApp({
    super.key,
    this.store,
    this.incoming = const AndroidIncomingSource(),
    this.proofSource,
    this.clock = DateTime.now,
    this.saveOldLedger,
  });

  @override
  State<BengalLedgerApp> createState() => _BengalLedgerAppState();
}

class _BengalLedgerAppState extends State<BengalLedgerApp>
    with WidgetsBindingObserver {
  late final LedgerStore _store;
  late final bool _ownsStore;
  final GlobalKey<NavigatorState> _navKey = GlobalKey<NavigatorState>();

  /// The open tab: 0 = Home, 1 = Ledger, 2 = People, 3 = Reports.
  final ValueNotifier<int> _tab = ValueNotifier<int>(0);

  DateTime? _leftAt;
  bool _wasOpen = false;
  bool _takingIncoming = false;

  /// Unlocked, past the first run, and ready: the ledger is on screen.
  bool get _open =>
      _store.ready &&
      !_store.oldLedgerUnread &&
      !_store.locked &&
      _store.firstRunDone;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ownsStore = widget.store == null;
    _store = widget.store ?? LedgerStore();
    _store.addListener(_onStore);
    if (!_store.ready) {
      _store.init(demo: kDemoMode);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _onStore());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _store.removeListener(_onStore);
    if (_ownsStore) {
      _store.disposeStore();
    }
    _tab.dispose();
    super.dispose();
  }

  /// The ledger has just come on screen: at the start, after the first run,
  /// or after the lock. Read what is new and take what was handed over.
  void _onStore() {
    final open = _open;
    if (open && !_wasOpen) {
      _wasOpen = true;
      _onOpened();
    } else if (!open) {
      _wasOpen = false;
    }
  }

  void _onOpened() {
    // Not awaited: Home shows what is there while the inbox is read.
    unawaited(_store.readInbox());
    unawaited(_takeIncoming());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _leftAt ??= widget.clock();
      case AppLifecycleState.resumed:
        final leftAt = _leftAt;
        _leftAt = null;
        if (leftAt != null &&
            _store.appLockEnabled &&
            widget.clock().difference(leftAt) >= BengalLedgerApp.lockAfter) {
          _store.lockApp();
          return;
        }
        if (_open) _onOpened();
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  /// Text shared from the messages app, and the home-screen shortcut.
  Future<void> _takeIncoming() async {
    if (_takingIncoming) return;
    _takingIncoming = true;
    try {
      final text = await widget.incoming.takeSharedText();
      final ctx = _navKey.currentContext;
      if (text != null && ctx != null && ctx.mounted) {
        await takeIncomingText(
          ctx,
          _store,
          text,
          origin: MessageOrigin.shared,
        );
      }
      final shortcut = await widget.incoming.takeShortcut();
      if (shortcut == 'add_entry') _openAdd();
    } finally {
      _takingIncoming = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        return MaterialApp(
          navigatorKey: _navKey,
          title: 'Bengal Ledger',
          theme: LedgerTheme.light(),
          darkTheme: LedgerTheme.dark(),
          themeMode: ThemeMode.system,
          debugShowCheckedModeBanner: false,
          // The lock covers every screen, the ones opened over Home too.
          builder: (context, child) {
            final locked = _store.ready && _store.locked;
            return Stack(
              children: [
                Offstage(
                  offstage: locked,
                  child: child ?? const SizedBox.shrink(),
                ),
                if (locked) Positioned.fill(child: LockScreen(store: _store)),
              ],
            );
          },
          home: _buildRoot(context),
        );
      },
    );
  }

  Widget _buildRoot(BuildContext context) {
    final s = _store.strings;
    if (!_store.ready) {
      return Scaffold(
        body: Center(
          child: Text(
            s.t('app_name'),
            style: LedgerTokens.title(LedgerTokens.lightPalette.ink),
          ),
        ),
      );
    }

    // The update of a ledger kept by an earlier version did not go through.
    // The old file is as it was.
    if (_store.oldLedgerUnread) {
      return _OldLedgerSafe(
        store: _store,
        save: widget.saveOldLedger ?? _saveWithPhone,
      );
    }

    if (!_store.firstRunDone) {
      return FirstRunFlow(
        store: _store,
        onOpenProof: _openProof,
        onPasteMessage: _pasteMessage,
        onBringStatement: _bringStatement,
      );
    }

    return LedgerShell(
      store: _store,
      onAdd: _openAdd,
      tab: _tab,
      tabViews: [
        HomeScreen(
          store: _store,
          onRefresh: () async {
            await _store.readInbox();
          },
          onOpenSearch: () => _push(
            (_) => SearchScreen(store: _store, onOpenEntry: _openEntry),
          ),
          onOpenSettings: () => _push(
            (_) => SettingsScreen(
              store: _store,
              onOpenCountry: () => _push(
                (_) => WhereYouBankScreen(store: _store, fromSettings: true),
              ),
              onOpenWhatAppCanDo: _openProof,
              onOpenPasteMessage: _pasteMessage,
              onOpenStatementImport: _bringStatement,
              onOpenAccount: _openAccount,
            ),
          ),
          onOpenReview: () => _push((_) => ReviewScreen(store: _store)),
          onOpenUpdated: _openUpdated,
          onOpenAccount: _openAccount,
          onOpenGap: (BalanceCheck chk) {
            final computed = _store.computedChecks
                .where((c) =>
                    c.accountId == chk.accountId &&
                    c.fromMessageId == chk.fromMessageId &&
                    c.toMessageId == chk.toMessageId)
                .firstOrNull;
            if (computed != null) _openGap(computed);
          },
          onOpenNotConfirmed: _openNotConfirmed,
          onOpenEntry: _openEntry,
          // "See ledger" and "See reports" go to their tabs.
          onSeeAllEntries: () => _tab.value = 1,
          onSeeReports: () => _tab.value = 3,
          onOpenComingUp: _openComingUp,
        ),
        LedgerScreen(
          store: _store,
          onOpenEntry: _openEntry,
          onOpenGap: _openGap,
          onOpenSearch: () => _push(
            (_) => SearchScreen(store: _store, onOpenEntry: _openEntry),
          ),
        ),
        PeopleScreen(
          store: _store,
          onOpenPerson: (person) => _push(
            (_) => PersonScreen(
              store: _store,
              person: person,
              onOpenEntry: _openEntry,
            ),
          ),
          onOpenComingUp: _openComingUp,
        ),
        ReportsScreen(
          store: _store,
          onOpenStatement: () => _push((_) => StatementScreen(store: _store)),
          onOpenYear: () => _push((_) => YearScreen(store: _store)),
          onFilterLedger: ({String? kind, String? category, String? monthKey}) =>
              _openLedger(kind: kind, category: category, monthKey: monthKey),
        ),
      ],
    );
  }

  void _push(WidgetBuilder builder) {
    _navKey.currentState?.push(MaterialPageRoute<void>(builder: builder));
  }

  void _openAdd() => _push((_) => AddEntryScreen(store: _store));

  void _openAccount(Account acc) {
    if (acc.id == null) return;
    _push(
      (_) => AccountScreen(
        store: _store,
        accountId: acc.id!,
        onOpenEntry: _openEntry,
        onOpenGap: _openGap,
      ),
    );
  }

  /// Screen 26, from the account row on Home that reads "not confirmed".
  /// A message the ledger can no longer lay out is answered in Review.
  void _openNotConfirmed(LedgerMessage message) {
    final view = _store.heldView(message);
    if (view == null) {
      _push((_) => ReviewScreen(store: _store));
      return;
    }
    _push(
      (_) => NotConfirmedScreen.forHeld(
        store: _store,
        view: view,
        onNeverCame: () => _store.answerHeldMessage(message, came: false),
        onIsInBalance: () => _store.answerHeldMessage(message, came: true),
      ),
    );
  }

  void _openComingUp() => _push(
        (_) => ComingUpScreen(store: _store, daysCovered: _daysCovered()),
      );

  /// The entries an update now counts another way, in the ledger. The line
  /// on Home that led here has done its work.
  void _openUpdated(UpdateNotice notice) {
    unawaited(_store.updateNoticeDone());
    _push(
      (ctx) => Scaffold(
        backgroundColor: LedgerPalette.of(ctx).canvas,
        appBar: AppBar(),
        body: LedgerScreen(
          store: _store,
          onOpenEntry: _openEntry,
          onOpenGap: _openGap,
          onlyEntryIds: notice.entryIds,
          onlyLabel: _store.strings.t('update_chip'),
        ),
      ),
    );
  }

  Future<bool> _saveWithPhone(String name, Uint8List bytes) async {
    final saved = await FilePicker.saveFile(
      fileName: name,
      bytes: bytes,
      dialogTitle: _store.strings.t('old_ledger_file_title'),
    );
    return saved != null;
  }

  /// Screen 06 over the tabs, with the filter of the row that opened it.
  void _openLedger({String? kind, String? category, String? monthKey}) {
    _push(
      (ctx) => Scaffold(
        backgroundColor: LedgerPalette.of(ctx).canvas,
        appBar: AppBar(),
        body: LedgerScreen(
          store: _store,
          onOpenEntry: _openEntry,
          onOpenGap: _openGap,
          onOpenSearch: () => _push(
            (_) => SearchScreen(store: _store, onOpenEntry: _openEntry),
          ),
          initialKind: kind,
          initialCategory: category,
          initialMonthKey: monthKey,
        ),
      ),
    );
  }

  /// Screen 28: what this app can do.
  void _openProof() {
    final source = widget.proofSource ??
        (_store.isDemo ? FakeProofSource.demo : const AndroidProofSource());
    _push((_) => WhatAppCanDoScreen(store: _store, proofSource: source));
  }

  Future<void> _pasteMessage() async {
    final ctx = _navKey.currentContext;
    if (ctx == null || !ctx.mounted) return;
    await showPasteMessage(ctx, _store);
  }

  Future<void> _bringStatement() async {
    final ctx = _navKey.currentContext;
    if (ctx == null || !ctx.mounted) return;
    await bringInStatement(ctx, _store);
  }

  void _openEntry(LedgerEntry e) {
    if (e.id == null) return;
    _push((_) => EntryDetailScreen(store: _store, entryId: e.id!));
  }

  int? _daysCovered() {
    final res = ReportsEngine.daysCovered(
      entries: _store.entries
          .where((e) => e.id != null)
          .map((e) => EntryRecord(
                id: e.id!,
                kind: e.kind,
                amountMinor: e.amountMinor,
                feeMinor: e.feeMinor,
                currency: e.currency,
                accountId: e.accountId,
                toAccountId: e.toAccountId,
                occurredAtMs: e.occurredAt,
                source: e.source,
                purse: e.purse,
              ))
          .toList(),
      now: _store.now,
      currency: _store.primaryPack.currency,
      totalBalanceMinor: _store.totalBalanceMinor,
      purseFilter: _store.purseFilter,
    );
    return res?.daysCovered;
  }

  void _openGap(ComputedCheck c) {
    _push((_) => MissingMoneyScreen(store: _store, check: c));
  }
}

/// "Your old ledger is safe. This update could not read it.", with the
/// option to export it. Not drawn in `05`: a title, a line and one button.
class _OldLedgerSafe extends StatefulWidget {
  final LedgerStore store;
  final Future<bool> Function(String name, Uint8List bytes) save;

  const _OldLedgerSafe({required this.store, required this.save});

  @override
  State<_OldLedgerSafe> createState() => _OldLedgerSafeState();
}

class _OldLedgerSafeState extends State<_OldLedgerSafe> {
  bool _busy = false;

  /// What the last export came to, said under the button.
  String? _said;

  Future<void> _export() async {
    final s = widget.store.strings;
    setState(() => _busy = true);
    var saved = false;
    try {
      final bytes = await widget.store.oldLedgerBytes();
      if (bytes != null) {
        saved = await widget.save('bengal-ledger-old.db', bytes);
      }
    } catch (_) {
      saved = false;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _said = s.t(saved ? 'old_ledger_exported' : 'old_ledger_not_exported');
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final s = widget.store.strings;
    return Scaffold(
      backgroundColor: p.canvas,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(LedgerTokens.sidePadding),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(s.t('app_name'), style: LedgerTokens.title(p.ink)),
              const SizedBox(height: LedgerTokens.space12),
              Text(s.t('old_ledger_safe'), style: LedgerTokens.body(p.ink)),
              const SizedBox(height: LedgerTokens.space20),
              LedgerButton(
                label: s.t('old_ledger_export'),
                expand: true,
                onPressed: _busy ? null : _export,
              ),
              if (_said != null) ...[
                const SizedBox(height: LedgerTokens.space12),
                Text(_said!, style: LedgerTokens.small(p.ink2)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
