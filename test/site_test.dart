import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';

/// The words of a piece of HTML: tags out, spaces single.
String _words(String html) => html
    .replaceAll(RegExp(r'</?(?:span|strong|a)\b[^>]*>'), '')
    .replaceAll(RegExp(r'<[^>]+>'), ' ')
    .replaceAll('&amp;', '&')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// What is inside every `<tag ...>...</tag>` of a page, in order.
List<String> _inside(String html, String tag) =>
    RegExp('<$tag\\b[^>]*>(.*?)</$tag>', dotAll: true)
        .allMatches(html)
        .map((m) => m.group(1)!)
        .toList();

/// An amount as Bangladesh writes it: 62,196.00.
String _plain(int minor) {
  final frac = (minor.abs() % 100).toString().padLeft(2, '0');
  var rest = (minor.abs() ~/ 100).toString();
  if (rest.length <= 3) return '$rest.$frac';
  final parts = <String>[rest.substring(rest.length - 3)];
  rest = rest.substring(0, rest.length - 3);
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '${parts.join(',')}.$frac';
}

/// An amount on the page, such as "−2,005.00" or "+67.30", in minor units.
int _minor(String shown) {
  final digits = shown.replaceAll(RegExp(r'[^0-9.]'), '');
  final parts = digits.split('.');
  final value = int.parse(parts[0]) * 100 + int.parse(parts[1]);
  return shown.contains('\u2212') || shown.contains('-') ? -value : value;
}

/// The width and height a WebP file says it has.
(int, int) _webpSize(Uint8List b) {
  final kind = String.fromCharCodes(b.sublist(12, 16));
  if (kind == 'VP8X') {
    return (
      1 + (b[24] | b[25] << 8 | b[26] << 16),
      1 + (b[27] | b[28] << 8 | b[29] << 16),
    );
  }
  if (kind == 'VP8L') {
    final bits = b[21] | b[22] << 8 | b[23] << 16 | b[24] << 24;
    return (1 + (bits & 0x3FFF), 1 + ((bits >> 14) & 0x3FFF));
  }
  return ((b[26] | b[27] << 8) & 0x3FFF, (b[28] | b[29] << 8) & 0x3FFF);
}

/// The width and height a PNG file says it has.
(int, int) _pngSize(Uint8List b) {
  expect(b.sublist(1, 4), 'PNG'.codeUnits);
  int be(int at) => b[at] << 24 | b[at + 1] << 16 | b[at + 2] << 8 | b[at + 3];
  return (be(16), be(20));
}

