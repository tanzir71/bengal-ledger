import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/export_service.dart';
import '../database_helper.dart';
import '../models/country_currency.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final ExportService _exportService = ExportService();
  final DatabaseHelper _dbHelper = DatabaseHelper();
  String _selectedCountry = 'Bangladesh (BDT)';
  String _selectedExportPeriod = 'All Time';

  final List<String> _countries = CountryCurrency.supportedCountries.map((c) => c.displayName).toList();

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final country = await _dbHelper.getSetting('selected_country');
    if (country != null && mounted) {
      setState(() {
        _selectedCountry = country;
      });
    }
  }

  List<String?> _getPeriodDates() {
    DateTime now = DateTime.now();
    DateTime start;
    DateTime end;
    
    switch (_selectedExportPeriod) {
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

  Future<void> _exportData() async {
    final dates = _getPeriodDates();
    final startDate = dates[0];
    final endDate = dates[1];

    String? path = await _exportService.exportToCsv(startDate: startDate, endDate: endDate);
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
        padding: const EdgeInsets.only(left: 16, right: 16, top: 16, bottom: 60),
        children: [
          DropdownButtonFormField<String>(
            value: _selectedCountry,
            decoration: const InputDecoration(
              labelText: 'Select Country / Currency',
              helperText: 'Select your country to update the currency symbol and local parser.'
            ),
            items: _countries.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
            onChanged: (val) async {
              if (val != null) {
                setState(() => _selectedCountry = val);
                await _dbHelper.saveSetting('selected_country', val);
              }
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
          const Divider(),
          const SizedBox(height: 16),
          Text('Export Transactions', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 8),
          const Text('Export your parsed transactions as a CSV spreadsheet. You can filter by date range below.', style: TextStyle(fontSize: 14)),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            value: _selectedExportPeriod,
            decoration: const InputDecoration(
              labelText: 'Export Time Period',
            ),
            items: ['Current Month', 'Previous Month', 'Last 3 Months', 'Full Year', 'All Time']
                .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                .toList(),
            onChanged: (val) {
              if (val != null) setState(() => _selectedExportPeriod = val);
            },
          ),
          const SizedBox(height: 16),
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
