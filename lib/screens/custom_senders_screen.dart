import 'package:flutter/material.dart';
import '../database_helper.dart';
import '../services/sms_service.dart';
import '../theme.dart';

class CustomSendersScreen extends StatefulWidget {
  const CustomSendersScreen({super.key});

  @override
  State<CustomSendersScreen> createState() => _CustomSendersScreenState();
}

class _CustomSendersScreenState extends State<CustomSendersScreen> {
  final DatabaseHelper _dbHelper = DatabaseHelper();
  final SmsService _smsService = SmsService();
  
  List<String> customSenders = [];
  List<String> inboxSenders = [];
  bool isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => isLoading = true);
    
    // Load existing custom senders
    final senders = await _dbHelper.getCustomSenders();
    
    // Load inbox senders
    final inbox = await _smsService.getUniqueSmsSenders();
    
    setState(() {
      customSenders = senders;
      // Filter out those already added
      inboxSenders = inbox.where((s) => !senders.contains(s)).toList();
      isLoading = false;
    });
  }

  Future<void> _addSender(String senderName) async {
    if (senderName.isEmpty) return;

    await _dbHelper.insertCustomSender(senderName);
    _loadData();
  }

  Future<void> _deleteSender(String senderName) async {
    await _dbHelper.deleteCustomSender(senderName);
    _loadData();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Custom Transaction Senders'),
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Text(
                    'Add senders (for example your bank or wallet) that the app should always read as transactions.',
                    style: TextStyle(color: Colors.grey[700]),
                  ),
                ),
                if (customSenders.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16.0),
                    child: Text('Your Custom Senders', style: Theme.of(context).textTheme.titleMedium),
                  ),
                  ListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: customSenders.length,
                    itemBuilder: (context, index) {
                      final sender = customSenders[index];
                      return ListTile(
                        leading: const Icon(Icons.check_circle, color: AppTheme.primary),
                        title: Text(sender),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete, color: Colors.red),
                          onPressed: () => _deleteSender(sender),
                        ),
                      );
                    },
                  ),
                  const Divider(),
                ],
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
                  child: Text('Recent Inbox Senders', style: Theme.of(context).textTheme.titleMedium),
                ),
                Expanded(
                  child: inboxSenders.isEmpty
                    ? const Center(child: Text('No other senders found in inbox.'))
                    : ListView.builder(
                        padding: const EdgeInsets.only(bottom: 40),
                        itemCount: inboxSenders.length,
                        itemBuilder: (context, index) {
                          final sender = inboxSenders[index];
                          return ListTile(
                            leading: const Icon(Icons.person_outline, color: AppTheme.neutral),
                            title: Text(sender),
                            trailing: IconButton(
                              icon: const Icon(Icons.add_circle, color: AppTheme.secondary),
                              onPressed: () => _addSender(sender),
                            ),
                          );
                        },
                      ),
                ),
              ],
            ),
    );
  }
}
