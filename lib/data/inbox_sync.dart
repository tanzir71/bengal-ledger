import '../ledger/balance_check.dart';
import '../ledger/not_confirmed.dart';
import '../ledger/pairing.dart';
import '../ledger/totals.dart';
import '../parsing/message_reader.dart';
import '../parsing/models.dart';
import '../parsing/packs/packs.dart';
import '../parsing/text_tidy.dart';
import '../platform/inbox_source.dart';
import 'fingerprint.dart';
import 'models.dart';
import 'repositories.dart';

class SyncReport {
  final int readCount;
  final int bookedCount;
  final int reviewCount;
  final int noticeCount;
  final int ignoredCount;
  final int joinedTransfers;

  const SyncReport({
    required this.readCount,
    required this.bookedCount,
    required this.reviewCount,
    required this.noticeCount,
    required this.ignoredCount,
    required this.joinedTransfers,
  });
}

/// Reads paged SMS from [InboxSource], parses with [MessageReader], joins
/// two-sided transfers, applies learned rules, and persists to Schema 5.
class InboxSyncService {
  final LedgerRepositories repos;
  final InboxSource inboxSource;
  final MessageReader reader;

  InboxSyncService({
    required this.repos,
    required this.inboxSource,
    MessageReader? reader,
  }) : reader = reader ?? MessageReader();

  static const int pageSize = 200;

  /// Reads new inbox pages (200 at a time, newest first) until a page is
  /// entirely at or before `last_read_at`, then processes oldest-first and
  /// saves `last_read_at` only after commit.
  Future<SyncReport> syncInbox({int? nowMs}) async {
    final lastReadAt = await repos.settings.getInt('last_read_at', defaultValue: 0);
    final batch = <InboxSms>[];
    int start = 0;

    while (true) {
      final page = await inboxSource.fetchPage(start: start, count: pageSize);
      if (page.isEmpty) break;

      bool allOld = true;
      for (final sms in page) {
        if (sms.receivedAtMs > lastReadAt) {
          allOld = false;
          batch.add(sms);
        }
      }
      if (allOld || page.length < pageSize) break;
      start += pageSize;
    }

    if (batch.isEmpty) {
      return const SyncReport(
        readCount: 0,
        bookedCount: 0,
        reviewCount: 0,
        noticeCount: 0,
        ignoredCount: 0,
        joinedTransfers: 0,
      );
    }

    // Process oldest first so proving layouts and transfer pairs see chronological order.
    batch.sort((a, b) => a.receivedAtMs.compareTo(b.receivedAtMs));

    final report = await ingestMessages(batch, nowMs: nowMs);

    final newestMs = batch.last.receivedAtMs;
    if (newestMs > lastReadAt) {
      await repos.settings.put('last_read_at', newestMs.toString());
    }

    return report;
  }

