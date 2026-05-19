import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'theme.dart';
import 'screens/dashboard_screen.dart';
import 'screens/transaction_list_screen.dart';
import 'screens/cod_entry_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/custom_senders_screen.dart';
import 'screens/deleted_transactions_screen.dart';
import 'screens/search_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('en_US', null);
  runApp(const BengalLedgerApp());
}

class BengalLedgerApp extends StatelessWidget {
  const BengalLedgerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Bengal Ledger',
      theme: AppTheme.lightTheme,
      home: const DashboardScreen(),
      routes: {
        '/transactions': (context) => const TransactionListScreen(),
        '/add_cod': (context) => const CodEntryScreen(),
        '/settings': (context) => const SettingsScreen(),
        '/custom_senders': (context) => const CustomSendersScreen(),
        '/deleted_transactions': (context) => const DeletedTransactionsScreen(),
        '/search': (context) => const SearchScreen(),
      },
      debugShowCheckedModeBanner: false,
    );
  }
}
