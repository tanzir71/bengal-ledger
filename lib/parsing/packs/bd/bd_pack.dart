import '../../models.dart';
import '../../text_tidy.dart';

class BangladeshPack extends CountryPack {
  static const _pBkash = ProviderSpec(
    name: 'bKash',
    nameBn: 'বিকাশ',
    type: 'wallet',
    senders: ['bKash', '16247'],
  );
  static const _pNagad = ProviderSpec(
    name: 'Nagad',
    nameBn: 'নগদ',
    type: 'wallet',
    senders: ['Nagad', '16167'],
  );
  static const _pDbbl = ProviderSpec(
    name: 'DBBL',
    nameBn: 'ডিবিবিএল',
    type: 'bank',
    senders: ['DBBL', '16216', 'NexusPay'],
  );
  static const _pEbl = ProviderSpec(
    name: 'EBL',
    nameBn: 'ইবিএল',
    type: 'bank',
    senders: ['EBL', '16230'],
  );
  static const _pCity = ProviderSpec(
    name: 'City Bank and AMEX',
    nameBn: 'সিটি ব্যাংক ও অ্যামেক্স',
    type: 'bank',
    senders: ['CityBank', '16234', 'AMEX'],
  );
  static const _pAibl = ProviderSpec(
    name: 'Al-Arafah',
    nameBn: 'আল-আরাফাহ',
    type: 'bank',
    senders: ['AIBL', '16268'],
  );
  static const _pMidland = ProviderSpec(
    name: 'Midland',
    nameBn: 'মিডল্যান্ড',
    type: 'bank',
    senders: ['Midland', 'MDB'],
  );
  static const _pPathao = ProviderSpec(
    name: 'Pathao Pay',
    nameBn: 'পাঠাও পে',
    type: 'wallet',
    senders: ['PathaoPay'],
  );

  @override
  String get id => 'bd';
  @override
  String get country => 'Bangladesh';

  @override
  String get countryBn => 'বাংলাদেশ';
  @override
  String get currency => 'BDT';

  @override
  String get moneyName => 'taka';

  @override
  String get moneyNameBn => 'টাকা';
  @override
  List<String> get signs => const ['BDT', 'Tk', 'Tk.', '৳'];
  @override
  String get showSign => '৳';
  @override
  String get grouping => 'lakh';
  @override
  int get yearStartsMonth => 7;
  @override
  PackTrust get trust => PackTrust.tested;
  @override
  String get summary => 'bKash, Nagad, Pathao Pay and 5 banks';
  @override
  List<String> get leftOut => const [
        'Cash you spend leaves no message.',
        'Card payments in dollars are kept in dollars and stay out of your totals.',
      ];

  @override
  List<ProviderSpec> get providers => const [
        _pBkash,
        _pNagad,
        _pDbbl,
        _pEbl,
        _pCity,
        _pAibl,
        _pMidland,
        _pPathao,
      ];

  @override
  String? categoryForParty(String party) {
    final lower = party.trim().toLowerCase();
    if (lower.isEmpty) return null;
    for (final k in const ['desco', 'dpdc', 'wasa', 'titas', 'link3']) {
      if (lower.contains(k)) return 'Bills';
    }
    for (final k in const ['shwapno', 'shopno', 'meena bazar', 'unimart', 'chaldal']) {
      if (lower.contains(k)) return 'Groceries';
    }
    for (final k in const ['pathao', 'uber']) {
      if (lower.contains(k)) return 'Transport';
    }
    if (lower.contains('foodpanda')) return 'Eating out';
    if (lower.contains('daraz')) return 'Shopping';
    return null;
  }

  /// The short list of common names, as people write them.
  static const _commonNames = <String, String>{
    'desco': 'DESCO',
    'dpdc': 'DPDC',
    'wasa': 'WASA',
    'titas': 'Titas',
    'link3': 'Link3',
    'shwapno': 'Shwapno',
    'meena bazar': 'Meena Bazar',
    'unimart': 'Unimart',
    'chaldal': 'Chaldal',
    'pathao': 'Pathao',
    'uber': 'Uber',
    'foodpanda': 'Foodpanda',
    'daraz': 'Daraz',
  };

  @override
  String partyName(String party) =>
      _commonNames[party.trim().toLowerCase()] ?? party;

  @override
  Reading? parseForProvider(
    ProviderSpec provider,
    String cleanedBody,
    int receivedAtMs,
  ) {
    if (isPromotionalOffer(cleanedBody)) {
      return const Reading.ignore();
    }
    switch (provider.name) {
      case 'bKash':
        return _parseBkash(cleanedBody);
      case 'Nagad':
        return _parseNagad(cleanedBody);
      case 'DBBL':
        return _parseDbbl(cleanedBody);
      case 'EBL':
        return _parseEbl(cleanedBody);
      case 'City Bank and AMEX':
        return _parseCityAmex(cleanedBody);
      case 'Al-Arafah':
        return _parseAibl(cleanedBody);
      case 'Midland':
        return _parseMidland(cleanedBody, receivedAtMs);
      case 'Pathao Pay':
        return _parsePathaoPay(cleanedBody);
      default:
        return null;
    }
  }

