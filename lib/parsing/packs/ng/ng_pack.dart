import '../../models.dart';
import '../../text_tidy.dart';

/// Nigeria pack (NGN, thousand grouping, year starts Jan: GTBank, Zenith, Moniepoint, OPay).
/// Pure Dart — imports neither Flutter nor sqflite.
class NigeriaPack extends CountryPack {
  @override
  String get id => 'ng';

  @override
  String get country => 'Nigeria';

  @override
  String get countryBn => 'নাইজেরিয়া';

  @override
  String get currency => 'NGN';

  @override
  String get moneyName => 'naira';

  @override
  String get moneyNameBn => 'নাইরা';

  @override
  List<String> get signs => const ['NGN', 'N', '₦'];

  @override
  String get showSign => '₦';

  @override
  String get grouping => 'thousand';

  @override
  int get yearStartsMonth => 1;

  @override
  PackTrust get trust => PackTrust.proving;

  @override
  String get summary => 'GTBank, Zenith, Moniepoint and OPay';

  @override
  List<String> get leftOut => const [
        'Banks charge for each SMS alert, and some people have moved to email. Those payments leave no SMS.',
        'A transfer fee often arrives as its own message. The app joins it to the transfer.',
      ];

  @override
  List<ProviderSpec> get providers => const [
        ProviderSpec(name: 'GTBank', type: 'bank', senders: ['GTBank']),
        ProviderSpec(
          name: 'Zenith Bank',
          type: 'bank',
          senders: ['ZENITHBANK'],
        ),
        ProviderSpec(name: 'Moniepoint', type: 'bank', senders: ['Moniepoint']),
        ProviderSpec(name: 'OPay', type: 'wallet', senders: ['OPay']),
      ];

  @override
  Reading? parseForProvider(
    ProviderSpec provider,
    String cleanedBody,
    int receivedAtMs,
  ) {
    switch (provider.name) {
      case 'GTBank':
        return _parseGtbank(cleanedBody);
      case 'Moniepoint':
        return _parseMoniepoint(cleanedBody);
      case 'Zenith Bank':
        return _parseZenith(cleanedBody);
      case 'OPay':
        return _parseOpay(cleanedBody);
      default:
        return null;
    }
  }

  Reading? _parseGtbank(String body) {
    final acc = RegExp(r'Acct:\s*([^\s\n]+)', caseSensitive: false).firstMatch(body)?.group(1);
    final amtM = RegExp(
      r'Amt:\s*(?:NGN|₦|N)?\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s*(DR|CR)',
      caseSensitive: false,
    ).firstMatch(body);
    if (amtM == null) return null;

    final amountMinor = parseAmountMinor(amtM.group(1)!);
    final isDr = amtM.group(2)!.toUpperCase() == 'DR';
    final balM = RegExp(
      r'Bal:\s*(?:NGN|₦|N)?\s*([0-9][0-9,]*(?:\.[0-9]+)?)',
      caseSensitive: false,
    ).firstMatch(body);
    final balanceMinor = balM != null ? parseAmountMinor(balM.group(1)!) : null;
    final desc = RegExp(r'Desc:\s*([^\n]+)', caseSensitive: false).firstMatch(body)?.group(1)?.trim() ?? '';
    final descUpper = desc.toUpperCase();

    // 1. Standalone NIP commission / transfer fee
    if (isDr && descUpper.contains('COMMISSION')) {
      return Reading(
        result: ParseResult.money,
        kind: 'charge',
        direction: FlowDirection.outflow,
        amountMinor: amountMinor,
        balanceMinor: balanceMinor,
        currency: currency,
        accountMask: acc,
        accountType: 'bank',
        accountName: 'GTBank',
        provider: 'GTBank',
        party: desc,
        layoutId: 'ng_gtbank_charge',
      );
    }

    // 2. Own account transfer -> ask "same money?"
    if (descUpper.contains('OWN ACCOUNT TRANSFER')) {
      return Reading(
        result: ParseResult.unsure,
        ask: AskReason.sameMoney,
        kind: 'move',
        direction: isDr ? FlowDirection.outflow : FlowDirection.inflow,
        amountMinor: amountMinor,
        balanceMinor: balanceMinor,
        currency: currency,
        accountMask: acc,
        accountType: 'bank',
        accountName: 'GTBank',
        provider: 'GTBank',
        layoutId: 'ng_gtbank_own_transfer',
      );
    }

    // 3. Outward transfer -> ask "what for", extract party after hyphen if present
    if (isDr && descUpper.contains('OUTWARD TRANSFER')) {
      String? party;
      final dashIdx = desc.lastIndexOf('-');
      if (dashIdx >= 0 && dashIdx + 1 < desc.length) {
        party = desc.substring(dashIdx + 1).trim();
      }
      return Reading(
        result: ParseResult.unsure,
        ask: AskReason.whatFor,
        kind: 'spend',
        direction: FlowDirection.outflow,
        amountMinor: amountMinor,
        balanceMinor: balanceMinor,
        currency: currency,
        accountMask: acc,
        accountType: 'bank',
        accountName: 'GTBank',
        provider: 'GTBank',
        party: party,
        layoutId: 'ng_gtbank_outward_transfer',
      );
    }

    return null;
  }

