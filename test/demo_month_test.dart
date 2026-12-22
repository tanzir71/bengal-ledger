import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:bengal_ledger/data/inbox_sync.dart';
import 'package:bengal_ledger/data/ledger_database.dart';
import 'package:bengal_ledger/data/models.dart';
import 'package:bengal_ledger/data/repositories.dart';
import 'package:bengal_ledger/ledger/totals.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('demo-month.json December totals, balances, categories, reviewCount, and mustBeIgnored match expect exactly', () async {
    final data = jsonDecode(
      File('handover/data/demo-month.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final exp = data['expect'] as Map<String, dynamic>;

    final ldb = await LedgerDatabase.openInMemory();
    try {
      final repos = LedgerRepositories(ldb);
      await DemoMonthLoader.loadFromJson(repos, data);

      // Nothing in mustBeIgnored is stored in messages
      final allMsgs = (await ldb.db.query('messages')).map(LedgerMessage.fromMap).toList();
      for (final raw in (data['mustBeIgnored'] as List<dynamic>)) {
        final ignoredBody = (raw as Map<String, dynamic>)['body'] as String;
        expect(
          allMsgs.any((m) => m.body == ignoredBody),
          isFalse,
          reason: 'mustBeIgnored message was stored: $ignoredBody',
        );
      }

      // Review count matches expect.reviewCount
      final reviewMsgs = await repos.messages.listByState(MessageState.review);
      expect(reviewMsgs.length, exp['reviewCount']);

      // Build pure-Dart records for December and all entries
      final accounts = await repos.accounts.listAll();
      final allEntries = await repos.entries.listActive();
      final decStart = DateTime.parse('2026-12-01T00:00:00+06:00').millisecondsSinceEpoch;
      final decEnd = DateTime.parse('2026-12-31T23:59:59+06:00').millisecondsSinceEpoch;
      final decEntries = allEntries
          .where((e) => e.occurredAt >= decStart && e.occurredAt <= decEnd)
          .toList();

      expect(decEntries.length, exp['entriesInDecember']);

      final decSummary = summarizeEntries(
        decEntries
            .map((e) => EntryRecord(
                  id: e.id!,
                  kind: e.kind,
                  amountMinor: e.amountMinor,
                  feeMinor: e.feeMinor,
                  currency: e.currency,
                  accountId: e.accountId,
                  toAccountId: e.toAccountId,
                  personId: e.personId,
                  party: e.party,
                  category: e.category,
                  occurredAtMs: e.occurredAt,
                  reference: e.reference,
                  source: e.source,
                  purse: e.purse,
                ))
            .toList(),
      );

      expect(decSummary.inMinor, exp['inMinor']);
      expect(decSummary.spentMinor, exp['spentMinor']);
      expect(decSummary.savedMinor, exp['savedMinor']);
      expect(decSummary.lentMinor, exp['lentMinor']);
      expect(decSummary.paidBackMinor, exp['paidBackMinor']);
      expect(decSummary.movedMinor, exp['movedMinor']);
      expect(decSummary.chargesMinor, exp['chargesMinor']);
      expect(decSummary.categoriesMinor, exp['categoriesMinor']);

      // Compute latest balances per account and total
      final entryRecords = allEntries
          .map((e) => EntryRecord(
                id: e.id!,
                kind: e.kind,
                amountMinor: e.amountMinor,
                feeMinor: e.feeMinor,
                currency: e.currency,
                accountId: e.accountId,
                toAccountId: e.toAccountId,
                personId: e.personId,
                party: e.party,
                category: e.category,
                occurredAtMs: e.occurredAt,
                reference: e.reference,
                source: e.source,
                purse: e.purse,
              ))
          .toList();

      final balMsgs = allMsgs
          .where((m) => m.accountId != null && m.statedBalanceMinor != null)
          .map((m) => BalanceMessageRecord(
                id: m.id!,
                accountId: m.accountId!,
                receivedAtMs: m.receivedAt,
                statedBalanceMinor: m.statedBalanceMinor!,
                state: m.state,
              ))
          .toList();

      final linkRows = await ldb.db.query('entry_messages');
      final entryIdsByMsg = <int, Set<int>>{};
      for (final row in linkRows) {
        final mid = row['message_id'] as int;
        final eid = row['entry_id'] as int;
        entryIdsByMsg.putIfAbsent(mid, () => <int>{}).add(eid);
      }

      final expBalances = exp['balancesMinor'] as Map<String, dynamic>;
      int total = 0;
      for (final acc in accounts) {
        final info = AccountInfo(
          id: acc.id!,
          name: acc.name,
          type: acc.type,
          currency: acc.currency,
          state: acc.state,
          openingMinor: acc.openingMinor,
          openingAtMs: acc.openingAt,
          purse: acc.purse,
          balanceStepMinor: acc.balanceStepMinor,
        );
        final bal = computeAccountBalance(
          account: info,
          entries: entryRecords,
          printedMessages: balMsgs,
          entryIdsByMessage: entryIdsByMsg,
        );
        if (expBalances.containsKey(acc.name)) {
          expect(bal, expBalances[acc.name], reason: 'Balance mismatch for ${acc.name}');
        }
        if (info.countsInTotal) {
          total += bal;
        }
      }

      expect(total, exp['youHaveMinor']);
      expect(total, exp['closingMinor']);
    } finally {
      await ldb.close();
    }
  });
}
