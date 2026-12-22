import 'models.dart';
import 'text_tidy.dart';

/// General-purpose fallback reader for unknown senders or unmatched layouts.
/// Never books automatically (at highest returns [ParseResult.unsure]).
class GeneralReader {
  static final _actionOut = RegExp(
    r'\b(debited|paid|purchased|withdrawn|sent|spent|deducted|payment|charge|charged|debit)\b',
    caseSensitive: false,
  );
  static final _actionIn = RegExp(
    r'\b(credited|received|deposited|refunded|returned|reversed|cashback|remittance|credit)\b',
    caseSensitive: false,
  );
  static final _codPattern = RegExp(
    r'\b(cod|cash on delivery)\b',
    caseSensitive: false,
  );
  static final _maskedAccountPattern = RegExp(
    r'(?:A/C|AC|Acct|Account|Card)\s*(?:No\.?|#|:)?\s*([A-Za-z0-9*xX]{4,})',
    caseSensitive: false,
  );
  static final _refPattern = RegExp(
    r'\b(?:TrxID|TxnID|Txn\s*ID|Ref(?:erence)?|RRN|UTR)\s*:?\s*([A-Za-z0-9\-]{4,})',
    caseSensitive: false,
  );

  Reading read({
    required String rawSender,
    required String cleanedBody,
    required CountryPack primaryPack,
    List<CountryPack> activePacks = const [],
    bool isCustomSender = false,
    String? knownProvider,
  }) {
    if (isVerificationCode(cleanedBody)) {
      return const Reading.ignore();
    }
    if (!isCustomSender && isPromotionalOffer(cleanedBody)) {
      return const Reading.ignore();
    }
    if (!isCustomSender && knownProvider == null && isPhoneNumberSender(rawSender)) {
      return const Reading.ignore();
    }

    final packs = activePacks.isEmpty ? [primaryPack] : activePacks;
    final allSigns = <String>[
      for (final p in packs) ...p.signs,
      'USD',
    ];
    final signsPat = buildSignsPattern(allSigns);

    // Extract balance if present
    final balRegex = RegExp(
      r'(?:Balance|Avl\.?\s*Bal\.?|Avail\.?\s*Bal\.?|Bal\.?|C/B)\s*(?:is|:)?\s*(?:' +
          signsPat +
          r')\s*([0-9][0-9,]*(?:\.[0-9]+)?)',
      caseSensitive: false,
    );
    final balMatch = balRegex.firstMatch(cleanedBody);
    final balanceMinor =
        balMatch != null ? parseAmountMinor(balMatch.group(1)!) : null;

    // Extract amount preceded by a currency sign (skipping the balance match span)
    final amtRegex = RegExp(
      r'(?:^|[\s:(])(' +
          signsPat +
          r')\s*([0-9][0-9,]*(?:\.[0-9]+)?)',
      caseSensitive: false,
    );
    int? amountMinor;
    String currency = primaryPack.currency;

    for (final m in amtRegex.allMatches(cleanedBody)) {
      if (balMatch != null &&
          m.start >= balMatch.start &&
          m.end <= balMatch.end) {
        continue;
      }
      final sign = m.group(1)!;
      final parsed = parseAmountMinor(m.group(2)!);
      if (parsed != null) {
        amountMinor = parsed;
        currency = _currencyForSign(sign, packs, primaryPack.currency);
        break;
      }
    }

    // Action word & direction
    final hasIn = _actionIn.hasMatch(cleanedBody);
    final hasOut = _actionOut.hasMatch(cleanedBody);
    final hasAction = hasIn || hasOut;
    final direction =
        (hasIn && !hasOut) ? FlowDirection.inflow : FlowDirection.outflow;
    final kind = direction == FlowDirection.inflow ? 'income' : 'spend';

    // Proof: masked account/card, reference, or printed balance
    final accMatch = _maskedAccountPattern.firstMatch(cleanedBody);
    final refMatch = _refPattern.firstMatch(cleanedBody);
    final hasProof = accMatch != null || refMatch != null || balanceMinor != null;

    // COD parcel check
    if (_codPattern.hasMatch(cleanedBody) && amountMinor != null) {
      return Reading(
        result: ParseResult.unsure,
        kind: 'spend',
        direction: FlowDirection.outflow,
        amountMinor: amountMinor,
        currency: currency,
        balanceMinor: balanceMinor,
        reference: refMatch?.group(1),
        provider: knownProvider ?? rawSender,
        ask: AskReason.parcel,
      );
    }

    // With currency amount + action + proof -> unsure
    if (amountMinor != null && hasAction && hasProof) {
      final ask = knownProvider != null
          ? AskReason.whatFor
          : (primaryPack.trust == PackTrust.learning
              ? AskReason.isThisRight
              : AskReason.whoseAccount);
      return Reading(
        result: ParseResult.unsure,
        kind: kind,
        direction: direction,
        amountMinor: amountMinor,
        currency: currency,
        balanceMinor: balanceMinor,
        accountMask: accMatch?.group(1),
        reference: refMatch?.group(1),
        provider: knownProvider ?? rawSender,
        ask: ask,
      );
    }

    // Version 1 preservation: if a custom sender or v1-style number exists without promo/phone/OTP
    if (isCustomSender) {
      final fallbackNum = amountMinor ??
          _firstNumberMinor(cleanedBody) ??
          0;
      return Reading(
        result: ParseResult.unsure,
        kind: kind,
        direction: direction,
        amountMinor: fallbackNum,
        currency: currency,
        balanceMinor: balanceMinor,
        accountMask: accMatch?.group(1),
        reference: refMatch?.group(1),
        provider: knownProvider ?? rawSender,
        ask: AskReason.isThisRight,
      );
    }

    // Known sender with currency amount + action even without proof -> unsure
    if (knownProvider != null && amountMinor != null && hasAction) {
      return Reading(
        result: ParseResult.unsure,
        kind: kind,
        direction: direction,
        amountMinor: amountMinor,
        currency: currency,
        balanceMinor: balanceMinor,
        accountMask: accMatch?.group(1),
        reference: refMatch?.group(1),
        provider: knownProvider,
        ask: AskReason.whatFor,
      );
    }

    // Learning country with currency amount + action -> unsure ("is this right?")
    if (primaryPack.trust == PackTrust.learning &&
        amountMinor != null &&
        hasAction) {
      return Reading(
        result: ParseResult.unsure,
        kind: kind,
        direction: direction,
        amountMinor: amountMinor,
        currency: currency,
        balanceMinor: balanceMinor,
        accountMask: accMatch?.group(1),
        reference: refMatch?.group(1),
        provider: knownProvider ?? rawSender,
        ask: AskReason.isThisRight,
      );
    }

    return const Reading.ignore();
  }

  String _currencyForSign(
    String sign,
    List<CountryPack> packs,
    String fallback,
  ) {
    final sLower = sign.toLowerCase();
    if (sLower == 'usd') return 'USD';
    for (final p in packs) {
      for (final ps in p.signs) {
        if (ps.toLowerCase() == sLower) return p.currency;
      }
    }
    return fallback;
  }

  int? _firstNumberMinor(String body) {
    final m = RegExp(r'([0-9][0-9,]*(?:\.[0-9]+)?)').firstMatch(body);
    return m != null ? parseAmountMinor(m.group(1)!) : null;
  }
}
