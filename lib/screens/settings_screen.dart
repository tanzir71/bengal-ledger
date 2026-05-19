import 'package:flutter/material.dart';
import '../services/export_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final ExportService _exportService = ExportService();
  String _selectedCountry = 'Bangladesh (BDT)';

  final List<String> _countries = [
    'Bangladesh (BDT)',
    'India (INR)',
    'Pakistan (PKR)',
    'Philippines (PHP)',
    'Nigeria (NGN)'
  ];

  Future<void> _exportData() async {
    String? path = await _exportService.exportToCsv();
    if (mounted) {
      if (path != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Statement exported locally: $path')),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to export data')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DropdownButtonFormField<String>(
            value: _selectedCountry,
            decoration: const InputDecoration(
              labelText: 'Select Country / Currency',
              helperText: 'Note: In this MVP, this only changes labels for new entries.'
            ),
            items: _countries.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
            onChanged: (val) {
              if (val != null) setState(() => _selectedCountry = val);
            },
          ),
          const SizedBox(height: 32),
          ListTile(
            leading: const Icon(Icons.people),
            title: const Text('Custom SMS Senders'),
            subtitle: const Text('Add senders to always treat as transactions'),
            onTap: () => Navigator.pushNamed(context, '/custom_senders'),
          ),
          ListTile(
            leading: const Icon(Icons.restore_from_trash),
            title: const Text('Deleted Transactions'),
            subtitle: const Text('Restore previously deleted transactions'),
            onTap: () => Navigator.pushNamed(context, '/deleted_transactions'),
          ),
          const SizedBox(height: 32),
          OutlinedButton.icon(
            icon: const Icon(Icons.file_download),
            label: const Text('Export as CSV'),
            onPressed: _exportData,
          )
        ],
      ),
    );
  }
}
