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

  /// What was understood, written as a search that reads the same: in
  /// English words, or in the Bangla words the app itself uses.
  String toQuery({bool bangla = false}) {
    String whole(int minor) {
      final text = '${minor ~/ 100}';
      return bangla ? SearchWords.banglaDigits(text) : text;
    }

    return [
      ...terms,
      if (overMinor != null)
        bangla
            ? '${whole(overMinor!)}${SearchWords.bnOf} ${SearchWords.bnOver.first}'
            : 'over ${whole(overMinor!)}',
      if (underMinor != null)
        bangla
            ? '${whole(underMinor!)}${SearchWords.bnOf} ${SearchWords.bnUnder.first}'
            : 'under ${whole(underMinor!)}',
      if (month != null)
        bangla
            ? '${SearchWords.bnMonths[month! - 1]} ${SearchWords.bnInMonth.first}'
            : 'in ${_monthFullNames[month! - 1].toLowerCase()}',
      if (cashOnly) bangla ? SearchWords.bnCash.first : 'cash',
      if (kind != null)
        switch (kind!) {
          'move' => bangla ? SearchWords.bnMoved.first : 'moved',
          'spend' => bangla ? SearchWords.bnSpent.first : 'spent',
          _ => bangla ? SearchWords.bnGot.first : 'got',
        },
    ].join(' ');
  }
}

/// The Bangla words the search reads beside the English ones. The first of
/// each list is the app's own word, the one its chips show.
class SearchWords {
  /// "৩০০-এর বেশি": the amount, this, then more or less.
  static const bnOf = '-এর';
  static const bnOver = ['বেশি', 'উপরে', 'ওপরে'];
  static const bnUnder = ['কম', 'নিচে', 'নীচে'];

  /// What may stand between the amount and "more" or "less".
  static const bnAmountLinks = ['-এর', 'এর', 'র', '-র', 'টাকার', 'টাকা'];

  static const bnMonths = [
    'জানুয়ারি', 'ফেব্রুয়ারি', 'মার্চ', 'এপ্রিল',
    'মে', 'জুন', 'জুলাই', 'আগস্ট',
    'সেপ্টেম্বর', 'অক্টোবর', 'নভেম্বর', 'ডিসেম্বর',
  ];

  /// "নভেম্বর মাসে", and the endings of "নভেম্বরে", "জানুয়ারিতে", "জুলাইয়ে".
  static const bnInMonth = ['মাসে', 'মাস', 'মাসের'];
  static const bnMonthEndings = ['ে', 'তে', 'য়ে', 'এ', '-এ', '-তে'];

  static const bnCash = ['হাতে', 'নগদ', 'ক্যাশ'];
  static const bnMoved = ['স্থানান্তর', 'সরানো'];
  static const bnSpent = ['খরচ'];
  static const bnGot = ['পেয়েছি', 'আয়'];

  static String banglaDigits(String text) => text.replaceAllMapped(
        RegExp('[0-9]'),
        (m) => String.fromCharCode(m.group(0)!.codeUnitAt(0) - 0x30 + 0x09E6),
      );

  /// One way of writing for what is typed and what is looked through:
  /// Latin digits, small letters, and one form for the Bangla letters that
  /// can be typed in two.
  static String tidy(String raw) => raw
      .replaceAllMapped(
        RegExp('[\u09E6-\u09EF]'),
        (m) => String.fromCharCode(m.group(0)!.codeUnitAt(0) - 0x09E6 + 0x30),
      )
      .replaceAll('\u09AF\u09BC', '\u09DF')
      .replaceAll('\u09A1\u09BC', '\u09DC')
      .replaceAll('\u09A2\u09BC', '\u09DD')
      .replaceAll(RegExp('[\u200B-\u200D]'), '')
      .toLowerCase();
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

