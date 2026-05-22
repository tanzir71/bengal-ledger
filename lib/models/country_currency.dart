class CountryCurrency {
  final String name;
  final String code;
  final String symbol;

  const CountryCurrency({
    required this.name,
    required this.code,
    required this.symbol,
  });

  String get displayName => '$name ($code)';

  static const List<CountryCurrency> supportedCountries = [
    CountryCurrency(name: 'Bangladesh', code: 'BDT', symbol: '৳'),
    CountryCurrency(name: 'India', code: 'INR', symbol: '₹'),
    CountryCurrency(name: 'Pakistan', code: 'PKR', symbol: 'Rs'),
    CountryCurrency(name: 'Philippines', code: 'PHP', symbol: '₱'),
    CountryCurrency(name: 'Nigeria', code: 'NGN', symbol: '₦'),
    CountryCurrency(name: 'Kenya', code: 'KES', symbol: 'KSh'),
    CountryCurrency(name: 'South Africa', code: 'ZAR', symbol: 'R'),
  ];

  static CountryCurrency fromDisplayName(String displayName) {
    return supportedCountries.firstWhere(
      (c) => c.displayName.toLowerCase() == displayName.toLowerCase(),
      orElse: () => supportedCountries[0],
    );
  }

  static CountryCurrency fromCode(String code) {
    return supportedCountries.firstWhere(
      (c) => c.code.toUpperCase() == code.toUpperCase(),
      orElse: () => supportedCountries[0],
    );
  }
  
  static CountryCurrency fromCountryName(String countryName) {
    return supportedCountries.firstWhere(
      (c) => c.name.toLowerCase() == countryName.toLowerCase(),
      orElse: () => supportedCountries[0],
    );
  }
}
