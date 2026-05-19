import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../database_helper.dart';
import '../models/transaction.dart';
import '../theme.dart';

class CodEntryScreen extends StatefulWidget {
  final AppTransaction? transaction;

  const CodEntryScreen({super.key, this.transaction});

  @override
  State<CodEntryScreen> createState() => _CodEntryScreenState();
}

class _CodEntryScreenState extends State<CodEntryScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _vendorController = TextEditingController();
  final _notesController = TextEditingController();
  
  String _type = 'Expense';
  DateTime _selectedDate = DateTime.now();

  @override
  void initState() {
    super.initState();
    if (widget.transaction != null) {
      _type = widget.transaction!.type;
      _amountController.text = widget.transaction!.amount.toString();
      _vendorController.text = widget.transaction!.vendorOrWebsite ?? widget.transaction!.fromSender ?? '';
      _notesController.text = widget.transaction!.notes ?? '';
      try {
        _selectedDate = DateFormat('yyyy-MM-dd').parse(widget.transaction!.date);
      } catch (_) {}
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    
    final dbHelper = DatabaseHelper();
    
    final newTx = AppTransaction(
      id: widget.transaction?.id,
      date: widget.transaction?.date ?? DateFormat('yyyy-MM-dd').format(_selectedDate),
      time: widget.transaction?.time ?? DateFormat('HH:mm:ss').format(_selectedDate),
      amount: double.parse(_amountController.text),
      currency: widget.transaction?.currency ?? 'BDT',
      country: widget.transaction?.country ?? 'Bangladesh',
      type: _type,
      source: widget.transaction?.source ?? 'manual_cod',
      vendorOrWebsite: _vendorController.text.isNotEmpty ? _vendorController.text : null,
      fromSender: widget.transaction?.fromSender,
      notes: _notesController.text.isNotEmpty ? _notesController.text : null,
      isDeleted: widget.transaction?.isDeleted ?? 0,
    );

    if (widget.transaction != null) {
      await dbHelper.updateTransaction(newTx);
    } else {
      await dbHelper.insertTransaction(newTx);
    }
    
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    bool isEdit = widget.transaction != null;
    return Scaffold(
      appBar: AppBar(title: Text(isEdit ? 'Edit Transaction' : 'Add Cash / COD Payment')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                value: _type,
                decoration: const InputDecoration(labelText: 'Type'),
                items: ['Income', 'Expense'].map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
                onChanged: (val) => setState(() => _type = val!),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _amountController,
                decoration: const InputDecoration(labelText: 'Amount', prefixText: '৳ '),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                validator: (val) => (val == null || val.isEmpty || double.tryParse(val) == null) ? 'Enter valid amount' : null,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _vendorController,
                decoration: const InputDecoration(labelText: 'Vendor or Website (e.g., Daraz)'),
                validator: (val) => (val == null || val.isEmpty) ? 'Required' : null,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _notesController,
                decoration: const InputDecoration(labelText: 'Notes (Optional)'),
                maxLines: 2,
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: _save,
                child: Text(isEdit ? 'Save Changes' : 'Save Payment'),
              )
            ],
          ),
        ),
      ),
    );
  }
}
