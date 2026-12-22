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
import 'screens/account_screen.dart';
import 'screens/add_entry_screen.dart';
import 'screens/coming_up_screen.dart';
import 'screens/entry_detail_screen.dart';
import 'screens/home_screen.dart';
import 'screens/ledger_screen.dart';
import 'screens/missing_money_screen.dart';
import 'screens/people_screen.dart';
import 'screens/person_screen.dart';
import 'screens/reports_screen.dart';
import 'screens/review_screen.dart';
import 'screens/search_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/statement_screen.dart';
import 'screens/where_you_bank_screen.dart';
import 'screens/year_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('en_US', null);
  final store = LedgerStore();
  await store.init(demo: kDemoMode);
  runApp(BengalLedgerApp(store: store));
}

class BengalLedgerApp extends StatefulWidget {
  final LedgerStore? store;

  const BengalLedgerApp({super.key, this.store});

  @override
  State<BengalLedgerApp> createState() => _BengalLedgerAppState();
}

class _BengalLedgerAppState extends State<BengalLedgerApp> {
  late final LedgerStore _store;
  late final bool _ownsStore;
  final GlobalKey<NavigatorState> _navKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    _ownsStore = widget.store == null;
    _store = widget.store ?? LedgerStore();
    if (!_store.ready) {
      _store.init(demo: kDemoMode);
    }
  }

  @override
  void dispose() {
    if (_ownsStore) {
      _store.disposeStore();
    }
    super.dispose();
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
          child: Text(s.t('app_name'), style: LedgerTokens.title(LedgerTokens.lightPalette.ink)),
        ),
      );
    }

    if (_store.locked) {
      return LockScreen(store: _store);
    }

    return LedgerShell(
      store: _store,
      onAdd: () => _navKey.currentState?.push(
        MaterialPageRoute<void>(builder: (_) => AddEntryScreen(store: _store)),
      ),
      tabViews: [
        HomeScreen(
          store: _store,
          onOpenSearch: () => _navKey.currentState?.push(
            MaterialPageRoute<void>(
              builder: (_) => SearchScreen(
                store: _store,
                onOpenEntry: _openEntry,
              ),
            ),
          ),
          onOpenSettings: () => _navKey.currentState?.push(
            MaterialPageRoute<void>(
              builder: (_) => SettingsScreen(
                store: _store,
                onOpenCountry: () => _navKey.currentState?.push(
                  MaterialPageRoute<void>(
                    builder: (_) => WhereYouBankScreen(
                      store: _store,
                      fromSettings: true,
                    ),
                  ),
                ),
                onOpenAccount: (Account acc) => _navKey.currentState?.push(
                  MaterialPageRoute<void>(
                    builder: (_) => AccountScreen(
                      store: _store,
                      accountId: acc.id!,
                      onOpenEntry: _openEntry,
                      onOpenGap: _openGap,
                    ),
                  ),
                ),
              ),
            ),
          ),
          onOpenReview: () => _navKey.currentState?.push(
            MaterialPageRoute<void>(builder: (_) => ReviewScreen(store: _store)),
          ),
          onOpenAccount: (Account acc) => _navKey.currentState?.push(
            MaterialPageRoute<void>(
              builder: (_) => AccountScreen(
                store: _store,
                accountId: acc.id!,
                onOpenEntry: _openEntry,
                onOpenGap: _openGap,
              ),
            ),
          ),
          onOpenGap: (BalanceCheck chk) {
            final computed = _store.computedChecks
                .where((c) =>
                    c.accountId == chk.accountId &&
                    c.fromMessageId == chk.fromMessageId &&
                    c.toMessageId == chk.toMessageId)
                .firstOrNull;
            if (computed != null) _openGap(computed);
          },
          onOpenEntry: _openEntry,
          onSeeAllEntries: () => _navKey.currentState?.push(
            MaterialPageRoute<void>(
              builder: (_) => Scaffold(
                appBar: AppBar(title: Text(s.t('tab_ledger'))),
                body: LedgerScreen(
                  store: _store,
                  onOpenEntry: _openEntry,
                  onOpenGap: _openGap,
                ),
              ),
            ),
          ),
          onOpenComingUp: () => _navKey.currentState?.push(
            MaterialPageRoute<void>(
              builder: (_) => ComingUpScreen(
                store: _store,
                daysCovered: _daysCovered(),
              ),
            ),
          ),
        ),
        LedgerScreen(
          store: _store,
          onOpenEntry: _openEntry,
          onOpenGap: _openGap,
        ),
        PeopleScreen(
          store: _store,
          onOpenPerson: (person) => _navKey.currentState?.push(
            MaterialPageRoute<void>(
              builder: (_) => PersonScreen(
                store: _store,
                person: person,
                onOpenEntry: _openEntry,
              ),
            ),
          ),
          onOpenComingUp: () => _navKey.currentState?.push(
            MaterialPageRoute<void>(
              builder: (_) => ComingUpScreen(
                store: _store,
                daysCovered: _daysCovered(),
              ),
            ),
          ),
        ),
        ReportsScreen(
          store: _store,
          onOpenStatement: () => _navKey.currentState?.push(
            MaterialPageRoute<void>(
              builder: (_) => StatementScreen(store: _store),
            ),
          ),
          onOpenYear: () => _navKey.currentState?.push(
            MaterialPageRoute<void>(
              builder: (_) => YearScreen(store: _store),
            ),
          ),
          onFilterLedger: ({String? kind, String? category}) =>
              _navKey.currentState?.push(
            MaterialPageRoute<void>(
              builder: (_) => Scaffold(
                appBar: AppBar(title: Text(category ?? kind ?? s.t('tab_ledger'))),
                body: LedgerScreen(
                  store: _store,
                  onOpenEntry: _openEntry,
                  onOpenGap: _openGap,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _openEntry(LedgerEntry e) {
    if (e.id == null) return;
    _navKey.currentState?.push(
      MaterialPageRoute<void>(
        builder: (_) => EntryDetailScreen(store: _store, entryId: e.id!),
      ),
    );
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
    _navKey.currentState?.push(
      MaterialPageRoute<void>(
        builder: (_) => MissingMoneyScreen(store: _store, check: c),
      ),
    );
  }
}
