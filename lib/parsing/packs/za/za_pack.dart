import '../../models.dart';
import '../../text_tidy.dart';

/// South Africa pack (ZAR, thousand grouping, year starts March: FNB, Absa, Capitec).
/// Pure Dart — imports neither Flutter nor sqflite.
class SouthAfricaPack extends CountryPack {
  @override
  String get id => 'za';

  @override
  String get country => 'South Africa';

  @override
  String get countryBn => 'দক্ষিণ আফ্রিকা';

  @override
  String get currency => 'ZAR';

  @override
  String get moneyName => 'rand';

  @override
  String get moneyNameBn => 'র‍্যান্ড';

  @override
  List<String> get signs => const ['ZAR', 'R'];

  @override
  String get showSign => 'R';

  @override
  String get grouping => 'thousand';

  @override
  int get yearStartsMonth => 3;

  @override
  PackTrust get trust => PackTrust.proving;

  @override
  String get summary => 'FNB, Absa and Capitec';

  @override
  List<String> get leftOut => const [
        'Banks charge for SMS and send app notices for free, so some payments leave no SMS.',
        'The balance in a message is the available balance, and a card payment is held before it clears.',
      ];

  @override
  List<ProviderSpec> get providers => const [
        ProviderSpec(name: 'FNB', type: 'bank', senders: ['FNB']),
        ProviderSpec(name: 'Absa', type: 'bank', senders: ['Absa']),
        ProviderSpec(name: 'Capitec', type: 'bank', senders: ['Capitec']),
      ];

  @override
  Reading? parseForProvider(
    ProviderSpec provider,
    String cleanedBody,
    int receivedAtMs,
  ) {
    switch (provider.name) {
      case 'FNB':
        return _parseFnb(cleanedBody);
      case 'Capitec':
        return _parseCapitec(cleanedBody);
      case 'Absa':
        return _parseAbsa(cleanedBody);
      default:
        return null;
    }
  }

  Reading? _parseFnb(String body) {
    // 1. Reversal -> refund
    final rev = RegExp(
      r'REVERSAL\s+of\s+(?:ZAR|R)\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s+for\s+goods\s+purchased',
      caseSensitive: false,
    ).firstMatch(body);
    if (rev != null) {
      final accM = RegExp(r'a/c\.\.([0-9]+)', caseSensitive: false).firstMatch(body);
      return Reading(
        result: ParseResult.money,
        kind: 'refund',
        direction: FlowDirection.inflow,
        amountMinor: parseAmountMinor(rev.group(1)!),
        balanceMinor: null,
        currency: currency,
        accountMask: accM?.group(1),
        accountType: 'bank',
        accountName: 'FNB',
        provider: 'FNB',
        layoutId: 'za_fnb_reversal',
      );
    }

    // 2. Reserved for purchase @ MERCHANT ... Avail R51276 (rounded to whole rand -> balanceStepMinor = 100)
    final res = RegExp(
      r'(?:ZAR|R)\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s+reserved\s+for\s+purchase\s*@\s*(.+?)\s+from\s+FNB.*?a/c\.\.([0-9]+).*?Avail\s+(?:ZAR|R)\s*([0-9][0-9,]*(?:\.[0-9]+)?)',
      caseSensitive: false,
    ).firstMatch(body);
    if (res != null) {
      final availStr = res.group(4)!;
      final isWholeRand = !availStr.contains('.');
      return Reading(
        result: ParseResult.money,
        kind: 'spend',
        direction: FlowDirection.outflow,
        amountMinor: parseAmountMinor(res.group(1)!),
        balanceMinor: parseAmountMinor(availStr),
        balanceMeaning: BalanceMeaning.available,
        balanceStepMinor: isWholeRand ? 100 : 1,
        currency: currency,
        accountMask: res.group(3),
        accountType: 'bank',
        accountName: 'FNB',
        provider: 'FNB',
        party: res.group(2)!.trim(),
        layoutId: 'za_fnb_reserved',
      );
    }
    return null;
  }

  Reading? _parseCapitec(String body) {
    // Capitec: Payment - R1,000.00 from SAVINGS ACCOUNT; Ref RENT; Avail R 5,230.00; 5-Sep
    final m = RegExp(
      r'Capitec:\s*Payment\s*-\s*(?:ZAR|R)\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s+from\s+([^;]+);\s*Ref\s+([^;]+);\s*Avail\s+(?:ZAR|R)\s*([0-9][0-9,]*(?:\.[0-9]+)?)',
      caseSensitive: false,
    ).firstMatch(body);
    if (m != null) {
      return Reading(
        result: ParseResult.money,
        kind: 'spend',
        direction: FlowDirection.outflow,
        amountMinor: parseAmountMinor(m.group(1)!),
        balanceMinor: parseAmountMinor(m.group(4)!),
        balanceMeaning: BalanceMeaning.available,
        currency: currency,
        accountMask: m.group(2)!.trim(),
        accountType: 'bank',
        accountName: 'Capitec',
        provider: 'Capitec',
        party: m.group(3)!.trim(),
        layoutId: 'za_capitec_payment',
      );
    }
    return null;
  }

  Reading? _parseAbsa(String body) {
    // Absa: CHEQ1234, Wthdr, 12/05/26 MAIN ROAD - ATM WITHDRAWAL, R-100.00, Available R1,229.14.
    final m = RegExp(
      r'Absa:\s*([A-Za-z0-9]+),\s*Wthdr,[^,]+ATM\s+WITHDRAWAL,\s*(?:ZAR|R)\s*-?([0-9][0-9,]*(?:\.[0-9]+)?),\s*Available\s+(?:ZAR|R)\s*([0-9][0-9,]*(?:\.[0-9]+)?)',
      caseSensitive: false,
    ).firstMatch(body);
    if (m != null) {
      return Reading(
        result: ParseResult.money,
        kind: 'move',
        direction: FlowDirection.outflow,
        isToCash: true,
        toProvider: 'Cash',
        amountMinor: parseAmountMinor(m.group(2)!),
        balanceMinor: parseAmountMinor(m.group(3)!),
        balanceMeaning: BalanceMeaning.available,
        currency: currency,
        accountMask: m.group(1)!.trim(),
        accountType: 'bank',
        accountName: 'Absa',
        provider: 'Absa',
        layoutId: 'za_absa_atm',
      );
    }
    return null;
  }
}
