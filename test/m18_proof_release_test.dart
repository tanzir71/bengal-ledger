import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:bengal_ledger/app/ledger_store.dart';
import 'package:bengal_ledger/app/strings.dart';
import 'package:bengal_ledger/app/theme.dart';
import 'package:bengal_ledger/app/tokens.dart';
import 'package:bengal_ledger/platform/proof_source.dart';
import 'package:bengal_ledger/screens/what_app_can_do_screen.dart';

const _readSms = 'android.permission.READ_SMS';
const _biometric = 'android.permission.USE_BIOMETRIC';
const _internet = 'android.permission.INTERNET';
const _ownReceiver =
    'bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION';

String _demoJson() => File('handover/data/demo-month.json').readAsStringSync();

Future<LedgerStore> _demoStore() async {
  final store = LedgerStore();
  await store.init(demo: true, demoJsonOverride: _demoJson());
  return store;
}

/// The screen reads the counters from the database, which needs real time.
Future<void> _show(
  WidgetTester tester,
  LedgerStore store,
  ProofSource source, {
  Key? key,
}) async {
  await tester.pumpWidget(MaterialApp(
    key: key,
    theme: LedgerTheme.light(),
    home: WhatAppCanDoScreen(store: store, proofSource: source),
  ));
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    if (find.byType(ListView).evaluate().isNotEmpty) break;
  }
  await tester.pumpAndSettle();
}

/// The value at the right of the row that starts with [label].
Text _valueText(WidgetTester tester, String label) {
  final row = find
      .ancestor(of: find.text(label), matching: find.byType(Row))
      .first;
  return tester
      .widgetList<Text>(find.descendant(of: row, matching: find.byType(Text)))
      .last;
}

