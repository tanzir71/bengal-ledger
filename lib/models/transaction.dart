class AppTransaction {
  final int? id;
  final String date;
  final String time;
  final double amount;
  final String currency;
  final String country;
  final String type; // "Income" or "Expense"
  final String source; // "sms" or "manual_cod"
  final String? description;
  final String? fromAccount;
  final String? fromSender;
  final String? vendorOrWebsite;
  final String? notes;
  final int isDeleted;

  AppTransaction({
    this.id,
    required this.date,
    required this.time,
    required this.amount,
    required this.currency,
    required this.country,
    required this.type,
    required this.source,
    this.description,
    this.fromAccount,
    this.fromSender,
    this.vendorOrWebsite,
    this.notes,
    this.isDeleted = 0,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'date': date,
      'time': time,
      'amount': amount,
      'currency': currency,
      'country': country,
      'type': type,
      'source': source,
      'description': description,
      'from_account': fromAccount,
      'from_sender': fromSender,
      'vendor_or_website': vendorOrWebsite,
      'notes': notes,
      'is_deleted': isDeleted,
    };
  }

  factory AppTransaction.fromMap(Map<String, dynamic> map) {
    return AppTransaction(
      id: map['id'],
      date: map['date'],
      time: map['time'],
      amount: map['amount'],
      currency: map['currency'],
      country: map['country'],
      type: map['type'],
      source: map['source'],
      description: map['description'],
      fromAccount: map['from_account'],
      fromSender: map['from_sender'],
      vendorOrWebsite: map['vendor_or_website'],
      notes: map['notes'],
      isDeleted: map['is_deleted'] ?? 0,
    );
  }
}
