import '../models.dart';
import 'bd/bd_pack.dart';

/// Learning-mode pack descriptor for countries without layouts yet (upgraded in M11).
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

  static final CountryPack india = LearningCountryPack(
    id: 'in',
    country: 'India',
    currency: 'INR',
    signs: const ['INR', 'Rs', 'Rs.', '₹'],
    showSign: '₹',
    grouping: 'lakh',
    yearStartsMonth: 4,
    summary: 'Learning. It asks before it counts',
    leftOut: const [
      'Many UPI messages print no balance, so the app cannot check them.',
      'From January 2027 a bank need not send an SMS for a payment of 500 rupees or less.',
      'UPI Lite sends one summary a day, not one message per payment.',
    ],
  );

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
  );

  static final CountryPack kenya = LearningCountryPack(
    id: 'ke',
    country: 'Kenya',
    currency: 'KES',
    signs: const ['KES', 'Ksh', 'KSh', 'Kshs.'],
    showSign: 'KSh',
    grouping: 'thousand',
    yearStartsMonth: 1,
    summary: 'Learning. It asks before it counts',
    leftOut: const [
      'M-PESA prints your balance in almost every message, so a gap shows at once.',
      'Fuliza is kept as money you owe, and M-Shwari as money put away.',
      'A bank card payment may send no SMS. Add it by hand or bring in a statement.',
    ],
  );

  static final CountryPack nigeria = LearningCountryPack(
    id: 'ng',
    country: 'Nigeria',
    currency: 'NGN',
    signs: const ['NGN', 'N', '₦'],
    showSign: '₦',
    grouping: 'thousand',
    yearStartsMonth: 1,
    summary: 'Learning. It asks before it counts',
    leftOut: const [
      'Some banks charge for SMS alerts, so smaller payments may not arrive as SMS.',
    ],
  );

  static final CountryPack southAfrica = LearningCountryPack(
    id: 'za',
    country: 'South Africa',
    currency: 'ZAR',
    signs: const ['ZAR', 'R'],
    showSign: 'R',
    grouping: 'thousand',
    yearStartsMonth: 3,
    summary: 'Learning. It asks before it counts',
    leftOut: const [
      'Available balances are often rounded to whole rand.',
    ],
  );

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
