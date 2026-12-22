import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:bengal_ledger/app/ledger_store.dart';
import 'package:bengal_ledger/app/theme.dart';
import 'package:bengal_ledger/data/models.dart';
import 'package:bengal_ledger/parsing/message_reader.dart';
import 'package:bengal_ledger/parsing/models.dart';
import 'package:bengal_ledger/parsing/packs/packs.dart';
import 'package:bengal_ledger/parsing/template_reader.dart';
import 'package:bengal_ledger/screens/teach_message_screen.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final casesJson = jsonDecode(
    File('handover/data/cases.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final taught = casesJson['taught'] as Map<String, dynamic>;

  group('M12: Teach a message, template reader, safe copy, and .blpack', () {
    test('Picks on first give exact template and safeCopy with no digits other than 0', () {
      final first = taught['first'] as String;
      final picks = Map<String, String>.from(taught['picks'] as Map);

      final template = TemplateReader.buildTemplate(
        message: first,
        picks: picks,
      );
      expect(template, taught['template']);

      final safeCopy = TemplateReader.buildSafeCopy(
        message: first,
        party: picks['party'],
      );
      expect(safeCopy, taught['safeCopy']);
      // Holds no digit other than 0
      expect(RegExp(r'[1-9]').hasMatch(safeCopy), isFalse);
    });

    test('Three messages in taught.then match their expect via MessageReader', () {
      final sender = taught['sender'] as String;
      final layout = TemplateLayout(
        country: 'bd',
        sender: sender,
        template: taught['template'] as String,
        kind: taught['kind'] as String,
        direction: 'out',
        safeCopy: taught['safeCopy'] as String,
      );
      final reader = MessageReader(primaryPack: PackRegistry.bangladesh);
      final thenList = (taught['then'] as List).cast<Map<String, dynamic>>();
      final ts = DateTime(2026, 12, 22, 10, 0).millisecondsSinceEpoch;

      for (int i = 0; i < thenList.length; i++) {
        final item = thenList[i];
        final body = item['body'] as String;
        final exp = item['expect'] as Map<String, dynamic>;

        final directMatch = TemplateReader.match(
          layout: layout,
          sender: sender,
          body: body,
          currency: 'BDT',
          receivedAtMs: ts,
        );
        expect(directMatch != null, exp['matches'], reason: 'then[$i] matches');

        final fullRead = reader.read(
          sender: sender,
          body: body,
          receivedAtMs: ts,
          taughtLayouts: [layout],
        );

        if (exp['matches'] == true) {
          expect(fullRead.result, ParseResult.money);
          expect(fullRead.kind, exp['kind']);
          expect(fullRead.amountMinor, exp['amountMinor']);
          expect(fullRead.balanceMinor, exp['balanceMinor']);
          expect(fullRead.party, exp['party']);
          expect(fullRead.reference, exp['reference']);
        } else {
          expect(fullRead.result.name, exp['result'], reason: 'then[$i] result');
        }
      }
    });

    test('Invalid .blpack files are refused and change nothing; valid file starts as proving', () async {
      final raw = File('handover/data/demo-month.json').readAsStringSync();
      final store = LedgerStore();
      await store.init(demo: true, demoJsonOverride: raw);
      final countBefore = store.layouts.length;

      // 1. Wrong format number
      final badFormat = jsonEncode({
        'format': 2,
        'country': 'bd',
        'sender': 'ABCBANK',
        'kind': 'spend',
        'direction': 'out',
        'template': taught['template'],
        'safeCopy': taught['safeCopy'],
      });
      await expectLater(
        () => store.importBlpackJson(badFormat),
        throwsA(isA<BlpackValidationException>()),
      );

      // 2. Missing {amount}
      final noAmount = jsonEncode({
        'format': 1,
        'country': 'bd',
        'sender': 'ABCBANK',
        'kind': 'spend',
        'direction': 'out',
        'template': 'Your account debited at {party} with balance {balance}',
        'safeCopy': 'Your account debited at NAME with balance 0',
      });
      await expectLater(
        () => store.importBlpackJson(noAmount),
        throwsA(isA<BlpackValidationException>()),
      );

      // 3. Over-long template (> 2000 chars)
      final tooLong = jsonEncode({
        'format': 1,
        'country': 'bd',
        'sender': 'ABCBANK',
        'kind': 'spend',
        'direction': 'out',
        'template': 'Debited Tk {amount} from account ${'x' * 2001}',
        'safeCopy': 'safe',
      });
      await expectLater(
        () => store.importBlpackJson(tooLong),
        throwsA(isA<BlpackValidationException>()),
      );

      // 4. Fewer than 3 fixed words
      final tooFewWords = jsonEncode({
        'format': 1,
        'country': 'bd',
        'sender': 'ABCBANK',
        'kind': 'spend',
        'direction': 'out',
        'template': 'Paid {amount}',
        'safeCopy': 'Paid 0',
      });
      await expectLater(
        () => store.importBlpackJson(tooFewWords),
        throwsA(isA<BlpackValidationException>()),
      );

      // Nothing was added
      expect(store.layouts.length, countBefore);

      // Valid .blpack imports and ALWAYS starts as proving with agreed == 0
      final valid = TemplateLayout(
        country: 'bd',
        sender: taught['sender'] as String,
        template: taught['template'] as String,
        kind: taught['kind'] as String,
        direction: 'out',
        safeCopy: taught['safeCopy'] as String,
      ).toBlpackJson();

      final id = await store.importBlpackJson(valid);
      expect(id, isNotNull);
      expect(store.layouts.length, countBefore + 1);
      final imported = store.layouts.firstWhere((l) => l.id == id);
      expect(imported.origin, LayoutOrigin.file);
      expect(imported.state, LayoutState.proving);
      expect(imported.agreed, 0);

      await store.disposeStore();
    });

    testWidgets('Screen 25 Teach this message renders and matches golden', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final raw = File('handover/data/demo-month.json').readAsStringSync();
      final store = (await tester.runAsync(() async {
        final st = LedgerStore();
        await st.init(demo: true, demoJsonOverride: raw);
        return st;
      }))!;

      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s25'),
        theme: LedgerTheme.light(),
        home: TeachMessageScreen(
          store: store,
          sender: taught['sender'] as String,
          messageBody: taught['first'] as String,
          // The time drawn on screen 25.
          messageTime: DateTime.parse('2026-12-21T16:40:00+06:00').toLocal(),
          matchingEarlierCount: 14,
          initialPicks: Map<String, String>.from(taught['picks'] as Map),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Teach this message'), findsOneWidget);
      expect(find.text('Tap each part of the message'), findsOneWidget);
      expect(find.text('Save and read 14 more'), findsOneWidget);
      // The words of screen 25 in handover/05-design.md.
      expect(
        find.text('The app will then read every message from ABCBANK that '
            'is written this way.'),
        findsOneWidget,
      );
      for (final row in [
        'Amount',
        'Balance after',
        'Who or where',
        'Charge',
        'Reference',
        'This money',
        'Went out',
        'Came in',
        'Moved',
        'Not now',
      ]) {
        expect(find.text(row), findsOneWidget, reason: row);
      }
      // The picks of the fixture fill their rows, and a row with no pick
      // says how to fill it.
      expect(find.text('1,500.00'), findsOneWidget);
      expect(find.text('8,250.00'), findsOneWidget);
      expect(find.text('GREEN MART'), findsOneWidget);
      expect(find.text('Tap it in the message'), findsOneWidget);
      expect(
        find.text('14 more messages from ABCBANK are written this way. They '
            'are counted only if their balances follow one another.'),
        findsOneWidget,
      );

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/25_teach_a_message.png'),
      );

      await tester.runAsync(() => store.disposeStore());
    });
  });
}
