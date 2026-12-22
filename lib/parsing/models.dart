/// Pure-Dart parsing models and CountryPack interface.
/// Must not import Flutter or sqflite.
library;

enum ParseResult { money, unsure, notice, ignore }

enum BalanceMeaning { money, available, creditLeft }

enum FlowDirection { inflow, outflow }

enum PackTrust { tested, proving, learning }

class AskReason {
  static const String whatFor = 'what for';
  static const String whoOrWhere = 'who or where';
  static const String whoseAccount = 'whose account';
  static const String sameMoney = 'same money?';
  static const String isThisRight = 'is this right?';
  static const String parcel = 'parcel';
}

class TextSpanMark {
  final int start;
  final int end;
  final String role; // amount | balance | party | reference | charge | account | date

  const TextSpanMark(this.start, this.end, this.role);
}

class Reading {
  final ParseResult result;
  final String? kind; // income | spend | move | saving | refund | lent | paid_back | borrowed | repaid | charge
  final FlowDirection? direction;
  final int? amountMinor;
  final int feeMinor;
  final String? currency;
  final int? balanceMinor;
  final BalanceMeaning balanceMeaning;
  final int balanceStepMinor;
  final String? party;
  final String? reference;
  final String? accountMask;
  final String? accountType; // bank | wallet | card | cash | savings | credit
  final String? accountName;
  final String? provider;
  final String? layoutId;
  final int? dueAtMs;
  final int? occurredAtMs;
  final String? ask;
  final bool isToCash;
  final bool isFromCash;
  final bool isToCard;
  final String? toProvider;
  final String? subAccountName;
  final String? subAccountPurse;
  final int? secondaryBalanceMinor;
  final String? secondaryAccountName;
  final String? secondaryAccountType;
  final int? creditOwedMinor;
  final String? categoryHint;
  final String? reverses;
  final String? fromProvider;
  final List<TextSpanMark> marks;

  /// The person a rule of the user's gives this money to. Set only by a rule.
  final int? personId;

  const Reading({
    required this.result,
    this.kind,
    this.direction,
    this.amountMinor,
    this.feeMinor = 0,
    this.currency,
    this.balanceMinor,
    this.balanceMeaning = BalanceMeaning.money,
    this.balanceStepMinor = 1,
    this.party,
    this.reference,
    this.accountMask,
    this.accountType,
    this.accountName,
    this.provider,
    this.layoutId,
    this.dueAtMs,
    this.occurredAtMs,
    this.ask,
    this.isToCash = false,
    this.isFromCash = false,
    this.isToCard = false,
    this.toProvider,
    this.subAccountName,
    this.subAccountPurse,
    this.secondaryBalanceMinor,
    this.secondaryAccountName,
    this.secondaryAccountType,
    this.creditOwedMinor,
    this.categoryHint,
    this.reverses,
    this.fromProvider,
    this.marks = const [],
    this.personId,
  });

  const Reading.ignore()
      : result = ParseResult.ignore,
        kind = null,
        direction = null,
        amountMinor = null,
        feeMinor = 0,
        currency = null,
        balanceMinor = null,
        balanceMeaning = BalanceMeaning.money,
        balanceStepMinor = 1,
        party = null,
        reference = null,
        accountMask = null,
        accountType = null,
        accountName = null,
        provider = null,
        layoutId = null,
        dueAtMs = null,
        occurredAtMs = null,
        ask = null,
        isToCash = false,
        isFromCash = false,
        isToCard = false,
        toProvider = null,
        subAccountName = null,
        subAccountPurse = null,
        secondaryBalanceMinor = null,
        secondaryAccountName = null,
        secondaryAccountType = null,
        creditOwedMinor = null,
        categoryHint = null,
        reverses = null,
        fromProvider = null,
        marks = const [],
        personId = null;