  static const _amtPat = r'(?:BDT|Tk\.?|৳)\s*([0-9][0-9,]*(?:\.[0-9]+)?)';

  int? _extractFee(String body) {
    final m = RegExp(
      r'(?:Fee|Charge)\s*:?\s*' + _amtPat,
      caseSensitive: false,
    ).firstMatch(body);
    return m != null ? parseAmountMinor(m.group(1)!) : null;
  }

  int? _extractBalance(String body) {
    final m = RegExp(
      r'(?:Balance|Bal\.?|C/B)\s*(?:is|:)?\s*' + _amtPat,
      caseSensitive: false,
    ).firstMatch(body);
    return m != null ? parseAmountMinor(m.group(1)!) : null;
  }

  String? _extractTrxId(String body) {
    final primary = RegExp(
      r'\b(?:TrxID|TxnID|Txn\s*ID)\s*:?\s*([A-Za-z0-9\-]+)',
      caseSensitive: false,
    ).firstMatch(body);
    if (primary != null) {
      return primary.group(1)!.trim();
    }
    final fallback = RegExp(
      r'\bRef\s*:?\s*([A-Za-z0-9\-/]+)',
      caseSensitive: false,
    ).firstMatch(body);
    final val = fallback?.group(1)?.trim();
    if (val == null || val.toUpperCase() == 'N/A' || val.toUpperCase() == 'NA') {
      return null;
    }
    return val;
  }

