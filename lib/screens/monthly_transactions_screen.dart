import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../database_helper.dart';
import '../models/transaction.dart';
import '../widgets/transaction_card.dart';
import 'cod_entry_screen.dart';

class MonthlyTransactionsScreen extends StatefulWidget {
  final String month; // Format: yyyy-MM

  const MonthlyTransactionsScreen({super.key, required this.month});

  @override
  State<MonthlyTransactionsScreen> createState() => _MonthlyTransactionsScreenState();
}

class _MonthlyTransactionsScreenState extends State<MonthlyTransactionsScreen> {
  final DatabaseHelper _dbHelper = DatabaseHelper();
  List<AppTransaction> transactions = [];
  bool isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadTransactions();
  }

  String _formatMonthTitle() {
    try {
      final parts = widget.month.split('-');
      final year = parts[0];
      final month = int.parse(parts[1]);
      const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
      return '${months[month - 1]} $year';
    } catch (_) {
      return widget.month;
    }
  }

  Future<void> _loadTransactions() async {
    try {
      final parts = widget.month.split('-');
      final year = int.parse(parts[0]);
      final month = int.parse(parts[1]);
      
      final startDate = DateTime(year, month, 1);
      final endDate = DateTime(year, month + 1, 0); // Last day of month
      
      final formatter = DateFormat('yyyy-MM-dd');
      
      final tx = await _dbHelper.getTransactions(
        startDate: formatter.format(startDate),
        endDate: formatter.format(endDate),
      );
      
      setState(() {
        transactions = tx;
        isLoading = false;
      });
    } catch (e) {
      setState(() => isLoading = false);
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
                    ).then((_) => _loadTransactions());
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.delete, color: Colors.red),
                  title: const Text('Delete', style: TextStyle(color: Colors.red)),
                  onTap: () async {
                    await _dbHelper.deleteTransaction(tx.id!);
                    if (mounted) Navigator.pop(ctx);
                    _loadTransactions();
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
    return Scaffold(
      appBar: AppBar(
        title: Text(_formatMonthTitle()),
        actions: [
          IconButton(
            icon: const Icon(Icons.search),
            onPressed: () => Navigator.pushNamed(context, '/search').then((_) => _loadTransactions()),
          ),
        ],
      ),
      body: isLoading 
        ? const Center(child: CircularProgressIndicator())
        : transactions.isEmpty 
          ? const Center(child: Text('No transactions found.'))
          : ListView.builder(
              padding: const EdgeInsets.only(left: 16, right: 16, top: 16, bottom: 40),
              itemCount: transactions.length,
              itemBuilder: (context, index) {
                return TransactionCard(
                  transaction: transactions[index],
                  onTap: () => _showActionOptions(context, transactions[index]),
                );
              },
            ),
    );
  }
}