  Reading copyWith({
    ParseResult? result,
    String? kind,
    FlowDirection? direction,
    int? amountMinor,
    int? feeMinor,
    String? currency,
    int? balanceMinor,
    BalanceMeaning? balanceMeaning,
    int? balanceStepMinor,
    String? party,
    String? reference,
    String? accountMask,
    String? accountType,
    String? accountName,
    String? provider,
    String? layoutId,
    int? dueAtMs,
    int? occurredAtMs,
    String? ask,
    bool clearAsk = false,
    bool? isToCash,
    bool? isFromCash,
    bool? isToCard,
    String? toProvider,
    String? subAccountName,
    String? subAccountPurse,
    int? secondaryBalanceMinor,
    String? secondaryAccountName,
    String? secondaryAccountType,
    int? creditOwedMinor,
    String? categoryHint,
    String? reverses,
    String? fromProvider,
    List<TextSpanMark>? marks,
    int? personId,
  }) {
    return Reading(
      result: result ?? this.result,
      kind: kind ?? this.kind,
      direction: direction ?? this.direction,
      amountMinor: amountMinor ?? this.amountMinor,
      feeMinor: feeMinor ?? this.feeMinor,
      currency: currency ?? this.currency,
      balanceMinor: balanceMinor ?? this.balanceMinor,
      balanceMeaning: balanceMeaning ?? this.balanceMeaning,
      balanceStepMinor: balanceStepMinor ?? this.balanceStepMinor,
      party: party ?? this.party,
      reference: reference ?? this.reference,
      accountMask: accountMask ?? this.accountMask,
      accountType: accountType ?? this.accountType,
      accountName: accountName ?? this.accountName,
      provider: provider ?? this.provider,
      layoutId: layoutId ?? this.layoutId,
      dueAtMs: dueAtMs ?? this.dueAtMs,
      occurredAtMs: occurredAtMs ?? this.occurredAtMs,
      ask: clearAsk ? null : (ask ?? this.ask),
      isToCash: isToCash ?? this.isToCash,
      isFromCash: isFromCash ?? this.isFromCash,
      isToCard: isToCard ?? this.isToCard,
      toProvider: toProvider ?? this.toProvider,
      subAccountName: subAccountName ?? this.subAccountName,
      subAccountPurse: subAccountPurse ?? this.subAccountPurse,
      secondaryBalanceMinor: secondaryBalanceMinor ?? this.secondaryBalanceMinor,
      secondaryAccountName: secondaryAccountName ?? this.secondaryAccountName,
      secondaryAccountType: secondaryAccountType ?? this.secondaryAccountType,
      creditOwedMinor: creditOwedMinor ?? this.creditOwedMinor,
      categoryHint: categoryHint ?? this.categoryHint,
      reverses: reverses ?? this.reverses,
      fromProvider: fromProvider ?? this.fromProvider,
      marks: marks ?? this.marks,
      personId: personId ?? this.personId,
    );
  }
}

class ProviderSpec {
  final String name;

  /// The name as people write it in Bangla, where there is one.
  final String? nameBn;
  final String type; // bank | wallet
  final List<String> senders;

  const ProviderSpec({
    required this.name,
    this.nameBn,
    required this.type,
    required this.senders,
  });
}

class SenderMatch {
  final ProviderSpec? provider;
  final bool forceIgnore;

  const SenderMatch.matched(this.provider) : forceIgnore = false;
  const SenderMatch.ignore()
      : provider = null,
        forceIgnore = true;
}

abstract class CountryPack {
  String get id;
  String get country;
  String get currency;
  List<String> get signs;
  String get showSign;
  String get grouping; // 'lakh' | 'thousand'
  int get yearStartsMonth;
  PackTrust get trust;
  String get summary;
  List<String> get leftOut;
  List<ProviderSpec> get providers;

  /// The money of the country in plain words, as in "2,500.00 taka".
  String get moneyName => currency;

  /// The same word in Bangla.
  String get moneyNameBn => moneyName;

  /// The country's name in Bangla.
  String get countryBn => country;

  /// The country's name in the language of the screen.
  String countryIn({required bool bangla}) => bangla ? countryBn : country;

  /// The wallets of the country, by name, in the pack's order.
  List<String> get walletNames => [
        for (final p in providers)
          if (p.type == 'wallet') p.name,
      ];

  /// Matches a raw SMS sender to a provider in this pack, or returns
  /// [SenderMatch.ignore] (e.g. India -P/-G), or null if unknown.
  SenderMatch? matchSender(String rawSender) {
    final norm = normalizeSender(rawSender);
    for (final p in providers) {
      for (final s in p.senders) {
        if (normalizeSender(s) == norm) {
          return SenderMatch.matched(p);
        }
      }
    }
    return null;
  }

  /// Tries all layouts of [provider] in order. Returns null if none fit.
  Reading? parseForProvider(
    ProviderSpec provider,
    String cleanedBody,
    int receivedAtMs,
  );

  /// Maps a known merchant/biller name to a starting category, or null.
  String? categoryForParty(String party) => null;

  /// How a party is written on a row. A message often prints a common name in
  /// capitals. The ledger keeps the party as printed, and a row shows the
  /// name as people write it when the pack knows it.
  String partyName(String party) => party;

  /// An account that still has its provider's name, in the language on
  /// screen. A name the user gave is shown as they wrote it.
  String accountName(String name, {required bool bangla}) {
    if (!bangla) return name;
    for (final provider in providers) {
      if (provider.name == name && provider.nameBn != null) {
        return provider.nameBn!;
      }
    }
    return name;
  }

  static String normalizeSender(String raw) {
    return raw.trim().toLowerCase().replaceAll(RegExp(r'[\s\-_]'), '');
  }
}