  Reading? _parseBkash(String body) {
    final fee = _extractFee(body) ?? 0;
    final bal = _extractBalance(body);
    final ref = _extractTrxId(body);

    // 1. Reversed Send Money (reversals come before payments)
    var m = RegExp(
      r'Your Send Money\s+' + _amtPat + r'\s+to\s+([^\s]+)\s+has been reversed',
      caseSensitive: false,
    ).firstMatch(body);
    if (m != null) {
      return Reading(
        result: ParseResult.money,
        kind: 'refund',
        direction: FlowDirection.inflow,
        amountMinor: parseAmountMinor(m.group(1)!),
        feeMinor: 0,
        currency: 'BDT',
        balanceMinor: bal,
        party: m.group(2)!.trim(),
        reference: ref,
        accountMask: 'bKash',
        accountName: 'bKash',
        accountType: 'wallet',
        provider: 'bKash',
        layoutId: 'bd_bkash_reversal',
      );
    }

    // 2. Failed Mobile Recharge
    m = RegExp(
      r'Mobile Recharge request has failed\.\s*' + _amtPat + r'\s+returned',
      caseSensitive: false,
    ).firstMatch(body);
    if (m != null) {
      return Reading(
        result: ParseResult.money,
        kind: 'refund',
        direction: FlowDirection.inflow,
        amountMinor: parseAmountMinor(m.group(1)!),
        feeMinor: 0,
        currency: 'BDT',
        balanceMinor: bal,
        party: 'Failed recharge',
        reference: ref,
        accountMask: 'bKash',
        accountName: 'bKash',
        accountType: 'wallet',
        provider: 'bKash',
        layoutId: 'bd_bkash_failed_recharge',
      );
    }

    // 3. Cashback
    m = RegExp(
      r'You have received Cashback\s+' + _amtPat + r'(?:\s+for Payment to\s+([^.\n]+))?',
      caseSensitive: false,
    ).firstMatch(body);
    if (m != null) {
      return Reading(
        result: ParseResult.money,
        kind: 'refund',
        direction: FlowDirection.inflow,
        amountMinor: parseAmountMinor(m.group(1)!),
        feeMinor: 0,
        currency: 'BDT',
        balanceMinor: bal,
        party: m.group(2)?.trim() ?? 'Cashback',
        reference: ref,
        accountMask: 'bKash',
        accountName: 'bKash',
        accountType: 'wallet',
        provider: 'bKash',
        layoutId: 'bd_bkash_cashback',
        categoryHint: 'Cashback',
      );
    }

    // 4. Remittance
    if (RegExp(r'You have received remittance\.', caseSensitive: false).hasMatch(body)) {
      final amtM = RegExp(r'Amount\s*:\s*' + _amtPat, caseSensitive: false).firstMatch(body);
      final senderM = RegExp(r'Sender\s*:\s*([^\n/]+)', caseSensitive: false).firstMatch(body);
      if (amtM != null) {
        return Reading(
          result: ParseResult.money,
          kind: 'income',
          direction: FlowDirection.inflow,
          amountMinor: parseAmountMinor(amtM.group(1)!),
          feeMinor: 0,
          currency: 'BDT',
          balanceMinor: bal,
          party: senderM?.group(1)?.trim() ?? 'Remittance',
          reference: ref,
          accountMask: 'bKash',
          accountName: 'bKash',
          accountType: 'wallet',
          provider: 'bKash',
          layoutId: 'bd_bkash_remittance',
        );
      }
    }

    // 5. Govt. incentive for remittance
    if (RegExp(r'govt\.?\s*incentive for remittance', caseSensitive: false).hasMatch(body)) {
      final amtM = RegExp(r'Incentive Amount\s*:\s*' + _amtPat, caseSensitive: false).firstMatch(body);
      if (amtM != null) {
        return Reading(
          result: ParseResult.money,
          kind: 'income',
          direction: FlowDirection.inflow,
          amountMinor: parseAmountMinor(amtM.group(1)!),
          feeMinor: 0,
          currency: 'BDT',
          balanceMinor: bal,
          party: 'Remittance incentive',
          reference: ref,
          accountMask: 'bKash',
          accountName: 'bKash',
          accountType: 'wallet',
          provider: 'bKash',
          layoutId: 'bd_bkash_remittance_incentive',
        );
      }
    }

    // 6. Deposit from iBanking
    m = RegExp(
      r'You have received deposit from iBanking of\s+' + _amtPat + r'\s+from\s+([^.\n]+)',
      caseSensitive: false,
    ).firstMatch(body);
    if (m != null) {
      return Reading(
        result: ParseResult.money,
        kind: 'move',
        direction: FlowDirection.inflow,
        amountMinor: parseAmountMinor(m.group(1)!),
        feeMinor: fee,
        currency: 'BDT',
        balanceMinor: bal,
        party: m.group(2)!.trim(),
        reference: ref,
        accountMask: 'bKash',
        accountName: 'bKash',
        accountType: 'wallet',
        provider: 'bKash',
        layoutId: 'bd_bkash_ibanking_deposit',
      );
    }

    // 7. You have received Tk ... from ...
    m = RegExp(
      r'You have received\s+' + _amtPat + r'\s+from\s+([^.\s]+)',
      caseSensitive: false,
    ).firstMatch(body);
    if (m != null) {
      return Reading(
        result: ParseResult.money,
        kind: 'income',
        direction: FlowDirection.inflow,
        amountMinor: parseAmountMinor(m.group(1)!),
        feeMinor: fee,
        currency: 'BDT',
        balanceMinor: bal,
        party: m.group(2)!.trim(),
        reference: ref,
        accountMask: 'bKash',
        accountName: 'bKash',
        accountType: 'wallet',
        provider: 'bKash',
        layoutId: 'bd_bkash_received',
      );
    }

    // 8. Bill successfully paid
    if (RegExp(r'Bill successfully paid', caseSensitive: false).hasMatch(body)) {
      final billerM = RegExp(r'Biller\s*:\s*([^\n/]+)', caseSensitive: false).firstMatch(body);
      final amtM = RegExp(r'Amount\s*:\s*' + _amtPat, caseSensitive: false).firstMatch(body);
      if (amtM != null) {
        final biller = billerM?.group(1)?.trim() ?? 'Bill';
        return Reading(
          result: ParseResult.money,
          kind: 'spend',
          direction: FlowDirection.outflow,
          amountMinor: parseAmountMinor(amtM.group(1)!),
          feeMinor: fee,
          currency: 'BDT',
          balanceMinor: bal,
          party: biller,
          reference: ref,
          accountMask: 'bKash',
          accountName: 'bKash',
          accountType: 'wallet',
          provider: 'bKash',
          layoutId: 'bd_bkash_bill',
          categoryHint: categoryForParty(biller) ?? 'Bills',
        );
      }
    }

    // 9. Received Recharge request
    m = RegExp(
      r'Received Recharge request of\s+' + _amtPat + r'\s+for\s+([^.\s]+)',
      caseSensitive: false,
    ).firstMatch(body);
    if (m != null) {
      return Reading(
        result: ParseResult.money,
        kind: 'spend',
        direction: FlowDirection.outflow,
        amountMinor: parseAmountMinor(m.group(1)!),
        feeMinor: fee,
        currency: 'BDT',
        balanceMinor: bal,
        party: m.group(2)!.trim(),
        reference: ref,
        accountMask: 'bKash',
        accountName: 'bKash',
        accountType: 'wallet',
        provider: 'bKash',
        layoutId: 'bd_bkash_recharge',
        categoryHint: 'Phone',
      );
    }

    // 10. Payment (handles both "Payment Tk 300.00 to SHOPNO-RM12345 successful" and "Payment of Tk. 100to Merchant is successful")
    m = RegExp(
      r'Payment\s+(?:of\s+)?' + _amtPat + r'\s*to\s+(.+?)\s+(?:is\s+)?successful',
      caseSensitive: false,
    ).firstMatch(body);
    if (m != null) {
      var party = m.group(2)!.trim();
      party = party.replaceAll(RegExp(r'-RM\d+$', caseSensitive: false), '').trim();
      return Reading(
        result: ParseResult.money,
        kind: 'spend',
        direction: FlowDirection.outflow,
        amountMinor: parseAmountMinor(m.group(1)!),
        feeMinor: fee,
        currency: 'BDT',
        balanceMinor: bal,
        party: party,
        reference: ref,
        accountMask: 'bKash',
        accountName: 'bKash',
        accountType: 'wallet',
        provider: 'bKash',
        layoutId: 'bd_bkash_payment',
        categoryHint: categoryForParty(party),
      );
    }

    // 11. Send Money
    m = RegExp(
      r'Send Money\s+' + _amtPat + r'\s+to\s+([^\s]+)\s+successful',
      caseSensitive: false,
    ).firstMatch(body);
    if (m != null) {
      return Reading(
        result: ParseResult.money,
        kind: 'spend',
        direction: FlowDirection.outflow,
        amountMinor: parseAmountMinor(m.group(1)!),
        feeMinor: fee,
        currency: 'BDT',
        balanceMinor: bal,
        party: m.group(2)!.trim(),
        reference: ref,
        accountMask: 'bKash',
        accountName: 'bKash',
        accountType: 'wallet',
        provider: 'bKash',
        layoutId: 'bd_bkash_send_money',
      );
    }

    // 12. Cash Out
    m = RegExp(
      r'Cash Out\s+' + _amtPat + r'\s+to\s+([^\s]+)\s+successful',
      caseSensitive: false,
    ).firstMatch(body);
    if (m != null) {
      return Reading(
        result: ParseResult.money,
        kind: 'move',
        direction: FlowDirection.outflow,
        amountMinor: parseAmountMinor(m.group(1)!),
        feeMinor: fee,
        currency: 'BDT',
        balanceMinor: bal,
        party: m.group(2)!.trim(),
        reference: ref,
        accountMask: 'bKash',
        accountName: 'bKash',
        accountType: 'wallet',
        provider: 'bKash',
        layoutId: 'bd_bkash_cash_out',
        isToCash: true,
      );
    }

    // 13. Cash In
    m = RegExp(
      r'Cash In\s+' + _amtPat + r'\s+from\s+([^\s]+)\s+successful',
      caseSensitive: false,
    ).firstMatch(body);
    if (m != null) {
      return Reading(
        result: ParseResult.money,
        kind: 'move',
        direction: FlowDirection.inflow,
        amountMinor: parseAmountMinor(m.group(1)!),
        feeMinor: fee,
        currency: 'BDT',
        balanceMinor: bal,
        party: m.group(2)!.trim(),
        reference: ref,
        accountMask: 'bKash',
        accountName: 'bKash',
        accountType: 'wallet',
        provider: 'bKash',
        layoutId: 'bd_bkash_cash_in',
        isFromCash: true,
      );
    }

    return null;
  }

