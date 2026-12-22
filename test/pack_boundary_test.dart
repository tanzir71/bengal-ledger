import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('no provider name, sender id, or currency sign from markets.json appears in lib/ outside lib/parsing/packs/', () {
    final marketsFile = File('handover/data/markets.json');
    expect(marketsFile.existsSync(), isTrue);
    final json = jsonDecode(marketsFile.readAsStringSync()) as Map<String, dynamic>;
    final markets = json['markets'] as List<dynamic>;

    final forbiddenTokens = <String>{};
    for (final m in markets) {
      final market = m as Map<String, dynamic>;
      // Collect distinctive currency symbols (non-single-ASCII-letter signs)
      for (final sign in (market['signs'] as List<dynamic>).cast<String>()) {
        if (sign.length >= 2 || sign.codeUnitAt(0) > 127) {
          if (sign != 'BDT' &&
              sign != 'INR' &&
              sign != 'PKR' &&
              sign != 'PHP' &&
              sign != 'NGN' &&
              sign != 'KES' &&
              sign != 'ZAR') {
            forbiddenTokens.add(sign);
          }
        }
      }
      for (final p in (market['providers'] as List<dynamic>)) {
        final prov = p as Map<String, dynamic>;
        final name = prov['name'] as String;
        if (name.length >= 3) forbiddenTokens.add(name);
        for (final s in (prov['senders'] as List<dynamic>).cast<String>()) {
          if (s.length >= 3) forbiddenTokens.add(s);
        }
      }
    }

    final libDir = Directory('lib');
    final violations = <String>[];

    for (final entity in libDir.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final normalizedPath = entity.path.replaceAll('\\', '/');
      if (normalizedPath.startsWith('lib/parsing/packs/')) continue;

      final raw = entity.readAsStringSync();
      // Strip comments so doc comments explaining architecture don't false-trigger.
      final code = raw
          .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), ' ')
          .replaceAll(RegExp(r'//.*$', multiLine: true), ' ');

      for (final token in forbiddenTokens) {
        final isAsciiWord = RegExp(r'^[A-Za-z0-9]+$').hasMatch(token);
        final pattern = isAsciiWord
            ? RegExp('\\b${RegExp.escape(token)}\\b')
            : RegExp(RegExp.escape(token));
        if (pattern.hasMatch(code)) {
          violations.add('$normalizedPath mentions "$token"');
        }
      }
    }

    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('lib/parsing/ and lib/ledger/ import neither Flutter nor sqflite', () {
    final violations = <String>[];
    for (final dirPath in ['lib/parsing', 'lib/ledger']) {
      final dir = Directory(dirPath);
      if (!dir.existsSync()) continue;
      for (final entity in dir.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final content = entity.readAsStringSync();
        if (RegExp(r'''import\s+['"]package:flutter/''').hasMatch(content)) {
          violations.add('${entity.path} imports Flutter');
        }
        if (RegExp(r'''import\s+['"]package:sqflite''').hasMatch(content)) {
          violations.add('${entity.path} imports sqflite');
        }
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('only lib/platform/inbox_source.dart imports flutter_sms_inbox', () {
    final libDir = Directory('lib');
    final violations = <String>[];
    for (final entity in libDir.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final norm = entity.path.replaceAll('\\', '/');
      if (norm == 'lib/platform/inbox_source.dart') continue;
      final content = entity.readAsStringSync();
      if (content.contains('package:flutter_sms_inbox')) {
        violations.add('$norm imports flutter_sms_inbox directly');
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });
}