String _value(WidgetTester tester, String label) =>
    _valueText(tester, label).data!;

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(412, 892);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('M18: What this app can do', () {
    testWidgets(
        'screen 28 lists what the fake returns, and its counts equal the counters in settings',
        (tester) async {
      _phone(tester);
      final store = (await tester.runAsync(_demoStore))!;

      // What the demo month must give: every message the fixture holds was
      // read, and only the ones under mustBeIgnored were not kept.
      final demo = jsonDecode(_demoJson()) as Map<String, dynamic>;
      final ignored = (demo['mustBeIgnored'] as List).length;
      final read = (demo['messages'] as List).length +
          (demo['leftInReview'] as List).length +
          ignored;

      final settings = store.repos!.settings;
      final counters = (await tester.runAsync(() async => (
            read: await settings.getInt('messages_read'),
            kept: await settings.getInt('messages_kept'),
            notKept: await settings.getInt('messages_not_kept'),
          )))!;
      expect(counters.read, read);
      expect(counters.notKept, ignored);
      expect(counters.kept, read - ignored);
      // The figures drawn on screen 28 in 05-design.md.
      expect([counters.read, counters.kept, counters.notKept], [26, 24, 2]);

      await _show(tester, store, FakeProofSource.demo);

      expect(find.text('What this app can do'), findsOneWidget);
      expect(find.text('This app cannot use the internet'), findsOneWidget);
      expect(find.text('This test build can use the internet'), findsNothing);
      expect(
        find.text(
          'Android keeps the list of what each app may do. The list below is '
          'read from Android each time this screen opens.',
        ),
        findsOneWidget,
      );

      expect(_value(tester, 'Use the internet'), 'No');
      expect(_value(tester, 'Read SMS'), 'Yes');
      expect(_value(tester, 'Send SMS'), 'No');
      expect(_value(tester, 'Contacts'), 'No');
      expect(_value(tester, 'Fingerprint or face, to lock the app'), 'Yes');
      expect(
        _valueText(tester, 'Use the internet').style!.color,
        LedgerTokens.lightPalette.inColor,
        reason: 'the No beside "Use the internet" is green',
      );

      expect(find.text('On this phone'), findsOneWidget);
      expect(_value(tester, 'Messages read'), '${counters.read}');
      expect(_value(tester, 'Kept as entries or questions'), '${counters.kept}');
      expect(_value(tester, 'Read and not kept'), '${counters.notKept}');

      expect(find.text('This build'), findsOneWidget);
      expect(_value(tester, 'Version'), '2.1.0');
      expect(_value(tester, 'Signed with'), 'A1:4F \u2026 9C:27');
      expect(
        find.text(
          'Compare the signature with the one on the download page. If they '
          'differ, this is not the published app.',
        ),
        findsOneWidget,
      );
      expect(find.text('Share this list'), findsOneWidget);

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/28_what_this_app_can_do.png'),
      );

      // Tap the signature for all of it.
      await tester.tap(find.text('Signed with'));
      await tester.pumpAndSettle();
      expect(
        _value(tester, 'Signed with'),
        FakeProofSource.demo.data!.signingSha256,
      );

      await tester.runAsync(store.disposeStore);
    });

    testWidgets(
        'a permission the app has no words for is shown by its own name, and it says "can use the internet" only when INTERNET is listed',
        (tester) async {
      _phone(tester);
      final store = (await tester.runAsync(_demoStore))!;

      // The list a release build really has: no INTERNET, and one name the
      // screen has no plain words for.
      const release = FakeProofSource(AppProofData(
        requestedPermissions: [_readSms, _biometric, _ownReceiver],
        versionName: '2.1.0',
        signingSha256: 'DE:AD:BE:EF:00:11',
      ));
      await _show(tester, store, release, key: const ValueKey('release'));
      expect(find.text('This app cannot use the internet'), findsOneWidget);
      expect(find.textContaining('can use the internet'), findsNothing);
      expect(_value(tester, 'Use the internet'), 'No');
      expect(find.text(_ownReceiver), findsOneWidget);
      expect(_value(tester, _ownReceiver), 'Yes');

      // A debug build: INTERNET is in the list, with another unknown name.
      const debug = FakeProofSource(AppProofData(
        requestedPermissions: [
          _internet,
          _readSms,
          'com.example.SOMETHING_NEW',
        ],
        versionName: '2.1.0',
        signingSha256: 'DE:AD:BE:EF:00:11',
      ));
      await _show(tester, store, debug, key: const ValueKey('debug'));
      expect(find.text('This test build can use the internet'), findsOneWidget);
      expect(find.text('This app cannot use the internet'), findsNothing);
      expect(_value(tester, 'Use the internet'), 'Yes');
      expect(
        _valueText(tester, 'Use the internet').style!.color,
        LedgerTokens.lightPalette.alert,
        reason: 'the Yes beside "Use the internet" is red',
      );
      expect(_value(tester, 'Read SMS'), 'Yes');
      expect(_value(tester, 'Fingerprint or face, to lock the app'), 'No');
      expect(find.text('com.example.SOMETHING_NEW'), findsOneWidget);
      expect(_value(tester, 'com.example.SOMETHING_NEW'), 'Yes');

      await tester.runAsync(store.disposeStore);
    });

    testWidgets('when Android gives no list the screen says so and claims nothing',
        (tester) async {
      _phone(tester);
      final store = (await tester.runAsync(_demoStore))!;

      await _show(tester, store, const FakeProofSource(null));
      expect(find.text('Android did not give the list'), findsOneWidget);
      expect(find.text('This app cannot use the internet'), findsNothing);
      expect(find.text('Use the internet'), findsNothing);
      expect(find.text('Signed with'), findsNothing);
      // The counters are the app's own, so they are still shown.
      expect(_value(tester, 'Messages read'), '26');

      await tester.runAsync(store.disposeStore);
    });

    testWidgets('screen 28 in Bangla has no English left on it', (tester) async {
      _phone(tester);
      final store = (await tester.runAsync(_demoStore))!;
      await tester.runAsync(() => store.setLanguage('bn'));

      await _show(tester, store, FakeProofSource.demo);
      const bn = AppStrings('bn');
      expect(find.text(bn.t('cannot_use_internet')), findsOneWidget);
      expect(find.text(bn.t('proof_note')), findsOneWidget);
      expect(_value(tester, bn.t('use_internet')), bn.t('no'));
      expect(_value(tester, bn.t('read_sms')), bn.t('yes'));
      expect(_value(tester, bn.t('messages_read')), '২৬');
      expect(_value(tester, bn.t('messages_kept')), '২৪');
      expect(_value(tester, bn.t('messages_not_kept')), '২');

      final latin = RegExp(r'[A-Za-z]{3,}');
      final leftInEnglish = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? '')
          // The version and the signature are the build's own values.
          .where((t) => latin.hasMatch(t) && !t.contains(':'))
          .toList();
      expect(leftInEnglish, isEmpty);

      await tester.runAsync(store.disposeStore);
    });

    test('the shared list holds every name exactly as Android gave it', () {
      const proof = AppProofData(
        requestedPermissions: [_readSms, _biometric, _ownReceiver],
        versionName: '2.1.0',
        signingSha256: 'A1:4F:00:9C:27',
      );
      final text = WhatAppCanDoScreen.shareText(
        s: const AppStrings('en'),
        proof: proof,
        messagesRead: 26,
        messagesKept: 24,
        messagesNotKept: 2,
      );
      for (final perm in proof.requestedPermissions) {
        expect(text, contains(perm));
      }
      expect(text, contains('This app cannot use the internet'));
      expect(text, contains('Use the internet: No'));
      expect(text, contains('Messages read: 26'));
      expect(text, contains('Kept as entries or questions: 24'));
      expect(text, contains('Read and not kept: 2'));
      expect(text, contains('A1:4F:00:9C:27'));
    });

    test('the signature is cut to its first two and last two bytes', () {
      const long = AppProofData(
        requestedPermissions: [],
        versionName: '',
        signingSha256: 'A1:4F:3B:92:0D:9C:27',
      );
      expect(long.shortSignature, 'A1:4F \u2026 9C:27');
      const none = AppProofData(
        requestedPermissions: [],
        versionName: '',
        signingSha256: '',
      );
      expect(none.hasSignature, isFalse);
    });

    test('the real source returns nothing, not a made-up list, when the channel is absent',
        () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      // No Kotlin side in a test run: the call fails with a missing plugin.
      expect(await const AndroidProofSource().readProof(), isNull);
    });

    test('the Kotlin channel has the name Dart calls and reads only this package',
        () {
      final kotlin = File(
        'android/app/src/main/kotlin/bengalledger/offline/sms/MainActivity.kt',
      ).readAsStringSync();
      final dart = File('lib/platform/proof_source.dart').readAsStringSync();
      expect(kotlin, contains('"bengalledger/proof"'));
      expect(dart, contains("MethodChannel('bengalledger/proof')"));
      expect(kotlin, contains('"getProof"'));
      expect(dart, contains("'getProof'"));
      for (final key in ['requestedPermissions', 'versionName', 'signingSha256']) {
        expect(kotlin, contains('"$key"'), reason: 'Kotlin returns $key');
        expect(dart, contains("'$key'"), reason: 'Dart reads $key');
      }
      expect(kotlin, contains('GET_PERMISSIONS'));
      expect(kotlin, contains('GET_SIGNING_CERTIFICATES'));
      // It asks about its own package and no other.
      expect(
        RegExp(r'getPackageInfo\(\s*(\w+)').allMatches(kotlin).map((m) => m[1]),
        everyElement('pkgName'),
      );
      expect(kotlin, contains('val pkgName = packageName'));
    });
  });

  group('M18: release', () {
    test('goldens for screens 24 to 31 are in the repo', () {
      const names = [
        '24_where_you_bank.png',
        '25_teach_a_message.png',
        '26_not_confirmed.png',
        '27_bring_in_a_statement.png',
        '28_what_this_app_can_do.png',
        '29_year.png',
        '30_paid_twice.png',
        '31_home_kenya.png',
      ];
      for (final name in names) {
        expect(File('test/goldens/$name').existsSync(), isTrue, reason: name);
      }
    });

    test('the version is 2.1.0+5', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(
        RegExp(r'^version:\s+2\.1\.0\+5\s*$', multiLine: true).hasMatch(pubspec),
        isTrue,
      );
    });

    test('play/listing.md has both descriptions and the permissions answer', () {
      final text = File('play/listing.md').readAsStringSync();
      final short = RegExp(r'## Short description[^\n]*\n+([^\n]+)')
          .firstMatch(text)
          ?.group(1);
      expect(short, isNotNull);
      expect(short!.length, lessThanOrEqualTo(80));
      expect(text, contains('## Full description'));
      expect(text, contains('READ_SMS'));
      final full = text
          .split('## Full description')[1]
          .split(RegExp(r'\n## '))[0];
      expect(full.trim().length, lessThanOrEqualTo(4000));
      for (final word in ['fake', 'scam', 'fraud']) {
        expect(text.toLowerCase(), isNot(contains(word)), reason: word);
      }
    });
  });
}