  Reading? _parseNagad(String body) {
    final normalized = body.replaceAll(' / ', '\n');
    final lines = normalized.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
    if (lines.isEmpty) return null;
    final head = lines.first.toLowerCase();

    final amtM = RegExp(r'Amount\s*:\s*' + _amtPat, caseSensitive: false).firstMatch(normalized);
    if (amtM == null) return null;
    final amount = parseAmountMinor(amtM.group(1)!);
    final fee = _extractFee(normalized) ?? 0;
    final bal = _extractBalance(normalized);
    final ref = _extractTrxId(normalized);

    String? field(String key) {
      final m = RegExp('$key\\s*:\\s*([^\\n]+)', caseSensitive: false).firstMatch(normalized);
      return m?.group(1)?.trim();
    }

    if (head.startsWith('money received')) {
      return Reading(
        result: ParseResult.money,
        kind: 'income',
        direction: FlowDirection.inflow,
        amountMinor: amount,
        feeMinor: fee,
        currency: 'BDT',
        balanceMinor: bal,
        party: field('Sender'),
        reference: ref,
        accountMask: 'Nagad',
        accountName: 'Nagad',
        accountType: 'wallet',
        provider: 'Nagad',
        layoutId: 'bd_nagad_received',
      );
    }
    if (head.startsWith('cash in')) {
      return Reading(
        result: ParseResult.money,
        kind: 'move',
        direction: FlowDirection.inflow,
        amountMinor: amount,
        feeMinor: fee,
        currency: 'BDT',
        balanceMinor: bal,
        party: field('Uddokta') ?? field('Agent'),
        reference: ref,
        accountMask: 'Nagad',
        accountName: 'Nagad',
        accountType: 'wallet',
        provider: 'Nagad',
        layoutId: 'bd_nagad_cash_in',
        isFromCash: true,
      );
    }
    if (head.startsWith('cash out')) {
      return Reading(
        result: ParseResult.money,
        kind: 'move',
        direction: FlowDirection.outflow,
        amountMinor: amount,
        feeMinor: fee,
        currency: 'BDT',
        balanceMinor: bal,
        party: field('Uddokta') ?? field('Agent'),
        reference: ref,
        accountMask: 'Nagad',
        accountName: 'Nagad',
        accountType: 'wallet',
        provider: 'Nagad',
        layoutId: 'bd_nagad_cash_out',
        isToCash: true,
      );
    }
    if (head.startsWith('send money')) {
      return Reading(
        result: ParseResult.money,
        kind: 'spend',
        direction: FlowDirection.outflow,
        amountMinor: amount,
        feeMinor: fee,
        currency: 'BDT',
        balanceMinor: bal,
        party: field('Receiver'),
        reference: ref,
        accountMask: 'Nagad',
        accountName: 'Nagad',
        accountType: 'wallet',
        provider: 'Nagad',
        layoutId: 'bd_nagad_send_money',
      );
    }
    if (head.startsWith('payment')) {
      final merchant = field('Merchant');
      return Reading(
        result: ParseResult.money,
        kind: 'spend',
        direction: FlowDirection.outflow,
        amountMinor: amount,
        feeMinor: fee,
        currency: 'BDT',
        balanceMinor: bal,
        party: merchant,
        reference: ref,
        accountMask: 'Nagad',
        accountName: 'Nagad',
        accountType: 'wallet',
        provider: 'Nagad',
        layoutId: 'bd_nagad_payment',
        categoryHint: merchant != null ? categoryForParty(merchant) : null,
      );
    }
    return null;
  }

