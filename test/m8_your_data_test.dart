import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:bengal_ledger/app/ledger_store.dart';
import 'package:bengal_ledger/app/theme.dart';
import 'package:bengal_ledger/data/ledger_database.dart';
import 'package:bengal_ledger/data/models.dart';
import 'package:bengal_ledger/files/backup_service.dart';
import 'package:bengal_ledger/screens/settings_screen.dart';
import 'package:bengal_ledger/widgets/parts.dart';

Future<LedgerStore> _loadDemoStore() async {
  final raw = File('handover/data/demo-month.json').readAsStringSync();
  final store = LedgerStore();
  await store.init(demo: true, demoJsonOverride: raw);
  return store;
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('M8: Your data (backup, restore, lock, settings)', () {
    test('Backup restores cleanly to identical totals on a fresh database', () async {
      final srcStore = await _loadDemoStore();
      final expectedTotal = srcStore.totalBalanceMinor;
      final expectedEntries = srcStore.entries.length;
      final expectedAccounts = srcStore.accounts.length;

      // Use modest memoryKiB for fast deterministic test execution while still running real Argon2id + AES-256-GCM
      final backupBytes = await BackupService.exportBytes(
        ldb: srcStore.ldb!,
        passphrase: 'correct horse battery staple',
        memoryKiB: 1024,
        iterations: 1,
      );

      final dstDb = await LedgerDatabase.openInMemory();
      await BackupService.restoreFromBytes(
        ldb: dstDb,
        bytes: backupBytes,
        passphrase: 'correct horse battery staple',
      );

      final dstStore = LedgerStore();
      await dstStore.init(demo: false, databaseOverride: dstDb);

      expect(dstStore.totalBalanceMinor, expectedTotal);
      expect(dstStore.entries.length, expectedEntries);
      expect(dstStore.accounts.length, expectedAccounts);

      await srcStore.disposeStore();
      await dstStore.disposeStore();
    });

    test('Wrong passphrase, cut-off file, and future format version change nothing', () async {
      final store = await _loadDemoStore();
      final totalBefore = store.totalBalanceMinor;
      final countBefore = store.entries.length;

      final validBytes = await BackupService.exportBytes(
        ldb: store.ldb!,
        passphrase: 'my-secret-passphrase',
        memoryKiB: 1024,
        iterations: 1,
      );

      // 1. Wrong passphrase -> fails and changes nothing
      await expectLater(
        () => BackupService.restoreFromBytes(
          ldb: store.ldb!,
          bytes: validBytes,
          passphrase: 'wrong-passphrase',
        ),
        throwsA(isA<BackupPassphraseException>()),
      );
      await store.reload();
      expect(store.totalBalanceMinor, totalBefore);
      expect(store.entries.length, countBefore);

      // 2. Cut-off / truncated file -> fails and changes nothing
      final truncated = Uint8List.sublistView(
        validBytes,
        0,
        validBytes.length ~/ 2,
      );
      await expectLater(
        () => BackupService.restoreFromBytes(
          ldb: store.ldb!,
          bytes: truncated,
          passphrase: 'my-secret-passphrase',
        ),
        throwsA(anyOf(
          isA<BackupCorruptedException>(),
          isA<BackupPassphraseException>(),
        )),
      );
      await store.reload();
      expect(store.totalBalanceMinor, totalBefore);
      expect(store.entries.length, countBefore);

      // 3. Future format version (format: 99) -> refused with clear line and changes nothing
      final futureHeader = utf8.encode(jsonEncode({
        'format': 99,
        'kdf': 'argon2id',
        'memory': 1024,
        'iterations': 1,
        'parallelism': 1,
        'salt': base64Encode(List.filled(16, 1)),
        'nonce': base64Encode(List.filled(12, 2)),
        'mac': base64Encode(List.filled(16, 3)),
      }));
      final futureBuilder = BytesBuilder();
      futureBuilder.add([0x42, 0x4C, 0x44, 0x47]); // BLDG
      final lenBuf = ByteData(4)..setUint32(0, futureHeader.length, Endian.big);
      futureBuilder.add(lenBuf.buffer.asUint8List());
      futureBuilder.add(futureHeader);
      futureBuilder.add([1, 2, 3, 4, 5, 6]);
      final futureBytes = futureBuilder.toBytes();

      await expectLater(
        () => BackupService.restoreFromBytes(
          ldb: store.ldb!,
          bytes: futureBytes,
          passphrase: 'my-secret-passphrase',
        ),
        throwsA(
          isA<BackupFormatException>().having(
            (e) => e.message.toLowerCase(),
            'message',
            contains('newer version'),
          ),
        ),
      );
      await store.reload();
      expect(store.totalBalanceMinor, totalBefore);
      expect(store.entries.length, countBefore);

      await store.disposeStore();
    });

    test('Deleted entries restore and clearDeleted preserves message fingerprints', () async {
      final store = await _loadDemoStore();
      final smsEntry = store.entries.firstWhere(
        (e) => store.messagesForEntry(e.id!).isNotEmpty,
      );
      final msgId = store.messagesForEntry(smsEntry.id!).first.id!;
      final fpBefore = (await store.repos!.messages.getById(msgId))!.fingerprint;

      await store.repos!.entries.softDelete(
        smsEntry.id!,
        deletedAt: store.now.millisecondsSinceEpoch,
      );
      await store.reload();
      expect(store.deletedEntries.any((e) => e.id == smsEntry.id), isTrue);

      await store.restoreDeletedEntry(smsEntry.id!);
      expect(store.deletedEntries.any((e) => e.id == smsEntry.id), isFalse);
      expect(store.entries.any((e) => e.id == smsEntry.id), isTrue);

      // Soft-delete again, then clearDeleted
      await store.repos!.entries.softDelete(
        smsEntry.id!,
        deletedAt: store.now.millisecondsSinceEpoch,
      );
      await store.reload();
      await store.clearDeletedEntries();
      expect(store.deletedEntries, isEmpty);

      // Fingerprint still exists so SMS cannot come back on re-read
      expect(await store.repos!.messages.existsByFingerprint(fpBefore), isTrue);
      final clearedMsg = await store.repos!.messages.getById(msgId);
      expect(clearedMsg!.body, isEmpty);

      await store.disposeStore();
    });

    testWidgets('Screen 17 Settings renders, toggles hideAmounts/appLock, and matches golden', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(_loadDemoStore))!;
      // What the picture of 17 shows: a backup made on 12 December, four
      // deleted entries and fourteen remembered answers. All made up here.
      await tester.runAsync(() async {
        final r = store.repos!;
        await r.settings.put(
          'last_backup_at',
          '${DateTime(2026, 12, 12, 21).millisecondsSinceEpoch}',
        );
        final old = store.entries.reversed.take(4).toList();
        for (final e in old) {
          await r.entries.softDelete(
            e.id!,
            deletedAt: store.now.millisecondsSinceEpoch,
          );
        }
        for (var i = 0; i < 14; i++) {
          await r.rules.insert(LedgerRule(
            sender: 'SENDER$i',
            party: 'Shop $i',
            kind: 'spend',
            category: 'Groceries',
            createdAt: store.now.millisecondsSinceEpoch,
          ));
        }
        await store.setAppLock(true);
        await store.reload();
      });
      expect(store.appLockEnabled, isTrue);
      expect(store.locked, isFalse);

      var proofOpened = 0;
      var pasteOpened = 0;
      var statementOpened = 0;
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s17'),
        theme: LedgerTheme.light(),
        home: SettingsScreen(
          store: store,
          onOpenWhatAppCanDo: () => proofOpened++,
          onOpenPasteMessage: () => pasteOpened++,
          onOpenStatementImport: () => statementOpened++,
        ),
      ));
      await tester.pumpAndSettle();

      // The words of the drawing, top to bottom.
      for (final words in [
        'Settings',
        'Privacy',
        'Lock with fingerprint or PIN',
        'Asks after 1 minute away',
        'Hide amounts when opened',
        'Your data',
        'Back up to a file',
        'Last on 12 Dec, locked with your passphrase',
        'Restore from a file',
        'Deleted entries',
        '4 kept until you clear them',
        'Reading messages',
        'Accounts',
        'DBBL, bKash, Nagad, cash',
        'What it has learned',
        '14 rules from your answers',
      ]) {
        expect(find.text(words), findsOneWidget, reason: words);
      }

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/17_settings.png'),
      );

      // "Hide amounts when opened" covers the figures now and is kept.
      expect(store.hideOnOpen, isFalse);
      await tester.tap(find.text('Hide amounts when opened'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
      expect(store.hideOnOpen, isTrue);
      expect(store.hideAmounts, isTrue);
      expect(await tester.runAsync(() => store.repos!.settings.get('hide_on_open')), '1');
      // The eye on Home uncovers them for now. The setting stays.
      await tester.runAsync(store.toggleHideAmounts);
      expect(store.hideAmounts, isFalse);
      expect(store.hideOnOpen, isTrue);
      await tester.tap(find.text('Hide amounts when opened'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
      expect(store.hideOnOpen, isFalse);

      // The lock goes off with one tap.
      await tester.tap(find.text('Lock with fingerprint or PIN'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
      expect(store.appLockEnabled, isFalse);
      expect(await tester.runAsync(() => store.repos!.settings.get('app_lock')), '0');

      // This machine has no fingerprint and no PIN, so the lock stays off
      // and the screen says why. A lock that cannot be opened would shut
      // the ledger for good.
      await tester.tap(find.text('Lock with fingerprint or PIN'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
      expect(store.appLockEnabled, isFalse);
      expect(find.text('Set a screen lock on this phone first'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(ListView))).clearSnackBars();
      await tester.pumpAndSettle();

      // The passphrase warning comes before a passphrase is set.
      await tester.tap(find.text('Back up to a file'));
      await tester.pumpAndSettle();
      expect(
        find.text('A forgotten passphrase cannot be recovered.'),
        findsOneWidget,
      );
      expect(find.text('Passphrase'), findsOneWidget);
      expect(find.text('Passphrase again'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'abc');
      await tester.tap(find.text('Save the file'));
      await tester.pumpAndSettle();
      expect(find.text('Use at least 4 characters'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'abcd');
      await tester.enterText(find.byType(TextField).last, 'abce');
      await tester.tap(find.text('Save the file'));
      await tester.pumpAndSettle();
      expect(find.text('The two do not match'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // "Restore" asks first.
      await tester.tap(find.text('Restore from a file'));
      await tester.pumpAndSettle();
      expect(find.text('Restore from a file?'), findsOneWidget);
      expect(
        find.text(
          'This replaces the ledger on this phone with the one in the file. '
          'A copy of the present ledger is kept first.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Restore from a file?'), findsNothing);

      // The lower half: other ways in, display, and the offline line.
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pumpAndSettle();
      for (final words in [
        'Other ways in',
        'Paste a message',
        'Bring in a statement',
        'Share from your messages app',
        'Display',
        'Language',
        'English',
        'বাংলা',
        'Country and money',
        'Bangladesh, taka',
        'This app cannot go online. Android shows no internet permission '
            'for it, and you can check that in app settings.',
      ]) {
        expect(find.text(words), findsOneWidget, reason: words);
      }
      await tester.tap(find.text('Paste a message'));
      await tester.tap(find.text('Bring in a statement'));
      await tester.tap(find.textContaining('This app cannot go online'));
      await tester.pumpAndSettle();
      expect([pasteOpened, statementOpened, proofOpened], [1, 1, 1]);

      // The whole screen follows the language chips.
      await tester.tap(find.text('বাংলা'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
      expect(store.lang, 'bn');
      expect(find.text('বাংলাদেশ, টাকা'), findsOneWidget);
      expect(find.text('দেশ ও মুদ্রা'), findsOneWidget);
      await tester.tap(find.text('English'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
      expect(store.lang, 'en');

      await tester.runAsync(() => store.disposeStore());
    });

    testWidgets('Deleted entries: each can be put back, and "Clear deleted" asks first', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(_loadDemoStore))!;
      final before = store.entries.length;
      await tester.runAsync(() async {
        for (final e in store.entries.reversed.take(3).toList()) {
          await store.repos!.entries.softDelete(
            e.id!,
            deletedAt: store.now.millisecondsSinceEpoch,
          );
        }
        await store.reload();
      });
      expect(store.deletedEntries.length, 3);

      await tester.pumpWidget(MaterialApp(
        theme: LedgerTheme.light(),
        home: DeletedEntriesScreen(store: store),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Deleted entries'), findsOneWidget);
      expect(find.text('Put back'), findsNWidgets(3));

      // One goes back into the ledger.
      await tester.tap(find.text('Put back').first);
      for (var i = 0; i < 20 && store.deletedEntries.length != 2; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(store.deletedEntries.length, 2);
      expect(store.entries.length, before - 2);

      // "Clear deleted" asks first, and "Cancel" clears nothing.
      await tester.tap(find.text('Clear deleted'));
      await tester.pumpAndSettle();
      expect(find.text('Clear deleted?'), findsOneWidget);
      expect(
        find.textContaining('This removes the deleted entries for good'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(store.deletedEntries.length, 2);

      await tester.tap(find.text('Clear deleted'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear deleted').last);
      for (var i = 0; i < 20 && store.deletedEntries.isNotEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(store.deletedEntries, isEmpty);
      expect(find.text('Nothing deleted'), findsOneWidget);
      // Gone for good: nothing is left to put back, in the store or in
      // the database.
      expect(store.entries.length, before - 2);
      final left = await tester.runAsync(
        () => store.repos!.entries.listDeleted(),
      );
      expect(left, isEmpty);

      await tester.runAsync(() => store.disposeStore());
    });

    testWidgets('What it has learned: a taught layout says how far it has proved itself, and a hold offers Share, Switch off and Remove', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(_loadDemoStore))!;
      await tester.pumpWidget(MaterialApp(
        theme: LedgerTheme.light(),
        home: LearnedRulesScreen(store: store),
      ));
      await tester.pumpAndSettle();
      expect(
        find.text('Nothing yet. An answer you ask it to remember shows here'),
        findsOneWidget,
      );
      expect(find.text('Bring in a layout'), findsOneWidget);

      late int layoutId;
      late int ruleId;
      await tester.runAsync(() async {
        final r = store.repos!;
        layoutId = await r.layouts.insert(StoredLayout(
          country: 'bd',
          provider: 'VILLAGEBANK',
          sender: 'VILLAGEBANK',
          template: 'Paid {amount} to {party}. Balance {balance}',
          kind: 'spend',
          direction: 'out',
          origin: LayoutOrigin.taught,
          state: LayoutState.proving,
          agreed: 2,
          safeCopy: 'Paid 0.00 to X. Balance 0.00',
          createdAt: store.now.millisecondsSinceEpoch,
        ));
        ruleId = await r.rules.insert(LedgerRule(
          sender: 'DBBL',
          party: 'Landlord',
          kind: 'spend',
          category: 'Rent',
          createdAt: store.now.millisecondsSinceEpoch,
        ));
        await store.reload();
      });
      await tester.pumpAndSettle();

      expect(find.text('Layouts you taught'), findsOneWidget);
      expect(find.text('VILLAGEBANK'), findsOneWidget);
      expect(find.text('Paid 0.00 to X. Balance 0.00'), findsOneWidget);
      expect(find.text('Asks first, 2 of 3'), findsOneWidget);
      expect(find.text('Answers it remembers'), findsOneWidget);
      expect(find.text('Landlord'), findsOneWidget);
      expect(find.text('Spent, Rent'), findsOneWidget);

      Future<void> settle(bool Function() until) async {
        for (var i = 0; i < 200 && !until(); i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
          await tester.pump();
        }
        // The store tells its listeners a moment after its lists change.
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pumpAndSettle();
      }

      StoredLayout layout() => store.layouts.firstWhere((l) => l.id == layoutId);

      await tester.longPress(find.text('VILLAGEBANK'));
      await tester.pumpAndSettle();
      expect(find.text('Share'), findsOneWidget);
      expect(find.text('Switch off'), findsOneWidget);
      expect(find.text('Remove'), findsOneWidget);
      await tester.tap(find.text('Switch off'));
      await settle(() => layout().state == LayoutState.off);
      expect(layout().state, LayoutState.off);
      expect(find.text('Switched off'), findsOneWidget);
      // A layout that is off reads nothing.
      expect(store.taughtTemplateLayouts.where((l) => l.id == layoutId), isEmpty);

      // Switched on again, it starts to prove itself again.
      await tester.longPress(find.text('VILLAGEBANK'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Switch on'));
      await settle(() => layout().state == LayoutState.proving);
      expect(layout().state, LayoutState.proving);

      await tester.longPress(find.text('VILLAGEBANK'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await settle(() => store.layouts.every((l) => l.id != layoutId));
      expect(store.layouts.where((l) => l.id == layoutId), isEmpty);
      expect(find.text('VILLAGEBANK'), findsNothing);

      await tester.longPress(find.text('Landlord'));
      await tester.pumpAndSettle();
      expect(find.text('Share'), findsNothing);
      await tester.tap(find.text('Remove'));
      await settle(() => store.rules.every((r) => r.id != ruleId));
      expect(store.rules.where((r) => r.id == ruleId), isEmpty);

      await tester.runAsync(() => store.disposeStore());
    });

    testWidgets('Accounts list names each kind in words, and the lock screen has the mark and one button', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(_loadDemoStore))!;
      final opened = <String>[];
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('accounts'),
        theme: LedgerTheme.light(),
        home: AccountsListScreen(
          store: store,
          onOpenAccount: (a) => opened.add(a.name),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Accounts'), findsOneWidget);
      expect(find.text('Bank account'), findsOneWidget);
      expect(find.text('Wallet'), findsNWidgets(2));
      expect(find.text('Cash in hand'), findsOneWidget);
      expect(find.text('67,519.50'), findsOneWidget);
      // No word of the database on the screen.
      expect(find.textContaining('active'), findsNothing);
      expect(find.textContaining('·'), findsNothing);
      await tester.tap(find.text('DBBL'));
      expect(opened, ['DBBL']);

      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('lock'),
        theme: LedgerTheme.light(),
        home: LockScreen(store: store),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(BrandMark), findsOneWidget);
      expect(find.text('Bengal Ledger is locked'), findsOneWidget);
      expect(find.text('Unlock'), findsOneWidget);
      expect(find.byType(LedgerButton), findsOneWidget);

      await tester.runAsync(() => store.disposeStore());
    });
  });
}
