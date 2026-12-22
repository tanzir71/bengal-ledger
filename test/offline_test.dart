import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Offline and safety invariants', () {
    test('lib/ has no network package imports or socket/HttpClient usage', () {
      final libDir = Directory('lib');
      expect(libDir.existsSync(), isTrue);

      final forbiddenImportPatterns = <RegExp>[
        RegExp(r'''import\s+['"]package:http/'''),
        RegExp(r'''import\s+['"]package:dio/'''),
        RegExp(r'''import\s+['"]package:google_fonts/'''),
        RegExp(r'''import\s+['"]dart:html['"]'''),
        RegExp(r'''import\s+['"]package:web/'''),
      ];

      final forbiddenSymbolPatterns = <RegExp>[
        RegExp(r'\bHttpClient\b'),
        RegExp(r'\bHttpServer\b'),
        RegExp(r'\bWebSocket\b'),
        RegExp(r'\bSocket\b'),
        RegExp(r'\bServerSocket\b'),
        RegExp(r'\bSecureSocket\b'),
        RegExp(r'\bRawSocket\b'),
        RegExp(r'\bRawDatagramSocket\b'),
        RegExp(r'\bInternetAddress\b'),
      ];

      final violations = <String>[];

      for (final entity in libDir.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final raw = entity.readAsStringSync();
        // Strip single-line and block comments so prose comments do not false-trigger.
        final code = raw
            .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), ' ')
            .replaceAll(RegExp(r'//.*$', multiLine: true), ' ');

        for (final pattern in forbiddenImportPatterns) {
          if (pattern.hasMatch(code)) {
            violations.add('${entity.path}: forbidden import ${pattern.pattern}');
          }
        }
        for (final pattern in forbiddenSymbolPatterns) {
          if (pattern.hasMatch(code)) {
            violations.add('${entity.path}: forbidden network symbol ${pattern.pattern}');
          }
        }
      }

      expect(violations, isEmpty, reason: violations.join('\n'));
    });

    test('release AndroidManifest removes INTERNET and ACCESS_NETWORK_STATE', () {
      final file = File('android/app/src/release/AndroidManifest.xml');
      expect(file.existsSync(), isTrue,
          reason: 'Release manifest must exist to strip network permissions.');
      final content = _stripXmlComments(file.readAsStringSync());

      expect(
        content.contains('xmlns:tools="http://schemas.android.com/tools"'),
        isTrue,
        reason: 'Release manifest must declare tools namespace.',
      );

      final internetRemoval = RegExp(
        r'<uses-permission\b[^>]*android:name="android\.permission\.INTERNET"[^>]*tools:node="remove"[^>]*/>'
        r'|<uses-permission\b[^>]*tools:node="remove"[^>]*android:name="android\.permission\.INTERNET"[^>]*/>',
      );
      expect(
        internetRemoval.hasMatch(content),
        isTrue,
        reason: 'Release manifest must remove android.permission.INTERNET.',
      );

      final networkStateRemoval = RegExp(
        r'<uses-permission\b[^>]*android:name="android\.permission\.ACCESS_NETWORK_STATE"[^>]*tools:node="remove"[^>]*/>'
        r'|<uses-permission\b[^>]*tools:node="remove"[^>]*android:name="android\.permission\.ACCESS_NETWORK_STATE"[^>]*/>',
      );
      expect(
        networkStateRemoval.hasMatch(content),
        isTrue,
        reason: 'Release manifest must remove android.permission.ACCESS_NETWORK_STATE.',
      );
    });

    test('main AndroidManifest requests only allowed permissions and disables backup', () {
      final file = File('android/app/src/main/AndroidManifest.xml');
      expect(file.existsSync(), isTrue);
      final content = _stripXmlComments(file.readAsStringSync());

      const allowed = <String>{
        'android.permission.READ_SMS',
        'android.permission.USE_BIOMETRIC',
      };

      final permRegex = RegExp(
        r'<uses-permission(?:-sdk-23)?\b[^>]*android:name="([^"]+)"',
      );
      final found = permRegex.allMatches(content).map((m) => m.group(1)!).toSet();

      expect(found, contains('android.permission.READ_SMS'));
      final disallowed = found.difference(allowed);
      expect(
        disallowed,
        isEmpty,
        reason: 'Main manifest contains disallowed permissions: $disallowed',
      );

      expect(
        content.contains('android:allowBackup="false"'),
        isTrue,
        reason: 'Main manifest must set android:allowBackup="false".',
      );
      expect(
        content.contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
        isTrue,
        reason: 'Main manifest must reference @xml/data_extraction_rules.',
      );

      final rulesFile = File('android/app/src/main/res/xml/data_extraction_rules.xml');
      expect(rulesFile.existsSync(), isTrue);
      final rules = rulesFile.readAsStringSync();
      expect(rules.contains('<cloud-backup>'), isTrue);
      expect(rules.contains('<device-transfer>'), isTrue);
      expect(rules.contains('<exclude'), isTrue);
    });

    test('pubspec pins flutter_sms_inbox 1.0.4, omits google_fonts, and bundles assets', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec.contains('google_fonts'), isFalse,
          reason: 'google_fonts must be removed.');
      expect(
        RegExp(r'^\s*flutter_sms_inbox:\s*1\.0\.4\s*$', multiLine: true).hasMatch(pubspec),
        isTrue,
        reason: 'flutter_sms_inbox must be pinned to 1.0.4 with no caret.',
      );

      for (final path in [
        'NOTICE.md',
        'assets/fonts/OFL.txt',
        'assets/fonts/AnekBangla-Regular.ttf',
        'assets/fonts/AnekBangla-Medium.ttf',
        'assets/fonts/AnekBangla-SemiBold.ttf',
        'assets/fonts/AnekLatin-Regular.ttf',
        'assets/fonts/AnekLatin-Medium.ttf',
        'assets/fonts/AnekLatin-SemiBold.ttf',
      ]) {
        final f = File(path);
        expect(f.existsSync(), isTrue, reason: 'Missing required file: $path');
        expect(f.lengthSync(), greaterThan(0), reason: 'Empty file: $path');
      }

      expect(
        File('android/app/src/main/kotlin/com/example/bengal_ledger/MainActivity.kt')
            .existsSync(),
        isFalse,
        reason: 'Unused com.example MainActivity.kt must be deleted.',
      );
    });
  });
}

String _stripXmlComments(String xml) {
  return xml.replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');
}
