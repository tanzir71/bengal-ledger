import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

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
}
