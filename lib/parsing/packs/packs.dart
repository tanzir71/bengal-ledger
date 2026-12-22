import '../models.dart';
import 'bd/bd_pack.dart';
import 'in/in_pack.dart';
import 'ke/ke_pack.dart';
import 'ng/ng_pack.dart';
import 'za/za_pack.dart';

/// Learning-mode pack descriptor for countries without built-in layouts yet.
class LearningCountryPack extends CountryPack {
  @override
  final String id;
  @override
  final String country;
  @override
  final String currency;
  @override
  final List<String> signs;
  @override
  final String showSign;
  @override
  final String grouping;
  @override
  final int yearStartsMonth;
  @override
  final String summary;
  @override
  final List<String> leftOut;
  @override
  final String moneyName;
  @override
  final String moneyNameBn;
  @override
  final String countryBn;

  LearningCountryPack({
    required this.id,
    required this.country,
    required this.currency,
    required this.signs,
    required this.showSign,
    required this.grouping,
    required this.yearStartsMonth,
    required this.summary,
    required this.leftOut,
    required this.moneyName,
    required this.moneyNameBn,
    required this.countryBn,
  });

  @override
  PackTrust get trust => PackTrust.learning;

  @override
  List<ProviderSpec> get providers => const [];

  @override
  Reading? parseForProvider(
    ProviderSpec provider,
    String cleanedBody,
    int receivedAtMs,
  ) =>
      null;
}

/// Central registry of all country packs.
/// Only files under `lib/parsing/packs/` may name providers, sender IDs, or currency signs.
class PackRegistry {
  static final CountryPack bangladesh = BangladeshPack();
  static final CountryPack india = IndiaPack();
  static final CountryPack kenya = KenyaPack();
  static final CountryPack nigeria = NigeriaPack();
  static final CountryPack southAfrica = SouthAfricaPack();

  static final CountryPack pakistan = LearningCountryPack(
    id: 'pk',
    country: 'Pakistan',
    currency: 'PKR',
    signs: const ['PKR', 'Rs', 'Rs.'],
    showSign: 'Rs',
    grouping: 'lakh',
    yearStartsMonth: 7,
    summary: 'Learning. It asks before it counts',
    leftOut: const [
      'Payments made inside a bank or wallet app may send a notification and no SMS.',
    ],
    moneyName: 'rupees',
    moneyNameBn: 'রুপি',
    countryBn: 'পাকিস্তান',
  );

  static final CountryPack philippines = LearningCountryPack(
    id: 'ph',
    country: 'Philippines',
    currency: 'PHP',
    signs: const ['PHP', 'P', '₱'],
    showSign: '₱',
    grouping: 'thousand',
    yearStartsMonth: 1,
    summary: 'Learning. It asks before it counts',
    leftOut: const [
      'GCash sends no SMS for money you send. Money you receive still has one.',
      'A message in the GCash thread may not be from GCash. The app checks the balance, not the sender.',
    ],
    moneyName: 'pesos',
    moneyNameBn: 'পেসো',
    countryBn: 'ফিলিপাইন',
  );

  /// All 7 countries sorted A to Z by country name.
  static List<CountryPack> get all => [
        bangladesh,
        india,
        kenya,
        nigeria,
        pakistan,
        philippines,
        southAfrica,
      ];

  static CountryPack byId(String id) {
    final lower = id.trim().toLowerCase();
    return all.firstWhere((p) => p.id == lower, orElse: () => bangladesh);
  }

  static CountryPack byCurrency(String code) {
    final upper = code.trim().toUpperCase();
    return all.firstWhere((p) => p.currency == upper, orElse: () => bangladesh);
  }

  static CountryPack byCountryName(String name) {
    final lower = name.trim().toLowerCase();
    return all.firstWhere(
      (p) => p.country.toLowerCase() == lower,
      orElse: () => bangladesh,
    );
  }
}
