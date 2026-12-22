import '../../models.dart';
import '../../text_tidy.dart';

/// Kenya pack (KES, thousand grouping, year starts Jan, M-PESA / Fuliza / M-Shwari / Pochi / Airtel / KCB / Equity / Coop).
/// Pure Dart — imports neither Flutter nor sqflite.
class KenyaPack extends CountryPack {
  @override
  String get id => 'ke';

  @override
  String get country => 'Kenya';

  @override
  String get countryBn => 'কেনিয়া';

  @override
  String get currency => 'KES';

  @override
  String get moneyName => 'shillings';

  @override
  String get moneyNameBn => 'শিলিং';

  @override
  List<String> get signs => const ['KES', 'Ksh', 'KSh', 'Kshs.'];

  @override
  String get showSign => 'KSh';

  @override
  String get grouping => 'thousand';

  @override
  int get yearStartsMonth => 1;

  @override
  PackTrust get trust => PackTrust.proving;

  @override
  String get summary => 'M-PESA, Airtel Money and 3 banks';

  @override
  List<String> get leftOut => const [
        'M-PESA prints your balance in almost every message, so a gap shows at once.',
        'Fuliza is kept as money you owe, and M-Shwari as money put away.',
        'A bank card payment may send no SMS. Add it by hand or bring in a statement.',
      ];

  @override
  List<ProviderSpec> get providers => const [
        ProviderSpec(name: 'M-PESA', type: 'wallet', senders: ['MPESA']),
        ProviderSpec(
          name: 'Airtel Money',
          type: 'wallet',
          senders: ['AirtelMoney'],
        ),
        ProviderSpec(name: 'KCB', type: 'bank', senders: ['KCB']),
        ProviderSpec(
          name: 'Equity Bank',
          type: 'bank',
          senders: ['EQUITYBANK', 'Equity Bank'],
        ),
        ProviderSpec(
          name: 'Co-operative Bank',
          type: 'bank',
          senders: ['CoopBank'],
        ),
      ];

  @override
  Reading? parseForProvider(
    ProviderSpec provider,
    String cleanedBody,
    int receivedAtMs,
  ) {
    switch (provider.name) {
      case 'M-PESA':
        return _parseMpesa(cleanedBody);
      case 'Airtel Money':
        return _parseAirtel(cleanedBody);
      case 'KCB':
        return _parseKcb(cleanedBody);
      default:
        return null;
    }
  }

  static final _mpesaBalRe = RegExp(
    r'(?:New\s+)?M-PESA(?:\s+account)?\s+balance\s+is\s+(?:Ksh\.?|KSh|KES)\s*([0-9][0-9,]*(?:\.[0-9]+)?)',
    caseSensitive: false,
  );
  static final _mpesaFeeRe = RegExp(
    r'Transaction\s+cost,?\s*(?:Ksh\.?|KSh|KES)\s*([0-9][0-9,]*(?:\.[0-9]+)?)',
    caseSensitive: false,
  );
  static final _mpesaRefRe = RegExp(r'^([A-Z0-9]{8,14})\s+Confirmed\.?', caseSensitive: false);

  int? _extractMpesaBalance(String body) {
    final m = _mpesaBalRe.firstMatch(body);
    return m != null ? parseAmountMinor(m.group(1)!) : null;
  }

  int _extractMpesaFee(String body) {
    final m = _mpesaFeeRe.firstMatch(body);
    return m != null ? (parseAmountMinor(m.group(1)!) ?? 0) : 0;
  }

