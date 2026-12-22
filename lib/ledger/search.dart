import 'totals.dart';

class SearchFilter {
  final List<String> terms;
  final int? overMinor;
  final int? underMinor;
  final int? month; // 1..12
  final String? kind;
  final bool cashOnly;

  const SearchFilter({
    this.terms = const [],
    this.overMinor,
    this.underMinor,
    this.month,
    this.kind,
    this.cashOnly = false,
  });

  List<String> toChips() {
    final chips = <String>[];
    for (final t in terms) {
      chips.add(t);
    }
    if (overMinor != null) chips.add('over ${overMinor! ~/ 100}');
    if (underMinor != null) chips.add('under ${underMinor! ~/ 100}');
    if (month != null) chips.add('in ${_monthFullNames[month! - 1]}');
    if (cashOnly) chips.add('cash');
    if (kind != null) chips.add(kind!);
    return chips;
  }

  static const _monthFullNames = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];
}

class SearchResult {
  final SearchFilter filter;
  final List<EntryRecord> matches;
  final int count;
  final int totalMinor;
  final int averageMinor;
  final Map<String, int> byMonthMinor;

  const SearchResult({
    required this.filter,
    required this.matches,
    required this.count,
    required this.totalMinor,
    required this.averageMinor,
    required this.byMonthMinor,
  });
}

/// Pure-Dart plain-phrase search ("pathao over 300", "under 50", "in november", "cash", "moved").
class SearchEngine {
  static const _monthMap = <String, int>{
    'jan': 1, 'january': 1,
    'feb': 2, 'february': 2,
    'mar': 3, 'march': 3,
    'apr': 4, 'april': 4,
    'may': 5,
    'jun': 6, 'june': 6,
    'jul': 7, 'july': 7,
    'aug': 8, 'august': 8,
    'sep': 9, 'sept': 9, 'september': 9,
    'oct': 10, 'october': 10,
    'nov': 11, 'november': 11,
    'dec': 12, 'december': 12,
  };

  static SearchFilter parseQuery(String raw) {
    // An amount typed in Bangla digits reads the same as one in Latin digits.
    final tokens = raw
        .replaceAllMapped(
          RegExp('[\u09E6-\u09EF]'),
          (m) => String.fromCharCode(m.group(0)!.codeUnitAt(0) - 0x09E6 + 0x30),
        )
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();

    final terms = <String>[];
    int? overMinor;
    int? underMinor;
    int? month;
    String? kind;
    bool cashOnly = false;

    for (int i = 0; i < tokens.length; i++) {
      final tok = tokens[i];
      if ((tok == 'over' || tok == 'above' || tok == '>') && i + 1 < tokens.length) {
        final n = int.tryParse(tokens[i + 1].replaceAll(',', ''));
        if (n != null) {
          overMinor = n * 100;
          i++;
          continue;
        }
      }
      if ((tok == 'under' || tok == 'below' || tok == '<') && i + 1 < tokens.length) {
        final n = int.tryParse(tokens[i + 1].replaceAll(',', ''));
        if (n != null) {
          underMinor = n * 100;
          i++;
          continue;
        }
      }
      if (tok == 'in' && i + 1 < tokens.length && _monthMap.containsKey(tokens[i + 1])) {
        month = _monthMap[tokens[i + 1]];
        i++;
        continue;
      }
      if (tok == 'cash') {
        cashOnly = true;
        continue;
      }
      if (tok == 'moved' || tok == 'move') {
        kind = 'move';
        continue;
      }
      if (tok == 'spent' || tok == 'spend') {
        kind = 'spend';
        continue;
      }
      if (tok == 'income' || tok == 'got') {
        kind = 'income';
        continue;
      }
      terms.add(tok);
    }

    return SearchFilter(
      terms: terms,
      overMinor: overMinor,
      underMinor: underMinor,
      month: month,
      kind: kind,
      cashOnly: cashOnly,
    );
  }

  static SearchResult execute({
    required String query,
    required List<EntryRecord> entries,
    required Map<int, AccountInfo> accountsById,
    Map<int, String> messageBodiesByEntry = const {},
  }) {
    final filter = parseQuery(query);
    return executeFilter(
      filter: filter,
      entries: entries,
      accountsById: accountsById,
      messageBodiesByEntry: messageBodiesByEntry,
    );
  }

  static SearchResult executeFilter({
    required SearchFilter filter,
    required List<EntryRecord> entries,
    required Map<int, AccountInfo> accountsById,
    Map<int, String> messageBodiesByEntry = const {},
  }) {
    final matches = <EntryRecord>[];
    for (final e in entries) {
      if (filter.overMinor != null && e.amountMinor <= filter.overMinor!) continue;
      if (filter.underMinor != null && e.amountMinor >= filter.underMinor!) continue;
      if (filter.kind != null && e.kind != filter.kind) continue;
      if (filter.month != null) {
        final m = DateTime.fromMillisecondsSinceEpoch(e.occurredAtMs).month;
        if (m != filter.month) continue;
      }
      if (filter.cashOnly) {
        final acc = e.accountId != null ? accountsById[e.accountId!] : null;
        if (acc == null || acc.type != 'cash') continue;
      }
      if (filter.terms.isNotEmpty) {
        final haystack = [
          e.party ?? '',
          e.category ?? '',
          e.reference ?? '',
          messageBodiesByEntry[e.id] ?? '',
        ].join(' ').toLowerCase();
        if (!filter.terms.every(haystack.contains)) continue;
      }
      matches.add(e);
    }

    int total = 0;
    final byMonth = <String, int>{};
    for (final e in matches) {
      total += e.amountMinor;
      final dt = DateTime.fromMillisecondsSinceEpoch(e.occurredAtMs);
      final k = '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}';
      byMonth[k] = (byMonth[k] ?? 0) + e.amountMinor;
    }

    final avg = matches.isEmpty ? 0 : divideRounded(total, matches.length);

    return SearchResult(
      filter: filter,
      matches: matches,
      count: matches.length,
      totalMinor: total,
      averageMinor: avg,
      byMonthMinor: byMonth,
    );
  }
}
