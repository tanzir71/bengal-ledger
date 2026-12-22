import '../parsing/packs/packs.dart';

class CountryCurrency {
  final String id;
  final String name;
  final String code;
  final String symbol;

  const CountryCurrency({
    required this.id,
    required this.name,
    required this.code,
    required this.symbol,
  });

  String get displayName => '$name ($code)';

  static List<CountryCurrency> get supportedCountries => PackRegistry.all
      .map((p) => CountryCurrency(
            id: p.id,
            name: p.country,
            code: p.currency,
            symbol: p.showSign,
          ))
      .toList();

  static CountryCurrency fromDisplayName(String displayName) {
    final all = supportedCountries;
    return all.firstWhere(
      (c) => c.displayName.toLowerCase() == displayName.toLowerCase(),
      orElse: () => all.first,
    );
  }

  static CountryCurrency fromCode(String code) {
    final all = supportedCountries;
    return all.firstWhere(
      (c) => c.code.toUpperCase() == code.toUpperCase(),
      orElse: () => all.first,
    );
  }

  static CountryCurrency fromCountryName(String countryName) {
    final all = supportedCountries;
    return all.firstWhere(
      (c) => c.name.toLowerCase() == countryName.toLowerCase(),
      orElse: () => all.first,
    );
  }
}
