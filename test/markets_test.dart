import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:bengal_ledger/app/format.dart';
import 'package:bengal_ledger/app/ledger_store.dart';
import 'package:bengal_ledger/app/theme.dart';
import 'package:bengal_ledger/ledger/proving.dart';
import 'package:bengal_ledger/parsing/message_reader.dart';
import 'package:bengal_ledger/parsing/models.dart';
import 'package:bengal_ledger/parsing/packs/packs.dart';
import 'package:bengal_ledger/screens/where_you_bank_screen.dart';

void _assertReadingMatchesExpect(
  Reading actual,
  Map<String, dynamic> exp,
  String contextLabel,
) {
  final expResult = exp['result'] as String;
  expect(actual.result.name, expResult, reason: '$contextLabel: result');

  if (exp.containsKey('kind')) {
    expect(actual.kind, exp['kind'], reason: '$contextLabel: kind');
  }
  if (exp.containsKey('direction')) {
    final expDir =
        exp['direction'] == 'in' ? FlowDirection.inflow : FlowDirection.outflow;
    expect(actual.direction, expDir, reason: '$contextLabel: direction');
  }
  if (exp.containsKey('ask')) {
    expect(actual.ask, exp['ask'], reason: '$contextLabel: ask');
  }
  if (exp.containsKey('amountMinor')) {
    expect(actual.amountMinor, exp['amountMinor'],
        reason: '$contextLabel: amountMinor');
  }
  if (exp.containsKey('feeMinor')) {
    expect(actual.feeMinor, exp['feeMinor'], reason: '$contextLabel: feeMinor');
  }
  if (exp.containsKey('balanceMinor')) {
    expect(actual.balanceMinor, exp['balanceMinor'],
        reason: '$contextLabel: balanceMinor');
  }
  if (exp.containsKey('balanceStepMinor')) {
    expect(actual.balanceStepMinor, exp['balanceStepMinor'],
        reason: '$contextLabel: balanceStepMinor');
  }
  if (exp.containsKey('party')) {
    expect(actual.party, exp['party'], reason: '$contextLabel: party');
  }
  if (exp.containsKey('category')) {
    expect(actual.categoryHint, exp['category'],
        reason: '$contextLabel: category');
  }
  if (exp.containsKey('reference')) {
    expect(actual.reference, exp['reference'],
        reason: '$contextLabel: reference');
  }
  if (exp.containsKey('reverses')) {
    expect(actual.reverses, exp['reverses'], reason: '$contextLabel: reverses');
  }
  if (exp.containsKey('from')) {
    final from = exp['from'] as String;
    if (from == 'Cash') {
      expect(actual.isFromCash, isTrue, reason: '$contextLabel: from Cash');
    } else {
      expect(actual.fromProvider, from, reason: '$contextLabel: from');
    }
  }
  if (exp.containsKey('to')) {
    final to = exp['to'] as String;
    if (to == 'Cash') {
      expect(actual.isToCash, isTrue, reason: '$contextLabel: to Cash');
    } else {
      expect(actual.toProvider, to, reason: '$contextLabel: to');
    }
  }
  if (exp.containsKey('toBalanceMinor')) {
    expect(actual.secondaryBalanceMinor, exp['toBalanceMinor'],
        reason: '$contextLabel: toBalanceMinor');
  }
  if (exp.containsKey('owedMinor')) {
    expect(actual.creditOwedMinor, exp['owedMinor'],
        reason: '$contextLabel: owedMinor');
  }
  if (exp.containsKey('dueOn')) {
    final due = DateTime.parse(exp['dueOn'] as String);
    expect(actual.dueAtMs, due.millisecondsSinceEpoch,
        reason: '$contextLabel: dueOn');
  }
  if (exp.containsKey('account')) {
    expect(actual.subAccountName ?? actual.accountName, exp['account'],
        reason: '$contextLabel: account');
  }
  if (exp.containsKey('purse')) {
    expect(actual.subAccountPurse, exp['purse'],
        reason: '$contextLabel: purse');
  }
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final marketsJson = jsonDecode(
    File('handover/data/markets.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final casesJson = jsonDecode(
    File('handover/data/cases.json').readAsStringSync(),
  ) as Map<String, dynamic>;

  group('M11: Countries, packs, proving, grouping, and Screen 24', () {
    test('Every pack metadata matches handover/data/markets.json exactly', () {
      final markets = marketsJson['markets'] as List<dynamic>;
      expect(PackRegistry.all.length, markets.length);

      for (final m in markets.cast<Map<String, dynamic>>()) {
        final pack = PackRegistry.byId(m['id'] as String);
        expect(pack.id, m['id']);
        expect(pack.country, m['country']);
        expect(pack.currency, m['currency']);
        expect(pack.signs, List<String>.from(m['signs'] as List));
        expect(pack.showSign, m['show']);
        expect(pack.grouping, m['grouping']);
        expect(pack.yearStartsMonth, m['yearStartsMonth']);
        expect(pack.trust.name, m['trust']);
        expect(pack.summary, m['summary']);
        expect(pack.leftOut, List<String>.from(m['leftOut'] as List));

        final expProviders = (m['providers'] as List).cast<Map<String, dynamic>>();
        expect(pack.providers.length, expProviders.length,
            reason: 'providers count for ${pack.id}');
        for (int i = 0; i < expProviders.length; i++) {
          expect(pack.providers[i].name, expProviders[i]['name']);
          expect(pack.providers[i].type, expProviders[i]['type']);
          expect(
            pack.providers[i].senders,
            List<String>.from(expProviders[i]['senders'] as List),
          );
        }
      }
    });

    test('Every sample in markets.json samples matches its expect', () {
      final samples = (marketsJson['samples'] as List).cast<Map<String, dynamic>>();
      final baseMs = DateTime(2026, 12, 22, 12, 0).millisecondsSinceEpoch;

      for (int i = 0; i < samples.length; i++) {
        final s = samples[i];
        final marketId = s['market'] as String;
        final pack = PackRegistry.byId(marketId);
        final reader = MessageReader(primaryPack: pack, activePacks: [pack]);
        final actual = reader.read(
          sender: s['sender'] as String,
          body: s['body'] as String,
          receivedAtMs: baseMs,
        );
        final exp = s['expect'] as Map<String, dynamic>;
        _assertReadingMatchesExpect(
          actual,
          exp,
          'sample[$i] ($marketId / ${s['sender']})',
        );
      }
    });

    test('Every message in kenyaWeek.messages matches its expect', () {
      final kw = marketsJson['kenyaWeek'] as Map<String, dynamic>;
      final msgs = (kw['messages'] as List).cast<Map<String, dynamic>>();
      final reader = MessageReader(
        primaryPack: PackRegistry.kenya,
        activePacks: [PackRegistry.kenya],
      );

      for (int i = 0; i < msgs.length; i++) {
        final m = msgs[i];
        final atMs = DateTime.parse(m['at'] as String).millisecondsSinceEpoch;
        final actual = reader.read(
          sender: m['sender'] as String,
          body: m['body'] as String,
          receivedAtMs: atMs,
        );
        final exp = m['expect'] as Map<String, dynamic>;
        _assertReadingMatchesExpect(actual, exp, 'kenyaWeek[$i]');
      }
    });

    test('Proving 4 steps in cases.json taught.proving match asks, asks, asks, books', () {
      final proving = (casesJson['taught'] as Map<String, dynamic>)['proving']
          as Map<String, dynamic>;
      final counts = (proving['agreedInARow'] as List).cast<int>();
      final states = (proving['state'] as List).cast<String>();

      var st = const LayoutProvingState(state: 'proving', agreedInARow: 0);
      for (int i = 0; i < counts.length; i++) {
        expect(st.agreedInARow, counts[i]);
        expect(st.behaviorLabel, states[i]);
        expect(
          LayoutProvingEngine.fromAgreedCount(counts[i]).behaviorLabel,
          states[i],
        );
        st = LayoutProvingEngine.recordAgreement(st);
      }

      // User correction resets proved layout back to proving (0)
      final reset = LayoutProvingEngine.recordDisagreementOrCorrection(st);
      expect(reset.state, 'proving');
      expect(reset.agreedInARow, 0);
      expect(reset.behaviorLabel, 'asks');
    });

    test('Grouping formats 1,03,200.00 for lakh and 103,200.00 for thousand', () {
      expect(
        LedgerFormat.money(10320000, pack: PackRegistry.bangladesh),
        '1,03,200.00',
      );
      expect(
        LedgerFormat.money(10320000, pack: PackRegistry.india),
        '1,03,200.00',
      );
      expect(
        LedgerFormat.money(10320000, pack: PackRegistry.kenya),
        '103,200.00',
      );
      expect(
        LedgerFormat.money(10320000, pack: PackRegistry.nigeria),
        '103,200.00',
      );
      expect(
        LedgerFormat.money(10320000, pack: PackRegistry.southAfrica),
        '103,200.00',
      );
    });

    testWidgets('Screen 24 Where you bank renders 7 countries, leftOut panel, and matches golden', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final raw = File('handover/data/demo-month.json').readAsStringSync();
      final store = (await tester.runAsync(() async {
        final st = LedgerStore();
        await st.init(demo: true, demoJsonOverride: raw);
        await st.setPrimaryPack(PackRegistry.kenya);
        return st;
      }))!;

      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s24'),
        theme: LedgerTheme.light(),
        home: WhereYouBankScreen(store: store),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Which country are your accounts in?'), findsOneWidget);
      expect(find.text('In Kenya'), findsOneWidget);
      expect(
        find.text('Fuliza is kept as money you owe, and M-Shwari as money put away.'),
        findsOneWidget,
      );

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/24_where_you_bank.png'),
      );

      await tester.runAsync(() => store.disposeStore());
    });
  });
}
