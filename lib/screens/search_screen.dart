import 'package:flutter/material.dart';
import '../database_helper.dart';
import '../models/transaction.dart';
import '../widgets/transaction_card.dart';
import 'cod_entry_screen.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final DatabaseHelper _dbHelper = DatabaseHelper();
  final TextEditingController _searchController = TextEditingController();
  
  List<AppTransaction> _searchResults = [];
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
  }

  Future<void> _performSearch(String query) async {
    if (query.trim().isEmpty) {
      setState(() {
        _searchResults = [];
        _isLoading = false;
      });
      return;
    }

    setState(() => _isLoading = true);
    final results = await _dbHelper.searchTransactions(query);
    
    setState(() {
      _searchResults = results;
      _isLoading = false;
    });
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
                    ).then((_) => _performSearch(_searchController.text));
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.delete, color: Colors.red),
                  title: const Text('Delete', style: TextStyle(color: Colors.red)),
                  onTap: () async {
                    await _dbHelper.deleteTransaction(tx.id!);
                    if (mounted) Navigator.pop(ctx);
                    _performSearch(_searchController.text);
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
        title: TextField(
          controller: _searchController,
          autofocus: true,
          decoration: InputDecoration(
            hintText: 'Search SMS, senders, notes...',
            border: InputBorder.none,
            hintStyle: TextStyle(color: Colors.grey[400]),
          ),
          style: TextStyle(color: Theme.of(context).textTheme.bodyLarge?.color ?? Colors.black),
          onChanged: _performSearch,
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.clear),
            onPressed: () {
              _searchController.clear();
              _performSearch('');
            },
          )
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _searchResults.isEmpty && _searchController.text.isNotEmpty
              ? const Center(child: Text('No matching transactions found.'))
              : _searchResults.isEmpty
                  ? const Center(child: Text('Type to start searching...'))
                  : ListView.builder(
                      padding: const EdgeInsets.only(left: 16, right: 16, top: 16, bottom: 40),
                      itemCount: _searchResults.length,
                      itemBuilder: (context, index) {
                        return TransactionCard(
                          transaction: _searchResults[index],
                          showDetails: true,
                          onTap: () => _showActionOptions(context, _searchResults[index]),
                        );
                      },
                    ),
    );
  }
}
