import 'package:flutter/material.dart';
import '../database_helper.dart';
import '../models/country_currency.dart';
import '../theme.dart';
import 'monthly_transactions_screen.dart';
import 'deleted_transactions_screen.dart';

class TransactionListScreen extends StatefulWidget {
  const TransactionListScreen({super.key});

  @override
  State<TransactionListScreen> createState() => _TransactionListScreenState();
}

class _TransactionListScreenState extends State<TransactionListScreen> {
  final DatabaseHelper _dbHelper = DatabaseHelper();
  List<Map<String, dynamic>> monthlySummaries = [];
  bool isLoading = true;
  CountryCurrency _selectedCurrency = CountryCurrency.supportedCountries[0];

  @override
  void initState() {
    super.initState();
    _loadSummaries();
  }

  Future<void> _loadSummaries() async {
    final countrySetting = await _dbHelper.getSetting('selected_country') ?? 'Bangladesh (BDT)';
    _selectedCurrency = CountryCurrency.fromDisplayName(countrySetting);
    
    final summaries = await _dbHelper.getMonthlySummary();
    setState(() {
      monthlySummaries = summaries;
      isLoading = false;
    });
  }

  String _formatMonth(String monthStr) {
    // monthStr is yyyy-MM
    try {
      final parts = monthStr.split('-');
      final year = parts[0];
      final month = int.parse(parts[1]);
      const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
      return '${months[month - 1]} $year';
    } catch (_) {
      return monthStr;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Monthly Summaries'),
        actions: [
          IconButton(
            icon: const Icon(Icons.search),
            onPressed: () => Navigator.pushNamed(context, '/search').then((_) => _loadSummaries()),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const DeletedTransactionsScreen()),
            ).then((_) => _loadSummaries()),
          ),
        ],
      ),
      body: isLoading 
        ? const Center(child: CircularProgressIndicator())
        : monthlySummaries.isEmpty 
          ? const Center(child: Text('No transactions found.'))
          : ListView.builder(
              padding: const EdgeInsets.only(left: 16, right: 16, top: 16, bottom: 40),
              itemCount: monthlySummaries.length,
              itemBuilder: (context, index) {
                final summary = monthlySummaries[index];
                final monthStr = summary['month'] as String;
                final income = (summary['totalIncome'] as num).toDouble();
                final expense = (summary['totalExpense'] as num).toDouble();
                
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => MonthlyTransactionsScreen(month: monthStr),
                        ),
                      ).then((_) => _loadSummaries());
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _formatMonth(monthStr),
                            style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('Income', style: TextStyle(color: Colors.grey, fontSize: 12)),
                                  Text(
                                    '+${_selectedCurrency.symbol}${income.toStringAsFixed(2)}',
                                    style: const TextStyle(color: AppTheme.primary, fontWeight: FontWeight.bold),
                                  ),
                                ],
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  const Text('Expense', style: TextStyle(color: Colors.grey, fontSize: 12)),
                                  Text(
                                    '-${_selectedCurrency.symbol}${expense.toStringAsFixed(2)}',
                                    style: const TextStyle(color: AppTheme.onSurface, fontWeight: FontWeight.bold),
                                  ),
                                ],
                              ),
                            ],
                          )
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