void main() {
  group('M10: Landing page (docs/)', () {
    test('docs/ files load nothing from http or https', () {
      final docsDir = Directory('docs');
      expect(docsDir.existsSync(), isTrue, reason: 'docs/ directory must exist');
      expect(File('docs/.nojekyll').existsSync(), isTrue);
      expect(File('docs/index.html').existsSync(), isTrue);
      expect(File('docs/bn.html').existsSync(), isTrue);
      expect(File('docs/style.css').existsSync(), isTrue);
      expect(File('docs/fonts/OFL.txt').existsSync(), isTrue);

      final resourcePattern = RegExp(
        r'''(?:src\s*=\s*["']https?://|url\(\s*["']?https?://|<link[^>]+href\s*=\s*["']https?://)''',
        caseSensitive: false,
      );

      for (final entity in docsDir.listSync(recursive: true)) {
        if (entity is! File) continue;
        final ext = entity.path.split('.').last.toLowerCase();
        if (ext != 'html' && ext != 'css' && ext != 'js') continue;
        final content = entity.readAsStringSync();
        expect(
          resourcePattern.hasMatch(content),
          isFalse,
          reason: '${entity.path} loads an external http/https resource',
        );
      }
    });

    test('Every local image, font, stylesheet and relative link target exists', () {
      final htmlFiles = [File('docs/index.html'), File('docs/bn.html')];
      final attrRe = RegExp(r'''(?:src|href)\s*=\s*["']([^"']+)["']''');

      for (final f in htmlFiles) {
        final content = f.readAsStringSync();
        for (final m in attrRe.allMatches(content)) {
          final target = m.group(1)!;
          if (target.startsWith('http://') ||
              target.startsWith('https://') ||
              target.startsWith('#') ||
              target.startsWith('mailto:')) {
            continue;
          }
          final cleanPath = target.split('#').first.split('?').first;
          final resolved = File('docs/$cleanPath');
          expect(
            resolved.existsSync(),
            isTrue,
            reason: 'Missing local target "$target" referenced in ${f.path}',
          );
        }
      }

      // Check CSS url(...) targets
      final css = File('docs/style.css').readAsStringSync();
      final urlRe = RegExp(r'''url\(\s*["']?([^"')]+)["']?\s*\)''');
      for (final m in urlRe.allMatches(css)) {
        final target = m.group(1)!;
        final resolved = File('docs/$target');
        expect(
          resolved.existsSync(),
          isTrue,
          reason: 'Missing CSS asset "$target" in docs/style.css',
        );
      }
    });

    test('No download button or APK download link exists while RELEASED is false', () {
      final buildPy = File('docs/build.py').readAsStringSync();
      final isReleased = RegExp(r'^RELEASED\s*=\s*True\b', multiLine: true).hasMatch(buildPy);

      if (!isReleased) {
        for (final path in const ['docs/index.html', 'docs/bn.html']) {
          final html = File(path).readAsStringSync();
          expect(
            html.contains('bengal-ledger.apk'),
            isFalse,
            reason: '$path links to APK while RELEASED is False',
          );
          expect(
            RegExp(r'>\s*(Download|Download APK|ডাউনলোড)\s*<').hasMatch(html),
            isFalse,
            reason: '$path shows a Download button while RELEASED is False',
          );
        }
      }
    });
  });

  // handover/07-landing-page.md and the two pictures in handover/landing/.
  group('The landing page says what its pictures say', () {
    final en = File('docs/index.html').readAsStringSync();
    final bn = File('docs/bn.html').readAsStringSync();
    final buildPy = File('docs/build.py').readAsStringSync();
    final demo = jsonDecode(
      File('handover/data/demo-month.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final expected = demo['expect'] as Map<String, dynamic>;

    test('One h1, and the headings of the pictures in their order', () {
      for (final page in [en, bn]) {
        expect(_inside(page, 'h1'), hasLength(1));
        expect(_inside(page, 'h2'), hasLength(7));
      }
      expect(
        _words(_inside(en, 'h1').single),
        'The ledger that checks itself against your bank',
      );
      expect(_inside(en, 'h2').map(_words).toList(), [
        'It does the sum your bank leaves to you',
        'Moving your own money is not spending',
        'A full set of accounts, every month',
        'Also inside',
        'It cannot go online',
        'Messages it knows on day one',
        'Install it by hand, in three steps',
      ]);
      // The five facts of the hero, and the lines under the three reports.
      for (final words in [
        'Entirely on your phone',
        'Internet permission',
        'Android 7 or newer',
        'Public on GitHub',
        'What came in, what went where, and what is left.',
        'Fixed costs, everyday costs, and the change since last month.',
        'Six months, a year, or everything your messages remember.',
        'Every figure on this page is a made-up month.',
      ]) {
        expect(_words(en), contains(words), reason: words);
      }
    });

    test('The table is a real table of four bKash messages of the fixture, '
        'and its one gap is the fixture\'s', () {
      final table = _inside(en, 'table').single;
      expect(
        _inside(table, 'th').map(_words).take(6).toList(),
        ['Date', 'Message from bKash', 'Entry', 'Change', 'Should be', 'bKash says'],
      );
      final rows = _inside(_inside(table, 'tbody').single, 'tr');
      expect(rows, hasLength(4));

      final messages = (demo['messages'] as List)
          .cast<Map<String, dynamic>>()
          .where((m) => m['sender'] == 'bKash')
          .toList();
      const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
      final gap = expected['gap'] as Map<String, dynamic>;
      int? saidBefore;
      var gaps = 0;
      for (final row in rows) {
        final cells = _inside(row, 't[dh]').map(_words).toList();
        expect(cells.length, greaterThanOrEqualTo(6));
        // The message is one of the fixture's, sentence by sentence, on its day.
        final sentences = cells[1]
            .split(RegExp(r'(?<=\.)\s+'))
            .where((p) => p.isNotEmpty)
            .toList();
        final from = messages.where((m) {
          final at = DateTime.parse((m['at'] as String).substring(0, 19));
          return '${at.day} ${months[at.month - 1]}' == cells[0] &&
              sentences.every((p) => (m['body'] as String).contains(p));
        });
        expect(from, hasLength(1), reason: 'not a fixture message: ${cells[1]}');
        // "bKash says" is the balance the message prints.
        final printed = RegExp(r'Balance Tk ([0-9,]+\.[0-9]{2})')
            .firstMatch(from.single['body'] as String)!
            .group(1)!;
        final change = _minor(cells[3]);
        final should = _minor(cells[4]);
        final says = _minor(cells[5]);
        expect(says, _minor(printed));
        // "Should be" follows from the balance printed before it.
        if (saidBefore != null) expect(should, saidBefore + change);
        if (should != says) {
          gaps++;
          expect(should - says, gap['amountMinor']);
          expect(should, gap['expectedMinor']);
          expect(says, gap['statedMinor']);
          expect(cells.last, contains(_plain(gap['amountMinor'] as int)));
        }
        saidBefore = says;
      }
      expect(gaps, 1);
      // The line under the table says the gap and what the app does about it.
      expect(
        _words(en),
        contains('${_plain(gap['amountMinor'] as int)} left bKash between 19 '
            'and 21 December and no message says why.'),
      );
    });

    test('The bar is the fixture\'s debit messages of December', () {
      final debit = expected['debitMessages'] as Map<String, dynamic>;
      final total = debit['totalMinor'] as int;
      final parts = [
        debit['spentMinor'] as int,
        debit['movedMinor'] as int,
        debit['savedMinor'] as int,
        debit['lentMinor'] as int,
      ];
      expect(parts.reduce((a, b) => a + b), total);
      expect(
        _words(en),
        contains('${_plain(total)} left these accounts in December. '
            '${_plain(parts[0])} of it was spent.'),
      );
      for (final page in [en, bn]) {
        final list = RegExp(r'<ul class="split".*?</ul>', dotAll: true)
            .firstMatch(page)!
            .group(0)!;
        final shares = RegExp(r'--share:\s*([0-9.]+)')
            .allMatches(list)
            .map((m) => double.parse(m.group(1)!))
            .toList();
        expect(shares, hasLength(4));
        for (var i = 0; i < 4; i++) {
          expect(shares[i], closeTo(parts[i] * 100 / total, 0.006));
        }
      }
      final shown = _inside(
        RegExp(r'<ul class="split".*?</ul>', dotAll: true).firstMatch(en)!.group(0)!,
        'li',
      ).map(_words).toList();
      expect(shown, [
        '${_plain(parts[0])} Spent',
        '${_plain(parts[1])} Moved between your accounts',
        '${_plain(parts[2])} Saved',
        '${_plain(parts[3])} Lent',
      ]);
    });

    test('The Bangla page has every part the English page has', () {
      for (final tag in ['section', 'h2', 'h3', 'table', 'tr', 'th', 'td', 'img', 'li', 'dt', 'dd', 'p', 'a']) {
        expect(
          RegExp('<$tag\\b').allMatches(bn).length,
          RegExp('<$tag\\b').allMatches(en).length,
          reason: 'the two pages differ in <$tag>',
        );
      }
      List<String> ids(String page) =>
          RegExp(r'\bid="([^"]+)"').allMatches(page).map((m) => m.group(1)!).toList();
      expect(ids(bn), ids(en));
      expect(RegExp(r'<html lang="en"').hasMatch(en), isTrue);
      expect(RegExp(r'<html lang="bn"').hasMatch(bn), isTrue);
      // A link to a part of the page leads to a part that is there.
      for (final page in [en, bn]) {
        for (final m in RegExp(r'href="#([^"]+)"').allMatches(page)) {
          expect(ids(page), contains(m.group(1)), reason: '#${m.group(1)}');
        }
      }
    });

    test('Each phone picture is a 2x golden of the app, with its size and '
        'words for it', () {
      for (final page in [en, bn]) {
        final images = RegExp(r'<img\b[^>]*>').allMatches(page).map((m) => m.group(0)!).toList();
        expect(images, hasLength(5));
        for (final img in images) {
          String attr(String name) =>
              RegExp('\\b$name="([^"]*)"').firstMatch(img)?.group(1) ?? '';
          expect(attr('width'), '412', reason: img);
          expect(attr('height'), '892', reason: img);
          expect(attr('alt').length, greaterThan(20), reason: img);
          final src = attr('src');
          final name = src.split('/').last.replaceAll('.webp', '');
          expect(File('test/goldens/landing/$name.png').existsSync(), isTrue,
              reason: '$src is not one of the app\'s own pictures');
          expect(_webpSize(File('docs/$src').readAsBytesSync()), (824, 1784),
              reason: '$src is not two pixels to one');
        }
      }
    });

    test('The seven countries are named, "tested" is said of Bangladesh '
        'alone, and the providers are the markets fixture\'s', () {
      final markets = ((jsonDecode(
        File('handover/data/markets.json').readAsStringSync(),
      ) as Map<String, dynamic>)['markets'] as List)
          .cast<Map<String, dynamic>>();
      expect(markets, hasLength(7));
      final words = _words(en);
      for (final market in markets) {
        expect(words, contains(market['country']), reason: '${market['country']}');
        for (final provider in (market['providers'] as List).cast<Map<String, dynamic>>()) {
          expect(words, contains(provider['name']), reason: '${provider['name']}');
        }
      }
      for (final m in RegExp('tested', caseSensitive: false).allMatches(words)) {
        final around = words.substring(
          (m.start - 40).clamp(0, words.length),
          (m.end + 40).clamp(0, words.length),
        );
        expect(around, contains('Bangladesh'), reason: around);
      }
      expect(RegExp('tested', caseSensitive: false).hasMatch(words), isTrue);
      expect(words, contains('Reads, and asks first'));
      expect(words, contains('Learning'));
    });

    // `07` draws no favicon. The owner asked for one once the page was live,
    // so it is the app's own mark: the block and its three bars.
    test('Both pages name a favicon, and its files are in docs/', () {
      for (final page in [en, bn]) {
        final head = page.substring(0, page.indexOf('</head>'));
        // No leading slash: the page is served under the repo's name.
        expect(
          head,
          contains(
            '<link rel="icon" href="favicon.png" type="image/png" sizes="48x48">',
          ),
        );
        expect(
          head,
          contains('<link rel="icon" href="favicon.svg" type="image/svg+xml">'),
        );
        expect(
          head,
          contains('<link rel="apple-touch-icon" href="apple-touch-icon.png">'),
        );
      }
      expect(_pngSize(File('docs/favicon.png').readAsBytesSync()), (48, 48));
      expect(
        _pngSize(File('docs/apple-touch-icon.png').readAsBytesSync()),
        (180, 180),
      );

      final svg = File('docs/favicon.svg').readAsStringSync();
      expect(svg, contains('viewBox="0 0 28 28"'));
      // Nothing is fetched and nothing runs.
      expect(svg.contains('<script'), isFalse);
      expect(RegExp(r'(?:href|src)\s*=|url\(').hasMatch(svg), isFalse);

      // The bars are the page's own mark, one unit lower: 28 by 26 in a square.
      List<(num, num, num, num)> rects(String drawing) => [
            for (final m in RegExp(r'<rect\b[^>]*>').allMatches(drawing))
              (
                num.parse(RegExp(r'\bx="([^"]+)"').firstMatch(m[0]!)?[1] ?? '0'),
                num.parse(RegExp(r'\by="([^"]+)"').firstMatch(m[0]!)?[1] ?? '0'),
                num.parse(RegExp(r'\bwidth="([^"]+)"').firstMatch(m[0]!)![1]!),
                num.parse(RegExp(r'\bheight="([^"]+)"').firstMatch(m[0]!)![1]!),
              ),
          ];
      final mark = RegExp(r'<svg class="mark".*?</svg>', dotAll: true)
          .firstMatch(en)!
          .group(0)!;
      expect(rects(mark), hasLength(4));
      expect(rects(svg), [
        for (final (x, y, w, h) in rects(mark)) (x, y + 1, w, h),
      ]);

      // Ink on canvas, and the other way round where the browser is dark.
      final colour = (jsonDecode(
        File('handover/data/tokens.json').readAsStringSync(),
      ) as Map<String, dynamic>)['colour'] as Map<String, dynamic>;
      final light = svg.split('prefers-color-scheme').first;
      final dark = svg.split('prefers-color-scheme').last;
      expect(svg.split('prefers-color-scheme'), hasLength(2));
      for (final name in ['ink', 'canvas']) {
        expect(light, contains(colour[name]['light'] as String));
        expect(dark, contains(colour[name]['dark'] as String));
      }
    });

    test('The page says nothing it may not say', () {
      final released =
          RegExp(r'^RELEASED\s*=\s*True\b', multiLine: true).hasMatch(buildPy);
      final onPlay =
          !RegExp(r'^PLAY_URL\s*=\s*""', multiLine: true).hasMatch(buildPy);
      final css = File('docs/style.css').readAsStringSync();
      for (final page in [en, bn]) {
        final words = _words(page);
        for (final word in ['fake', 'scam', 'fraud']) {
          expect(words.toLowerCase(), isNot(contains(word)));
        }
        // The repo has no licence file, so the code is "public".
        if (!File('LICENSE').existsSync() && !File('LICENSE.md').existsSync()) {
          expect(words.toLowerCase(), isNot(contains('open source')));
        }
        // Not a word about Play until the owner has set its address.
        if (!onPlay) {
          expect(words, isNot(contains('Play')));
          expect(words, isNot(contains('প্লে')));
        }
        // No italics.
        expect(RegExp(r'<(em|i)\b').hasMatch(page), isFalse);
        // No script is needed to read the page.
        expect(RegExp(r'<script\b').hasMatch(page), isFalse);
      }
      expect(css.contains('italic'), isFalse);
      if (!released) {
        expect(_words(en), contains('The first public build is not out yet.'));
      }
    });
  });
}
