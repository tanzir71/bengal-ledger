import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:bengal_ledger/app/ledger_store.dart';
import 'package:bengal_ledger/app/strings.dart';
import 'package:bengal_ledger/app/theme.dart';
import 'package:bengal_ledger/app/tokens.dart';
import 'package:bengal_ledger/data/ledger_database.dart';
import 'package:bengal_ledger/data/models.dart';
import 'package:bengal_ledger/data/repositories.dart';
import 'package:bengal_ledger/parsing/message_reader.dart';
import 'package:bengal_ledger/parsing/models.dart';
import 'package:bengal_ledger/parsing/packs/packs.dart';
import 'package:bengal_ledger/screens/home_screen.dart';
import 'package:bengal_ledger/screens/ledger_screen.dart';
import 'package:bengal_ledger/screens/reports_screen.dart';
import 'package:bengal_ledger/widgets/parts.dart';

double _relativeLuminance(Color c) {
  double channel(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
}

double _contrastRatio(Color a, Color b) {
  final l1 = _relativeLuminance(a);
  final l2 = _relativeLuminance(b);
  final hi = math.max(l1, l2);
  final lo = math.min(l1, l2);
  return (hi + 0.05) / (lo + 0.05);
}

Future<LedgerStore> _loadDemoStore() async {
  final raw = File('handover/data/demo-month.json').readAsStringSync();
  final store = LedgerStore();
  await store.init(demo: true, demoJsonOverride: raw);
  return store;
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('M9: Bangla, dark, contrast, speed, release', () {
    test('English and Bangla string tables have identical non-empty keys and obey wording rules', () {
      final enKeys = AppStrings.en.keys.toSet();
      final bnKeys = AppStrings.bn.keys.toSet();

      expect(bnKeys.difference(enKeys), isEmpty,
          reason: 'Extra Bangla keys not in English');
      expect(enKeys.difference(bnKeys), isEmpty,
          reason: 'Missing Bangla translations');

      for (final k in enKeys) {
        expect(AppStrings.en[k]!.trim(), isNotEmpty, reason: 'Empty en key $k');
        expect(AppStrings.bn[k]!.trim(), isNotEmpty, reason: 'Empty bn key $k');
      }

      // Cash in Bangla is always হাতে, never নগদ
      expect(AppStrings.bn['cash_name'], 'হাতে');

      // Forbidden words must never appear in either language
      final forbidden = RegExp(r'\b(fake|scam|fraud)\b', caseSensitive: false);
      for (final v in [...AppStrings.en.values, ...AppStrings.bn.values]) {
        expect(forbidden.hasMatch(v), isFalse, reason: 'Forbidden word in "$v"');
      }
    });

    test('All token colour pairs in use meet WCAG AA contrast in light and dark', () {
      void checkPalette(LedgerPalette p, String name) {
        // Primary ink on canvas, surface, sunken (>= 7.0 AAA)
        expect(_contrastRatio(p.ink, p.canvas), greaterThanOrEqualTo(7.0),
            reason: '$name ink on canvas');
        expect(_contrastRatio(p.ink, p.surface), greaterThanOrEqualTo(7.0),
            reason: '$name ink on surface');
        expect(_contrastRatio(p.ink, p.sunken), greaterThanOrEqualTo(7.0),
            reason: '$name ink on sunken');
        expect(_contrastRatio(p.onInk, p.ink), greaterThanOrEqualTo(7.0),
            reason: '$name onInk on ink');

        // Secondary & tertiary ink on canvas & surface (>= 4.5 AA)
        expect(_contrastRatio(p.ink2, p.canvas), greaterThanOrEqualTo(4.5),
            reason: '$name ink2 on canvas');
        expect(_contrastRatio(p.ink2, p.surface), greaterThanOrEqualTo(4.5),
            reason: '$name ink2 on surface');
        expect(_contrastRatio(p.ink3, p.canvas), greaterThanOrEqualTo(4.5),
            reason: '$name ink3 on canvas');
        expect(_contrastRatio(p.ink3, p.surface), greaterThanOrEqualTo(4.5),
            reason: '$name ink3 on surface');

        // Semantic colours on canvas & surface (>= 4.5 AA)
        expect(_contrastRatio(p.inColor, p.canvas), greaterThanOrEqualTo(4.5),
            reason: '$name inColor on canvas');
        expect(_contrastRatio(p.inColor, p.surface), greaterThanOrEqualTo(4.5),
            reason: '$name inColor on surface');
        expect(_contrastRatio(p.alert, p.canvas), greaterThanOrEqualTo(4.5),
            reason: '$name alert on canvas');
        expect(_contrastRatio(p.alert, p.surface), greaterThanOrEqualTo(4.5),
            reason: '$name alert on surface');
      }

      checkPalette(LedgerTokens.lightPalette, 'light');
      checkPalette(LedgerTokens.darkPalette, 'dark');
    });

    test('20,000 made-up messages are read in under 30 seconds', () {
      final reader = MessageReader(primaryPack: PackRegistry.bangladesh);
      final templates = [
        (
          'bKash',
          'Send Money Tk 2,500.00 to 01912****77 successful. Ref N/A. Fee Tk 5.00. Balance Tk 3,350.00. TrxID DL80IJ33KL at 08/12/2026 21:10',
        ),
        (
          'bKash',
          'Cash Out Tk 2,000.00 to 01711000011 successful. Fee Tk 37.00. Balance Tk 2,163.50. TrxID BK2026X002 at 12/12/2026 19:00',
        ),
        (
          'Nagad',
          'Payment Successful.\nAmount: Tk 850.00\nMerchant: MEENA BAZAR\nTxnID: 74EFGH02\nBalance: Tk 4,790.00',
        ),
        (
          'DBBL',
          'Dear Customer, your A/C ***1234 debited (POS Purchase) by Tk4,180.50 on 05-Dec-26. C/B Tk71,019.50',
        ),
        (
          'bKash',
          'Your bKash verification code is 492817. Never share your OTP with anyone.',
        ),
      ];

      final sw = Stopwatch()..start();
      int understood = 0;
      int ignored = 0;
      const baseMs = 1765500000000;
      for (int i = 0; i < 20000; i++) {
        final (sender, body) = templates[i % templates.length];
        final res = reader.read(
          sender: sender,
          body: body,
          receivedAtMs: baseMs + i * 1000,
        );
        if (res.result == ParseResult.ignore) {
          ignored++;
        } else {
          understood++;
        }
      }
      sw.stop();

      expect(understood, 16000);
      expect(ignored, 4000);
      expect(
        sw.elapsedMilliseconds,
        lessThan(30000),
        reason: 'Reading 20,000 messages took ${sw.elapsedMilliseconds}ms (limit 30000ms)',
      );
    });

    testWidgets('Ledger list scrolls lazily with 1,000 entries', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ldb = await LedgerDatabase.openInMemory();
        final repos = LedgerRepositories(ldb);
        final acc = await repos.accounts.upsert(const Account(
          provider: 'Cash',
          mask: 'cash',
          name: 'Cash',
          type: AccountType.cash,
          currency: 'BDT',
          state: AccountState.active,
          openingMinor: 50000000,
        ));
        final accId = acc.id!;
        final nowDt = DateTime.now();
        final baseMs = DateTime(nowDt.year, nowDt.month, 1, 0, 0).millisecondsSinceEpoch;
        await ldb.db.transaction((txn) async {
          for (int i = 0; i < 1000; i++) {
            await txn.insert('entries', {
              'kind': EntryKind.spend,
              'amount_minor': 1000 + i,
              'fee_minor': 0,
              'currency': 'BDT',
              'account_id': accId,
              'party': 'Shop $i',
              'category': 'Groceries',
              'occurred_at': baseMs + i * 30 * 60 * 1000,
              'source': EntrySource.hand,
              'purse': Purse.personal,
              'created_at': baseMs,
              'updated_at': baseMs,
            });
          }
        });
        final st = LedgerStore();
        await st.init(demo: false, databaseOverride: ldb);
        return st;
      }))!;

      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('lazy_ledger'),
        theme: LedgerTheme.light(),
        home: Scaffold(
          body: LedgerScreen(
            store: store,
            onOpenEntry: (_) {},
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // ListView.builder only builds visible items (+ cache extent), far below 1,000
      final builtRows = find.byType(EntryRow).evaluate().length;
      expect(builtRows, greaterThan(0));
      expect(builtRows, lessThan(150));

      await tester.runAsync(() => store.disposeStore());
    });

    testWidgets('Screens 18 (Home Bangla) and 19 (Home dark) match goldens and all 23 Part One goldens exist', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(_loadDemoStore))!;

      // 19 Home dark (English)
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s19'),
        theme: LedgerTheme.dark(),
        home: Scaffold(
          body: HomeScreen(
            store: store,
            onOpenSearch: () {},
            onOpenSettings: () {},
            onOpenReview: () {},
            onOpenAccount: (_) {},
            onOpenGap: (_) {},
            onOpenEntry: (_) {},
            onSeeAllEntries: () {},
            onOpenComingUp: () {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/19_home_dark.png'),
      );

      // 18 Home Bangla (light)
      await tester.runAsync(() => store.setLanguage('bn'));
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s18'),
        theme: LedgerTheme.light(),
        home: Scaffold(
          body: HomeScreen(
            store: store,
            onOpenSearch: () {},
            onOpenSettings: () {},
            onOpenReview: () {},
            onOpenAccount: (_) {},
            onOpenGap: (_) {},
            onOpenEntry: (_) {},
            onSeeAllEntries: () {},
            onOpenComingUp: () {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      // The approved wording of screen 18, handover/screens/18-home-bangla.png.
      for (final words in [
        'মঙ্গল ২২ ডিসেম্বর',
        'মোট আছে',
        'মাস',
        '৩ মাস',
        'বছর',
        'সব',
        'অ্যাকাউন্ট',
        '১টি দেখা দরকার',
        'ডিবিবিএল',
        'হাতে',
        'নগদ',
        'বিকাশ',
        'মেসেজের সাথে মেলে, ১৭ ডিসে',
        'আপনার লেখা থেকে',
        'মেসেজের সাথে মেলে, ১৬ ডিসে',
        '৩২০.০০ মিলছে না',
        '৩টি মেসেজ একবার দেখুন',
        'ডিসেম্বরে এ পর্যন্ত',
        'এসেছে',
        'খরচ',
        'সঞ্চয়',
        '৬৭,৫১৯.৫০',
        '+২৬,৩১৯.৫০',
        '৭৪,৫০০.০০',
        '৩৩,৮৭৮.৭০',
        '৫,০০০.০০',
      ]) {
        expect(find.text(words), findsOneWidget, reason: words);
      }
      expect(
        find.text('+৩৭,৮০১.৩০ ১ ডিসেম্বর থেকে', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('৳\u200A৮৩,৭৬১.৮০', findRichText: true), findsOneWidget);
      // The tab bar of screen 18.
      expect(store.strings.t('tab_home'), 'হোম');
      expect(store.strings.t('tab_ledger'), 'খাতা');
      expect(store.strings.t('tab_people'), 'মানুষ');
      expect(store.strings.t('tab_reports'), 'হিসাব');
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/18_home_bangla.png'),
      );

      // Verify all 23 Part One goldens exist on disk
      final expectedGoldens = [
        '01_first_run.png',
        '02_sms_blocked.png',
        '03_what_it_found.png',
        '04_home.png',
        '05_review.png',
        '06_ledger.png',
        '07_entry.png',
        '08_account.png',
        '09_missing_money.png',
        '10_add.png',
        '11_people.png',
        '12_person.png',
        '13_coming_up.png',
        '14_cash_flow.png',
        '15_search.png',
        '16_statement.png',
        '17_settings.png',
        '18_home_bangla.png',
        '19_home_dark.png',
        '20_spending.png',
        '21_trend.png',
        '22_home_lower.png',
        '23_cash_flow_dark.png',
      ];
      for (final g in expectedGoldens) {
        expect(
          File('test/goldens/$g').existsSync(),
          isTrue,
          reason: 'Missing golden test/goldens/$g',
        );
      }

      // Check version in pubspec.yaml is at least 2.0.0
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(RegExp(r'^version:\s+2\.\d+\.\d+\+\d+', multiLine: true).hasMatch(pubspec), isTrue);

      await tester.runAsync(() => store.disposeStore());
    });

    testWidgets(
        'The five phone pictures of the landing page are the app\'s own '
        'screens, drawn at two pixels to one', (tester) async {
      // handover/07-landing-page.md: "Phone pictures: the app's own goldens
      // from M9 at 2x". These are the screens of goldens 04, 23, 14, 20 and
      // 21 on the same 412 by 892 phone, with two device pixels to each one.
      // docs/build.py turns them into the WebP files of the page.
      tester.view.physicalSize = const Size(824, 1784);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final expected = (jsonDecode(
        File('handover/data/demo-month.json').readAsStringSync(),
      ) as Map<String, dynamic>)['expect'] as Map<String, dynamic>;
      final store = (await tester.runAsync(_loadDemoStore))!;
      // An amount of the fixture as Bangladesh writes it: 83,761.80.
      String plain(String key) {
        final minor = (expected[key] as int).abs();
        final frac = (minor % 100).toString().padLeft(2, '0');
        var rest = (minor ~/ 100).toString();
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

      Widget home() => Scaffold(
            body: HomeScreen(
              store: store,
              onOpenSearch: () {},
              onOpenSettings: () {},
              onOpenReview: () {},
              onOpenAccount: (_) {},
              onOpenGap: (_) {},
              onOpenEntry: (_) {},
              onSeeAllEntries: () {},
              onOpenComingUp: () {},
            ),
          );
      Widget reports(int tab) =>
          Scaffold(body: ReportsScreen(store: store, initialTab: tab));

      Future<void> picture(
        String name,
        ThemeData theme,
        Widget screen,
        List<String> words,
      ) async {
        await tester.pumpWidget(MaterialApp(
          key: ValueKey('landing $name'),
          theme: theme,
          home: screen,
        ));
        await tester.pumpAndSettle();
        // The phone is the one the other goldens are drawn on.
        expect(
          tester.view.physicalSize / tester.view.devicePixelRatio,
          const Size(412, 892),
        );
        for (final w in words) {
          expect(find.textContaining(w, findRichText: true), findsWidgets,
              reason: '$name: $w');
        }
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/landing/$name.png'),
        );
        // A PNG keeps its width and height in bytes 16 to 23.
        final bytes = File('test/goldens/landing/$name.png').readAsBytesSync();
        final size = ByteData.sublistView(bytes, 16, 24);
        expect(size.getUint32(0), 824, reason: '$name is two pixels to one');
        expect(size.getUint32(4), 1784, reason: '$name is two pixels to one');
      }

      await picture('home', LedgerTheme.light(), home(), [
        'Total balance',
        plain('youHaveMinor'),
        '${expected['reviewCount']} messages need a quick look',
      ]);
      await picture('cash-flow-dark', LedgerTheme.dark(), reports(0), [
        'Closing balance, 22 December',
        plain('closingMinor'),
      ]);
      await picture('cash-flow', LedgerTheme.light(), reports(0), [
        'Opening balance',
        plain('openingMinor'),
        'Not explained',
      ]);
      await picture('spending', LedgerTheme.light(), reports(1), [
        'Fixed',
        'Everyday',
        plain('spentMinor'),
      ]);
      await picture('trend', LedgerTheme.light(), reports(2), [
        'Dec so far',
        plain('averageLeftMinor'),
      ]);

      await tester.runAsync(() => store.disposeStore());
    });
  });
}