  /// Processes a chronological list of [InboxSms] messages into Schema 5.
  Future<SyncReport> ingestMessages(
    List<InboxSms> messages, {
    int? nowMs,
    String origin = MessageOrigin.inbox,
  }) async {
    final clock = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final cash = await repos.accounts.ensureCashAccount(reader.primaryPack.currency);

    final askedAccounts = await repos.accounts.listAll(state: AccountState.asked);
    final customSendersLower =
        askedAccounts.map((a) => a.provider.toLowerCase()).toSet();

    final storedRules = await repos.rules.listAll();
    final parsingRules = storedRules
        .map((r) => ParsingRule(
              provider: r.provider,
              sender: r.sender,
              layout: r.layout,
              party: r.party,
              kind: r.kind,
              category: r.category,
              personId: r.personId,
            ))
        .toList();

    int readCount = 0;
    int bookedCount = 0;
    int reviewCount = 0;
    int noticeCount = 0;
    int ignoredCount = 0;
    int joinedTransfers = 0;

    // Track recent transfer candidates for joining within 30 minutes.
    final recentCandidates = <TransferCandidate>[];
    final existingActive = await repos.entries.listActive();
    for (final e in existingActive) {
      if (e.accountId == null) continue;
      if (e.kind == EntryKind.move || e.kind == EntryKind.spend) {
        recentCandidates.add(TransferCandidate(
          id: e.id!,
          accountId: e.accountId!,
          currency: e.currency,
          kind: e.kind,
          isOutflow: e.toAccountId == null,
          isUnsureBankTransfer: false,
          amountMinor: e.amountMinor,
          feeMinor: e.feeMinor,
          occurredAtMs: e.occurredAt,
        ));
      }
    }

    for (final sms in messages) {
      final fp = origin == MessageOrigin.inbox
          ? inboxFingerprint(
              sender: sms.sender,
              receivedAtMs: sms.receivedAtMs,
              body: sms.body,
            )
          : nonInboxFingerprint(origin: origin, body: sms.body);

      if (await repos.messages.existsByFingerprint(fp)) {
        continue;
      }

      readCount++;

      var reading = reader.read(
        sender: sms.sender,
        body: sms.body,
        receivedAtMs: sms.receivedAtMs,
        customSendersLower: customSendersLower,
        rules: parsingRules,
      );

      final isPhoneSender = isPhoneNumberSender(sms.sender);
      bool phoneSpoofKnownLayout = false;

      if (reading.result == ParseResult.ignore) {
        // M13: phone number sending a message that fits a known provider's incoming layout -> hold not_confirmed
        if (isPhoneSender) {
          final bodyReading = reader.readBodyWithoutSender(
            body: sms.body,
            receivedAtMs: sms.receivedAtMs,
          );
          if (bodyReading != null &&
              bodyReading.result == ParseResult.money &&
              bodyReading.direction == FlowDirection.inflow &&
              bodyReading.amountMinor != null) {
            reading = bodyReading;
            phoneSpoofKnownLayout = true;
          }
        }
        if (!phoneSpoofKnownLayout) {
          ignoredCount++;
          continue;
        }
      }

      if (reading.result == ParseResult.notice) {
        await repos.messages.insert(LedgerMessage(
          fingerprint: fp,
          sender: sms.sender,
          body: sms.body,
          receivedAt: sms.receivedAtMs,
          state: MessageState.notice,
          origin: origin,
          layout: reading.layoutId,
        ));
        if (reading.amountMinor != null && reading.dueAtMs != null) {
          await repos.plans.insert(Plan(
            party: reading.party ?? sms.sender,
            category: 'Bills',
            kind: EntryKind.spend,
            amountMinor: reading.amountMinor!,
            rhythm: 'once',
            nextAt: reading.dueAtMs!,
            state: PlanState.active,
            source: PlanSource.found,
          ));
        }
        noticeCount++;
        continue;
      }

      // Resolve or create the account for this reading
      final currency = reading.currency ?? reader.primaryPack.currency;
      final providerName = reading.provider ?? sms.sender;
      final accType = reading.accountType ?? AccountType.bank;
      final mask = reading.subAccountName ?? reading.accountMask ?? providerName;
      final accName = reading.subAccountName ?? reading.accountName ?? providerName;
      final accPurse = reading.subAccountPurse ?? Purse.personal;
      final isUnknownAccount = reading.ask == AskReason.whoseAccount;

      Account? account;
      if (!isUnknownAccount) {
        final existingAcc = await repos.accounts.getByProviderMask(providerName, mask);
        if (existingAcc != null) {
          account = existingAcc;
        } else {
          // Also try matching an existing account by provider & name (e.g. demo-month pre-seeded DBBL)
          final allAccs = await repos.accounts.listAll();
          final byName = allAccs.where(
            (a) => reading.subAccountName != null
                ? a.name.toLowerCase() == accName.toLowerCase()
                : (a.provider.toLowerCase() == providerName.toLowerCase() ||
                    a.name.toLowerCase() == accName.toLowerCase()),
          );
          if (byName.isNotEmpty) {
            account = byName.first;
          } else {
            account = await repos.accounts.upsert(Account(
              provider: providerName,
              mask: mask,
              name: accName,
              type: accType,
              currency: currency,
              state: AccountState.active,
              purse: accPurse,
              balanceStepMinor: reading.balanceStepMinor,
            ));
          }
        }
      }

      final isUnsure = reading.result == ParseResult.unsure;

      // Check if an unsure bank transfer can auto-join with a matched move side
      if (account != null &&
          reading.amountMinor != null &&
          (reading.kind == EntryKind.move ||
              (isUnsure &&
                  reading.direction == FlowDirection.outflow &&
                  reading.ask == AskReason.whatFor))) {
        final isOutflow = reading.direction == FlowDirection.outflow;
        final pair = findTransferPair(
          incoming: TransferCandidate(
            id: -1,
            accountId: account.id!,
            currency: currency,
            kind: reading.kind ?? EntryKind.spend,
            isOutflow: isOutflow,
            isUnsureBankTransfer: isUnsure && isOutflow,
            amountMinor: reading.amountMinor!,
            feeMinor: reading.feeMinor,
            occurredAtMs: sms.receivedAtMs,
          ),
          existing: recentCandidates,
        );

        if (pair.decision == PairDecision.autoJoin && pair.candidate != null) {
          final targetId = pair.candidate!.id;
          final msgId = await repos.messages.insert(LedgerMessage(
            fingerprint: fp,
            sender: sms.sender,
            body: sms.body,
            receivedAt: sms.receivedAtMs,
            state: MessageState.booked,
            origin: origin,
            layout: reading.layoutId,
            statedBalanceMinor: reading.balanceMinor,
            accountId: account.id,
          ));

          // Update existing entry (or promote unsure review message to booked move)
          final targetEntry = await repos.entries.getById(targetId);
          if (targetEntry != null) {
            final fromAccId = isOutflow ? account.id! : targetEntry.accountId;
            final toAccId = isOutflow ? targetEntry.accountId : account.id!;
            final fee = reading.feeMinor > targetEntry.feeMinor
                ? reading.feeMinor
                : targetEntry.feeMinor;
            await repos.entries.updateFields(
              targetId,
              kind: EntryKind.move,
              accountId: fromAccId,
              toAccountId: toAccId,
              feeMinor: fee,
              updatedAt: clock,
            );
            await repos.messages.linkToEntry(targetId, msgId);
            // Also mark any linked review message of targetEntry as booked
            for (final m in await repos.messages.forEntry(targetId)) {
              if (m.state == MessageState.review) {
                await repos.messages.updateState(m.id!, MessageState.booked);
                reviewCount = reviewCount > 0 ? reviewCount - 1 : 0;
              }
            }
            recentCandidates.removeWhere((c) => c.id == targetId);
            joinedTransfers++;
            bookedCount++;
            continue;
          }
        }
      }

      if (isUnsure) {
        final msgId = await repos.messages.insert(LedgerMessage(
          fingerprint: fp,
          sender: sms.sender,
          body: sms.body,
          receivedAt: sms.receivedAtMs,
          state: MessageState.review,
          origin: origin,
          layout: reading.layoutId,
          statedBalanceMinor: reading.balanceMinor,
          accountId: account?.id,
        ));

        // If this is an unsure bank transfer outflow on a known account, keep a
        // tentative entry reference? Wait: unsure messages are NOT counted until
        // answered, EXCEPT if a matching iBanking deposit arrives 1 minute later!
        // Store a temporary candidate linked via negative/review handling:
        if (account != null &&
            reading.amountMinor != null &&
            reading.direction == FlowDirection.outflow &&
            reading.ask == AskReason.whatFor) {
          // Track review-held bank transfer by inserting a pending review entry only if joined later.
          // We track it with a synthetic candidate that materializes upon autoJoin.
          _pendingReviewOutflows.add(_PendingReviewTransfer(
            messageId: msgId,
            accountId: account.id!,
            currency: currency,
            amountMinor: reading.amountMinor!,
            feeMinor: reading.feeMinor,
            occurredAtMs: sms.receivedAtMs,
            party: reading.party,
            reference: reading.reference,
          ));
        }
        reviewCount++;
        continue;
      }

      // Check if this incoming `move` matches a pending review bank outflow (e.g. DBBL -> bKash 1 min apart!)
      if (account != null &&
          reading.kind == EntryKind.move &&
          reading.direction == FlowDirection.inflow &&
          reading.amountMinor != null) {
        final match = _findPendingReviewOutflow(
          toAccountId: account.id!,
          currency: currency,
          amountMinor: reading.amountMinor!,
          receivedAtMs: sms.receivedAtMs,
        );
        if (match != null) {
          _pendingReviewOutflows.remove(match);
          final msgId = await repos.messages.insert(LedgerMessage(
            fingerprint: fp,
            sender: sms.sender,
            body: sms.body,
            receivedAt: sms.receivedAtMs,
            state: MessageState.booked,
            origin: origin,
            layout: reading.layoutId,
            statedBalanceMinor: reading.balanceMinor,
            accountId: account.id,
          ));
          await repos.messages.updateState(match.messageId, MessageState.booked);
          if (reviewCount > 0) reviewCount--;
          await repos.entries.insert(
            LedgerEntry(
              kind: EntryKind.move,
              amountMinor: match.amountMinor,
              feeMinor: match.feeMinor + reading.feeMinor,
              currency: currency,
              accountId: match.accountId,
              toAccountId: account.id,
              party: 'Own ${account.name}',
              occurredAt: match.occurredAtMs,
              reference: reading.reference ?? match.reference,
              source: EntrySource.sms,
              createdAt: clock,
              updatedAt: clock,
            ),
            messageIds: [match.messageId, msgId],
          );
          joinedTransfers++;
          bookedCount++;
          continue;
        }
      }

      // M13: Not-confirmed check for incoming money messages (phone spoof or balance does not follow on clean account)
      if (!isUnsure &&
          account != null &&
          reading.direction == FlowDirection.inflow &&
          reading.amountMinor != null) {
        final ctx = await _accountBalanceContext(account, beforeMs: sms.receivedAtMs);
        final eval = NotConfirmedEngine.evaluateIncoming(
          senderIsPhoneNumber: phoneSpoofKnownLayout || isPhoneSender,
          amountMinor: reading.amountMinor!,
          feeMinor: reading.feeMinor,
          printsMinor: reading.balanceMinor,
          lastStatedMinor: ctx.lastStatedMinor,
          countedSinceMinor: ctx.countedSinceMinor,
          accountHasOpenGap: ctx.hasOpenGap,
          balanceStepMinor: account.balanceStepMinor,
        );
        if (!eval.booked) {
          await repos.messages.insert(LedgerMessage(
            fingerprint: fp,
            sender: sms.sender,
            body: sms.body,
            receivedAt: sms.receivedAtMs,
            state: MessageState.notConfirmed,
            origin: origin,
            layout: reading.layoutId,
            statedBalanceMinor: reading.balanceMinor,
            accountId: account.id,
          ));
          reviewCount++;
          continue;
        }
      }

      // M13: Same payment twice — same account + same reference + same layout attaches to existing entry
      if (!isUnsure &&
          account != null &&
          reading.reference != null &&
          reading.reference!.isNotEmpty) {
        final dupRows = await repos.ldb.db.rawQuery('''
          SELECT e.id AS entry_id, m.layout AS msg_layout
          FROM entries e
          INNER JOIN entry_messages em ON em.entry_id = e.id
          INNER JOIN messages m ON m.id = em.message_id
          WHERE e.account_id = ? AND e.reference = ? AND e.deleted_at IS NULL
        ''', [account.id, reading.reference]);
        final sameLayout = dupRows.where(
          (r) => (r['msg_layout'] as String?) == reading.layoutId,
        );
        if (sameLayout.isNotEmpty) {
          final existingEntryId = sameLayout.first['entry_id'] as int;
          final msgId = await repos.messages.insert(LedgerMessage(
            fingerprint: fp,
            sender: sms.sender,
            body: sms.body,
            receivedAt: sms.receivedAtMs,
            state: MessageState.booked,
            origin: origin,
            layout: reading.layoutId,
            statedBalanceMinor: reading.balanceMinor,
            accountId: account.id,
          ));
          await repos.messages.linkToEntry(existingEntryId, msgId);
          bookedCount++;
          continue;
        }
      }

      // Book normal money reading
      final msgId = await repos.messages.insert(LedgerMessage(
        fingerprint: fp,
        sender: sms.sender,
        body: sms.body,
        receivedAt: sms.receivedAtMs,
        state: MessageState.booked,
        origin: origin,
        layout: reading.layoutId,
        statedBalanceMinor: reading.balanceMinor,
        accountId: account?.id,
      ));

      int? fromAccountId = account?.id;
      int? toAccountId;
      if (reading.isToCash) {
        toAccountId = cash.id;
      } else if (reading.isFromCash) {
        fromAccountId = cash.id;
        toAccountId = account?.id;
      } else if (reading.secondaryAccountName != null &&
          reading.secondaryAccountType != null) {
        final secAcc = await _ensureSubAccount(
          name: reading.secondaryAccountName!,
          type: reading.secondaryAccountType!,
          currency: currency,
        );
        toAccountId = secAcc.id;
      } else if (reading.kind == EntryKind.borrowed &&
          reading.fromProvider != null) {
        final creditAcc = await _ensureSubAccount(
          name: reading.fromProvider!,
          type: AccountType.credit,
          currency: currency,
        );
        toAccountId = creditAcc.id;
      } else if (reading.kind == EntryKind.repaid &&
          reading.toProvider != null) {
        final creditAcc = await _ensureSubAccount(
          name: reading.toProvider!,
          type: AccountType.credit,
          currency: currency,
        );
        toAccountId = creditAcc.id;
      }

      final category = reading.categoryHint ??
          (reading.party != null
              ? reader.primaryPack.categoryForParty(reading.party!)
              : null);

      final entryId = await repos.entries.insert(
        LedgerEntry(
          kind: reading.kind ?? EntryKind.spend,
          amountMinor: reading.amountMinor ?? 0,
          feeMinor: reading.feeMinor,
          currency: currency,
          accountId: fromAccountId,
          toAccountId: toAccountId,
          party: reading.party,
          category: category,
          occurredAt: sms.receivedAtMs,
          reference: reading.reference,
          source: EntrySource.sms,
          purse: account?.purse ?? Purse.personal,
          createdAt: clock,
          updatedAt: clock,
        ),
        messageIds: [msgId],
      );

      if (reading.kind == EntryKind.move &&
          !reading.isToCash &&
          !reading.isFromCash &&
          account != null) {
        recentCandidates.add(TransferCandidate(
          id: entryId,
          accountId: account.id!,
          currency: currency,
          kind: EntryKind.move,
          isOutflow: reading.direction == FlowDirection.outflow,
          amountMinor: reading.amountMinor ?? 0,
          feeMinor: reading.feeMinor,
          occurredAtMs: sms.receivedAtMs,
        ));
      }

      // M13: Settle any held not_confirmed messages on this account when a real-sender balance arrives
      if (!isPhoneSender &&
          account != null &&
          reading.balanceMinor != null) {
        await _settleHeldMessagesForAccount(
          account: account,
          nextBalanceMinor: reading.balanceMinor!,
          nextReceivedAtMs: sms.receivedAtMs,
          clock: clock,
        );
      }

      bookedCount++;
    }

    // Update settings counters (messages read, kept, not kept)
    final kept = bookedCount + reviewCount + noticeCount;
    await repos.settings.incrementInt('messages_read', readCount);
    await repos.settings.incrementInt('messages_kept', kept);
    await repos.settings.incrementInt('messages_not_kept', ignoredCount);

    return SyncReport(
      readCount: readCount,
      bookedCount: bookedCount,
      reviewCount: reviewCount,
      noticeCount: noticeCount,
      ignoredCount: ignoredCount,
      joinedTransfers: joinedTransfers,
    );
  }

