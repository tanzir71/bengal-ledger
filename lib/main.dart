import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'app/ledger_store.dart';
import 'app/shell.dart';
import 'app/theme.dart';
import 'app/tokens.dart';
import 'data/models.dart';
import 'screens/add_entry_screen.dart';
import 'screens/entry_detail_screen.dart';
import 'screens/home_screen.dart';
import 'screens/ledger_screen.dart';
import 'screens/review_screen.dart';
import 'screens/search_screen.dart';
import 'screens/settings_screen.dart';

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

    return LedgerShell(
      store: _store,
      onAdd: () => _navKey.currentState?.push(
        MaterialPageRoute<void>(builder: (_) => AddEntryScreen(store: _store)),
      ),
      tabViews: [
        HomeScreen(
          store: _store,
          onOpenSearch: () => _navKey.currentState?.push(
            MaterialPageRoute<void>(builder: (_) => const SearchScreen()),
          ),
          onOpenSettings: () => _navKey.currentState?.push(
            MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
          ),
          onOpenReview: () => _navKey.currentState?.push(
            MaterialPageRoute<void>(builder: (_) => ReviewScreen(store: _store)),
          ),
          onOpenAccount: (Account acc) => _navKey.currentState?.push(
            MaterialPageRoute<void>(
              builder: (_) => Scaffold(
                appBar: AppBar(title: Text(acc.name)),
                body: LedgerScreen(
                  store: _store,
                  initialAccountId: acc.id,
                  onOpenEntry: (e) => _openEntry(e),
                ),
              ),
            ),
          ),
          onOpenEntry: _openEntry,
          onSeeAllEntries: () => _navKey.currentState?.push(
            MaterialPageRoute<void>(
              builder: (_) => Scaffold(
                appBar: AppBar(title: Text(s.t('tab_ledger'))),
                body: LedgerScreen(store: _store, onOpenEntry: _openEntry),
              ),
            ),
          ),
        ),
        LedgerScreen(store: _store, onOpenEntry: _openEntry),
        SafeArea(
          child: Center(child: Text(s.t('tab_people'))),
        ),
        SafeArea(
          child: Center(child: Text(s.t('tab_reports'))),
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
}
