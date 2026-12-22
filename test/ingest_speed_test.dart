import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:bengal_ledger/app/ledger_store.dart';
import 'package:bengal_ledger/data/inbox_sync.dart';
import 'package:bengal_ledger/data/ledger_database.dart';
import 'package:bengal_ledger/data/models.dart';
import 'package:bengal_ledger/data/repositories.dart';
import 'package:bengal_ledger/parsing/message_reader.dart';
import 'package:bengal_ledger/parsing/packs/packs.dart';
import 'package:bengal_ledger/platform/inbox_source.dart';

/// Writes an amount in minor units the way the messages print it.
String _tk(int minor) {
  final whole = (minor ~/ 100).toString();
  final cents = (minor % 100).toString().padLeft(2, '0');
  final out = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) out.write(',');
    out.write(whole[i]);
  }
  return '$out.$cents';
}

String _stamp(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(t.day)}/${two(t.month)}/${t.year} ${two(t.hour)}:${two(t.minute)}';
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  // M9: "20,000 made-up messages read in under 30 seconds on this machine".
  // The reader alone is timed in m9_bangla_dark_release_test.dart. This one
  // times what a first run does: every message through the reader, the
  // balance check, the transfer joins and the database.
  test('20,000 made-up messages become a ledger in under 30 seconds', () async {
    final ldb = await LedgerDatabase.openInMemory();
    final repos = LedgerRepositories(ldb);

    // Every fifth message is a code and is not kept. The other four move
    // money on two wallets, with balances that follow one another.
    final start = DateTime.utc(2026, 1, 1, 6);
    var bkash = 600000000; // 6,000,000.00, enough for every payment below
    var nagad = 3000000;
    var spent = 0;
    var received = 0;
    var charges = 0;
    final messages = <InboxSms>[];
    for (var i = 0; i < 20000; i++) {
      final at = start.add(Duration(minutes: i * 7));
      final ms = at.millisecondsSinceEpoch;
      final ref = 'SPD${i.toString().padLeft(7, '0')}';
      switch (i % 5) {
        case 0:
          final amount = 12000 + (i % 37) * 100;
          bkash -= amount;
          spent += amount;
          messages.add(InboxSms(
            sender: 'bKash',
            body: 'Payment Tk ${_tk(amount)} to SHOP ${i % 40} successful. '
                'Fee Tk 0.00. Balance Tk ${_tk(bkash)}. TrxID $ref at ${_stamp(at)}',
            receivedAtMs: ms,
          ));
        case 1:
          final amount = 150000 + (i % 11) * 1000;
          nagad += amount;
          received += amount;
          messages.add(InboxSms(
            sender: 'Nagad',
            body: 'Money Received.\nAmount: Tk ${_tk(amount)}\n'
                'Sender: 01712****55\nRef: N/A\nTxnID: $ref\n'
                'Balance: Tk ${_tk(nagad)}\n${_stamp(at)}',
            receivedAtMs: ms,
          ));
        case 2:
          final amount = 50000 + (i % 13) * 500;
          nagad -= amount;
          spent += amount;
          messages.add(InboxSms(
            sender: 'Nagad',
            body: 'Payment Successful.\nAmount: Tk ${_tk(amount)}\n'
                'Merchant: STORE ${i % 25}\nTxnID: $ref\n'
                'Balance: Tk ${_tk(nagad)}',
            receivedAtMs: ms,
          ));
        case 3:
          const amount = 100000;
          const fee = 500;
          bkash -= amount + fee;
          spent += amount;
          charges += fee;
          messages.add(InboxSms(
            sender: 'bKash',
            body: 'Send Money Tk ${_tk(amount)} to 01912****77 successful. '
                'Ref N/A. Fee Tk ${_tk(fee)}. Balance Tk ${_tk(bkash)}. '
                'TrxID $ref at ${_stamp(at)}',
            receivedAtMs: ms,
          ));
        default:
          messages.add(InboxSms(
            sender: 'bKash',
            body: 'Your bKash verification code is ${100000 + i}. '
                'Never share your OTP with anyone.',
            receivedAtMs: ms,
          ));
      }
    }
    expect(messages.length, 20000);

    final sync = InboxSyncService(
      repos: repos,
      inboxSource: FakeInboxSource(messages),
      reader: MessageReader(primaryPack: PackRegistry.bangladesh),
    );

    final nowMs = messages.last.receivedAtMs;
    var progressCalls = 0;
    final sw = Stopwatch()..start();
    final report = await sync.ingestMessages(
      messages,
      nowMs: nowMs,
      onProgress: (soFar, done, total) => progressCalls++,
    );
    sw.stop();

    expect(
      sw.elapsedMilliseconds,
      lessThan(30000),
      reason: 'Reading 20,000 messages into the ledger took '
          '${sw.elapsedMilliseconds} ms (limit 30000 ms)',
    );
    expect(report.readCount, 20000);
    expect(report.ignoredCount, 4000);
    expect(progressCalls, 20000 ~/ InboxSyncService.chunkSize);
    expect(await repos.settings.getInt('messages_read'), 20000);
    expect(await repos.settings.getInt('messages_not_kept'), 4000);
    expect(await repos.settings.getInt('messages_kept'), 16000);

    // The ledger says what the last message on each wallet printed, and
    // nothing is left unexplained on the way.
    final store = LedgerStore();
    await store.init(demo: false, databaseOverride: ldb);
    final byName = {for (final a in store.accounts) a.name: a};
    expect(store.accountBalanceMinor(byName['bKash']!), bkash);
    expect(store.accountBalanceMinor(byName['Nagad']!), nagad);
    expect(
      store.computedChecks.where((c) => c.state == CheckState.open),
      isEmpty,
    );
    expect(store.reviewMessages, isEmpty);
    await store.disposeStore();

    // ignore: avoid_print
    print('20,000 messages: ${sw.elapsedMilliseconds} ms, '
        '$spent spent, $received received, $charges in charges');
  }, timeout: const Timeout(Duration(minutes: 5)));
}