  final List<_PendingReviewTransfer> _pendingReviewOutflows = [];

  Future<Account> _ensureSubAccount({
    required String name,
    required String type,
    required String currency,
  }) async {
    final allAccs = await repos.accounts.listAll();
    final match = allAccs.where(
      (a) => a.name.toLowerCase() == name.toLowerCase(),
    );
    if (match.isNotEmpty) return match.first;
    return repos.accounts.upsert(Account(
      provider: name,
      mask: name,
      name: name,
      type: type,
      currency: currency,
      state: AccountState.active,
    ));
  }

  Future<({int? lastStatedMinor, int? lastStatedAtMs, int? lastStatedMsgId, int countedSinceMinor, bool hasOpenGap})>
      _accountBalanceContext(
    Account account, {
    required int beforeMs,
  }) async {
    final accMsgs = (await repos.messages.listForAccount(
      account.id!,
      withBalanceOnly: true,
    ))
        .where((m) => m.state == MessageState.booked && m.receivedAt <= beforeMs)
        .toList();
    if (accMsgs.isEmpty) {
      return (
        lastStatedMinor: null,
        lastStatedAtMs: null,
        lastStatedMsgId: null,
        countedSinceMinor: 0,
        hasOpenGap: false,
      );
    }

    final latest = accMsgs.last;
    final allEntries = await repos.entries.listActive(accountId: account.id);
    final linkRows = await repos.ldb.db.query('entry_messages');
    final entryIdsByMsg = <int, Set<int>>{};
    for (final r in linkRows) {
      entryIdsByMsg
          .putIfAbsent(r['message_id'] as int, () => <int>{})
          .add(r['entry_id'] as int);
    }
    final latestLinked = entryIdsByMsg[latest.id!] ?? const <int>{};

    int countedSince = 0;
    final entryRecs = <EntryRecord>[];
    for (final e in allEntries) {
      final rec = EntryRecord(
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
      );
      entryRecs.add(rec);
      if (e.occurredAt > latest.receivedAt &&
          e.occurredAt <= beforeMs &&
          !latestLinked.contains(e.id)) {
        countedSince +=
            entryDeltaForAccount(rec, account.id!, accountType: account.type);
      }
    }

    final msgRecs = accMsgs
        .map((m) => BalanceMessageRecord(
              id: m.id!,
              accountId: m.accountId!,
              receivedAtMs: m.receivedAt,
              statedBalanceMinor: m.statedBalanceMinor!,
              state: m.state,
            ))
        .toList();
    final checks = BalanceCheckEngine.checkAccount(
      account: AccountInfo(
        id: account.id!,
        name: account.name,
        type: account.type,
        currency: account.currency,
        state: account.state,
        openingMinor: account.openingMinor,
        openingAtMs: account.openingAt,
        purse: account.purse,
        balanceStepMinor: account.balanceStepMinor,
      ),
      allEntries: entryRecs,
      allMessages: msgRecs,
      entryIdsByMessage: entryIdsByMsg,
    );
    final hasOpenGap = checks.any((c) => c.state == CheckState.open);

    return (
      lastStatedMinor: latest.statedBalanceMinor,
      lastStatedAtMs: latest.receivedAt,
      lastStatedMsgId: latest.id,
      countedSinceMinor: countedSince,
      hasOpenGap: hasOpenGap,
    );
  }