  Reading? _parseDbbl(String body) {
    final m = RegExp(
      r'A/C\s+([A-Za-z0-9*]+)\s+(debited|credited)\s+\(([^)]+)\)\s+by\s+' + _amtPat,
      caseSensitive: false,
    ).firstMatch(body);
    if (m == null) return null;

    final mask = m.group(1)!.trim();
    final isCredit = m.group(2)!.toLowerCase() == 'credited';
    final reason = m.group(3)!.trim();
    final reasonLower = reason.toLowerCase();
    final amount = parseAmountMinor(m.group(4)!);
    final bal = _extractBalance(body);

    if (!isCredit && reasonLower.contains('atm')) {
      return Reading(
        result: ParseResult.money,
        kind: 'move',
        direction: FlowDirection.outflow,
        amountMinor: amount,
        feeMinor: 0,
        currency: 'BDT',
        balanceMinor: bal,
        party: 'ATM',
        accountMask: mask,
        accountName: 'DBBL',
        accountType: 'bank',
        provider: 'DBBL',
        layoutId: 'bd_dbbl_atm',
        isToCash: true,
      );
    }

    if (!isCredit && reasonLower.contains('pos')) {
      return Reading(
        result: ParseResult.unsure,
        kind: 'spend',
        direction: FlowDirection.outflow,
        amountMinor: amount,
        feeMinor: 0,
        currency: 'BDT',
        balanceMinor: bal,
        accountMask: mask,
        accountName: 'DBBL',
        accountType: 'bank',
        provider: 'DBBL',
        layoutId: 'bd_dbbl_pos',
        ask: AskReason.whoOrWhere,
      );
    }

    if (isCredit && reasonLower.contains('salary')) {
      return Reading(
        result: ParseResult.money,
        kind: 'income',
        direction: FlowDirection.inflow,
        amountMinor: amount,
        feeMinor: 0,
        currency: 'BDT',
        balanceMinor: bal,
        party: 'Salary',
        accountMask: mask,
        accountName: 'DBBL',
        accountType: 'bank',
        provider: 'DBBL',
        layoutId: 'bd_dbbl_salary',
      );
    }

    return Reading(
      result: ParseResult.unsure,
      kind: isCredit ? 'income' : 'spend',
      direction: isCredit ? FlowDirection.inflow : FlowDirection.outflow,
      amountMinor: amount,
      feeMinor: 0,
      currency: 'BDT',
      balanceMinor: bal,
      accountMask: mask,
      accountName: 'DBBL',
      accountType: 'bank',
      provider: 'DBBL',
      layoutId: isCredit ? 'bd_dbbl_credit' : 'bd_dbbl_debit',
      ask: AskReason.whatFor,
    );
  }

