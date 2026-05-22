import 'package:flutter/material.dart';
import '../database_helper.dart';
import '../models/transaction.dart';
import '../models/country_currency.dart';
import '../widgets/transaction_card.dart';
import '../theme.dart';
import '../services/sms_service.dart';
import 'cod_entry_screen.dart';
import 'package:intl/intl.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final DatabaseHelper _dbHelper = DatabaseHelper();
  final SmsService _smsService = SmsService();
  
  double totalIncome = 0;
  double totalExpense = 0;
  List<AppTransaction> recentTransactions = [];
  bool isLoading = false;
  String _selectedPeriod = 'Current Month';
  CountryCurrency _selectedCurrency = CountryCurrency.supportedCountries[0];

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  List<String?> _getPeriodDates() {
    DateTime now = DateTime.now();
    DateTime start;
    DateTime end;
    
    switch (_selectedPeriod) {
      case 'Current Month':
        start = DateTime(now.year, now.month, 1);
        end = DateTime(now.year, now.month + 1, 0);
        break;
      case 'Previous Month':
        start = DateTime(now.year, now.month - 1, 1);
        end = DateTime(now.year, now.month, 0);
        break;
      case 'Last 3 Months':
        start = DateTime(now.year, now.month - 2, 1);
        end = DateTime(now.year, now.month + 1, 0);
        break;
      case 'Full Year':
        start = DateTime(now.year, 1, 1);
        end = DateTime(now.year, 12, 31);
        break;
      case 'All Time':
      default:
        return [null, null];
    }
    
    final DateFormat formatter = DateFormat('yyyy-MM-dd');
    return [formatter.format(start), formatter.format(end)];
  }

  Future<void> _loadData() async {
    setState(() => isLoading = true);
    
    final countrySetting = await _dbHelper.getSetting('selected_country') ?? 'Bangladesh (BDT)';
    _selectedCurrency = CountryCurrency.fromDisplayName(countrySetting);

    final dates = _getPeriodDates();
    final startDate = dates[0];
    final endDate = dates[1];

    totalIncome = await _dbHelper.getTotalIncome(startDate: startDate, endDate: endDate);
    totalExpense = await _dbHelper.getTotalExpense(startDate: startDate, endDate: endDate);
    
    final allTx = await _dbHelper.getTransactions(startDate: startDate, endDate: endDate);
    recentTransactions = allTx.take(5).toList();
    
    setState(() => isLoading = false);
  }

  Future<void> _scanSms() async {
    setState(() => isLoading = true);
    int newRecords = await _smsService.scanAndSaveSms(_selectedCurrency.name, _selectedCurrency.code);
    await _loadData();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Scanned SMS. Added $newRecords new records.')),
      );
    }
  }

  void _showActionOptions(BuildContext context, AppTransaction tx) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
            child: Wrap(
              children: [
                if (tx.description != null && tx.description!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('SMS Body / Details', style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Colors.grey[700])),
                        const SizedBox(height: 8),
                        Text(tx.description!),
                        const Divider(),
                      ],
                    ),
                  ),
                ListTile(
                  leading: const Icon(Icons.edit),
                  title: const Text('Edit'),
                  onTap: () {
                    Navigator.pop(ctx);
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => CodEntryScreen(transaction: tx)),
                    ).then((_) => _loadData());
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.delete, color: Colors.red),
                  title: const Text('Delete', style: TextStyle(color: Colors.red)),
                  onTap: () async {
                    await _dbHelper.deleteTransaction(tx.id!);
                    if (mounted) Navigator.pop(ctx);
                    _loadData();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    double balance = totalIncome - totalExpense;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Bengal Ledger'),
        actions: [
          IconButton(
            icon: const Icon(Icons.search),
            onPressed: () => Navigator.pushNamed(context, '/search').then((_) => _loadData()),
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.pushNamed(context, '/settings').then((_) => _loadData()),
          )
        ],
      ),
      body: isLoading 
        ? const Center(child: CircularProgressIndicator()) 
        : RefreshIndicator(
            onRefresh: _loadData,
            child: ListView(
              padding: const EdgeInsets.only(left: 16, right: 16, top: 16, bottom: 120),
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Period:', style: Theme.of(context).textTheme.titleMedium),
                    DropdownButton<String>(
                      value: _selectedPeriod,
                      items: ['Current Month', 'Previous Month', 'Last 3 Months', 'Full Year', 'All Time']
                          .map((String value) {
                        return DropdownMenuItem<String>(
                          value: value,
                          child: Text(value),
                        );
                      }).toList(),
                      onChanged: (newValue) {
                        if (newValue != null) {
                          setState(() {
                            _selectedPeriod = newValue;
                          });
                          _loadData();
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _buildBalanceCard(balance),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(child: _buildSummaryCard('Income', totalIncome, true)),
                    const SizedBox(width: 16),
                    Expanded(child: _buildSummaryCard('Expense', totalExpense, false)),
                  ],
                ),
                const SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Recent Transactions', style: Theme.of(context).textTheme.headlineMedium),
                    TextButton(
                      onPressed: () => Navigator.pushNamed(context, '/transactions').then((_) => _loadData()),
                      child: const Text('See All'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (recentTransactions.isEmpty)
                  const Center(child: Padding(
                    padding: EdgeInsets.all(32.0),
                    child: Text('No transactions yet.'),
                  ))
                else ...[
                  ...recentTransactions.map((t) => TransactionCard(
                    transaction: t,
                    onTap: () => _showActionOptions(context, t),
                  )),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.center,
                    child: TextButton.icon(
                      onPressed: () => Navigator.pushNamed(context, '/transactions').then((_) => _loadData()),
                      icon: const Icon(Icons.arrow_forward, size: 16),
                      label: const Text('See All Transactions'),
                      style: TextButton.styleFrom(
                        foregroundColor: AppTheme.primary,
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
      floatingActionButton: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          FloatingActionButton(
            heroTag: 'sms',
            backgroundColor: AppTheme.secondary,
            onPressed: _scanSms,
            child: const Icon(Icons.sms),
          ),
          const SizedBox(height: 16),
          FloatingActionButton(
            heroTag: 'add',
            backgroundColor: AppTheme.primary,
            onPressed: () => Navigator.pushNamed(context, '/add_cod').then((_) => _loadData()),
            child: const Icon(Icons.add),
          ),
        ],
      ),
    );
  }

  Widget _buildBalanceCard(double balance) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.primary,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: AppTheme.primary.withOpacity(0.3),
            blurRadius: 12,
            offset: const Offset(0, 4),
          )
        ]
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => Navigator.pushNamed(context, '/transactions').then((_) => _loadData()),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Current Balance', style: TextStyle(color: Colors.white.withOpacity(0.8), fontSize: 14)),
                    Icon(Icons.arrow_forward_ios, color: Colors.white.withOpacity(0.6), size: 14),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '${_selectedCurrency.symbol} ${balance.toStringAsFixed(2)}', 
                  style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.bold, fontFamily: 'Inter'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSummaryCard(String title, double amount, bool isIncome) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.border),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => Navigator.pushNamed(context, '/transactions').then((_) => _loadData()),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(isIncome ? Icons.arrow_downward : Icons.arrow_upward, 
                             color: isIncome ? AppTheme.primary : AppTheme.neutral, size: 16),
                        const SizedBox(width: 4),
                        Text(title, style: Theme.of(context).textTheme.labelMedium),
                      ],
                    ),
                    Icon(Icons.arrow_forward_ios, color: AppTheme.neutral.withOpacity(0.4), size: 10),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '${_selectedCurrency.symbol} ${amount.toStringAsFixed(2)}',
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    color: isIncome ? AppTheme.primary : AppTheme.onSurface,
                  ),
                )
              ],
            ),
          ),
        ),
      ),
    );
  }
}
