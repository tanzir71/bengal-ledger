import '../../models.dart';
import '../../text_tidy.dart';

/// India pack (INR, lakh grouping, fiscal year starts April, DLT sender rules).
/// Pure Dart — imports neither Flutter nor sqflite.
class IndiaPack extends CountryPack {
  @override
  String get id => 'in';

  @override
  String get country => 'India';

  @override
  String get countryBn => 'ভারত';

  @override
  String get currency => 'INR';

  @override
  String get moneyName => 'rupees';

  @override
  String get moneyNameBn => 'রুপি';

  @override
  List<String> get signs => const ['INR', 'Rs', 'Rs.', '₹'];

  @override
  String get showSign => '₹';

  @override
  String get grouping => 'lakh';

  @override
  int get yearStartsMonth => 4;

  @override
  PackTrust get trust => PackTrust.proving;

  @override
  String get summary => 'Bank and UPI alerts from 3 banks';

  @override
  List<String> get leftOut => const [
        'Many UPI messages print no balance, so the app cannot check them.',
        'From January 2027 a bank need not send an SMS for a payment of 500 rupees or less.',
        'UPI Lite sends one summary a day, not one message per payment.',
      ];

  @override
  List<ProviderSpec> get providers => const [
        ProviderSpec(name: 'HDFC Bank', type: 'bank', senders: ['HDFCBK']),
        ProviderSpec(
          name: 'State Bank of India',
          type: 'bank',
          senders: ['SBIUPI', 'SBIINB'],
        ),
        ProviderSpec(name: 'Axis Bank', type: 'bank', senders: ['AXISBK']),
      ];

  /// Indian TRAI DLT header rule:
  /// Take the six letters after the first hyphen as the sender.
  /// Accept endings -S (service) and -T (transaction); ignore -P (promo) and -G (govt).
  @override
  SenderMatch? matchSender(String rawSender) {
    final s = rawSender.trim().toUpperCase();
    final dlt = RegExp(r'^[A-Z0-9]{2}-([A-Z0-9]{4,10})(?:-([A-Z]))?$').firstMatch(s);
    if (dlt != null) {
      final core = dlt.group(1)!;
      final suffix = dlt.group(2);
      if (suffix == 'P' || suffix == 'G') {
        return const SenderMatch.ignore();
      }
      if (suffix != null && suffix != 'S' && suffix != 'T') {
        return null;
      }
      for (final p in providers) {
        for (final cand in p.senders) {
          if (cand.toUpperCase() == core) {
            return SenderMatch.matched(p);
          }
        }
      }
      return null;
    }
    return super.matchSender(rawSender);
  }

  static final _minBalNotice = RegExp(
    r'Your\s+account\s+balance\s+is\s+(?:Rs\.?|INR|₹)\s*[0-9,.]+',
    caseSensitive: false,
  );

  @override
  Reading? parseForProvider(
    ProviderSpec provider,
    String cleanedBody,
    int receivedAtMs,
  ) {
    if (_minBalNotice.hasMatch(cleanedBody)) {
      return const Reading.ignore();
    }

    switch (provider.name) {
      case 'HDFC Bank':
        return _parseHdfc(cleanedBody, receivedAtMs);
      case 'State Bank of India':
        return _parseSbi(cleanedBody, receivedAtMs);
      case 'Axis Bank':
        return _parseAxis(cleanedBody, receivedAtMs);
      default:
        return null;
    }
  }

  Reading? _parseHdfc(String body, int receivedAtMs) {
    // Credit with Avl Bal -> unsure ("what for")
    final cred = RegExp(
      r'(?:Rs\.?|INR|₹)\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s+credited\s+to\s+A/c\s+([A-Za-z0-9*X]+).*?(?:Avl\.?\s*Bal|Bal)\s*:?\s*(?:Rs\.?|INR|₹)?\s*([0-9][0-9,]*(?:\.[0-9]+)?)',
      caseSensitive: false,
    ).firstMatch(body);
    if (cred != null) {
      return Reading(
        result: ParseResult.unsure,
        ask: AskReason.whatFor,
        kind: 'income',
        direction: FlowDirection.inflow,
        amountMinor: parseAmountMinor(cred.group(1)!),
        balanceMinor: parseAmountMinor(cred.group(3)!),
        currency: currency,
        accountMask: cred.group(2),
        accountType: 'bank',
        accountName: 'HDFC Bank',
        provider: 'HDFC Bank',
        layoutId: 'in_hdfc_credit',
      );
    }

    // UPI debit: Rs.450.00 debited from A/c XX1234 on 15-APR for UPI/610987654321-FRESH BASKET
    final upi = RegExp(
      r'(?:Rs\.?|INR|₹)\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s+debited\s+from\s+A/c\s+([A-Za-z0-9*X]+)\s+on\s+([0-9A-Za-z\-]+)\s+for\s+UPI/([0-9A-Za-z]+)-(.+?)(?:\.|$)',
      caseSensitive: false,
    ).firstMatch(body);
    if (upi != null) {
      return Reading(
        result: ParseResult.money,
        kind: 'spend',
        direction: FlowDirection.outflow,
        amountMinor: parseAmountMinor(upi.group(1)!),
        balanceMinor: null,
        currency: currency,
        accountMask: upi.group(2),
        accountType: 'bank',
        accountName: 'HDFC Bank',
        provider: 'HDFC Bank',
        reference: upi.group(4)!.trim(),
        party: upi.group(5)!.trim(),
        layoutId: 'in_hdfc_upi_debit',
      );
    }
    return null;
  }

  Reading? _parseSbi(String body, int receivedAtMs) {
    // A/C X6299 debited by 356.00 on date 26Apr26 trf to GREEN MART Refno 611234567890
    final m = RegExp(
      r'A/C\s+([A-Za-z0-9*X]+)\s+debited\s+by\s+(?:Rs\.?|INR|₹)?\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s+on\s+date\s+[0-9A-Za-z\-]+\s+trf\s+to\s+(.+?)\s+Refno\s+([A-Za-z0-9]+)',
      caseSensitive: false,
    ).firstMatch(body);
    if (m != null) {
      return Reading(
        result: ParseResult.money,
        kind: 'spend',
        direction: FlowDirection.outflow,
        amountMinor: parseAmountMinor(m.group(2)!),
        balanceMinor: null,
        currency: currency,
        accountMask: m.group(1),
        accountType: 'bank',
        accountName: 'State Bank of India',
        provider: 'State Bank of India',
        party: m.group(3)!.trim(),
        reference: m.group(4)!.trim(),
        layoutId: 'in_sbi_upi_debit',
      );
    }
    return null;
  }

  Reading? _parseAxis(String body, int receivedAtMs) {
    // INR 120 spent on UPI to CITY CABS ref 610555444333 on 15-Apr
    final m = RegExp(
      r'(?:INR|Rs\.?|₹)\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s+spent\s+on\s+UPI\s+to\s+(.+?)\s+ref\s+([A-Za-z0-9]+)',
      caseSensitive: false,
    ).firstMatch(body);
    if (m != null) {
      return Reading(
        result: ParseResult.money,
        kind: 'spend',
        direction: FlowDirection.outflow,
        amountMinor: parseAmountMinor(m.group(1)!),
        balanceMinor: null,
        currency: currency,
        accountType: 'bank',
        accountName: 'Axis Bank',
        provider: 'Axis Bank',
        party: m.group(2)!.trim(),
        reference: m.group(3)!.trim(),
        layoutId: 'in_axis_upi_spend',
      );
    }
    return null;
  }
}