  Reading? _parseMoniepoint(String body) {
    final isCredit = body.toUpperCase().contains('CREDIT ALERT');
    final acc = RegExp(r'Acc:\s*([^\s\n]+)', caseSensitive: false).firstMatch(body)?.group(1);
    final amtM = RegExp(
      r'Amt:\s*(?:NGN|₦|N)?\s*([0-9][0-9,]*(?:\.[0-9]+)?)',
      caseSensitive: false,
    ).firstMatch(body);
    if (amtM == null) return null;
    final balM = RegExp(
      r'Bal:\s*(?:NGN|₦|N)?\s*([0-9][0-9,]*(?:\.[0-9]+)?)',
      caseSensitive: false,
    ).firstMatch(body);
    final desc = RegExp(r'Desc:\s*([^\n]+)', caseSensitive: false).firstMatch(body)?.group(1)?.trim();
    String? party = desc;
    if (party != null) {
      party = party.replaceFirst(RegExp(r'^Transfer\s+from\s+', caseSensitive: false), '').trim();
    }

    if (isCredit) {
      return Reading(
        result: ParseResult.money,
        kind: 'income',
        direction: FlowDirection.inflow,
        amountMinor: parseAmountMinor(amtM.group(1)!),
        balanceMinor: balM != null ? parseAmountMinor(balM.group(1)!) : null,
        currency: currency,
        accountMask: acc,
        accountType: 'bank',
        accountName: 'Moniepoint',
        provider: 'Moniepoint',
        party: party,
        layoutId: 'ng_moniepoint_credit',
      );
    }
    return null;
  }

  Reading? _parseZenith(String body) {
    final acc = RegExp(r'Acct:\s*([^\s\n]+)', caseSensitive: false).firstMatch(body)?.group(1);
    final amtM = RegExp(
      r'(DR|CR)\s+Amt:\s*(?:NGN|₦|N)?\s*([0-9][0-9,]*(?:\.[0-9]+)?)',
      caseSensitive: false,
    ).firstMatch(body);
    if (amtM == null) return null;
    final balM = RegExp(
      r'Bal:\s*(?:NGN|₦|N)?\s*([0-9][0-9,]*(?:\.[0-9]+)?)',
      caseSensitive: false,
    ).firstMatch(body);
    final posM = RegExp(r'POS\s+PURCHASE\s+([^\n]+)', caseSensitive: false).firstMatch(body);
    if (posM != null && amtM.group(1)!.toUpperCase() == 'DR') {
      return Reading(
        result: ParseResult.money,
        kind: 'spend',
        direction: FlowDirection.outflow,
        amountMinor: parseAmountMinor(amtM.group(2)!),
        balanceMinor: balM != null ? parseAmountMinor(balM.group(1)!) : null,
        currency: currency,
        accountMask: acc,
        accountType: 'bank',
        accountName: 'Zenith Bank',
        provider: 'Zenith Bank',
        party: posM.group(1)!.trim(),
        layoutId: 'ng_zenith_pos',
      );
    }
    return null;
  }

  Reading? _parseOpay(String body) {
    final m = RegExp(
      r'(?:NGN|₦|N)\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s+has\s+been\s+debited\s+for\s+Card\s+Payment\s+via\s+POS',
      caseSensitive: false,
    ).firstMatch(body);
    if (m != null) {
      return Reading(
        result: ParseResult.unsure,
        ask: AskReason.whoOrWhere,
        kind: 'spend',
        direction: FlowDirection.outflow,
        amountMinor: parseAmountMinor(m.group(1)!),
        balanceMinor: null,
        currency: currency,
        accountType: 'wallet',
        accountName: 'OPay',
        provider: 'OPay',
        layoutId: 'ng_opay_pos',
      );
    }
    return null;
  }
}
