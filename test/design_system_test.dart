import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:bengal_ledger/app/format.dart';
import 'package:bengal_ledger/app/ledger_store.dart';
import 'package:bengal_ledger/app/shell.dart';
import 'package:bengal_ledger/app/strings.dart';
import 'package:bengal_ledger/app/theme.dart';
import 'package:bengal_ledger/app/tokens.dart';
import 'package:bengal_ledger/parsing/packs/packs.dart';
import 'package:bengal_ledger/widgets/ledger_chart.dart';
import 'package:bengal_ledger/widgets/parts.dart';

Color _hexColor(String hex) {
  final clean = hex.replaceFirst('#', '');
  return Color(int.parse('FF$clean', radix: 16));
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('Design tokens match handover/data/tokens.json', () {
    test('colours, type scale, spacing, radius, and font match tokens.json', () {
      final raw = jsonDecode(File('handover/data/tokens.json').readAsStringSync())
          as Map<String, dynamic>;

      // Font family
      expect(LedgerTokens.fontFamily, raw['font']);

      // Colours (light and dark)
      final lightMap = LedgerTokens.lightPalette.toTokenMap();
      final darkMap = LedgerTokens.darkPalette.toTokenMap();
      final jsonColours = raw['colour'] as Map<String, dynamic>;

      for (final entry in jsonColours.entries) {
        final pair = entry.value as Map<String, dynamic>;
        expect(lightMap[entry.key], _hexColor(pair['light'] as String),
            reason: 'Light token mismatch for ${entry.key}');
        expect(darkMap[entry.key], _hexColor(pair['dark'] as String),
            reason: 'Dark token mismatch for ${entry.key}');
      }

      // Spacing steps
      final jsonSpace = (raw['space'] as List<dynamic>).map((e) => (e as num).toDouble()).toList();
      expect(LedgerTokens.space, jsonSpace);

      // Radius
      final jsonRadius = raw['radius'] as Map<String, dynamic>;
      expect(LedgerTokens.radiusControl, (jsonRadius['control'] as num).toDouble());
      expect(LedgerTokens.radiusPanel, (jsonRadius['panel'] as num).toDouble());
      expect(LedgerTokens.radiusSheet, (jsonRadius['sheet'] as num).toDouble());

      // Type scale
      final typeStyles = <String, TextStyle>{
        'total': LedgerTokens.total(LedgerTokens.lightPalette.ink),
        'title': LedgerTokens.title(LedgerTokens.lightPalette.ink),
        'strong': LedgerTokens.strong(LedgerTokens.lightPalette.ink),
        'body': LedgerTokens.body(LedgerTokens.lightPalette.ink),
        'small': LedgerTokens.small(LedgerTokens.lightPalette.ink),
        'smallStrong': LedgerTokens.smallStrong(LedgerTokens.lightPalette.ink),
        'label': LedgerTokens.label(LedgerTokens.lightPalette.ink),
      };

      for (final item in (raw['type'] as List<dynamic>)) {
        final t = item as Map<String, dynamic>;
        final name = t['name'] as String;
        final style = typeStyles[name]!;
        final size = (t['size'] as num).toDouble();
        final lh = (t['lineHeight'] as num).toDouble();
        final weight = (t['weight'] as num).toInt();
        final lsPct = (t['letterSpacingPercent'] as num).toDouble();

        expect(style.fontFamily, raw['font'], reason: '$name fontFamily');
        expect(style.fontSize, size, reason: '$name fontSize');
        expect(style.height, closeTo(lh / size, 0.0001), reason: '$name height');
        expect(style.fontWeight!.value, weight, reason: '$name weight');
        expect(style.letterSpacing ?? 0, closeTo(size * lsPct / 100.0, 0.0001),
            reason: '$name letterSpacing');
      }
    });

    test('strings en and bn have identical keys and no forbidden words', () {
      expect(AppStrings.en.keys.toSet(), AppStrings.bn.keys.toSet());
      final forbidden = RegExp(r'\b(fake|scam|fraud)\b', caseSensitive: false);
      for (final v in [...AppStrings.en.values, ...AppStrings.bn.values]) {
        expect(forbidden.hasMatch(v), isFalse, reason: 'Forbidden word in "$v"');
      }
    });

    test('money grouping formats lakh and thousand accurately', () {
      expect(
        LedgerFormat.money(10320000, pack: PackRegistry.bangladesh),
        '1,03,200.00',
      );
      expect(
        LedgerFormat.money(10320000, pack: PackRegistry.kenya),
        '103,200.00',
      );
      expect(
        LedgerFormat.money(10320000, pack: PackRegistry.bangladesh, banglaDigits: true),
        '১,০৩,২০০.০০',
      );
    });
  });

  group('All parts and charts render cleanly in light/dark at 100% and 200% text', () {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets(
          'parts & charts (${brightness.name}, ${(scale * 100).round()}% text) have no overflow',
          (tester) async {
            tester.view.physicalSize = const Size(412, 892);
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.reset);

            final theme = brightness == Brightness.dark
                ? LedgerTheme.dark()
                : LedgerTheme.light();

            await tester.pumpWidget(
              MaterialApp(
                theme: theme,
                builder: (ctx, child) => MediaQuery(
                  data: MediaQuery.of(ctx).copyWith(
                    textScaler: TextScaler.linear(scale),
                  ),
                  child: child!,
                ),
                home: Scaffold(
                  body: ListView(
                    padding: const EdgeInsets.all(LedgerTokens.sidePadding),
                    children: [
                      const Row(
                        children: [
                          BrandMark(),
                          SizedBox(width: 12),
                          Expanded(child: Text('Bengal Ledger')),
                        ],
                      ),
                      const SizedBox(height: 12),
                      LedgerButton(label: 'Primary action', onPressed: () {}, expand: true),
                      const SizedBox(height: 8),
                      LedgerButton(
                        label: 'Quiet action',
                        kind: LedgerButtonKind.quiet,
                        onPressed: () {},
                        expand: true,
                      ),
                      const SizedBox(height: 8),
                      LedgerButton(
                        label: 'Plain action',
                        kind: LedgerButtonKind.plain,
                        onPressed: () {},
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          LedgerChip(label: 'All', selected: true, onTap: () {}),
                          LedgerChip(label: 'Spent', selected: false, onTap: () {}),
                        ],
                      ),
                      LedgerSwitchRow(
                        title: 'Hide amounts',
                        subtitle: 'Replace figures with dots',
                        value: true,
                        onChanged: (_) {},
                      ),
                      SectionHead(title: 'Accounts', actionLabel: 'All match', onAction: () {}),
                      PageTabs(
                        tabs: const ['Cash flow', 'Spending', 'Trend'],
                        index: 0,
                        onChanged: (_) {},
                      ),
                      const SizedBox(height: 8),
                      RangeSelector(
                        labels: const ['Month', '3 months', 'Year', 'All'],
                        index: 0,
                        onChanged: (_) {},
                      ),
                      AccountRow(
                        name: 'Wallet A',
                        statusLine: '320.00 not explained',
                        isAlert: true,
                        balanceText: '4,402.30',
                        changeText: '+2,581.80',
                        sparklineValues: const [1820, 8910, 5855, 4402],
                        onTap: () {},
                      ),
                      const LedgerTableRow(
                        label: 'Opening balance',
                        primaryValue: '45,960.50',
                        compareValue: '40,665.50',
                        kind: LedgerTableRowKind.line,
                      ),
                      const LedgerTableRow(
                        label: 'Closing balance',
                        primaryValue: '83,761.80',
                        compareValue: '67,425.50',
                        kind: LedgerTableRowKind.total,
                      ),
                      DayGroup(
                        dayNumber: '22',
                        weekday: 'Tue',
                        children: [
                          EntryRow(
                            title: 'CHALDAL',
                            subtitle: 'Groceries · 9:12 am',
                            amountText: '460.00',
                            balanceAfterText: '4,402.30',
                            type: EntryRowType.outFlow,
                            onTap: () {},
                          ),
                          EntryRow(
                            title: 'Salary',
                            subtitle: 'Income · 10:05 am',
                            amountText: '+62,000.00',
                            type: EntryRowType.inFlow,
                            onTap: () {},
                          ),
                        ],
                      ),
                      const SizeBarRow(
                        label: 'Groceries',
                        fraction: 0.72,
                        amountText: '5,490.50',
                        changeText: '+1,370.50',
                      ),
                      const SizedBox(height: 8),
                      const MessagePanel(
                        sender: 'BANK',
                        timeText: 'Tue 22 Dec, 9:12 am',
                        body: 'Payment Tk 460.00 to CHALDAL successful. Balance Tk 4,402.30.',
                        highlightTerms: ['460.00', 'CHALDAL', '4,402.30'],
                      ),
                      const SizedBox(height: 12),
                      const LedgerChart.steppedLine(
                        points: [
                          ChartPoint(label: '1 Dec', value: 45960),
                          ChartPoint(label: '10 Dec', value: 78500),
                          ChartPoint(label: '22 Dec', value: 83761),
                          ChartPoint(label: '31 Dec', value: 55121, isFuture: true),
                        ],
                        alertBands: [ChartBand(1, 2)],
                      ),
                      const SizedBox(height: 12),
                      const LedgerChart.bridge(
                        bridgeBars: [
                          BridgeBar(label: 'Open', start: 0, end: 45960, isTotal: true),
                          BridgeBar(label: 'In', start: 45960, end: 120460, isPositive: true),
                          BridgeBar(label: 'Spent', start: 120460, end: 86581),
                          BridgeBar(label: 'Close', start: 0, end: 83761, isTotal: true),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const LedgerChart.pairedBars(
                        pairedBars: [
                          PairedBar(label: 'Oct', inValue: 76000, outValue: 60415),
                          PairedBar(label: 'Nov', inValue: 62000, outValue: 52705),
                          PairedBar(label: 'Dec', inValue: 74500, outValue: 33878),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          },
        );
      }
    }

    testWidgets('LedgerShell switches tabs and fires Add callback in demo mode', (tester) async {
      final store = LedgerStore();
      await tester.runAsync(() => store.init(
            demo: true,
            demoJsonOverride: File('handover/data/demo-month.json').readAsStringSync(),
          ));
      addTearDown(() => tester.runAsync(store.disposeStore));

      expect(store.now.year, 2026);
      expect(store.now.month, 12);
      expect(store.now.day, 22);
      expect(store.totalBalanceMinor, 8376180);

      bool addTapped = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: LedgerTheme.light(),
          home: LedgerShell(
            store: store,
            tabViews: const [
              Center(child: Text('HomeBody')),
              Center(child: Text('LedgerBody')),
              Center(child: Text('PeopleBody')),
              Center(child: Text('ReportsBody')),
            ],
            onAdd: () => addTapped = true,
          ),
        ),
      );
      expect(find.text('HomeBody'), findsOneWidget);
      await tester.tap(find.text('Ledger'));
      await tester.pumpAndSettle();
      expect(find.text('LedgerBody'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.add));
      await tester.pump();
      expect(addTapped, isTrue);
    });
  });
}
