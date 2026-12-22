import '../parsing/models.dart';

/// Pure formatting utilities for money, Bangla digits, grouping, and dates.
class LedgerFormat {
  static const String hairSpace = '\u200A';
  static const String trueMinus = '\u2212';

  static String toBanglaDigits(String input) {
    const map = ['০', '১', '২', '৩', '৪', '৫', '৬', '৭', '৮', '৯'];
    final buf = StringBuffer();
    for (int i = 0; i < input.length; i++) {
      final c = input.codeUnitAt(i);
      if (c >= 0x30 && c <= 0x39) {
        buf.write(map[c - 0x30]);
      } else {
        buf.writeCharCode(c);
      }
    }
    return buf.toString();
  }

  /// Formats whole digits with either `lakh` (1,03,200) or `thousand` (103,200).
  static String groupWhole(int wholeAbs, String grouping) {
    final s = wholeAbs.toString();
    if (s.length <= 3) return s;
    if (grouping == 'lakh') {
      final last3 = s.substring(s.length - 3);
      var rest = s.substring(0, s.length - 3);
      final chunks = <String>[];
      while (rest.length > 2) {
        chunks.add(rest.substring(rest.length - 2));
        rest = rest.substring(0, rest.length - 2);
      }
      if (rest.isNotEmpty) chunks.add(rest);
      return '${chunks.reversed.join(',')},$last3';
    } else {
      final chunks = <String>[];
      var rest = s;
      while (rest.length > 3) {
        chunks.add(rest.substring(rest.length - 3));
        rest = rest.substring(0, rest.length - 3);
      }
      if (rest.isNotEmpty) chunks.add(rest);
      return chunks.reversed.join(',');
    }
  }

  /// Formats minor units into whole + decimal parts so UI can render decimals in ink3.
  static ({String prefix, String whole, String decimal}) splitMoney(
    int minor, {
    required CountryPack pack,
    bool showSign = false,
    bool signed = false,
    bool plusForPositive = false,
    bool banglaDigits = false,
    bool wholeOnly = false,
    bool hidden = false,
  }) {
    if (hidden) {
      return (prefix: '', whole: '••••', decimal: '');
    }

    final isNeg = minor < 0;
    final abs = minor.abs();
    int wholeNum = abs ~/ 100;
    int fracNum = abs % 100;
    if (wholeOnly && fracNum >= 50) {
      wholeNum += 1;
      fracNum = 0;
    }

    final signBuf = StringBuffer();
    if (isNeg && (signed || true)) {
      if (signed) {
        signBuf.write(trueMinus);
      }
    } else if (minor > 0 && plusForPositive) {
      signBuf.write('+');
    }

    if (showSign) {
      signBuf.write(pack.showSign);
      signBuf.write(hairSpace);
    }

    var wholeStr = groupWhole(wholeNum, pack.grouping);
    var decStr = wholeOnly ? '' : '.${fracNum.toString().padLeft(2, '0')}';

    if (banglaDigits) {
      wholeStr = toBanglaDigits(wholeStr);
      decStr = toBanglaDigits(decStr);
    }

    return (prefix: signBuf.toString(), whole: wholeStr, decimal: decStr);
  }

  static String money(
    int minor, {
    required CountryPack pack,
    bool showSign = false,
    bool signed = false,
    bool plusForPositive = false,
    bool banglaDigits = false,
    bool wholeOnly = false,
    bool hidden = false,
  }) {
    final parts = splitMoney(
      minor,
      pack: pack,
      showSign: showSign,
      signed: signed,
      plusForPositive: plusForPositive,
      banglaDigits: banglaDigits,
      wholeOnly: wholeOnly,
      hidden: hidden,
    );
    return '${parts.prefix}${parts.whole}${parts.decimal}';
  }

  static const _enDays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _bnDays = ['সোম', 'মঙ্গল', 'বুধ', 'বৃহঃ', 'শুক্র', 'শনি', 'রবি'];
  static const _enMonths = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  static const _bnMonths = [
    'জানু', 'ফেব্রু', 'মার্চ', 'এপ্রিল', 'মে', 'জুন',
    'জুলাই', 'আগস্ট', 'সেপ্টে', 'অক্টো', 'নভে', 'ডিসে',
  ];
  static const _enFullMonths = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];
  static const _bnFullMonths = [
    'জানুয়ারি', 'ফেব্রুয়ারি', 'মার্চ', 'এপ্রিল', 'মে', 'জুন',
    'জুলাই', 'আগস্ট', 'সেপ্টেম্বর', 'অক্টোবর', 'নভেম্বর', 'ডিসেম্বর',
  ];

  static String weekdayShort(int weekday, {bool bangla = false}) =>
      bangla ? _bnDays[weekday - 1] : _enDays[weekday - 1];

  static String monthShort(int month, {bool bangla = false}) =>
      bangla ? _bnMonths[month - 1] : _enMonths[month - 1];

  static String monthFull(int month, {bool bangla = false}) =>
      bangla ? _bnFullMonths[month - 1] : _enFullMonths[month - 1];

  /// Formats e.g. "Tue 22 Dec".
  static String dayDate(DateTime dt, {bool bangla = false}) {
    final wd = weekdayShort(dt.weekday, bangla: bangla);
    final d = bangla ? toBanglaDigits(dt.day.toString()) : dt.day.toString();
    final m = monthShort(dt.month, bangla: bangla);
    return '$wd $d $m';
  }

  /// Formats e.g. "22 Dec".
  static String shortDate(DateTime dt, {bool bangla = false}) {
    final d = bangla ? toBanglaDigits(dt.day.toString()) : dt.day.toString();
    final m = monthShort(dt.month, bangla: bangla);
    return '$d $m';
  }

  static String digits(String input, {bool bangla = false}) =>
      bangla ? toBanglaDigits(input) : input;

  /// Formats e.g. "December 2026".
  static String monthYear(DateTime dt, {bool bangla = false}) {
    final m = monthFull(dt.month, bangla: bangla);
    final y = digits(dt.year.toString(), bangla: bangla);
    return '$m $y';
  }

  /// Formats e.g. "22 Dec".
  static String shortMonthDay(DateTime dt, {bool bangla = false}) =>
      shortDate(dt, bangla: bangla);

  /// Formats e.g. "9:12 am".
  static String time12h(DateTime dt, {bool bangla = false}) {
    final isPm = dt.hour >= 12;
    final h12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final mm = dt.minute.toString().padLeft(2, '0');
    final suffix = bangla ? (isPm ? 'অপরাহ্ণ' : 'পূর্বাহ্ণ') : (isPm ? 'pm' : 'am');
    final core = '$h12:$mm';
    return '${bangla ? toBanglaDigits(core) : core} $suffix';
  }
}