  Reading? _parseMpesa(String body) {
    // 1. Failed / insufficient funds -> ignore (even though it prints a balance!)
    if (RegExp(r'^Failed\.|Insufficient\s+funds', caseSensitive: false).hasMatch(body)) {
      return const Reading.ignore();
    }

    final ref = _mpesaRefRe.firstMatch(body)?.group(1);

    // 2. Reversal
    final rev = RegExp(
      r'Reversal\s+of\s+transaction\s+([A-Z0-9]+)\s+has\s+been\s+successfully\s+reversed.*?and\s+(?:Ksh\.?|KSh|KES)\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s+is\s+credited',
      caseSensitive: false,
    ).firstMatch(body);
    if (rev != null) {
      return Reading(
        result: ParseResult.money,
        kind: 'refund',
        direction: FlowDirection.inflow,
        amountMinor: parseAmountMinor(rev.group(2)!),
        balanceMinor: _extractMpesaBalance(body),
        currency: currency,
        accountType: 'wallet',
        accountName: 'M-PESA',
        provider: 'M-PESA',
        reference: ref,
        reverses: rev.group(1)!.trim(),
        layoutId: 'ke_mpesa_reversal',
      );
    }

    // 3. Fuliza borrowed
    final fulizaBorrow = RegExp(
      r'Fuliza\s+M-PESA\s+amount\s+is\s+(?:Ksh\.?|KSh|KES)\s*([0-9][0-9,]*(?:\.[0-9]+)?)\.\s*Access\s+Fee\s+charged\s+(?:Ksh\.?|KSh|KES)\s*([0-9][0-9,]*(?:\.[0-9]+)?)\.\s*Total\s+Fuliza\s+M-PESA\s+outstanding\s+amount\s+is\s+(?:Ksh\.?|KSh|KES)\s*([0-9][0-9,]*(?:\.[0-9]+)?)(?:\s+due\s+on\s+(\d{2})/(\d{2})/(\d{2,4}))?',
      caseSensitive: false,
    ).firstMatch(body);
    if (fulizaBorrow != null) {
      int? dueAtMs;
      if (fulizaBorrow.group(4) != null) {
        final dd = int.parse(fulizaBorrow.group(4)!);
        final mm = int.parse(fulizaBorrow.group(5)!);
        var yy = int.parse(fulizaBorrow.group(6)!);
        if (yy < 100) yy += 2000;
        dueAtMs = DateTime(yy, mm, dd).millisecondsSinceEpoch;
      }
      return Reading(
        result: ParseResult.money,
        kind: 'borrowed',
        direction: FlowDirection.inflow,
        amountMinor: parseAmountMinor(fulizaBorrow.group(1)!),
        feeMinor: parseAmountMinor(fulizaBorrow.group(2)!) ?? 0,
        creditOwedMinor: parseAmountMinor(fulizaBorrow.group(3)!),
        dueAtMs: dueAtMs,
        currency: currency,
        accountType: 'wallet',
        accountName: 'M-PESA',
        provider: 'M-PESA',
        fromProvider: 'Fuliza',
        reference: ref,
        layoutId: 'ke_mpesa_fuliza_borrow',
      );
    }

    // 4. Fuliza repaid
    final fulizaRepay = RegExp(
      r'(?:Ksh\.?|KSh|KES)\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s+from\s+your\s+M-PESA\s+has\s+been\s+used\s+to\s+(?:fully\s+|partially\s+)?pay\s+your\s+outstanding\s+Fuliza\s+M-PESA',
      caseSensitive: false,
    ).firstMatch(body);
    if (fulizaRepay != null) {
      final fully = body.toLowerCase().contains('fully pay');
      return Reading(
        result: ParseResult.money,
        kind: 'repaid',
        direction: FlowDirection.outflow,
        amountMinor: parseAmountMinor(fulizaRepay.group(1)!),
        balanceMinor: _extractMpesaBalance(body),
        creditOwedMinor: fully ? 0 : null,
        currency: currency,
        accountType: 'wallet',
        accountName: 'M-PESA',
        provider: 'M-PESA',
        toProvider: 'Fuliza',
        reference: ref,
        layoutId: 'ke_mpesa_fuliza_repay',
      );
    }

    // 5. Transfer to M-Shwari (two balances!)
    final mshwari = RegExp(
      r'(?:Ksh\.?|KSh|KES)\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s+transferred\s+to\s+M-Shwari\s+account.*?New\s+M-Shwari\s+saving\s+account\s+balance\s+is\s+(?:Ksh\.?|KSh|KES)\s*([0-9][0-9,]*(?:\.[0-9]+)?)',
      caseSensitive: false,
    ).firstMatch(body);
    if (mshwari != null) {
      return Reading(
        result: ParseResult.money,
        kind: 'saving',
        direction: FlowDirection.outflow,
        amountMinor: parseAmountMinor(mshwari.group(1)!),
        feeMinor: _extractMpesaFee(body),
        balanceMinor: _extractMpesaBalance(body),
        secondaryBalanceMinor: parseAmountMinor(mshwari.group(2)!),
        secondaryAccountName: 'M-Shwari',
        secondaryAccountType: 'savings',
        toProvider: 'M-Shwari',
        currency: currency,
        accountType: 'wallet',
        accountName: 'M-PESA',
        provider: 'M-PESA',
        reference: ref,
        layoutId: 'ke_mpesa_mshwari_save',
      );
    }

    // 6. Cash deposit at agent ("Give Ksh2,000.00 cash to CITY AGENT")
    final giveCash = RegExp(
      r'Give\s+(?:Ksh\.?|KSh|KES)\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s+cash\s+to\s+(.+?)\s+New\s+M-PESA\s+balance',
      caseSensitive: false,
    ).firstMatch(body);
    if (giveCash != null) {
      return Reading(
        result: ParseResult.money,
        kind: 'move',
        direction: FlowDirection.inflow,
        isFromCash: true,
        fromProvider: 'Cash',
        amountMinor: parseAmountMinor(giveCash.group(1)!),
        balanceMinor: _extractMpesaBalance(body),
        currency: currency,
        accountType: 'wallet',
        accountName: 'M-PESA',
        provider: 'M-PESA',
        party: giveCash.group(2)!.trim(),
        reference: ref,
        layoutId: 'ke_mpesa_cash_in',
      );
    }

    // 7. Cash withdraw at agent ("Withdraw Ksh2,000.00 from 123456 - CITY AGENT")
    final withdraw = RegExp(
      r'Withdraw\s+(?:Ksh\.?|KSh|KES)\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s+from\s+(?:\d+\s*-\s*)?(.+?)\s+New\s+M-PESA\s+balance',
      caseSensitive: false,
    ).firstMatch(body);
    if (withdraw != null) {
      return Reading(
        result: ParseResult.money,
        kind: 'move',
        direction: FlowDirection.outflow,
        isToCash: true,
        toProvider: 'Cash',
        amountMinor: parseAmountMinor(withdraw.group(1)!),
        feeMinor: _extractMpesaFee(body),
        balanceMinor: _extractMpesaBalance(body),
        currency: currency,
        accountType: 'wallet',
        accountName: 'M-PESA',
        provider: 'M-PESA',
        party: withdraw.group(2)!.trim(),
        reference: ref,
        layoutId: 'ke_mpesa_cash_out',
      );
    }

    // 8. Bought airtime
    final airtime = RegExp(
      r'You\s+bought\s+(?:Ksh\.?|KSh|KES)\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s+of\s+airtime',
      caseSensitive: false,
    ).firstMatch(body);
    if (airtime != null) {
      return Reading(
        result: ParseResult.money,
        kind: 'spend',
        direction: FlowDirection.outflow,
        amountMinor: parseAmountMinor(airtime.group(1)!),
        feeMinor: _extractMpesaFee(body),
        balanceMinor: _extractMpesaBalance(body),
        currency: currency,
        accountType: 'wallet',
        accountName: 'M-PESA',
        provider: 'M-PESA',
        party: 'Airtime',
        categoryHint: 'Phone',
        reference: ref,
        layoutId: 'ke_mpesa_airtime',
      );
    }

    // 9. Pochi received (separate work wallet account!)
    final pochi = RegExp(
      r'You\s+have\s+received\s+(?:Ksh\.?|KSh|KES)\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s+from\s+(.+?)\s+on\s+\d{1,2}/\d{1,2}/\d{2,4}.*?New\s+Pochi\s+balance\s+is\s+(?:Ksh\.?|KSh|KES)\s*([0-9][0-9,]*(?:\.[0-9]+)?)',
      caseSensitive: false,
    ).firstMatch(body);
    if (pochi != null) {
      return Reading(
        result: ParseResult.money,
        kind: 'income',
        direction: FlowDirection.inflow,
        amountMinor: parseAmountMinor(pochi.group(1)!),
        balanceMinor: parseAmountMinor(pochi.group(3)!),
        currency: currency,
        accountType: 'wallet',
        accountName: 'Pochi',
        subAccountName: 'Pochi',
        subAccountPurse: 'work',
        provider: 'M-PESA',
        party: pochi.group(2)!.trim(),
        reference: ref,
        layoutId: 'ke_mpesa_pochi_in',
      );
    }

    // 10. Received into M-PESA
    final received = RegExp(
      r'You\s+have\s+received\s+(?:Ksh\.?|KSh|KES)\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s+from\s+(.+?)\s+on\s+\d{1,2}/\d{1,2}/\d{2,4}',
      caseSensitive: false,
    ).firstMatch(body);
    if (received != null) {
      return Reading(
        result: ParseResult.money,
        kind: 'income',
        direction: FlowDirection.inflow,
        amountMinor: parseAmountMinor(received.group(1)!),
        feeMinor: 0,
        balanceMinor: _extractMpesaBalance(body),
        currency: currency,
        accountType: 'wallet',
        accountName: 'M-PESA',
        provider: 'M-PESA',
        party: received.group(2)!.trim(),
        reference: ref,
        layoutId: 'ke_mpesa_received',
      );
    }

    // 11. Sent to / Paid to
    final sentOrPaid = RegExp(
      r'(?:Ksh\.?|KSh|KES)\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s+(?:sent|paid)\s+to\s+(.+?)(?:\s+for\s+account\s+\S+)?\.?\s+on\s+\d{1,2}/\d{1,2}/\d{2,4}',
      caseSensitive: false,
    ).firstMatch(body);
    if (sentOrPaid != null) {
      final party = sentOrPaid.group(2)!.trim().replaceAll(RegExp(r'\.+$'), '');
      String? cat;
      if (party.toUpperCase().contains('KPLC')) cat = 'Bills';
      return Reading(
        result: ParseResult.money,
        kind: 'spend',
        direction: FlowDirection.outflow,
        amountMinor: parseAmountMinor(sentOrPaid.group(1)!),
        feeMinor: _extractMpesaFee(body),
        balanceMinor: _extractMpesaBalance(body),
        currency: currency,
        accountType: 'wallet',
        accountName: 'M-PESA',
        provider: 'M-PESA',
        party: party,
        categoryHint: cat,
        reference: ref,
        layoutId: 'ke_mpesa_sent_or_paid',
      );
    }

    return null;
  }