  Future<void> _settleHeldMessagesForAccount({
    required Account account,
    required int nextBalanceMinor,
    required int nextReceivedAtMs,
    required int clock,
  }) async {
    final heldMsgs = (await repos.messages.listForAccount(account.id!))
        .where((m) =>
            m.state == MessageState.notConfirmed &&
            m.receivedAt <= nextReceivedAtMs)
        .toList();
    if (heldMsgs.isEmpty) return;

    // Booked messages strictly BEFORE the held message give lastBalanceMinor
    final bookedMsgs = (await repos.messages.listForAccount(
      account.id!,
      withBalanceOnly: true,
    ))
        .where((m) =>
            m.state == MessageState.booked && m.receivedAt < nextReceivedAtMs)
        .toList();
    if (bookedMsgs.isEmpty) return;

    final linkRows = await repos.ldb.db.query('entry_messages');
    final entryIdsByMsg = <int, Set<int>>{};
    for (final r in linkRows) {
      entryIdsByMsg
          .putIfAbsent(r['message_id'] as int, () => <int>{})
          .add(r['entry_id'] as int);
    }

    final activeEntries = await repos.entries.listActive(accountId: account.id);

    for (final held in heldMsgs) {
      final priorBooked = bookedMsgs
          .where((m) => m.receivedAt <= held.receivedAt)
          .toList();
      if (priorBooked.isEmpty) continue;
      final anchor = priorBooked.last;
      final anchorLinked = entryIdsByMsg[anchor.id!] ?? const <int>{};

      // Parse held message via body without sender
      final heldReading = reader.readBodyWithoutSender(
        body: held.body,
        receivedAtMs: held.receivedAt,
      );
      if (heldReading == null || heldReading.amountMinor == null) continue;

      int countedSince = 0;
      for (final e in activeEntries) {
        if (e.occurredAt > anchor.receivedAt &&
            e.occurredAt <= nextReceivedAtMs &&
            !anchorLinked.contains(e.id)) {
          countedSince += entryDeltaForAccount(
            EntryRecord(
              id: e.id!,
              kind: e.kind,
              amountMinor: e.amountMinor,
              feeMinor: e.feeMinor,
              currency: e.currency,
              accountId: e.accountId,
              toAccountId: e.toAccountId,
              occurredAtMs: e.occurredAt,
              source: e.source,
            ),
            account.id!,
            accountType: account.type,
          );
        }
      }

      final decision = NotConfirmedEngine.settleWithNextRealMessage(
        lastBalanceMinor: anchor.statedBalanceMinor!,
        heldAmountMinor: heldReading.amountMinor!,
        heldFeeMinor: heldReading.feeMinor,
        heldBalanceMinor: held.statedBalanceMinor,
        countedSinceMinor: countedSince,
        nextBalanceMinor: nextBalanceMinor,
        balanceStepMinor: account.balanceStepMinor,
      );

      if (decision.outcome == SettlementOutcome.didNotCome) {
        await repos.messages.updateState(held.id!, MessageState.notCounted);
      } else if (decision.outcome == SettlementOutcome.came ||
          decision.outcome == SettlementOutcome.wasRealWithPriorGap) {
        // When outcome == came, the held message's printed balance was wrong
        // (from an old message) while the money actually arrived, so clear its
        // stale stated_balance_minor so no spurious gap opens. When outcome ==
        // wasRealWithPriorGap, keep its stated_balance_minor so BalanceCheckEngine
        // opens the exact prior gap before it!
        if (decision.outcome == SettlementOutcome.came) {
          await repos.ldb.db.update(
            'messages',
            {'state': MessageState.booked, 'stated_balance_minor': null},
            where: 'id = ?',
            whereArgs: [held.id],
          );
        } else {
          await repos.messages.updateState(held.id!, MessageState.booked);
        }
        await repos.entries.insert(
          LedgerEntry(
            kind: heldReading.kind ?? EntryKind.income,
            amountMinor: heldReading.amountMinor!,
            feeMinor: heldReading.feeMinor,
            currency: heldReading.currency ?? account.currency,
            accountId: account.id,
            party: heldReading.party,
            reference: heldReading.reference,
            occurredAt: held.receivedAt,
            source: EntrySource.sms,
            createdAt: clock,
            updatedAt: clock,
          ),
          messageIds: [held.id!],
        );
      }
    }
  }