  Reading? _parseEbl(String body) {
    final isCards = body.toUpperCase().startsWith('EBL CARDS:');

    if (isCards) {
      // Reversed purchase
      var m = RegExp(
        r'Purchase transaction\s+([A-Z]{3})\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s+has been reversed to card\s+([0-9*]+)',
        caseSensitive: false,
      ).firstMatch(body);
      if (m != null) {
        return Reading(
          result: ParseResult.money,
          kind: 'refund',
          direction: FlowDirection.inflow,
          amountMinor: parseAmountMinor(m.group(2)!),
          feeMinor: 0,
          currency: m.group(1)!.toUpperCase(),
          accountMask: m.group(3)!.trim(),
          accountName: 'EBL Card',
          accountType: 'card',
          provider: 'EBL',
          layoutId: 'bd_ebl_card_reversal',
        );
      }

      // Card payment credited
      m = RegExp(
        r'Payment of\s+([A-Z]{3})\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s+credited to Card\s+([0-9*]+)',
        caseSensitive: false,
      ).firstMatch(body);
      if (m != null) {
        return Reading(
          result: ParseResult.money,
          kind: 'move',
          direction: FlowDirection.inflow,
          amountMinor: parseAmountMinor(m.group(2)!),
          feeMinor: 0,
          currency: m.group(1)!.toUpperCase(),
          accountMask: m.group(3)!.trim(),
          accountName: 'EBL Card',
          accountType: 'card',
          provider: 'EBL',
          layoutId: 'bd_ebl_card_payment',
          isToCard: true,
        );
      }

      // Card purchase
      m = RegExp(
        r'Purchase txn\s+([A-Z]{3})\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s+from\s+(.+?)\.\s*Card\s+([0-9*]+)',
        caseSensitive: false,
      ).firstMatch(body);
      if (m != null) {
        final cur = m.group(1)!.toUpperCase();
        final balM = RegExp(
          r'Balance\s*:?\s*[A-Z]{3}\s*([0-9][0-9,]*(?:\.[0-9]+)?)',
          caseSensitive: false,
        ).firstMatch(body);
        final party = m.group(3)!.trim();
        return Reading(
          result: ParseResult.money,
          kind: 'spend',
          direction: FlowDirection.outflow,
          amountMinor: parseAmountMinor(m.group(2)!),
          feeMinor: 0,
          currency: cur,
          balanceMinor: balM != null ? parseAmountMinor(balM.group(1)!) : null,
          balanceMeaning: BalanceMeaning.creditLeft,
          party: party,
          accountMask: m.group(4)!.trim(),
          accountName: 'EBL Card',
          accountType: 'card',
          provider: 'EBL',
          layoutId: 'bd_ebl_card_purchase',
          categoryHint: categoryForParty(party),
        );
      }
    }

    // BEFTN Inward credit
    var m = RegExp(
      r'AC\s+([0-9*]+)\s+is credited with\s+([A-Z]{3})\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s+BEFTN Inward from\s+([^.\n]+)',
      caseSensitive: false,
    ).firstMatch(body);
    if (m != null) {
      return Reading(
        result: ParseResult.money,
        kind: 'income',
        direction: FlowDirection.inflow,
        amountMinor: parseAmountMinor(m.group(3)!),
        feeMinor: 0,
        currency: m.group(2)!.toUpperCase(),
        balanceMinor: _extractBalance(body),
        party: m.group(4)!.trim(),
        accountMask: m.group(1)!.trim(),
        accountName: 'EBL',
        accountType: 'bank',
        provider: 'EBL',
        layoutId: 'bd_ebl_beftn_in',
      );
    }

    // NPSB Fund Transfer debit -> ask what for
    m = RegExp(
      r'AC\s+([0-9*]+)\s+is debited with\s+([A-Z]{3})\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s+NPSB Fund Transfer to\s+([^.\n]+)',
      caseSensitive: false,
    ).firstMatch(body);
    if (m != null) {
      return Reading(
        result: ParseResult.unsure,
        kind: 'spend',
        direction: FlowDirection.outflow,
        amountMinor: parseAmountMinor(m.group(3)!),
        feeMinor: 0,
        currency: m.group(2)!.toUpperCase(),
        balanceMinor: _extractBalance(body),
        party: m.group(4)!.trim(),
        accountMask: m.group(1)!.trim(),
        accountName: 'EBL',
        accountType: 'bank',
        provider: 'EBL',
        layoutId: 'bd_ebl_npsb_out',
        ask: AskReason.whatFor,
      );
    }

    // ATM Cash WD
    m = RegExp(
      r'Cash WD\s+([A-Z]{3})\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s+from\s+([^.\n]+)',
      caseSensitive: false,
    ).firstMatch(body);
    if (m != null) {
      final acM = RegExp(r'Your A/C\s+([0-9*]+)', caseSensitive: false).firstMatch(body);
      final cardM = RegExp(r'Card\s+([0-9*]+)', caseSensitive: false).firstMatch(body);
      return Reading(
        result: ParseResult.money,
        kind: 'move',
        direction: FlowDirection.outflow,
        amountMinor: parseAmountMinor(m.group(2)!),
        feeMinor: 0,
        currency: m.group(1)!.toUpperCase(),
        balanceMinor: _extractBalance(body),
        party: m.group(3)!.trim(),
        accountMask: acM?.group(1)?.trim() ?? cardM?.group(1)?.trim() ?? 'EBL',
        accountName: 'EBL',
        accountType: 'bank',
        provider: 'EBL',
        layoutId: 'bd_ebl_atm',
        isToCash: true,
      );
    }

    // Debit card purchase
    m = RegExp(
      r'Purchase txn\s+([A-Z]{3})\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s+from\s+(.+?)\.\s*Card\s+([0-9*]+)',
      caseSensitive: false,
    ).firstMatch(body);
    if (m != null) {
      final acM = RegExp(r'Your A/C\s+([0-9*]+)', caseSensitive: false).firstMatch(body);
      final party = m.group(3)!.trim();
      return Reading(
        result: ParseResult.money,
        kind: 'spend',
        direction: FlowDirection.outflow,
        amountMinor: parseAmountMinor(m.group(2)!),
        feeMinor: 0,
        currency: m.group(1)!.toUpperCase(),
        balanceMinor: _extractBalance(body),
        party: party,
        accountMask: acM?.group(1)?.trim() ?? m.group(4)!.trim(),
        accountName: 'EBL',
        accountType: 'bank',
        provider: 'EBL',
        layoutId: 'bd_ebl_debit_purchase',
        categoryHint: categoryForParty(party),
      );
    }

    return null;
  }

