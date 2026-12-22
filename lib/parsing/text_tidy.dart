/// Pure-Dart text tidying, digit normalization, phone-number detection,
/// code/offer filtering, and integer minor-unit amount parsing.
library;

/// Converts Bangla digits (০-৯) to ASCII 0-9, CRLF/CR to LF, and collapses
/// horizontal whitespace runs into a single space while preserving newlines.
String tidyMessage(String raw) {
  final buf = StringBuffer();
  for (int i = 0; i < raw.length; i++) {
    final code = raw.codeUnitAt(i);
    if (code >= 0x09E6 && code <= 0x09EF) {
      buf.writeCharCode(0x30 + (code - 0x09E6));
    } else if (code == 0x0D) {
      // Skip CR (handle CRLF and standalone CR)
      if (i + 1 >= raw.length || raw.codeUnitAt(i + 1) != 0x0A) {
        buf.write('\n');
      }
    } else {
      buf.writeCharCode(code);
    }
  }
  final lines = buf.toString().split('\n');
  return lines
      .map((l) => l.replaceAll(RegExp(r'[ \t]+'), ' ').trim())
      .join('\n')
      .trim();
}

/// Returns true if the message contains an OTP / verification / security code.
/// Checked before any layout, even when an amount is present.
bool isVerificationCode(String cleanedBody) {
  return RegExp(
    r'\b(otp|one[\s\-]?time[\s\-]?password|verification\s+code|security\s+code|login\s+code|auth(?:entication)?\s+code)\b',
    caseSensitive: false,
  ).hasMatch(cleanedBody);
}

/// A sender is a phone number when it starts with `+` or has 8 or more digits.
/// Short codes (3 to 6 digits) are NOT phone numbers.
bool isPhoneNumberSender(String rawSender) {
  final s = rawSender.trim();
  if (s.startsWith('+')) return true;
  final digits = s.replaceAll(RegExp(r'[^0-9]'), '');
  return digits.length >= 8;
}

/// Returns true if [cleanedBody] looks like a promotional offer/discount/ad.
bool isPromotionalOffer(String cleanedBody) {
  final lower = cleanedBody.toLowerCase();
  if (RegExp(r'\b(t&c\s*apply|offer\s+ends|dial\s+\*[0-9#*]+|valid\s+\d+\s+days?)\b')
      .hasMatch(lower)) {
    return true;
  }
  if (RegExp(r'\b(get\s+\d+%|discount\s+with|buy\s+\d+\s*(gb|mb|min)|special\s+offer|enjoy\s+\d+%|flat\s+\d+%\s+off|win\s+up\s+to)\b')
      .hasMatch(lower)) {
    return true;
  }
  return false;
}

/// Parses an integer minor-unit amount string (e.g. "1,03,200.50", "500", "100.")
/// without ever using `double`.
int? parseAmountMinor(String raw) {
  var s = raw.trim().replaceAll(',', '').replaceAll(' ', '');
  // Strip optional trailing dot (e.g. "100." at end of sentence)
  while (s.endsWith('.')) {
    s = s.substring(0, s.length - 1);
  }
  if (s.isEmpty) return null;
  final negative = s.startsWith('-') || s.startsWith('−');
  if (negative || s.startsWith('+')) {
    s = s.substring(1);
  }
  final parts = s.split('.');
  if (parts.length > 2) return null;
  final whole = int.tryParse(parts[0].isEmpty ? '0' : parts[0]);
  if (whole == null) return null;
  int frac = 0;
  if (parts.length == 2 && parts[1].isNotEmpty) {
    final f = parts[1];
    if (f.length == 1) {
      final d = int.tryParse(f);
      if (d == null) return null;
      frac = d * 10;
    } else if (f.length == 2) {
      final d = int.tryParse(f);
      if (d == null) return null;
      frac = d;
    } else {
      final d = int.tryParse(f.substring(0, 2));
      final third = int.tryParse(f[2]);
      if (d == null || third == null) return null;
      frac = third >= 5 ? d + 1 : d;
    }
  }
  final total = whole * 100 + frac;
  return negative ? -total : total;
}

/// Escapes currency signs and sorts longest-first for safe regex alternation.
String buildSignsPattern(List<String> signs) {
  final sorted = [...signs]..sort((a, b) => b.length.compareTo(a.length));
  return sorted.map(RegExp.escape).join('|');
}

/// Parses dates such as "05-Nov-2026", "12-Oct-26", "23/10/2026", "14/12/26", "26Apr26".
int? parseFlexibleDateMs(String raw, {int? fallbackYear}) {
  final s = raw.trim();
  const months = <String, int>{
    'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
    'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
  };

  // dd-MMM-yyyy or dd-MMM-yy or ddMMMyy or dd-MMM
  final m1 = RegExp(
    r'^(\d{1,2})[\-\s]?([A-Za-z]{3})(?:[\-\s]?(\d{2,4}))?$',
  ).firstMatch(s);
  if (m1 != null) {
    final day = int.tryParse(m1.group(1)!);
    final month = months[m1.group(2)!.toLowerCase()];
    int? year = m1.group(3) != null ? int.tryParse(m1.group(3)!) : fallbackYear;
    if (day != null && month != null && year != null) {
      if (year < 100) year += 2000;
      return DateTime.utc(year, month, day).millisecondsSinceEpoch;
    }
  }

  // dd/MM/yyyy or dd/MM/yy or dd-MM-yyyy
  final m2 = RegExp(r'^(\d{1,2})[/\-](\d{1,2})[/\-](\d{2,4})$').firstMatch(s);
  if (m2 != null) {
    final day = int.tryParse(m2.group(1)!);
    final month = int.tryParse(m2.group(2)!);
    var year = int.tryParse(m2.group(3)!);
    if (day != null && month != null && year != null) {
      if (year < 100) year += 2000;
      return DateTime.utc(year, month, day).millisecondsSinceEpoch;
    }
  }

  // yyyy-MM-dd
  final m3 = RegExp(r'^(\d{4})[/\-](\d{1,2})[/\-](\d{1,2})$').firstMatch(s);
  if (m3 != null) {
    final year = int.tryParse(m3.group(1)!);
    final month = int.tryParse(m3.group(2)!);
    final day = int.tryParse(m3.group(3)!);
    if (day != null && month != null && year != null) {
      return DateTime.utc(year, month, day).millisecondsSinceEpoch;
    }
  }

  return null;
}