  _PendingReviewTransfer? _findPendingReviewOutflow({
    required int toAccountId,
    required String currency,
    required int amountMinor,
    required int receivedAtMs,
  }) {
    const thirtyMinMs = 30 * 60 * 1000;
    final matches = _pendingReviewOutflows.where((p) {
      if (p.accountId == toAccountId) return false;
      if (p.currency != currency) return false;
      final diff = p.amountMinor - amountMinor;
      if (diff != 0 && !(p.feeMinor > 0 && diff == p.feeMinor)) return false;
      return (receivedAtMs - p.occurredAtMs).abs() <= thirtyMinMs;
    }).toList();
    return matches.length == 1 ? matches.first : null;
  }

  /// Answers a review message, creating its entry and optionally saving a rule.
  Future<int> answerReviewMessage({
    required int messageId,
    required String kind,
    required int amountMinor,
    int feeMinor = 0,
    required String currency,
    int? accountId,
    int? toAccountId,
    int? personId,
    String? party,
    String? category,
    bool rememberRule = false,
    int? nowMs,
  }) async {
    final clock = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final msg = await repos.messages.getById(messageId);
    if (msg == null) throw ArgumentError('Message $messageId not found');

    await repos.messages.updateState(
      messageId,
      MessageState.booked,
      accountId: accountId ?? msg.accountId,
    );

    final entryId = await repos.entries.insert(
      LedgerEntry(
        kind: kind,
        amountMinor: amountMinor,
        feeMinor: feeMinor,
        currency: currency,
        accountId: accountId ?? msg.accountId,
        toAccountId: toAccountId,
        personId: personId,
        party: party,
        category: category,
        occurredAt: msg.receivedAt,
        source: EntrySource.sms,
        createdAt: clock,
        updatedAt: clock,
      ),
      messageIds: [messageId],
    );

    if (rememberRule) {
      await repos.rules.insert(LedgerRule(
        sender: msg.sender,
        layout: msg.layout,
        party: party,
        kind: kind,
        category: category,
        personId: personId,
        createdAt: clock,
      ));
    }

    return entryId;
  }
}