  Reading? _parseCityAmex(String body) {
    final normalized = body.replaceAll(' / ', '\n');

    // AMEX purchased
    var m = RegExp(
      _amtPat + r'\s+purchased at\s+([^\n]+)',
      caseSensitive: false,
    ).firstMatch(normalized);
    if (m != null) {
      final cardM = RegExp(r'CARD NO\s*:\s*([0-9*]+)', caseSensitive: false).firstMatch(normalized);
      final bal = _extractBalance(normalized);
      final party = m.group(2)!.trim();
      return Reading(
        result: ParseResult.money,
        kind: 'spend',
        direction: FlowDirection.outflow,
        amountMinor: parseAmountMinor(m.group(1)!),
        feeMinor: 0,
        currency: 'BDT',
        balanceMinor: bal,
        balanceMeaning: BalanceMeaning.creditLeft,
        party: party,
        accountMask: cardM?.group(1)?.trim() ?? 'AMEX',
        accountName: 'AMEX',
        accountType: 'card',
        provider: 'City Bank and AMEX',
        layoutId: 'bd_amex_purchase',
        categoryHint: categoryForParty(party),
      );
    }

    // AMEX payment received
    m = RegExp(
      _amtPat + r'\s+payment received',
      caseSensitive: false,
    ).firstMatch(normalized);
    if (m != null) {
      final cardM = RegExp(r'CARD NO\s*:\s*([0-9*]+)', caseSensitive: false).firstMatch(normalized);
      return Reading(
        result: ParseResult.money,
        kind: 'move',
        direction: FlowDirection.inflow,
        amountMinor: parseAmountMinor(m.group(1)!),
        feeMinor: 0,
        currency: 'BDT',
        accountMask: cardM?.group(1)?.trim() ?? 'AMEX',
        accountName: 'AMEX',
        accountType: 'card',
        provider: 'City Bank and AMEX',
        layoutId: 'bd_amex_payment',
        isToCard: true,
      );
    }

    // City Bank debited for bKash transfer
    m = RegExp(
      _amtPat + r'\s+has been debited from your A/C\s*:?\s*([0-9*]+)\s+for\s+bKash\s+transfer',
      caseSensitive: false,
    ).firstMatch(normalized);
    if (m != null) {
      return Reading(
        result: ParseResult.money,
        kind: 'move',
        direction: FlowDirection.outflow,
        amountMinor: parseAmountMinor(m.group(1)!),
        feeMinor: 0,
        currency: 'BDT',
        accountMask: m.group(2)!.trim(),
        accountName: 'City Bank',
        accountType: 'bank',
        provider: 'City Bank and AMEX',
        layoutId: 'bd_city_bkash_transfer',
        toProvider: 'bKash',
      );
    }

    // City Bank credited by Citytouch transfer
    m = RegExp(
      _amtPat + r'\s+credited to A/C\s*:?\s*([0-9*]+)\s+by Citytouch transfer from\s+([^.\n]+)',
      caseSensitive: false,
    ).firstMatch(normalized);
    if (m != null) {
      return Reading(
        result: ParseResult.money,
        kind: 'income',
        direction: FlowDirection.inflow,
        amountMinor: parseAmountMinor(m.group(1)!),
        feeMinor: 0,
        currency: 'BDT',
        balanceMinor: _extractBalance(normalized),
        party: m.group(3)!.trim(),
        accountMask: m.group(2)!.trim(),
        accountName: 'City Bank',
        accountType: 'bank',
        provider: 'City Bank and AMEX',
        layoutId: 'bd_city_transfer_in',
      );
    }

    // City Bank line style: balance comes BEFORE the word "Balance"
    final lineStyleBal = RegExp(
      _amtPat + r'\s+Balance\b',
      caseSensitive: false,
    ).firstMatch(normalized);
    final acM = RegExp(r'A/C\s*:\s*([0-9*]+)', caseSensitive: false).firstMatch(normalized);
    final actM = RegExp(
      _amtPat + r'\s+(Withdrawal|Deposit|Purchased)\b',
      caseSensitive: false,
    ).firstMatch(normalized);
    if (actM != null && acM != null) {
      final amount = parseAmountMinor(actM.group(1)!);
      final action = actM.group(2)!.toLowerCase();
      final bal = lineStyleBal != null ? parseAmountMinor(lineStyleBal.group(1)!) : null;
      final mask = acM.group(1)!.trim();
      final lines = normalized.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
      // Find descriptive line (skip date line, USD rate line, amount line, balance line, A/C line)
      String? descLine;
      for (final line in lines) {
        if (RegExp(r'^\d{1,2}-[A-Za-z]{3}-\d{2,4}$').hasMatch(line)) continue;
        if (RegExp(r'^USD\s+rate\b', caseSensitive: false).hasMatch(line)) continue;
        if (RegExp(r'(Withdrawal|Deposit|Purchased|Balance|A/C:)', caseSensitive: false).hasMatch(line)) continue;
        descLine = line;
      }

      if (action == 'withdrawal') {
        return Reading(
          result: ParseResult.unsure,
          kind: 'spend',
          direction: FlowDirection.outflow,
          amountMinor: amount,
          feeMinor: 0,
          currency: 'BDT',
          balanceMinor: bal,
          party: descLine,
          accountMask: mask,
          accountName: 'City Bank',
          accountType: 'bank',
          provider: 'City Bank and AMEX',
          layoutId: 'bd_city_line_withdrawal',
          ask: AskReason.whatFor,
        );
      }
      if (action == 'deposit') {
        return Reading(
          result: ParseResult.money,
          kind: 'income',
          direction: FlowDirection.inflow,
          amountMinor: amount,
          feeMinor: 0,
          currency: 'BDT',
          balanceMinor: bal,
          party: descLine,
          accountMask: mask,
          accountName: 'City Bank',
          accountType: 'bank',
          provider: 'City Bank and AMEX',
          layoutId: 'bd_city_line_deposit',
        );
      }
      if (action == 'purchased') {
        return Reading(
          result: ParseResult.money,
          kind: 'spend',
          direction: FlowDirection.outflow,
          amountMinor: amount,
          feeMinor: 0,
          currency: 'BDT',
          balanceMinor: bal,
          party: descLine,
          accountMask: mask,
          accountName: 'City Bank',
          accountType: 'bank',
          provider: 'City Bank and AMEX',
          layoutId: 'bd_city_line_purchased',
          categoryHint: descLine != null ? categoryForParty(descLine) : null,
        );
      }
    }

    return null;
  }

