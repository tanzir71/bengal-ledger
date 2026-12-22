/// Unchanged copy of version 1's `_parseMessage` from `lib/services/sms_service.dart`
/// at commit 12e43c0. Never edit this file after it is committed.
library;

class V1Result {
  final double amount;
  final String type; // 'Income' or 'Expense'

  const V1Result({required this.amount, required this.type});

  @override
  String toString() => 'V1Result(amount: $amount, type: $type)';
}

V1Result? v1ParseMessage({
  required String sender,
  required String body,
  Set<String> customSendersLower = const {},
}) {
  double? amount;
  String type = 'Expense';

  final amountRegex = RegExp(
    r'(?:BDT|Tk|Tk\.|Amount|Total|by|for|with|received|paid|debited|credited|balance|payment|cod|cash on delivery)\s*:?\s*(?:BDT|Tk\.|Tk)?\s*([0-9,]+\.?[0-9]*)',
    caseSensitive: false,
  );
  final match = amountRegex.firstMatch(body);

  if (match != null && match.group(1) != null) {
    final amtStr = match.group(1)!.replaceAll(',', '');
    amount = double.tryParse(amtStr);
  }

  final isCustomSender = customSendersLower.contains(sender.toLowerCase());

  if (amount == null) {
    if (isCustomSender) {
      final fallbackRegex = RegExp(r'([0-9,]+\.?[0-9]*)');
      final fallbackMatch = fallbackRegex.firstMatch(body);
      if (fallbackMatch != null && fallbackMatch.group(1) != null) {
        amount = double.tryParse(fallbackMatch.group(1)!.replaceAll(',', '')) ?? 0.0;
      } else {
        amount = 0.0;
      }
    } else {
      return null;
    }
  }

  if (body.toLowerCase().contains('received') ||
      body.toLowerCase().contains('cash in') ||
      body.toLowerCase().contains('credited') ||
      body.toLowerCase().contains('remittance')) {
    type = 'Income';
  } else {
    type = 'Expense';
  }

  return V1Result(amount: amount, type: type);
}