  Reading? _parseAirtel(String body) {
    final m = RegExp(
      r'TID:([A-Z0-9]+)\.\s*Received\s+(?:Ksh\.?|KSh|KES)\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s+from\s+(.+?)\s+on\s+.*?Bal:\s*(?:Ksh\.?|KSh|KES)\s*([0-9][0-9,]*(?:\.[0-9]+)?)',
      caseSensitive: false,
    ).firstMatch(body);
    if (m != null) {
      return Reading(
        result: ParseResult.money,
        kind: 'income',
        direction: FlowDirection.inflow,
        amountMinor: parseAmountMinor(m.group(2)!),
        balanceMinor: parseAmountMinor(m.group(4)!),
        currency: currency,
        accountType: 'wallet',
        accountName: 'Airtel Money',
        provider: 'Airtel Money',
        party: m.group(3)!.trim(),
        reference: m.group(1)!.trim(),
        layoutId: 'ke_airtel_received',
      );
    }
    return null;
  }

  Reading? _parseKcb(String body) {
    final m = RegExp(
      r'your\s+acc\s+([A-Za-z0-9*]+)\s+has\s+been\s+debited\s+(?:KES|Ksh\.?|KSh)\s*([0-9][0-9,]*(?:\.[0-9]+)?)',
      caseSensitive: false,
    ).firstMatch(body);
    if (m != null) {
      return Reading(
        result: ParseResult.unsure,
        ask: AskReason.whatFor,
        kind: 'spend',
        direction: FlowDirection.outflow,
        amountMinor: parseAmountMinor(m.group(2)!),
        balanceMinor: null,
        currency: currency,
        accountMask: m.group(1),
        accountType: 'bank',
        accountName: 'KCB',
        provider: 'KCB',
        layoutId: 'ke_kcb_debit',
      );
    }
    return null;
  }
}