  Reading? _parseAibl(String body) {
    // Transfer to DPS A/C
    var m = RegExp(
      _amtPat + r'\s+has been Transfer(?:r)?ed from A/C\s*:?\s*([0-9*]+)\s+to\s+DPS\s+A/C',
      caseSensitive: false,
    ).firstMatch(body);
    if (m != null) {
      return Reading(
        result: ParseResult.money,
        kind: 'saving',
        direction: FlowDirection.outflow,
        amountMinor: parseAmountMinor(m.group(1)!),
        feeMinor: 0,
        currency: 'BDT',
        party: 'DPS',
        accountMask: m.group(2)!.trim(),
        accountName: 'Al-Arafah',
        accountType: 'bank',
        provider: 'Al-Arafah',
        layoutId: 'bd_aibl_dps',
      );
    }

    // Debited -> ask what for
    m = RegExp(
      r'Your A/C\s+([0-9*]+)\s+has been Debited by\s+' + _amtPat,
      caseSensitive: false,
    ).firstMatch(body);
    if (m != null) {
      return Reading(
        result: ParseResult.unsure,
        kind: 'spend',
        direction: FlowDirection.outflow,
        amountMinor: parseAmountMinor(m.group(2)!),
        feeMinor: 0,
        currency: 'BDT',
        balanceMinor: _extractBalance(body),
        reference: _extractTrxId(body),
        accountMask: m.group(1)!.trim(),
        accountName: 'Al-Arafah',
        accountType: 'bank',
        provider: 'Al-Arafah',
        layoutId: 'bd_aibl_debit',
        ask: AskReason.whatFor,
      );
    }

    return null;
  }

  Reading? _parseMidland(String body, int receivedAtMs) {
    // Bill notice with Due date
    var m = RegExp(
      r'Card#\s*([0-9*]+)\s+bill on\s+[^\s]+\s+is\s+' + _amtPat + r'.*?Due date\s+([0-9]{1,2}-[A-Za-z]{3}-[0-9]{2,4})',
      caseSensitive: false,
    ).firstMatch(body);
    if (m != null) {
      final year = DateTime.fromMillisecondsSinceEpoch(receivedAtMs, isUtc: true).year;
      return Reading(
        result: ParseResult.notice,
        kind: 'spend',
        direction: FlowDirection.outflow,
        amountMinor: parseAmountMinor(m.group(2)!),
        feeMinor: 0,
        currency: 'BDT',
        party: 'Midland Card Bill',
        accountMask: m.group(1)!.trim(),
        accountName: 'Midland Card',
        accountType: 'card',
        provider: 'Midland',
        layoutId: 'bd_midland_bill_notice',
        dueAtMs: parseFlexibleDateMs(m.group(3)!, fallbackYear: year),
      );
    }

    // Visa Card purchase
    m = RegExp(
      r'Card#\s*([0-9*]+)\s+for\s+' + _amtPat + r'\s+at\s+(.+?)\s+on\s+',
      caseSensitive: false,
    ).firstMatch(body);
    if (m != null) {
      final party = m.group(3)!.trim();
      return Reading(
        result: ParseResult.money,
        kind: 'spend',
        direction: FlowDirection.outflow,
        amountMinor: parseAmountMinor(m.group(2)!),
        feeMinor: 0,
        currency: 'BDT',
        balanceMinor: _extractBalance(body),
        balanceMeaning: BalanceMeaning.creditLeft,
        party: party,
        accountMask: m.group(1)!.trim(),
        accountName: 'Midland Card',
        accountType: 'card',
        provider: 'Midland',
        layoutId: 'bd_midland_card_purchase',
        categoryHint: categoryForParty(party),
      );
    }

    return null;
  }

  Reading? _parsePathaoPay(String body) {
    final normalized = body.replaceAll(' / ', '\n');
    final partyM = RegExp(r'Paid to\s+([^.\n]+)', caseSensitive: false).firstMatch(normalized);
    final amtM = RegExp(r'Amount\s+' + _amtPat, caseSensitive: false).firstMatch(normalized);
    if (partyM == null || amtM == null) return null;
    final party = partyM.group(1)!.trim();
    return Reading(
      result: ParseResult.money,
      kind: 'spend',
      direction: FlowDirection.outflow,
      amountMinor: parseAmountMinor(amtM.group(1)!),
      feeMinor: _extractFee(normalized) ?? 0,
      currency: 'BDT',
      balanceMinor: _extractBalance(normalized),
      party: party,
      reference: _extractTrxId(normalized),
      accountMask: 'Pathao Pay',
      accountName: 'Pathao Pay',
      accountType: 'wallet',
      provider: 'Pathao Pay',
      layoutId: 'bd_pathaopay_paid',
      categoryHint: categoryForParty(party),
    );
  }
}
