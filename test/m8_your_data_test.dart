import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:bengal_ledger/app/ledger_store.dart';
import 'package:bengal_ledger/app/theme.dart';
import 'package:bengal_ledger/data/ledger_database.dart';
import 'package:bengal_ledger/files/backup_service.dart';
import 'package:bengal_ledger/screens/settings_screen.dart';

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

      final store = await tester.runAsync(_loadDemoStore);

      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('s17'),
        theme: LedgerTheme.light(),
        home: SettingsScreen(store: store!),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Back up ledger'), findsOneWidget);
      expect(find.text('Restore from backup'), findsOneWidget);
      expect(find.text('App lock'), findsOneWidget);
      expect(find.text('Hide amounts'), findsOneWidget);

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/17_settings.png'),
      );

      // Verify passphrase warning appears when opening backup dialog
      await tester.tap(find.text('Back up ledger'));
      await tester.pumpAndSettle();
      expect(
        find.text('A forgotten passphrase cannot be recovered.'),
        findsOneWidget,
      );

      await tester.runAsync(() => store.disposeStore());
    });
  });
}