class _PendingReviewTransfer {
  final int messageId;
  final int accountId;
  final String currency;
  final int amountMinor;
  final int feeMinor;
  final int occurredAtMs;
  final String? party;
  final String? reference;

  _PendingReviewTransfer({
    required this.messageId,
    required this.accountId,
    required this.currency,
    required this.amountMinor,
    required this.feeMinor,
    required this.occurredAtMs,
    this.party,
    this.reference,
  });
}

/// Loads `demo-month.json` into [repos] using the real [InboxSyncService] for
/// December messages, `leftInReview`, and `mustBeIgnored`.
class DemoMonthLoader {
  static Future<void> loadFromJson(
    LedgerRepositories repos,
    Map<String, dynamic> data,
  ) async {
    final nowMs = DateTime.parse(data['now'] as String).millisecondsSinceEpoch;
    final pack = PackRegistry.bangladesh;

    await repos.settings.put('selected_country', 'Bangladesh (BDT)');
    await repos.settings.put('primary_pack', 'bd');
    await repos.settings.put('demo_now_ms', nowMs.toString());

    // 1. Create accounts dynamically from historyOpening keys (no hardcoded providers)
    final histOpen = data['historyOpening'] as Map<String, dynamic>;
    final histOpenAt = DateTime.parse(histOpen['at'] as String).millisecondsSinceEpoch;

    final accountsByName = <String, Account>{};
    int sortOrder = 1;
    for (final entry in histOpen.entries) {
      if (entry.key == 'at') continue;
      final accName = entry.key;
      final openingMinor = (entry.value as num).toInt();
      final isCash = accName.toLowerCase() == 'cash';
      final matchedProv = pack.providers.where(
        (p) => p.name.toLowerCase() == accName.toLowerCase(),
      );
      final accType = isCash
          ? AccountType.cash
          : (matchedProv.isNotEmpty ? matchedProv.first.type : AccountType.bank);
      final provider = isCash ? 'cash' : accName;
      final mask = isCash ? 'cash' : accName;
      final acc = await repos.accounts.upsert(Account(
        provider: provider,
        mask: mask,
        name: accName,
        type: accType,
        currency: pack.currency,
        state: AccountState.active,
        openingMinor: openingMinor,
        openingAt: histOpenAt,
        sort: sortOrder++,
      ));
      accountsByName[accName] = acc;
    }

    // 2. Load historyEntries (July to November) as booked entries
    final histEntries = (data['historyEntries'] as List<dynamic>?) ?? const [];
    for (final raw in histEntries) {
      final m = raw as Map<String, dynamic>;
      final at = DateTime.parse(m['at'] as String).millisecondsSinceEpoch;
      final accName = m['account'] as String?;
      final toAccName = m['toAccount'] as String?;
      await repos.entries.insert(LedgerEntry(
        kind: m['kind'] as String,
        amountMinor: (m['amountMinor'] as num).toInt(),
        feeMinor: ((m['feeMinor'] as num?) ?? 0).toInt(),
        currency: 'BDT',
        accountId: accName != null ? accountsByName[accName]?.id : null,
        toAccountId: toAccName != null ? accountsByName[toAccName]?.id : null,
        party: m['party'] as String?,
        category: m['category'] as String?,
        occurredAt: at,
        source: EntrySource.sms,
        createdAt: at,
        updatedAt: at,
      ));
    }

    // Also record December opening balances on bank/wallet accounts via opening anchor?
    // Actually July opening + July..Nov historyEntries equals December opening exactly!
    // Let's also feed December messages + leftInReview + mustBeIgnored through InboxSyncService!
    final allSms = <InboxSms>[];
    for (final key in const ['messages', 'leftInReview', 'mustBeIgnored']) {
      for (final raw in (data[key] as List<dynamic>? ?? const [])) {
        final m = raw as Map<String, dynamic>;
        allSms.add(InboxSms(
          sender: m['sender'] as String,
          body: m['body'] as String,
          receivedAtMs: DateTime.parse(m['at'] as String).millisecondsSinceEpoch,
        ));
      }
    }
    allSms.sort((a, b) => a.receivedAtMs.compareTo(b.receivedAtMs));

    final sync = InboxSyncService(
      repos: repos,
      inboxSource: FakeInboxSource(allSms),
      reader: MessageReader(primaryPack: pack),
    );
    await sync.ingestMessages(allSms, nowMs: nowMs);

    // 3. Apply `answers` (answering review messages or reclassifying booked person transfers)
    final peopleByNumber = <String, Person>{};
    for (final raw in (data['answers'] as List<dynamic>? ?? const [])) {
      final ans = raw as Map<String, dynamic>;
      final msgAt = DateTime.parse(ans['messageAt'] as String).millisecondsSinceEpoch;
      final sender = ans['sender'] as String;
      final party = ans['party'] as String?;
      final number = ans['number'] as String?;
      final kind = ans['kind'] as String;
      final category = ans['category'] as String?;

      int? personId;
      if (number != null && party != null) {
        var person = peopleByNumber[number];
        if (person == null) {
          final id = await repos.people.insert(Person(name: party, number: number));
          person = Person(id: id, name: party, number: number);
          peopleByNumber[number] = person;
        }
        personId = person.id;
      }

      // Find the matching message by received_at and sender
      final msgRows = await repos.ldb.db.query(
        'messages',
        where: 'received_at = ? AND sender = ?',
        whereArgs: [msgAt, sender],
      );
      if (msgRows.isEmpty) continue;
      final msg = LedgerMessage.fromMap(msgRows.first);

      // Check if an entry is already linked to this message
      final linkRows = await repos.ldb.db.query(
        'entry_messages',
        where: 'message_id = ?',
        whereArgs: [msg.id],
      );

      if (linkRows.isNotEmpty) {
        final entryId = linkRows.first['entry_id'] as int;
        await repos.entries.updateFields(
          entryId,
          kind: kind,
          party: party,
          category: category,
          personId: personId,
          updatedAt: nowMs,
        );
      } else {
        // Message was in Review: parse amount & answer it
        final reading = sync.reader.read(
          sender: msg.sender,
          body: msg.body,
          receivedAtMs: msg.receivedAt,
        );
        await sync.answerReviewMessage(
          messageId: msg.id!,
          kind: kind,
          amountMinor: reading.amountMinor ?? 0,
          feeMinor: reading.feeMinor,
          currency: reading.currency ?? 'BDT',
          accountId: msg.accountId,
          personId: personId,
          party: party,
          category: category,
          nowMs: nowMs,
        );
      }
    }

    // 4. Load handEntries
    for (final raw in (data['handEntries'] as List<dynamic>? ?? const [])) {
      final h = raw as Map<String, dynamic>;
      final at = DateTime.parse(h['at'] as String).millisecondsSinceEpoch;
      final accName = h['account'] as String?;
      await repos.entries.insert(LedgerEntry(
        kind: h['kind'] as String,
        amountMinor: (h['amountMinor'] as num).toInt(),
        currency: 'BDT',
        accountId: accName != null ? accountsByName[accName]?.id : null,
        party: h['party'] as String?,
        category: h['category'] as String?,
        occurredAt: at,
        source: EntrySource.hand,
        createdAt: at,
        updatedAt: at,
      ));
    }

    // 5. Load plans (hand parcels)
    for (final raw in (data['plans'] as List<dynamic>? ?? const [])) {
      final p = raw as Map<String, dynamic>;
      final nextAt = DateTime.parse('${p['nextAt']}T00:00:00+06:00').millisecondsSinceEpoch;
      await repos.plans.insert(Plan(
        party: p['party'] as String,
        category: p['category'] as String?,
        kind: p['kind'] as String,
        amountMinor: (p['amountMinor'] as num).toInt(),
        rhythm: 'once',
        nextAt: nextAt,
        state: PlanState.active,
        source: (p['source'] as String?) ?? PlanSource.hand,
      ));
    }

    // 6. Load dues (e.g. Karim Store shop tab with account == null)
    for (final raw in (data['dues'] as List<dynamic>? ?? const [])) {
      final d = raw as Map<String, dynamic>;
      final at = DateTime.parse('${d['at']}T12:00:00+06:00').millisecondsSinceEpoch;
      final accName = d['account'] as String?;
      await repos.entries.insert(LedgerEntry(
        kind: d['kind'] as String,
        amountMinor: (d['amountMinor'] as num).toInt(),
        currency: 'BDT',
        accountId: accName != null ? accountsByName[accName]?.id : null,
        party: d['party'] as String?,
        occurredAt: at,
        source: EntrySource.hand,
        createdAt: at,
        updatedAt: at,
      ));
    }

    // 7. Load named people from fixture if not already created via answers
    for (final raw in (data['people'] as List<dynamic>? ?? const [])) {
      final p = raw as Map<String, dynamic>;
      final name = p['name'] as String;
      final number = p['number'] as String?;
      if (number != null && peopleByNumber.containsKey(number)) continue;
      final existing = await repos.people.listAll();
      if (existing.any((e) => e.name.toLowerCase() == name.toLowerCase())) continue;
      await repos.people.insert(Person(
        name: name,
        number: number,
        defaultCategory: p['category'] as String?,
      ));
    }
  }
}