  static final Set<String> _bnOver = SearchWords.bnOver.map(SearchWords.tidy).toSet();
  static final Set<String> _bnUnder =
      SearchWords.bnUnder.map(SearchWords.tidy).toSet();
  static final Set<String> _bnLinks =
      SearchWords.bnAmountLinks.map(SearchWords.tidy).toSet();
  static final List<String> _bnMonths =
      SearchWords.bnMonths.map(SearchWords.tidy).toList();
  static final Set<String> _bnInMonth =
      SearchWords.bnInMonth.map(SearchWords.tidy).toSet();
  static final List<String> _bnMonthEndings =
      SearchWords.bnMonthEndings.map(SearchWords.tidy).toList();
  static final Set<String> _bnCash = SearchWords.bnCash.map(SearchWords.tidy).toSet();
  static final Set<String> _bnMoved =
      SearchWords.bnMoved.map(SearchWords.tidy).toSet();
  static final Set<String> _bnSpent =
      SearchWords.bnSpent.map(SearchWords.tidy).toSet();
  static final Set<String> _bnGot = SearchWords.bnGot.map(SearchWords.tidy).toSet();

  /// A whole amount as typed: "300", "1,200", or with the sign of a
  /// currency in front of it.
  static int? _whole(String token) => int.tryParse(
        token.replaceAll(RegExp(r'[\p{Sc},]', unicode: true), ''),
      );

  static final RegExp _amountThenRest =
      RegExp(r'^(\p{Sc}?\d[\d,]*)(.*)$', unicode: true);

  /// The month of "নভেম্বরে": a month's name with the ending that says "in".
  static int? _bnMonthWithEnding(String token) {
    for (var m = 0; m < _bnMonths.length; m++) {
      if (!token.startsWith(_bnMonths[m])) continue;
      final ending = token.substring(_bnMonths[m].length);
      if (_bnMonthEndings.contains(ending)) return m + 1;
    }
    return null;
  }

  static SearchFilter parseQuery(String raw) {
    // An amount typed in Bangla digits reads the same as one in Latin digits.
    final tokens = SearchWords.tidy(raw)
        .trim()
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
        final n = _whole(tokens[i + 1]);
        if (n != null) {
          overMinor = n * 100;
          i++;
          continue;
        }
      }
      if ((tok == 'under' || tok == 'below' || tok == '<') && i + 1 < tokens.length) {
        final n = _whole(tokens[i + 1]);
        if (n != null) {
          underMinor = n * 100;
          i++;
          continue;
        }
      }
      // Bangla puts the amount first: "৩০০-এর বেশি", "৩০০ টাকার কম".
      final amount = _amountThenRest.firstMatch(tok);
      if (amount != null) {
        final n = _whole(amount.group(1)!);
        final joined = amount.group(2)!;
        var next = i + 1;
        if (joined.isEmpty && next < tokens.length && _bnLinks.contains(tokens[next])) {
          next++;
        }
        if (n != null &&
            (joined.isEmpty || _bnLinks.contains(joined)) &&
            next < tokens.length) {
          if (_bnOver.contains(tokens[next])) {
            overMinor = n * 100;
            i = next;
            continue;
          }
          if (_bnUnder.contains(tokens[next])) {
            underMinor = n * 100;
            i = next;
            continue;
          }
        }
      }
      if (tok == 'in' && i + 1 < tokens.length && _monthMap.containsKey(tokens[i + 1])) {
        month = _monthMap[tokens[i + 1]];
        i++;
        continue;
      }
      // "নভেম্বর মাসে" and "নভেম্বরে". The name alone is a word to look for.
      final bnMonth = _bnMonths.indexOf(tok);
      if (bnMonth >= 0 && i + 1 < tokens.length && _bnInMonth.contains(tokens[i + 1])) {
        month = bnMonth + 1;
        i++;
        continue;
      }
      final bnMonthIn = _bnMonthWithEnding(tok);
      if (bnMonthIn != null) {
        month = bnMonthIn;
        continue;
      }
      if (tok == 'cash' || _bnCash.contains(tok)) {
        cashOnly = true;
        continue;
      }
      if (tok == 'moved' || tok == 'move' || _bnMoved.contains(tok)) {
        kind = 'move';
        continue;
      }
      if (tok == 'spent' || tok == 'spend' || _bnSpent.contains(tok)) {
        kind = 'spend';
        continue;
      }
      if (tok == 'income' || tok == 'got' || _bnGot.contains(tok)) {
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
        final haystack = SearchWords.tidy([
          e.party ?? '',
          e.category ?? '',
          e.reference ?? '',
          messageBodiesByEntry[e.id] ?? '',
        ].join(' '));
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
