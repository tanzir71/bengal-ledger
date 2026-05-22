import 'package:flutter/material.dart';
import '../database_helper.dart';
import '../models/transaction.dart';
import '../widgets/transaction_card.dart';

class DeletedTransactionsScreen extends StatefulWidget {
  const DeletedTransactionsScreen({super.key});

  @override
  State<DeletedTransactionsScreen> createState() => _DeletedTransactionsScreenState();
}

class _DeletedTransactionsScreenState extends State<DeletedTransactionsScreen> {
  final DatabaseHelper _dbHelper = DatabaseHelper();
  List<AppTransaction> deletedTransactions = [];
  bool isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadDeletedTransactions();
  }

  Future<void> _loadDeletedTransactions() async {
    final tx = await _dbHelper.getDeletedTransactions();
    setState(() {
      deletedTransactions = tx;
      isLoading = false;
    });
  }

  void _restoreTransaction(AppTransaction tx) async {
    await _dbHelper.restoreTransaction(tx.id!);
    _loadDeletedTransactions();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Transaction Restored')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Deleted Transactions'),
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : deletedTransactions.isEmpty
              ? const Center(child: Text('No deleted transactions.'))
              : ListView.builder(
                  padding: const EdgeInsets.only(left: 16, right: 16, top: 16, bottom: 40),
                  itemCount: deletedTransactions.length,
                  itemBuilder: (context, index) {
                    final tx = deletedTransactions[index];
                    return TransactionCard(
                      transaction: tx,
                      onTap: () {
                        showDialog(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('Restore Transaction?'),
                            content: const Text('This will restore the transaction back to your active list.'),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                              ElevatedButton(
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  _restoreTransaction(tx);
                                },
                                child: const Text('Restore'),
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
    );
  }
}
