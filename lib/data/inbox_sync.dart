import 'dart:math' as math;

import '../ledger/balance_check.dart';
import '../ledger/not_confirmed.dart';
import '../ledger/pairing.dart';
import '../ledger/proving.dart';
import '../ledger/questions.dart' show QuestionEngine;
import '../ledger/totals.dart';
import '../parsing/message_reader.dart';
import '../parsing/models.dart';
import '../parsing/packs/packs.dart';
import '../parsing/template_reader.dart';
import '../parsing/text_tidy.dart';
import '../platform/inbox_source.dart';
import 'fingerprint.dart';
import 'migration.dart';
import 'models.dart';
import 'repositories.dart';

class SyncReport {
  final int readCount;
  final int bookedCount;

  /// Everything that waits for the user: unsure messages, messages held as
  /// not confirmed, and messages that ask "Is this right?".
  final int reviewCount;
  final int noticeCount;
  final int ignoredCount;
  final int joinedTransfers;

  /// Of [reviewCount], the ones that ask "Is this right?".
  final int waitingCount;

  /// Of [reviewCount], the ones held as not confirmed.
  final int notConfirmedCount;

  /// "Worth a look" questions raised.
  final int questionCount;

  const SyncReport({
    required this.readCount,
    required this.bookedCount,
    required this.reviewCount,
    required this.noticeCount,
    required this.ignoredCount,
    required this.joinedTransfers,
    this.waitingCount = 0,
    this.notConfirmedCount = 0,
    this.questionCount = 0,
  });

  static const SyncReport empty = SyncReport(
    readCount: 0,
    bookedCount: 0,
    reviewCount: 0,
    noticeCount: 0,
    ignoredCount: 0,
    joinedTransfers: 0,
  );
}

/// Called after each part of a batch is saved: what has been found so far,
/// and how far the reading is.
typedef SyncProgress = void Function(SyncReport soFar, int done, int total);

/// The taught layouts and the layouts from a file that are switched on, in
/// the form the reader takes.
List<TemplateLayout> templateLayoutsFrom(List<StoredLayout> rows) => rows
    .where((l) =>
        (l.origin == LayoutOrigin.taught || l.origin == LayoutOrigin.file) &&
        l.state != LayoutState.off &&
        l.template.isNotEmpty)
    .map((l) => TemplateLayout(
          id: l.id,
          country: l.country,
          sender: l.sender.isNotEmpty ? l.sender : l.provider,
          template: l.template,
          kind: l.kind,
          direction: l.direction,
          origin: l.origin,
          state: l.state,
          agreed: l.agreed,
          safeCopy: l.safeCopy ?? l.template,
        ))
    .toList();

/// The key a reading names its layout by. A pack layout's row keeps its id in
/// `template`. A taught layout is named after its sender and row id.
String layoutKeyOf(StoredLayout l) {
  if (l.origin == LayoutOrigin.pack) return l.template;
  final sender = l.sender.isNotEmpty ? l.sender : l.provider;
  return 'taught:$sender:${l.id ?? 0}';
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

  /// Messages saved in one transaction. One commit for each message would
  /// make the first read of a full inbox take minutes on a phone.
  static const int chunkSize = 200;

  /// A message older than this when it is counted is history. It raises no
  /// "worth a look" question, so a first read of an old inbox asks nothing
  /// about last year.
  static const int questionWindowMs = 30 * 24 * 60 * 60 * 1000;

  static const int _dayMs = 24 * 60 * 60 * 1000;

  /// Set while a part of a batch is being written.
  LedgerRepositories? _txn;
  LedgerRepositories get _r => _txn ?? repos;

  /// Reads new inbox pages (200 at a time, newest first) until a page is
  /// entirely at or before `last_read_at`, then processes oldest-first and
  /// saves `last_read_at` only after commit.
  Future<SyncReport> syncInbox({int? nowMs, SyncProgress? onProgress}) async {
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

    if (batch.isEmpty) return SyncReport.empty;

    // Oldest first, so that a proving layout proves itself on old messages
    // and the two sides of a transfer meet in order.
    batch.sort((a, b) => a.receivedAtMs.compareTo(b.receivedAtMs));

    final report = await ingestMessages(
      batch,
      nowMs: nowMs,
      onProgress: onProgress,
    );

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
    SyncProgress? onProgress,
  }) async {
    final b = _Batch(
      clock: nowMs ?? DateTime.now().millisecondsSinceEpoch,
      origin: origin,
    );
    await _prepare(b, messages);

    for (var start = 0; start < messages.length; start += chunkSize) {
      final end = math.min(start + chunkSize, messages.length);
      await repos.inTransaction((r) async {
        _txn = r;
        try {
          await _loadKnownFingerprints(b, messages, start, end);
          for (var i = start; i < end; i++) {
            await _ingestOne(b, messages[i]);
          }
          await _saveCounters(b);
        } finally {
          _txn = null;
        }
      });
      onProgress?.call(b.report(), end, messages.length);
    }
    return b.report();
  }

  String _fingerprint(String origin, InboxSms sms) =>
      origin == MessageOrigin.inbox
          ? inboxFingerprint(
              sender: sms.sender,
              receivedAtMs: sms.receivedAtMs,
              body: sms.body,
            )
          : nonInboxFingerprint(origin: origin, body: sms.body);

  /// Which messages of this part are already stored, in one query.
  Future<void> _loadKnownFingerprints(
    _Batch b,
    List<InboxSms> messages,
    int start,
    int end,
  ) async {
    final prints = <String>[
      for (var i = start; i < end; i++) _fingerprint(b.origin, messages[i]),
    ];
    if (prints.isEmpty) return;
    final rows = await _r.exec.rawQuery(
      'SELECT fingerprint FROM messages WHERE fingerprint IN '
      '(${List.filled(prints.length, '?').join(',')})',
      prints,
    );
    for (final row in rows) {
      b.knownFingerprints.add(row['fingerprint'] as String);
    }
    b.fingerprintsLoaded = true;

    // Read the new ones ahead, and ask once which of their references the
    // ledger already holds. The same payment told twice joins its entry.
    b.readAhead.clear();
    final references = <String>{};
    for (var i = start; i < end; i++) {
      final fp = prints[i - start];
      if (b.knownFingerprints.contains(fp) || b.readAhead.containsKey(fp)) {
        continue;
      }
      final reading = _read(b, messages[i]);
      b.readAhead[fp] = reading;
      final ref = reading.reference;
      if (ref != null && ref.isNotEmpty) references.add(ref);
    }
    final byReference = <String, Map<String, int>>{};
    if (references.isNotEmpty) {
      final found = await _r.exec.rawQuery(
        'SELECT e.id AS entry_id, e.account_id AS account_id, '
        'e.to_account_id AS to_account_id, '
        'e.reference AS reference, m.layout AS layout '
        'FROM entries e '
        'INNER JOIN entry_messages em ON em.entry_id = e.id '
        'INNER JOIN messages m ON m.id = em.message_id '
        'WHERE e.deleted_at IS NULL AND e.reference IN '
        '(${List.filled(references.length, '?').join(',')})',
        references.toList(),
      );
      for (final row in found) {
        final entries =
            byReference.putIfAbsent(row['reference'] as String, () => {});
        // The message's account is on one side of its entry or the other.
        for (final side in [row['account_id'], row['to_account_id']]) {
          if (side != null) {
            entries['$side|${row['layout']}'] = row['entry_id'] as int;
          }
        }
      }
    }
    b.entriesByReference = byReference;
  }

  Reading _read(_Batch b, InboxSms sms) => reader.read(
        sender: sms.sender,
        body: sms.body,
        receivedAtMs: sms.receivedAtMs,
        customSendersLower: b.customSendersLower,
        rules: b.parsingRules,
        taughtLayouts: b.taughtLayouts,
      );

  Future<void> _prepare(_Batch b, List<InboxSms> messages) async {
    b.cash = await repos.accounts.ensureCashAccount(reader.primaryPack.currency);

    // Only a ledger that version 1 kept has rows that wait for their inbox
    // message. Any other ledger pays one query for this, once a batch, and
    // it finds nothing.
    b.oldRows.clear();
    if (b.origin == MessageOrigin.inbox) {
      final waiting = await repos.exec.rawQuery(
        'SELECT id, sender, received_at, body FROM messages '
        'WHERE fingerprint GLOB ? ORDER BY id',
        ['$kV1FingerprintMark*'],
      );
      for (final row in waiting) {
        b.oldRows
            .putIfAbsent(
              _oldRowKey(row['sender'] as String, row['received_at'] as int),
              () => <_OldRow>[],
            )
            .add(_OldRow(row['id'] as int, row['body'] as String));
      }
    }

    final askedAccounts = await repos.accounts.listAll(state: AccountState.asked);
    b.customSendersLower =
        askedAccounts.map((a) => a.provider.toLowerCase()).toSet();

    final storedRules = await repos.rules.listAll();
    b.parsingRules = storedRules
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

    final layouts = await repos.layouts.listAll();
    b.taughtLayouts = templateLayoutsFrom(layouts);
    for (final l in layouts) {
      b.layoutRows[layoutKeyOf(l)] = l;
    }

    final heldRows = await repos.exec.rawQuery(
      'SELECT DISTINCT account_id FROM messages '
      'WHERE state = ? AND account_id IS NOT NULL',
      [MessageState.notConfirmed],
    );
    for (final row in heldRows) {
      b.heldAccountIds.add(row['account_id'] as int);
    }
    final reviewRows = await repos.exec.rawQuery(
      'SELECT DISTINCT account_id FROM messages '
      'WHERE state = ? AND account_id IS NOT NULL',
      [MessageState.review],
    );
    for (final row in reviewRows) {
      b.reviewAccountIds.add(row['account_id'] as int);
    }

    // One side of a transfer that still waits for its other side. Only the
    // day before the batch can matter: the two sides join within 30 minutes.
    int? earliest;
    for (final m in messages) {
      if (earliest == null || m.receivedAtMs < earliest) {
        earliest = m.receivedAtMs;
      }
    }
    if (earliest != null) {
      final near = await repos.entries.listActive(
        startMs: earliest - _dayMs,
        kind: EntryKind.move,
      );
      for (final e in near) {
        final out = e.accountId != null && e.toAccountId == null;
        final into = e.accountId == null && e.toAccountId != null;
        if (!out && !into) continue;
        b.recentCandidates.add(TransferCandidate(
          id: e.id!,
          accountId: out ? e.accountId! : e.toAccountId!,
          currency: e.currency,
          kind: e.kind,
          isOutflow: out,
          amountMinor: e.amountMinor,
          feeMinor: e.feeMinor,
          occurredAtMs: e.occurredAt,
        ));
      }

      // And the bank transfers that still wait in Review. They are found
      // again from the stored messages, so a transfer whose other side comes
      // the next time the app opens is still joined.
      final waiting = await repos.exec.query(
        'messages',
        where: 'state = ? AND received_at >= ? AND account_id IS NOT NULL',
        whereArgs: [MessageState.review, earliest - _dayMs],
        orderBy: 'received_at ASC, id ASC',
      );
      for (final raw in waiting) {
        final m = LedgerMessage.fromMap(raw);
        final reading = _read(
          b,
          InboxSms(sender: m.sender, body: m.body, receivedAtMs: m.receivedAt),
        );
        if (reading.result == ParseResult.unsure &&
            reading.direction == FlowDirection.outflow &&
            reading.ask == AskReason.whatFor &&
            reading.amountMinor != null) {
          b.pendingReviewOutflows.add(_PendingReviewTransfer(
            messageId: m.id!,
            accountId: m.accountId!,
            currency: reading.currency ?? reader.primaryPack.currency,
            amountMinor: reading.amountMinor!,
            feeMinor: reading.feeMinor,
            occurredAtMs: m.receivedAt,
            party: reading.party,
            reference: reading.reference,
          ));
        }
      }
    }
  }

  /// Counters for screen 28. Every message read is either stored or not
  /// kept. The booked and review counts cannot be added up for this: two
  /// messages that join into one transfer are both kept.
  Future<void> _saveCounters(_Batch b) async {
    if (!b.countsAsRead) return;
    final read = b.readCount - b.savedRead;
    final ignored = b.ignoredCount - b.savedIgnored;
    if (read == 0 && ignored == 0) return;
    await _r.settings.incrementInt('messages_read', read);
    await _r.settings.incrementInt('messages_kept', read - ignored);
    await _r.settings.incrementInt('messages_not_kept', ignored);
    b.savedRead = b.readCount;
    b.savedIgnored = b.ignoredCount;
  }

  Future<void> _ingestOne(_Batch b, InboxSms sms, {String? from}) async {
    final r = _r;
    final origin = from ?? b.origin;
    final clock = b.clock;
    final fp = _fingerprint(origin, sms);

    if (b.knownFingerprints.contains(fp)) return;
    if (!b.fingerprintsLoaded && await r.messages.existsByFingerprint(fp)) {
      return;
    }
    b.knownFingerprints.add(fp);

    // A message that a ledger kept by version 1 already holds.
    if (b.oldRows.isNotEmpty &&
        origin == MessageOrigin.inbox &&
        await _attachToOldRow(b, sms, fp)) {
      return;
    }

    b.readCount++;

    var reading = b.readAhead.remove(fp) ?? _read(b, sms);

    final isPhoneSender = isPhoneNumberSender(sms.sender);
    bool phoneSpoofKnownLayout = false;

    if (reading.result == ParseResult.ignore) {
      // A phone number sending a message that fits a known provider's
      // incoming layout is held as not confirmed. Anything else is not kept.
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
        b.ignoredCount++;
        return;
      }
    }

    if (reading.result == ParseResult.notice) {
      await r.messages.insert(LedgerMessage(
        fingerprint: fp,
        sender: sms.sender,
        body: sms.body,
        receivedAt: sms.receivedAtMs,
        state: MessageState.notice,
        origin: origin,
        layout: reading.layoutId,
      ));
      if (reading.amountMinor != null && reading.dueAtMs != null) {
        await r.plans.insert(Plan(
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
      b.noticeCount++;
      return;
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
    final accountKey = '$providerName|$mask|$accName';
    if (isUnknownAccount) {
      // The user may have answered "Is this account yours?" for it already.
      final answered = b.answeredAccounts.containsKey(accountKey)
          ? b.answeredAccounts[accountKey]
          : (b.answeredAccounts[accountKey] =
              await r.accounts.getByProviderMask(providerName, mask));
      if (answered != null) {
        if (answered.state == AccountState.notMine ||
            answered.state == AccountState.closed) {
          b.ignoredCount++;
          return;
        }
        if (answered.state == AccountState.active) {
          account = answered;
          reading = reading.copyWith(ask: AskReason.whatFor);
        }
      }
    } else if (b.accountsByKey.containsKey(accountKey)) {
      account = b.accountsByKey[accountKey];
    } else {
      final existingAcc = await r.accounts.getByProviderMask(providerName, mask);
      if (existingAcc != null) {
        account = existingAcc;
      } else {
        // Also match an account by provider and name: one made before its
        // messages came (the demo month, an account added by hand). Such an
        // account has no number of its own yet. Once it has one, a message
        // that prints another number is another account at the same bank.
        final allAccs = await r.accounts.listAll();
        final printsNumber = reading.accountMask != null;
        final byName = allAccs.where((a) {
          if (reading.subAccountName != null) {
            return a.name.toLowerCase() == accName.toLowerCase();
          }
          final same = a.provider.toLowerCase() == providerName.toLowerCase() ||
              a.name.toLowerCase() == accName.toLowerCase();
          if (!same) return false;
          final noNumberYet = a.mask.toLowerCase() == a.provider.toLowerCase() ||
              a.mask.toLowerCase() == a.name.toLowerCase();
          return noNumberYet || !printsNumber;
        });
        if (byName.isNotEmpty) {
          account = byName.first;
          if (reading.subAccountName == null &&
              printsNumber &&
              account.mask != mask &&
              await r.accounts.getByProviderMask(account.provider, mask) ==
                  null) {
            // Keep the number the bank prints for it.
            await r.exec.update(
              'accounts',
              {'mask': mask},
              where: 'id = ?',
              whereArgs: [account.id],
            );
            account = account.copyWith(mask: mask);
          }
        } else {
          account = await r.accounts.upsert(Account(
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
      b.accountsByKey[accountKey] = account;
    }

    // The user said this account is not theirs, or that it is closed. Its
    // messages are read and not kept.
    if (account != null &&
        (account.state == AccountState.notMine ||
            account.state == AccountState.closed)) {
      b.ignoredCount++;
      return;
    }

    final isUnsure = reading.result == ParseResult.unsure;
    final isMoney = reading.result == ParseResult.money;
    final senderIsPhone = phoneSpoofKnownLayout || isPhoneSender;
    final nobodyVouches =
        origin == MessageOrigin.pasted || origin == MessageOrigin.shared;

    // A layout that is still proving reads the message in full, and the
    // message waits in Review with "Is this right?" until the layout has
    // proved itself on this phone.
    final layoutRow =
        isMoney && !senderIsPhone ? await _layoutRow(b, reading) : null;
    final proving = layoutRow != null && layoutRow.state == LayoutState.proving;

    Future<int> store(String state) {
      if (state == MessageState.review && account?.id != null) {
        b.reviewAccountIds.add(account!.id!);
      }
      return r.messages.insert(LedgerMessage(
        fingerprint: fp,
        sender: sms.sender,
        body: sms.body,
        receivedAt: sms.receivedAtMs,
        state: state,
        origin: origin,
        layout: reading.layoutId,
        statedBalanceMinor: reading.balanceMinor,
        accountId: account?.id,
      ));
    }
    if (account != null && reading.balanceMinor != null) {
      b.noAnchorAccountIds.remove(account.id);
    }

    // The other side of a transfer that is already in the ledger.
    if (!proving &&
        account != null &&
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
        existing: b.recentCandidates,
      );

      if (pair.decision == PairDecision.autoJoin && pair.candidate != null) {
        final targetId = pair.candidate!.id;
        final targetEntry = await r.entries.getById(targetId);
        if (targetEntry != null) {
          final msgId = await store(MessageState.booked);
          final targetAccountId =
              targetEntry.accountId ?? targetEntry.toAccountId;
          final fromAccId = isOutflow ? account.id! : targetAccountId;
          final toAccId = isOutflow ? targetAccountId : account.id!;
          final fee = reading.feeMinor > targetEntry.feeMinor
              ? reading.feeMinor
              : targetEntry.feeMinor;
          await r.entries.updateFields(
            targetId,
            kind: EntryKind.move,
            accountId: fromAccId,
            toAccountId: toAccId,
            feeMinor: fee,
            updatedAt: clock,
          );
          await r.messages.linkToEntry(targetId, msgId);
          b.forgetHistory();
          // A review message of the entry it joined is answered by this.
          for (final m in await r.messages.forEntry(targetId)) {
            if (m.state == MessageState.review) {
              await r.messages.updateState(m.id!, MessageState.booked);
              if (b.reviewCount > 0) b.reviewCount--;
            }
          }
          b.recentCandidates.removeWhere((c) => c.id == targetId);
          b.joinedTransfers++;
          b.bookedCount++;
          return;
        }
      }
    }

    if (isUnsure) {
      final msgId = await store(MessageState.review);

      // An unsure bank transfer out is not counted until it is answered,
      // unless the money arrives in another of the user's accounts within
      // 30 minutes. Remember it for that.
      if (account != null &&
          reading.amountMinor != null &&
          reading.direction == FlowDirection.outflow &&
          reading.ask == AskReason.whatFor) {
        b.pendingReviewOutflows.add(_PendingReviewTransfer(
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
      b.reviewCount++;
      return;
    }

    // Money arriving that matches a bank transfer waiting in Review.
    if (!proving &&
        account != null &&
        reading.kind == EntryKind.move &&
        reading.direction == FlowDirection.inflow &&
        reading.amountMinor != null) {
      final match = _findPendingReviewOutflow(
        b,
        toAccountId: account.id!,
        currency: currency,
        amountMinor: reading.amountMinor!,
        receivedAtMs: sms.receivedAtMs,
      );
      if (match != null) {
        b.pendingReviewOutflows.remove(match);
        final msgId = await store(MessageState.booked);
        await r.messages.updateState(match.messageId, MessageState.booked);
        if (b.reviewCount > 0) b.reviewCount--;
        await r.entries.insert(
          LedgerEntry(
            kind: EntryKind.move,
            amountMinor: match.amountMinor,
            feeMinor: match.feeMinor + reading.feeMinor,
            currency: currency,
            accountId: match.accountId,
            toAccountId: account.id,
            // The demo month names its own-account moves this way.
            party: '$kOwnPartyPrefix${account.name}',
            occurredAt: match.occurredAtMs,
            reference: reading.reference ?? match.reference,
            source: EntrySource.sms,
            createdAt: clock,
            updatedAt: clock,
          ),
          messageIds: [match.messageId, msgId],
        );
        b.forgetHistory();
        b.joinedTransfers++;
        b.bookedCount++;
        return;
      }
    }

    // Where this message stands against the last printed balance.
    _Chain? chain;
    int delta = 0;
    bool? agreement;
    final needsChain = account != null &&
        reading.amountMinor != null &&
        (proving ||
            nobodyVouches ||
            reading.direction == FlowDirection.inflow);
    if (needsChain) {
      chain = await _chain(b, account, beforeMs: sms.receivedAtMs);
      delta = _readingDelta(b, reading, account);
      agreement = _agreement(chain, reading, account, delta);
    }

    // Not confirmed: money in from a phone number, or with a balance that
    // does not follow on an account whose balances have added up so far.
    if (chain != null &&
        account != null &&
        reading.direction == FlowDirection.inflow) {
      NotConfirmedEvaluation evaluate(bool hasOpenGap) =>
          NotConfirmedEngine.evaluateIncoming(
            senderIsPhoneNumber: senderIsPhone,
            amountMinor: reading.amountMinor!,
            feeMinor: reading.feeMinor,
            printsMinor: reading.balanceMinor,
            lastStatedMinor: chain!.anchorBalanceMinor,
            countedSinceMinor: chain.countedSinceMinor,
            accountHasOpenGap: hasOpenGap,
            balanceStepMinor: account!.balanceStepMinor,
          );
      var eval = evaluate(false);
      if (!eval.booked &&
          eval.reasons.contains(NotConfirmedReason.balanceDoesNotFollow) &&
          await _hasOpenGap(b, account, beforeMs: sms.receivedAtMs)) {
        // Where messages already go missing, the difference is a gap.
        eval = evaluate(true);
      }
      var hold = !eval.booked;
      if (!hold && nobodyVouches && agreement != true) {
        // Nobody vouches for pasted or shared text. Money in is counted
        // only when its balance follows or it closes a gap.
        hold = !await _closesGap(
          account,
          atMs: sms.receivedAtMs,
          deltaMinor: delta,
        );
      }
      if (hold) {
        await store(MessageState.notConfirmed);
        b.heldAccountIds.add(account.id!);
        if (proving && agreement == false) {
          await _recordProving(b, layoutRow, agreed: false);
        }
        b.reviewCount++;
        b.notConfirmedCount++;
        return;
      }
    }

    // Pasted or shared money out that does not fit the balance goes to
    // Review, with everything filled in.
    if (nobodyVouches &&
        isMoney &&
        account != null &&
        reading.direction == FlowDirection.outflow &&
        agreement == false &&
        !await _closesGap(account, atMs: sms.receivedAtMs, deltaMinor: delta)) {
      await store(MessageState.review);
      b.reviewCount++;
      b.waitingCount++;
      return;
    }

    if (proving) {
      final next = await _recordProving(b, layoutRow, agreed: agreement);
      if (next.state == LayoutState.proving) {
        final msgId = await store(MessageState.review);
        b.waitingIds.add(msgId);
        b.reviewCount++;
        b.waitingCount++;
        return;
      }
      // Proved by this message. What waited and agreed is counted at once.
      await _releaseWaiting(b, next);
    }

    final msgId = await store(MessageState.booked);
    await _bookReading(
      b,
      messageId: msgId,
      reading: reading,
      account: account,
      receivedAtMs: sms.receivedAtMs,
      senderIsPhone: isPhoneSender,
    );
    b.bookedCount++;
  }

  // ---------------------------------------------------------------------
  // Rows kept from version 1
  // ---------------------------------------------------------------------

  /// The entry a ledger kept by version 1 has for a message, where the
  /// update left it as version 1 had it. Null for any other message.
  Future<int?> keptRowOf(int messageId) async {
    final rows = await repos.exec.rawQuery(
      'SELECT e.id AS id FROM entries e '
      'INNER JOIN entry_messages em ON em.entry_id = e.id '
      'WHERE em.message_id = ? AND e.source = ? '
      'AND e.deleted_at IS NULL AND e.parent_id IS NULL '
      'ORDER BY e.id LIMIT 1',
      [messageId, EntrySource.old],
    );
    return rows.isEmpty ? null : rows.first['id'] as int;
  }

  /// `03`, "Moving version 1 data", step 6: an inbox message that matches
  /// an old row by sender, date and time attaches to that row instead of
  /// making a new one. Version 1 kept the time to the second.
  ///
  /// The row then holds the message as the inbox has it, with the
  /// fingerprint `03` gives, so the next scan knows it at once.
  Future<bool> _attachToOldRow(_Batch b, InboxSms sms, String fp) async {
    final r = _r;
    final second = sms.receivedAtMs - sms.receivedAtMs % 1000;
    final rows = b.oldRows[_oldRowKey(sms.sender, second)];
    if (rows == null || rows.isEmpty) return false;

    // The row that holds this very message. Failing that, a row whose
    // body an edit in version 1 erased (fault 1 in `01`).
    var at = rows.indexWhere((row) => row.body == sms.body);
    if (at < 0) at = rows.indexWhere((row) => row.body.isEmpty);
    if (at < 0) return false;
    final found = rows.removeAt(at);

    final links = await r.exec.query(
      'entry_messages',
      columns: ['entry_id'],
      where: 'message_id = ?',
      whereArgs: [found.messageId],
      orderBy: 'entry_id ASC',
      limit: 1,
    );
    final entryId = links.isEmpty ? null : links.first['entry_id'] as int;
    final lostBody = found.body.isEmpty;
    await r.exec.update(
      'messages',
      {
        'fingerprint': fp,
        'received_at': sms.receivedAtMs,
        // A body that "Clear deleted" removed stays removed.
        if (lostBody && entryId != null) 'body': sms.body,
      },
      where: 'id = ?',
      whereArgs: [found.messageId],
    );
    if (lostBody && entryId != null) {
      await _placeOldRow(
        b,
        messageId: found.messageId,
        entryId: entryId,
        sms: sms,
      );
    }
    b.forgetHistory();
    return true;
  }

  static String _oldRowKey(String sender, int secondMs) => '$sender|$secondMs';

  /// An edited row from version 1 has its message again. Version 1 had put
  /// it on no account, so the update put it on cash. Where the message's
  /// amount and direction are the row's, the row goes to the account the
  /// message speaks of, and the message keeps its balance. Everything the
  /// user wrote on the row stays.
  Future<void> _placeOldRow(
    _Batch b, {
    required int messageId,
    required int entryId,
    required InboxSms sms,
  }) async {
    final r = _r;
    final entry = await r.entries.getById(entryId);
    if (entry == null || entry.source != EntrySource.old) return;
    if (entry.accountId != b.cash.id || entry.toAccountId != null) return;

    final reading = _read(b, sms);
    if (reading.result != ParseResult.money &&
        reading.result != ParseResult.unsure) {
      return;
    }
    if (reading.provider == null ||
        reading.amountMinor != entry.amountMinor ||
        reading.direction == null ||
        reading.ask == AskReason.whoseAccount) {
      return;
    }
    final cameIn = entry.kind == EntryKind.income;
    if (cameIn != (reading.direction == FlowDirection.inflow)) return;

    final providerName = reading.provider!;
    final mask = reading.subAccountName ?? reading.accountMask ?? providerName;
    final name = reading.subAccountName ?? reading.accountName ?? providerName;
    var account = await r.accounts.getByProviderMask(providerName, mask);
    if (account == null && reading.subAccountName == null) {
      for (final a in await r.accounts.listAll()) {
        if (a.type != AccountType.cash &&
            a.provider.toLowerCase() == providerName.toLowerCase()) {
          account = a;
          break;
        }
      }
    }
    account ??= await r.accounts.upsert(Account(
      provider: providerName,
      mask: mask,
      name: name,
      type: reading.accountType ?? AccountType.bank,
      currency: reading.currency ?? reader.primaryPack.currency,
      state: AccountState.active,
      purse: reading.subAccountPurse ?? Purse.personal,
      balanceStepMinor: reading.balanceStepMinor,
    ));
    if (account.state != AccountState.active) return;

    await r.exec.update(
      'entries',
      {'account_id': account.id, 'purse': account.purse, 'updated_at': b.clock},
      where: 'id = ?',
      whereArgs: [entryId],
    );
    await r.exec.update(
      'messages',
      {
        'account_id': account.id,
        'layout': reading.layoutId,
        'stated_balance_minor': reading.balanceMinor,
      },
      where: 'id = ?',
      whereArgs: [messageId],
    );
  }

  // ---------------------------------------------------------------------
  // Counting a reading
  // ---------------------------------------------------------------------

  /// Makes the entry for [reading], whose message [messageId] is already
  /// stored as booked. A second message about a payment that is already in
  /// the ledger joins that entry and makes no new one.
  Future<int> _bookReading(
    _Batch b, {
    required int messageId,
    required Reading reading,
    required Account? account,
    required int receivedAtMs,
    bool senderIsPhone = false,
  }) async {
    final r = _r;
    final clock = b.clock;
    final currency = reading.currency ?? reader.primaryPack.currency;

    // The same payment twice: same account, same reference, same layout.
    final reference = reading.reference;
    final referenceKey = '${account?.id}|${reading.layoutId}';
    if (account != null && reference != null && reference.isNotEmpty) {
      int? existingEntryId;
      final known = b.entriesByReference;
      if (known != null) {
        existingEntryId = known[reference]?[referenceKey];
      } else {
        final dupRows = await r.exec.rawQuery('''
          SELECT e.id AS entry_id, m.layout AS msg_layout
          FROM entries e
          INNER JOIN entry_messages em ON em.entry_id = e.id
          INNER JOIN messages m ON m.id = em.message_id
          WHERE (e.account_id = ? OR e.to_account_id = ?)
            AND e.reference = ? AND e.deleted_at IS NULL AND m.id != ?
        ''', [account.id, account.id, reference, messageId]);
        for (final row in dupRows) {
          if ((row['msg_layout'] as String?) == reading.layoutId) {
            existingEntryId = row['entry_id'] as int;
            break;
          }
        }
      }
      if (existingEntryId != null) {
        await r.messages.linkToEntry(existingEntryId, messageId);
        return existingEntryId;
      }
    }

    // A fee that arrives as its own message is the charge of the transfer
    // just before it on the same account.
    if (reading.kind == _chargeKind && account != null) {
      final rows = await r.exec.query(
        'entries',
        where: 'account_id = ? AND occurred_at <= ? AND occurred_at >= ? '
            "AND kind IN (?, ?) AND (category IS NULL OR category != ?) "
            'AND deleted_at IS NULL',
        whereArgs: [
          account.id,
          receivedAtMs,
          receivedAtMs - 2 * 60 * 1000,
          EntryKind.move,
          EntryKind.spend,
          _chargesCategory,
        ],
        orderBy: 'occurred_at DESC, id DESC',
        limit: 1,
      );
      if (rows.isNotEmpty) {
        final transfer = LedgerEntry.fromMap(rows.first);
        await r.entries.updateFields(
          transfer.id!,
          feeMinor: transfer.feeMinor + (reading.amountMinor ?? 0),
          updatedAt: clock,
        );
        await r.messages.linkToEntry(transfer.id!, messageId);
        b.forgetHistory();
        return transfer.id!;
      }
    }

    final placed = _place(b, reading, account);
    int? fromAccountId = placed.fromId;
    int? toAccountId = placed.toId;
    if (placed.needsSecondAccount) {
      if (reading.secondaryAccountName != null &&
          reading.secondaryAccountType != null) {
        toAccountId = (await _ensureSubAccount(
          name: reading.secondaryAccountName!,
          type: reading.secondaryAccountType!,
          currency: currency,
        ))
            .id;
      } else if (reading.kind == EntryKind.borrowed) {
        toAccountId = (await _ensureSubAccount(
          name: reading.fromProvider!,
          type: AccountType.credit,
          currency: currency,
        ))
            .id;
      } else {
        toAccountId = (await _ensureSubAccount(
          name: reading.toProvider!,
          type: AccountType.credit,
          currency: currency,
        ))
            .id;
      }
    }

    final isCharge = reading.kind == _chargeKind;
    final category = isCharge
        ? _chargesCategory
        : reading.categoryHint ??
            (reading.party != null
                ? reader.primaryPack.categoryForParty(reading.party!)
                : null);

    final entry = LedgerEntry(
      kind: isCharge ? EntryKind.spend : (reading.kind ?? EntryKind.spend),
      amountMinor: reading.amountMinor ?? 0,
      feeMinor: reading.feeMinor,
      currency: currency,
      accountId: fromAccountId,
      toAccountId: toAccountId,
      party: reading.party,
      personId: reading.personId,
      category: category,
      occurredAt: receivedAtMs,
      reference: reading.reference,
      source: EntrySource.sms,
      purse: account?.purse ?? Purse.personal,
      createdAt: clock,
      updatedAt: clock,
    );
    final entryId = await r.entries.insert(entry, messageIds: [messageId]);
    if (account != null && reference != null && reference.isNotEmpty) {
      b.entriesByReference
          ?.putIfAbsent(reference, () => {})[referenceKey] = entryId;
    }

    if (reading.kind == EntryKind.move &&
        !reading.isToCash &&
        !reading.isFromCash &&
        account != null) {
      b.recentCandidates.add(TransferCandidate(
        id: entryId,
        accountId: account.id!,
        currency: currency,
        kind: EntryKind.move,
        isOutflow: reading.direction == FlowDirection.outflow,
        amountMinor: reading.amountMinor ?? 0,
        feeMinor: reading.feeMinor,
        occurredAtMs: receivedAtMs,
      ));
    }

    // A message held as not confirmed on this account is settled by the
    // next balance from the real sender.
    if (!senderIsPhone &&
        account != null &&
        reading.balanceMinor != null &&
        b.heldAccountIds.contains(account.id)) {
      await _settleHeldMessagesForAccount(
        b,
        account: account,
        nextBalanceMinor: reading.balanceMinor!,
        nextReceivedAtMs: receivedAtMs,
      );
    }

    await _raiseQuestions(b, entry.copyWith(id: entryId));
    return entryId;
  }

  static const String _chargeKind = 'charge';
  static const String _chargesCategory = 'Charges';

  /// Which side of the entry the message's own account is on.
  _Placement _place(_Batch b, Reading reading, Account? account) {
    final own = account?.id;
    if (reading.isToCash) {
      return _Placement(fromId: own, toId: b.cash.id);
    }
    if (reading.isFromCash) {
      return _Placement(fromId: b.cash.id, toId: own);
    }
    if (reading.secondaryAccountName != null &&
        reading.secondaryAccountType != null) {
      return _Placement(fromId: own, needsSecondAccount: true);
    }
    if (reading.kind == EntryKind.borrowed && reading.fromProvider != null) {
      return _Placement(fromId: own, needsSecondAccount: true);
    }
    if (reading.kind == EntryKind.repaid && reading.toProvider != null) {
      return _Placement(fromId: own, needsSecondAccount: true);
    }
    if (reading.kind == EntryKind.move &&
        reading.direction == FlowDirection.inflow) {
      // Money that came in from the user's own account elsewhere, whose
      // other side has not been seen. The account is where it arrived.
      return _Placement(toId: own);
    }
    return _Placement(fromId: own);
  }

  /// What counting [reading] would change on its own account.
  int _readingDelta(_Batch b, Reading reading, Account account) {
    final placed = _place(b, reading, account);
    return entryDeltaForAccount(
      EntryRecord(
        id: -1,
        kind: reading.kind == _chargeKind
            ? EntryKind.spend
            : (reading.kind ?? EntryKind.spend),
        amountMinor: reading.amountMinor ?? 0,
        feeMinor: reading.feeMinor,
        currency: reading.currency ?? account.currency,
        accountId: placed.fromId,
        toAccountId: placed.needsSecondAccount ? -1 : placed.toId,
        occurredAtMs: 0,
        source: EntrySource.sms,
      ),
      account.id!,
      accountType: account.type,
    );
  }

  Future<Account> _ensureSubAccount({
    required String name,
    required String type,
    required String currency,
  }) async {
    final allAccs = await _r.accounts.listAll();
    final match = allAccs.where(
      (a) => a.name.toLowerCase() == name.toLowerCase(),
    );
    if (match.isNotEmpty) return match.first;
    return _r.accounts.upsert(Account(
      provider: name,
      mask: name,
      name: name,
      type: type,
      currency: currency,
      state: AccountState.active,
    ));
  }

  // ---------------------------------------------------------------------
  // Proving
  // ---------------------------------------------------------------------

  /// The stored row of the layout that read [reading]. A pack layout gets its
  /// row the first time it reads a message: tested for a tested pack,
  /// proving for the others.
  Future<StoredLayout?> _layoutRow(_Batch b, Reading reading) async {
    final id = reading.layoutId;
    if (id == null || id.isEmpty) return null;
    final known = b.layoutRows[id];
    if (known != null) return known;
    if (id.startsWith('taught:')) return null;

    final cut = id.indexOf('_');
    if (cut <= 0) return null;
    final packId = id.substring(0, cut);
    final packs = PackRegistry.all.where((p) => p.id == packId);
    if (packs.isEmpty) return null;
    final pack = packs.first;
    if (pack.trust == PackTrust.learning) return null;

    final row = StoredLayout(
      country: pack.id,
      provider: reading.provider ?? '',
      sender: '',
      template: id,
      kind: reading.kind ?? '',
      direction: reading.direction == FlowDirection.inflow ? 'in' : 'out',
      origin: LayoutOrigin.pack,
      state: pack.trust == PackTrust.tested
          ? LayoutState.tested
          : LayoutState.proving,
      createdAt: b.clock,
    );
    final rowId = await _r.layouts.insert(row);
    final saved = StoredLayout.fromMap({...row.toMap(), 'id': rowId});
    b.layoutRows[id] = saved;
    return saved;
  }

  /// Moves a proving layout's count on: [agreed] true adds one, false
  /// starts again, null leaves it. Returns the row as it is now.
  Future<StoredLayout> _recordProving(
    _Batch b,
    StoredLayout row, {
    required bool? agreed,
  }) async {
    var state = LayoutProvingState(state: row.state, agreedInARow: row.agreed);
    if (agreed == true) {
      state = LayoutProvingEngine.recordAgreement(state);
    } else if (agreed == false) {
      state = LayoutProvingEngine.recordDisagreementOrCorrection(state);
    }
    if (state.state == row.state && state.agreedInARow == row.agreed) {
      return row;
    }
    await _r.layouts.updateState(
      row.id!,
      state: state.state,
      agreed: state.agreedInARow,
    );
    final next = StoredLayout.fromMap({
      ...row.toMap(),
      'state': state.state,
      'agreed': state.agreedInARow,
    });
    b.layoutRows[layoutKeyOf(next)] = next;
    return next;
  }

  /// Counts the messages of a layout that has just proved itself, for those
  /// whose printed balance agreed. The others keep their question.
  Future<void> _releaseWaiting(_Batch b, StoredLayout row) async {
    final r = _r;
    final rows = await r.exec.query(
      'messages',
      // A message beside a row kept from version 1 has its entry already.
      where: 'state = ? AND layout = ? '
          'AND id NOT IN (SELECT message_id FROM entry_messages)',
      whereArgs: [MessageState.review, layoutKeyOf(row)],
      orderBy: 'received_at ASC, id ASC',
    );
    for (final raw in rows) {
      final m = LedgerMessage.fromMap(raw);
      if (m.accountId == null) continue;
      final reading = _waitingReading(b, m);
      if (reading == null) continue;
      final account = await r.accounts.getById(m.accountId!);
      if (account == null) continue;
      final chain = await _chain(
        b,
        account,
        beforeMs: m.receivedAt,
        beforeId: m.id,
      );
      final delta = _readingDelta(b, reading, account);
      if (_agreement(chain, reading, account, delta) != true) continue;

      await r.messages.updateState(m.id!, MessageState.booked);
      b.waitingCache.remove(m.id);
      await _bookReading(
        b,
        messageId: m.id!,
        reading: reading,
        account: account,
        receivedAtMs: m.receivedAt,
      );
      b.bookedCount++;
      if (b.waitingIds.remove(m.id)) {
        if (b.reviewCount > 0) b.reviewCount--;
        if (b.waitingCount > 0) b.waitingCount--;
      }
    }
  }

  /// The reading of a stored message that waits with every answer filled
  /// in, or null when the message is an unsure one with a question of its
  /// own.
  Reading? _waitingReading(_Batch b, LedgerMessage m) {
    if (b.waitingCache.containsKey(m.id)) return b.waitingCache[m.id];
    final reading = _storedReading(b, m);
    final waiting =
        reading.result == ParseResult.money && reading.amountMinor != null
            ? reading
            : null;
    if (m.id != null) b.waitingCache[m.id!] = waiting;
    return waiting;
  }

  /// A stored message read again, whatever it reads as.
  Reading _storedReading(_Batch b, LedgerMessage m) {
    var reading = reader.read(
      sender: m.sender,
      body: m.body,
      receivedAtMs: m.receivedAt,
      customSendersLower: b.customSendersLower,
      rules: b.parsingRules,
      taughtLayouts: b.taughtLayouts,
    );
    // Text that came with no sender, or from a phone number that copies a
    // provider's wording, is read by its body alone.
    if (reading.result != ParseResult.money &&
        (m.origin != MessageOrigin.inbox || isPhoneNumberSender(m.sender))) {
      reading = reader.readBodyWithoutSender(
            body: m.body,
            receivedAtMs: m.receivedAt,
          ) ??
          reading;
    }
    // The account is known by now: only what the money was for is open.
    if (reading.ask == AskReason.whoseAccount && m.accountId != null) {
      reading = reading.copyWith(ask: AskReason.whatFor);
    }
    return reading;
  }

  /// Whether the balance [reading] prints follows from the chain. Null when
  /// it prints none, or there is no earlier balance to compare with.
  bool? _agreement(_Chain chain, Reading reading, Account account, int delta) {
    final prints = reading.balanceMinor;
    final last = chain.anchorBalanceMinor;
    if (prints == null || last == null) return null;
    final expected = last + chain.countedSinceMinor + delta;
    final step = math.max(account.balanceStepMinor, reading.balanceStepMinor);
    final diff = (expected - prints).abs();
    return step > 1 ? diff < step : diff == 0;
  }

  /// The last printed balance on [account] at or before a time, and what has
  /// been counted on the account since. A message that waits for "Is this
  /// right?" is part of the chain as if it were counted.
  Future<_Chain> _chain(
    _Batch b,
    Account account, {
    required int beforeMs,
    int? beforeId,
  }) async {
    final r = _r;
    final accountId = account.id!;
    if (beforeId == null && b.noAnchorAccountIds.contains(accountId)) {
      return const _Chain();
    }

    LedgerMessage? anchor;
    // What the waiting messages with no balance of their own would change,
    // with the time of each.
    final waitingDeltas = <(int, int)>[];
    if (beforeId == null && !b.reviewAccountIds.contains(accountId)) {
      // Nothing waits on this account: the last counted balance is the one.
      final rows = await r.exec.query(
        'messages',
        where: 'account_id = ? AND received_at <= ? '
            'AND stated_balance_minor IS NOT NULL AND state = ?',
        whereArgs: [accountId, beforeMs, MessageState.booked],
        orderBy: 'received_at DESC, id DESC',
        limit: 1,
      );
      if (rows.isNotEmpty) anchor = LedgerMessage.fromMap(rows.first);
    } else {
      const page = 20;
      var offset = 0;
      scan:
      while (true) {
        final rows = await r.exec.query(
          'messages',
          where: beforeId == null
              ? 'account_id = ? AND received_at <= ? '
                  'AND (stated_balance_minor IS NOT NULL OR state = ?) '
                  'AND state IN (?, ?)'
              : 'account_id = ? AND (received_at < ? OR '
                  '(received_at = ? AND id < ?)) '
                  'AND (stated_balance_minor IS NOT NULL OR state = ?) '
                  'AND state IN (?, ?)',
          whereArgs: beforeId == null
              ? [
                  accountId,
                  beforeMs,
                  MessageState.review,
                  MessageState.booked,
                  MessageState.review,
                ]
              : [
                  accountId,
                  beforeMs,
                  beforeMs,
                  beforeId,
                  MessageState.review,
                  MessageState.booked,
                  MessageState.review,
                ],
          orderBy: 'received_at DESC, id DESC',
          limit: page,
          offset: offset,
        );
        for (final raw in rows) {
          final m = LedgerMessage.fromMap(raw);
          if (m.state == MessageState.booked) {
            if (m.statedBalanceMinor == null) continue;
            anchor = m;
            break scan;
          }
          final waiting = _waitingReading(b, m);
          if (waiting == null) continue;
          if (m.statedBalanceMinor != null) {
            anchor = m;
            break scan;
          }
          waitingDeltas.add((m.receivedAt, _readingDelta(b, waiting, account)));
        }
        if (rows.length < page) break;
        offset += page;
      }
    }

    if (anchor == null) {
      if (beforeId == null && waitingDeltas.isEmpty) {
        b.noAnchorAccountIds.add(accountId);
      }
      return const _Chain();
    }

    // A printed balance already holds everything that happened in the same
    // minute, so only what came after it is added. The entries below follow
    // the same rule.
    int waitingDelta = 0;
    for (final (at, delta) in waitingDeltas) {
      if (at > anchor.receivedAt) waitingDelta += delta;
    }

    // What was counted after the anchor. The anchor's own entry is already
    // in its balance.
    final entryRows = await r.exec.rawQuery(
      'SELECT * FROM entries WHERE (account_id = ? OR to_account_id = ?) '
      'AND occurred_at > ? AND occurred_at <= ? '
      'AND ${EntryRepository.activeLeafWhere} '
      'AND id NOT IN '
      '(SELECT entry_id FROM entry_messages WHERE message_id = ?)',
      [accountId, accountId, anchor.receivedAt, beforeMs, anchor.id],
    );
    int counted = 0;
    for (final raw in entryRows) {
      counted += entryDeltaForAccount(
        _record(LedgerEntry.fromMap(raw)),
        accountId,
        accountType: account.type,
      );
    }

    return _Chain(
      anchorBalanceMinor: anchor.statedBalanceMinor,
      anchorAtMs: anchor.receivedAt,
      countedSinceMinor: counted + waitingDelta,
    );
  }

  static EntryRecord _record(LedgerEntry e) => EntryRecord(
        id: e.id ?? -1,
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

  // ---------------------------------------------------------------------
  // Gaps
  // ---------------------------------------------------------------------

  Future<List<ComputedCheck>> _checksFor(
    Account account, {
    int? beforeMs,
  }) async {
    final r = _r;
    final accMsgs = (await r.messages.listForAccount(
      account.id!,
      withBalanceOnly: true,
    ))
        .where((m) => beforeMs == null || m.receivedAt <= beforeMs)
        .toList();
    if (accMsgs.length < 2) return const [];

    final allEntries = await r.entries.listActive(accountId: account.id);
    final linkRows = await r.exec.query('entry_messages');
    final entryIdsByMsg = <int, Set<int>>{};
    for (final row in linkRows) {
      entryIdsByMsg
          .putIfAbsent(row['message_id'] as int, () => <int>{})
          .add(row['entry_id'] as int);
    }
    return BalanceCheckEngine.checkAccount(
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
      allEntries: allEntries.map(_record).toList(),
      allMessages: accMsgs
          .map((m) => BalanceMessageRecord(
                id: m.id!,
                accountId: m.accountId!,
                receivedAtMs: m.receivedAt,
                statedBalanceMinor: m.statedBalanceMinor!,
                state: m.state,
              ))
          .toList(),
      entryIdsByMessage: entryIdsByMsg,
    );
  }

  /// Whether the account already has a gap that nothing explains. Worked
  /// out only when a balance does not follow, because it reads the whole
  /// account.
  Future<bool> _hasOpenGap(
    _Batch b,
    Account account, {
    required int beforeMs,
  }) async {
    if (b.openGapAccountIds.contains(account.id)) return true;
    final checks = await _checksFor(account, beforeMs: beforeMs);
    final open = checks.any((c) => c.state == CheckState.open);
    if (open) b.openGapAccountIds.add(account.id!);
    return open;
  }

  /// Whether an entry of [deltaMinor] at [atMs] is exactly what an open gap
  /// on the account is missing.
  Future<bool> _closesGap(
    Account account, {
    required int atMs,
    required int deltaMinor,
  }) async {
    final checks = await _checksFor(account);
    return checks.any((c) =>
        c.state == CheckState.open &&
        c.fromAtMs <= atMs &&
        atMs <= c.toAtMs &&
        c.gapMinor == -deltaMinor);
  }

  // ---------------------------------------------------------------------
  // Not confirmed
  // ---------------------------------------------------------------------

  Future<void> _settleHeldMessagesForAccount(
    _Batch b, {
    required Account account,
    required int nextBalanceMinor,
    required int nextReceivedAtMs,
  }) async {
    final r = _r;
    final clock = b.clock;
    final heldRows = await r.exec.query(
      'messages',
      where: 'account_id = ? AND state = ?',
      whereArgs: [account.id, MessageState.notConfirmed],
      orderBy: 'received_at ASC, id ASC',
    );
    final allHeld = heldRows.map(LedgerMessage.fromMap).toList();
    if (allHeld.isEmpty) {
      b.heldAccountIds.remove(account.id);
      return;
    }
    final heldMsgs =
        allHeld.where((m) => m.receivedAt <= nextReceivedAtMs).toList();
    if (heldMsgs.isEmpty) return;
    b.forgetHistory();

    for (final held in heldMsgs) {
      // The last counted balance before the held message.
      final anchorRows = await r.exec.query(
        'messages',
        where: 'account_id = ? AND state = ? '
            'AND stated_balance_minor IS NOT NULL '
            'AND received_at <= ? AND received_at < ?',
        whereArgs: [
          account.id,
          MessageState.booked,
          held.receivedAt,
          nextReceivedAtMs,
        ],
        orderBy: 'received_at DESC, id DESC',
        limit: 1,
      );
      if (anchorRows.isEmpty) continue;
      final anchor = LedgerMessage.fromMap(anchorRows.first);
      final linkRows = await r.exec.query(
        'entry_messages',
        columns: ['entry_id'],
        where: 'message_id = ?',
        whereArgs: [anchor.id],
      );
      final anchorLinked = {
        for (final row in linkRows) row['entry_id'] as int,
      };

      final heldReading = reader.readBodyWithoutSender(
        body: held.body,
        receivedAtMs: held.receivedAt,
      );
      if (heldReading == null || heldReading.amountMinor == null) continue;

      final entryRows = await r.exec.query(
        'entries',
        where: '(account_id = ? OR to_account_id = ?) '
            'AND occurred_at > ? AND occurred_at <= ? '
            'AND ${EntryRepository.activeLeafWhere}',
        whereArgs: [
          account.id,
          account.id,
          anchor.receivedAt,
          nextReceivedAtMs,
        ],
      );
      int countedSince = 0;
      for (final raw in entryRows) {
        final e = LedgerEntry.fromMap(raw);
        if (anchorLinked.contains(e.id)) continue;
        countedSince += entryDeltaForAccount(
          _record(e),
          account.id!,
          accountType: account.type,
        );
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
        await r.messages.updateState(held.id!, MessageState.notCounted);
      } else if (decision.outcome == SettlementOutcome.came ||
          decision.outcome == SettlementOutcome.wasRealWithPriorGap) {
        // When the money came, the balance the held message printed was
        // wrong, so it is dropped and no gap opens. When the message was
        // real and something before it is missing, its balance is kept, and
        // the check opens the gap before it.
        if (decision.outcome == SettlementOutcome.came) {
          await r.exec.update(
            'messages',
            {'state': MessageState.booked, 'stated_balance_minor': null},
            where: 'id = ?',
            whereArgs: [held.id],
          );
        } else {
          await r.messages.updateState(held.id!, MessageState.booked);
        }
        await r.entries.insert(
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

  _PendingReviewTransfer? _findPendingReviewOutflow(
    _Batch b, {
    required int toAccountId,
    required String currency,
    required int amountMinor,
    required int receivedAtMs,
  }) {
    const thirtyMinMs = 30 * 60 * 1000;
    final matches = b.pendingReviewOutflows.where((p) {
      if (p.accountId == toAccountId) return false;
      if (p.currency != currency) return false;
      final diff = p.amountMinor - amountMinor;
      if (diff != 0 && !(p.feeMinor > 0 && diff == p.feeMinor)) return false;
      return (receivedAtMs - p.occurredAtMs).abs() <= thirtyMinMs;
    }).toList();
    return matches.length == 1 ? matches.first : null;
  }

  // ---------------------------------------------------------------------
  // Worth a look
  // ---------------------------------------------------------------------

  /// Raises the "worth a look" questions for an entry that has just been
  /// counted. None of them changes a total.
  Future<void> _raiseQuestions(_Batch b, LedgerEntry entry) async {
    if (entry.id == null) return;
    final r = _r;
    final rec = _record(entry);
    final partyKey = (entry.party ?? '').trim().toLowerCase();
    final isSpendWithParty =
        entry.kind == EntryKind.spend && partyKey.isNotEmpty;
    final hasCharge = entry.feeMinor > 0 && entry.accountId != null;
    final chargeKey = '${entry.accountId}|${entry.kind}';

    if (b.clock - entry.occurredAt > questionWindowMs) {
      // History. It asks nothing, but it is what later entries are held
      // against, so what is already remembered is kept up to date.
      if (isSpendWithParty) b.spendByParty[partyKey]?.add(rec);
      if (hasCharge) b.chargedByAccountKind[chargeKey]?.add(rec);
      return;
    }

    Future<void> raise(String kind, {int? otherEntryId}) async {
      final have = await r.exec.query(
        'questions',
        columns: ['id'],
        where: 'kind = ? AND entry_id = ?',
        whereArgs: [kind, entry.id],
        limit: 1,
      );
      if (have.isNotEmpty) return;
      await r.questions.insert(LedgerQuestion(
        kind: kind,
        entryId: entry.id!,
        otherEntryId: otherEntryId,
        createdAt: b.clock,
      ));
      b.questionCount++;
    }

    if (hasCharge) {
      var charged = b.chargedByAccountKind[chargeKey];
      if (charged == null) {
        final rows = await r.exec.query(
          'entries',
          where: 'account_id = ? AND kind = ? AND fee_minor > 0 '
              'AND ${EntryRepository.activeLeafWhere}',
          whereArgs: [entry.accountId, entry.kind],
          orderBy: 'occurred_at ASC, id ASC',
        );
        charged = rows.map((m) => _record(LedgerEntry.fromMap(m))).toList();
        b.chargedByAccountKind[chargeKey] = charged;
      } else {
        charged.add(rec);
      }
      final found = QuestionEngine.checkChargeHigher(
        entry: rec,
        earlierEntries: charged,
      );
      if (found != null) await raise(QuestionKind.chargeHigher);
    }

    if (!isSpendWithParty) return;

    var spends = b.spendByParty[partyKey];
    if (spends == null) {
      final rows = await r.exec.query(
        'entries',
        where: 'kind = ? AND LOWER(TRIM(party)) = LOWER(TRIM(?)) '
            'AND ${EntryRepository.activeLeafWhere}',
        whereArgs: [EntryKind.spend, entry.party],
        orderBy: 'occurred_at ASC, id ASC',
      );
      spends = rows.map((m) => _record(LedgerEntry.fromMap(m))).toList();
      b.spendByParty[partyKey] = spends;
    } else {
      spends.add(rec);
    }

    if (entry.accountId != null && (entry.reference ?? '').trim().isNotEmpty) {
      final found = QuestionEngine.checkPaidTwice(
        entry: rec,
        earlierEntries: spends,
      );
      if (found != null) {
        await raise(QuestionKind.paidTwice, otherEntryId: found.otherEntryId);
      }
    }

    final found = QuestionEngine.checkPriceChanged(
      entry: rec,
      earlierEntries: spends,
    );
    if (found != null) await raise(QuestionKind.priceChanged);
  }

  // ---------------------------------------------------------------------
  // Answers from Review
  // ---------------------------------------------------------------------

  /// Reads again the messages that wait in Review with no answer yet, oldest
  /// first: all of them, or those from [sender]. Called when the app has
  /// learned something new, such as a layout the user has just taught. A
  /// message that a layout now reads in full takes its place in the proving
  /// count like a new one. With [ids], only those messages are read again:
  /// a message that already waits with every answer filled in has had its
  /// turn in the proving count, and must not have a second one.
  Future<SyncReport> readWaitingAgain({
    String? sender,
    Iterable<int>? ids,
    int? nowMs,
  }) async {
    final rows = await repos.exec.rawQuery(
      'SELECT * FROM messages WHERE state = ? '
      '${sender == null ? '' : 'AND sender = ? '}'
      'AND id NOT IN (SELECT message_id FROM entry_messages) '
      'ORDER BY received_at ASC, id ASC',
      [MessageState.review, if (sender != null) sender],
    );
    final only = ids?.toSet();
    final stored = rows
        .map(LedgerMessage.fromMap)
        .where((m) => only == null || only.contains(m.id))
        .toList();
    if (stored.isEmpty) return SyncReport.empty;

    final b = _Batch(
      clock: nowMs ?? DateTime.now().millisecondsSinceEpoch,
      origin: MessageOrigin.inbox,
    )..countsAsRead = false;
    final again = [
      for (final m in stored)
        InboxSms(sender: m.sender, body: m.body, receivedAtMs: m.receivedAt),
    ];
    // Taken out first, so that none of them is found as its own earlier
    // balance or its own other side.
    await repos.inTransaction((r) async {
      for (final m in stored) {
        await r.exec.delete('messages', where: 'id = ?', whereArgs: [m.id]);
      }
    });
    await _prepare(b, again);
    await repos.inTransaction((r) async {
      _txn = r;
      try {
        for (var i = 0; i < stored.length; i++) {
          await _ingestOne(b, again[i], from: stored[i].origin);
        }
        // A message that is not kept this time was counted as kept before.
        if (b.ignoredCount > 0) {
          await r.settings.incrementInt('messages_kept', -b.ignoredCount);
          await r.settings.incrementInt('messages_not_kept', b.ignoredCount);
        }
      } finally {
        _txn = null;
      }
    });
    return b.report();
  }

  /// What each stored message reads as now, with the user's rules and the
  /// layouts they taught: for Review, which shows the answers filled in.
  Future<Map<int, Reading>> readAllStored(List<LedgerMessage> messages) async {
    if (messages.isEmpty) return const {};
    final b = _Batch(clock: 0, origin: MessageOrigin.inbox);
    await _prepare(b, const []);
    return {
      for (final m in messages)
        if (m.id != null) m.id!: _storedReading(b, m),
    };
  }

  /// What a stored message reads as, for the screens that show it with its
  /// answers filled in. Null when no layout reads it as money.
  Future<Reading?> readStored(LedgerMessage message) async {
    final b = _Batch(clock: 0, origin: message.origin);
    await _prepare(b, const []);
    return _waitingReading(b, message);
  }

  /// "Yes, count it" on a message that waits with "Is this right?". Returns
  /// the entry, or null when the message no longer reads as money.
  Future<int?> confirmWaitingMessage(int messageId, {int? nowMs}) async {
    final msg = await repos.messages.getById(messageId);
    if (msg == null || msg.state != MessageState.review) return null;

    // A row kept from version 1: "yes" means it is right as it stands.
    final keptId = await keptRowOf(messageId);
    if (keptId != null) {
      await repos.messages.updateState(messageId, MessageState.booked);
      return keptId;
    }
    final b = _Batch(
      clock: nowMs ?? DateTime.now().millisecondsSinceEpoch,
      origin: msg.origin,
    );
    await _prepare(b, const []);
    final reading = _waitingReading(b, msg);
    if (reading == null) return null;

    return repos.inTransaction((r) async {
      _txn = r;
      try {
        final account =
            msg.accountId == null ? null : await r.accounts.getById(msg.accountId!);
        // A layout that prints no balance cannot prove itself by its
        // balances. It counts the times the user said yes instead.
        final row = await _layoutRow(b, reading);
        if (row != null &&
            row.state == LayoutState.proving &&
            reading.balanceMinor == null) {
          await _recordProving(b, row, agreed: true);
        }
        await r.messages.updateState(messageId, MessageState.booked);
        return await _bookReading(
          b,
          messageId: messageId,
          reading: reading,
          account: account,
          receivedAtMs: msg.receivedAt,
        );
      } finally {
        _txn = null;
      }
    });
  }

  /// The user changed the amount, the direction or the balance of what a
  /// layout read. A layout that is not part of a tested pack goes back to
  /// proving, with its count at zero.
  Future<void> noteCorrection(String? layoutId) async {
    if (layoutId == null || layoutId.isEmpty) return;
    final rows = await repos.layouts.listAll();
    for (final row in rows) {
      if (layoutKeyOf(row) != layoutId) continue;
      if (row.state == LayoutState.proved || row.state == LayoutState.proving) {
        await repos.layouts.updateState(
          row.id!,
          state: LayoutState.proving,
          agreed: 0,
        );
      }
    }
  }

  /// "It is in my balance" on a message held as not confirmed: the money is
  /// counted. Returns the entry.
  Future<int?> heldMessageCame(int messageId, {int? nowMs}) async {
    final msg = await repos.messages.getById(messageId);
    if (msg == null || msg.state != MessageState.notConfirmed) return null;
    final b = _Batch(
      clock: nowMs ?? DateTime.now().millisecondsSinceEpoch,
      origin: msg.origin,
    );
    await _prepare(b, const []);
    var reading = reader.read(
      sender: msg.sender,
      body: msg.body,
      receivedAtMs: msg.receivedAt,
      customSendersLower: b.customSendersLower,
      rules: b.parsingRules,
      taughtLayouts: b.taughtLayouts,
    );
    if (reading.result != ParseResult.money) {
      reading = reader.readBodyWithoutSender(
            body: msg.body,
            receivedAtMs: msg.receivedAt,
          ) ??
          reading;
    }
    if (reading.amountMinor == null) return null;
    final fromPhone = isPhoneNumberSender(msg.sender);

    return repos.inTransaction((r) async {
      _txn = r;
      try {
        final account =
            msg.accountId == null ? null : await r.accounts.getById(msg.accountId!);
        // Nobody vouches for a balance that came from a phone number, so it
        // is not kept as a check. A balance from the real sender is kept:
        // if it does not follow, something before it is missing, and the
        // check shows that gap.
        await r.exec.update(
          'messages',
          {
            'state': MessageState.booked,
            if (fromPhone) 'stated_balance_minor': null,
          },
          where: 'id = ?',
          whereArgs: [messageId],
        );
        return await _bookReading(
          b,
          messageId: messageId,
          reading: reading,
          account: account,
          receivedAtMs: msg.receivedAt,
          senderIsPhone: true,
        );
      } finally {
        _txn = null;
      }
    });
  }

  /// "It never came" on a message held as not confirmed. It stays in no
  /// total, and its balance is not used as a check.
  Future<void> heldMessageNeverCame(int messageId) async {
    final msg = await repos.messages.getById(messageId);
    if (msg == null || msg.state != MessageState.notConfirmed) return;
    await repos.messages.updateState(messageId, MessageState.notCounted);
  }

  /// The answer to "Is this account yours?" for the account a waiting
  /// message names. [state] is active, not_mine or closed. Yes makes the
  /// account and leaves the message waiting for what the money was for.
  /// Otherwise the message is no longer counted, and neither are the others
  /// that wait from the same account. Returns the account.
  Future<Account?> answerAccountQuestion(
    int messageId, {
    required String state,
    int? nowMs,
  }) async {
    final msg = await repos.messages.getById(messageId);
    if (msg == null || msg.state != MessageState.review) return null;
    final b = _Batch(
      clock: nowMs ?? DateTime.now().millisecondsSinceEpoch,
      origin: msg.origin,
    );
    await _prepare(b, const []);
    final reading = _storedReading(b, msg);
    final provider = reading.provider ?? msg.sender;
    final mask = reading.subAccountName ?? reading.accountMask ?? provider;

    Account account;
    final existing = await repos.accounts.getByProviderMask(provider, mask);
    if (existing != null) {
      await repos.accounts.updateState(existing.id!, state);
      account = existing.copyWith(state: state);
    } else {
      account = await repos.accounts.upsert(Account(
        provider: provider,
        mask: mask,
        name: reading.subAccountName ?? reading.accountName ?? provider,
        type: reading.accountType ?? AccountType.bank,
        currency: reading.currency ?? reader.primaryPack.currency,
        state: state,
        purse: reading.subAccountPurse ?? Purse.personal,
        balanceStepMinor: reading.balanceStepMinor,
      ));
    }

    if (state == AccountState.active) {
      await repos.messages.updateState(
        messageId,
        MessageState.review,
        accountId: account.id,
      );
      return account;
    }

    await repos.messages.updateState(messageId, MessageState.notCounted);
    await repos.settings.incrementInt('messages_kept', -1);
    await repos.settings.incrementInt('messages_not_kept', 1);
    // The others that wait from this sender with the same question are read
    // again. Those of the same account are not kept this time.
    final waiting = await repos.messages.listByState(MessageState.review);
    final again = [
      for (final m in waiting)
        if (m.id != null &&
            m.sender == msg.sender &&
            _storedReading(b, m).result != ParseResult.money)
          m.id!,
    ];
    if (again.isNotEmpty) {
      await readWaitingAgain(sender: msg.sender, ids: again, nowMs: nowMs);
    }
    return account;
  }

  /// The user says an account the app found is not theirs. Its messages stop
  /// counting and the entries that were only its own leave the ledger. Money
  /// that moved between it and one of the user's own accounts stays, as
  /// money that left or came.
  Future<void> markAccountNotMine(int accountId, {int? nowMs}) async {
    final clock = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    await repos.inTransaction((r) async {
      final account = await r.accounts.getById(accountId);
      if (account == null) return;
      await r.accounts.updateState(accountId, AccountState.notMine);

      final rows = await r.exec.query(
        'entries',
        where: 'account_id = ? OR to_account_id = ?',
        whereArgs: [accountId, accountId],
        orderBy: 'id DESC',
      );
      final gone = <int>[];
      for (final row in rows) {
        final e = LedgerEntry.fromMap(row);
        final other = e.accountId == accountId ? e.toAccountId : e.accountId;
        // A move the ledger joined is named after the user's own account.
        // That account is no longer theirs, so it goes by its plain name.
        final said = (e.party ?? '').trim();
        final party = said.isEmpty || said.startsWith(kOwnPartyPrefix)
            ? account.name
            : said;
        if (other == null || other == accountId) {
          gone.add(e.id!);
        } else if (e.accountId == accountId) {
          // It came from there into an account of the user's.
          await r.exec.update(
            'entries',
            {
              'account_id': other,
              'to_account_id': null,
              'kind': EntryKind.income,
              'party': party,
              'updated_at': clock,
            },
            where: 'id = ?',
            whereArgs: [e.id],
          );
        } else {
          // It went there from an account of the user's.
          await r.exec.update(
            'entries',
            {
              'to_account_id': null,
              'kind': EntryKind.spend,
              'party': party,
              'category': e.category ?? 'Other',
              'updated_at': clock,
            },
            where: 'id = ?',
            whereArgs: [e.id],
          );
        }
      }
      await r.exec.delete('checks',
          where: 'account_id = ?', whereArgs: [accountId]);
      for (var i = 0; i < gone.length; i += 400) {
        final part = gone.sublist(i, math.min(i + 400, gone.length));
        final marks = List.filled(part.length, '?').join(',');
        await r.exec.delete('questions',
            where: 'entry_id IN ($marks) OR other_entry_id IN ($marks)',
            whereArgs: [...part, ...part]);
        await r.exec.update('checks', {'entry_id': null},
            where: 'entry_id IN ($marks)', whereArgs: part);
        await r.exec.delete('entry_messages',
            where: 'entry_id IN ($marks)', whereArgs: part);
        await r.exec.delete('entries',
            where: 'parent_id IN ($marks)', whereArgs: part);
        await r.exec.delete('entries',
            where: 'id IN ($marks)', whereArgs: part);
      }

      const keptStates = [
        MessageState.booked,
        MessageState.review,
        MessageState.notConfirmed,
      ];
      final marks = List.filled(keptStates.length, '?').join(',');
      final changed = await r.exec.update(
        'messages',
        {'state': MessageState.notCounted},
        where: 'account_id = ? AND state IN ($marks)',
        whereArgs: [accountId, ...keptStates],
      );
      if (changed > 0) {
        await r.settings.incrementInt('messages_kept', -changed);
        await r.settings.incrementInt('messages_not_kept', changed);
      }
    });
  }

  /// Answers a review message, creating its entry and optionally saving a
  /// rule. [corrected] says the user changed the amount, the direction or
  /// the balance of what the layout read. [accountId] is the side the money
  /// left and [toAccountId] the side it reached. [messageAccountId] is the
  /// account the message itself is about, when that is not [accountId], and
  /// [balanceMinor] the balance the user says it prints.
  Future<int> answerReviewMessage({
    required int messageId,
    required String kind,
    required int amountMinor,
    int feeMinor = 0,
    required String currency,
    int? accountId,
    int? toAccountId,
    int? messageAccountId,
    int? personId,
    String? party,
    String? category,
    String? reference,
    int? balanceMinor,
    bool rememberRule = false,
    bool corrected = false,
    int? nowMs,
  }) async {
    final clock = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final msg = await repos.messages.getById(messageId);
    if (msg == null) throw ArgumentError('Message $messageId not found');

    await repos.messages.updateState(
      messageId,
      MessageState.booked,
      accountId: messageAccountId ?? accountId ?? msg.accountId,
    );
    if (balanceMinor != null && balanceMinor != msg.statedBalanceMinor) {
      await repos.exec.update(
        'messages',
        {'stated_balance_minor': balanceMinor},
        where: 'id = ?',
        whereArgs: [messageId],
      );
    }

    final entry = LedgerEntry(
      kind: kind,
      amountMinor: amountMinor,
      feeMinor: feeMinor,
      currency: currency,
      accountId: accountId ?? msg.accountId,
      toAccountId: toAccountId,
      personId: personId,
      party: party,
      category: category,
      reference: reference,
      occurredAt: msg.receivedAt,
      source: EntrySource.sms,
      createdAt: clock,
      updatedAt: clock,
    );
    // A row kept from version 1 beside a message that waited in Review: the
    // answer changes that row. It does not add a second one.
    final keptId = await keptRowOf(messageId);
    final int entryId;
    if (keptId != null) {
      entryId = keptId;
      await repos.exec.update(
        'entries',
        {
          'kind': entry.kind,
          'amount_minor': entry.amountMinor,
          'fee_minor': entry.feeMinor,
          'currency': entry.currency,
          'account_id': entry.accountId,
          'to_account_id': entry.toAccountId,
          'person_id': entry.personId,
          'party': entry.party,
          'category': entry.category,
          'reference': entry.reference,
          'source': EntrySource.sms,
          'updated_at': clock,
        },
        where: 'id = ?',
        whereArgs: [entryId],
      );
    } else {
      entryId = await repos.entries.insert(entry, messageIds: [messageId]);
    }

    lastAnswerMadeRule = false;
    if (rememberRule) {
      // The rules already kept for this sender, layout, name and way.
      final about = [
        for (final r in await repos.rules.listAll())
          if (_ruleIsAbout(r, sender: msg.sender, layout: msg.layout, kind: kind) &&
              _sameName(r.party, party))
            r,
      ];
      final against = [
        for (final r in about)
          if (r.kind != kind || r.personId != personId) r,
      ];
      if (against.isNotEmpty) {
        // Two answers that disagree: no rule, and it asks again.
        for (final r in against) {
          await repos.rules.delete(r.id!);
        }
      } else if (about.isEmpty) {
        await repos.rules.insert(LedgerRule(
          sender: msg.sender,
          layout: msg.layout,
          party: party,
          kind: kind,
          category: category,
          personId: personId,
          createdAt: clock,
        ));
        lastAnswerMadeRule = true;
      }
    }

    if (corrected) await noteCorrection(msg.layout);

    await _raiseQuestions(
      _Batch(clock: clock, origin: msg.origin),
      entry.copyWith(id: entryId),
    );

    return entryId;
  }

  // ---------------------------------------------------------------------
  // Rules from answers
  // ---------------------------------------------------------------------

  /// Whether the last [answerReviewMessage] kept a new rule.
  bool lastAnswerMadeRule = false;

  static bool _sameName(String? a, String? b) =>
      (a ?? '').trim().toLowerCase() == (b ?? '').trim().toLowerCase();

  /// A rule from an answer speaks about one sender and layout, and about
  /// money going one way.
  static bool _ruleIsAbout(
    LedgerRule r, {
    required String sender,
    required String? layout,
    required String kind,
  }) {
    if (r.sender == null || !_sameName(r.sender, sender)) return false;
    if (r.layout != layout) return false;
    final a = MessageReader.goesOut(r.kind);
    final b = MessageReader.goesOut(kind);
    return a == null || b == null || a == b;
  }

  /// The user has said what [entry] is, after it was counted: [kind], and
  /// [personId] where one was given. A rule that read its message another
  /// way has now had two answers that disagree. It is removed, and the next
  /// message like it is asked about. Returns how many rules went.
  ///
  /// A category is not an answer of this sort: Review never asks for one,
  /// so a rule's category is the app's own guess, and a changed category
  /// leaves the rule alone.
  Future<int> forgetRulesAgainst(
    LedgerEntry entry, {
    required String kind,
    int? personId,
  }) async {
    if (entry.id == null) return 0;
    final messages = await repos.messages.forEntry(entry.id!);
    if (messages.isEmpty) return 0;
    var removed = 0;
    for (final r in await repos.rules.listAll()) {
      final about = messages.any((m) =>
          _ruleIsAbout(r, sender: m.sender, layout: m.layout, kind: entry.kind) &&
          (r.party == null || _sameName(r.party, entry.party)));
      if (!about) continue;
      final disagrees = (r.kind != null && r.kind != kind) ||
          (personId != null && r.personId != null && r.personId != personId);
      if (!disagrees) continue;
      await repos.rules.delete(r.id!);
      removed++;
    }
    return removed;
  }

  /// The entries [rule] would have read another way, had it been there when
  /// their messages came. Each is the one entry of a counted message from
  /// the rule's sender, with money going the rule's way. A move is left
  /// alone: it has another account on its far side.
  Future<List<EarlierUse>> earlierEntriesFor(
    LedgerRule rule, {
    required int exceptEntryId,
  }) async {
    final sender = rule.sender;
    final kind = rule.kind;
    final out = MessageReader.goesOut(kind);
    if (sender == null || kind == null || out == null) return const [];
    final rows = await repos.exec.rawQuery(
      'SELECT * FROM messages WHERE LOWER(sender) = LOWER(?) AND state = ? '
      'ORDER BY received_at ASC, id ASC',
      [sender, MessageState.booked],
    );
    if (rows.isEmpty) return const [];

    final b = _Batch(clock: 0, origin: MessageOrigin.inbox);
    await _prepare(b, const []);
    b.parsingRules = const [];
    final asked = ParsingRule(
      provider: rule.provider,
      sender: rule.sender,
      layout: rule.layout,
      party: rule.party,
      kind: rule.kind,
      category: rule.category,
      personId: rule.personId,
    );

    final uses = <EarlierUse>[];
    for (final row in rows) {
      final m = LedgerMessage.fromMap(row);
      final raw = _read(
        b,
        InboxSms(sender: m.sender, body: m.body, receivedAtMs: m.receivedAt),
      );
      if (!reader.ruleApplies(asked, raw, m.sender)) continue;
      final found = await repos.exec.query(
        'entries',
        where: 'id IN (SELECT entry_id FROM entry_messages '
            'WHERE message_id = ?) AND ${EntryRepository.activeLeafWhere}',
        whereArgs: [m.id],
      );
      if (found.length != 1) continue;
      final e = LedgerEntry.fromMap(found.single);
      if (e.id == exceptEntryId || MessageReader.goesOut(e.kind) != out) {
        continue;
      }
      // A message that names nobody takes the name the user gave.
      final name = raw.party ?? rule.party;
      final same = e.kind == kind &&
          e.personId == rule.personId &&
          _sameName(e.party, name);
      if (!same) uses.add(EarlierUse(entryId: e.id!, party: name));
    }
    return uses;
  }

  /// Gives each of [uses] what [rule] says: its kind, its person, and the
  /// name. The amount, the account and the day stay as they are.
  Future<void> useForEarlier(
    LedgerRule rule,
    List<EarlierUse> uses, {
    required int nowMs,
  }) async {
    await repos.inTransaction((r) async {
      for (final use in uses) {
        await r.exec.update(
          'entries',
          {
            'kind': rule.kind,
            'party': use.party,
            'person_id': rule.personId,
            if (rule.kind != EntryKind.spend)
              'category': null
            else if (rule.category != null)
              'category': rule.category,
            'updated_at': nowMs,
          },
          where: 'id = ?',
          whereArgs: [use.entryId],
        );
      }
    });
  }
}

/// One earlier entry a new rule would change, and the name it would get.
class EarlierUse {
  final int entryId;
  final String? party;
  const EarlierUse({required this.entryId, required this.party});
}

/// A message kept from version 1: its row, and its body where it has one.
class _OldRow {
  final int messageId;
  final String body;
  const _OldRow(this.messageId, this.body);
}

class _Batch {
  final int clock;
  final String origin;

  _Batch({required this.clock, required this.origin});

  late Account cash;

  /// Rows kept from version 1 that still wait for their inbox message, by
  /// sender and the second they were received in.
  final Map<String, List<_OldRow>> oldRows = {};
  Set<String> customSendersLower = const {};
  List<ParsingRule> parsingRules = const [];
  List<TemplateLayout> taughtLayouts = const [];
  final Map<String, StoredLayout> layoutRows = {};
  final List<TransferCandidate> recentCandidates = [];

  /// Accounts no pack knows that the user has answered for, by key. Null
  /// when nobody has answered yet.
  final Map<String, Account?> answeredAccounts = {};

  /// Accounts with a message held as not confirmed.
  final Set<int> heldAccountIds = {};

  /// Accounts known to have an open gap.
  final Set<int> openGapAccountIds = {};

  /// Accounts with no printed balance yet.
  final Set<int> noAnchorAccountIds = {};

  /// Stored messages read again, by id.
  final Map<int, Reading?> waitingCache = {};

  /// Messages that began to wait in this batch.
  final Set<int> waitingIds = {};

  /// Fingerprints known to be stored already.
  final Set<String> knownFingerprints = {};
  bool fingerprintsLoaded = false;

  /// Accounts met in this batch, by provider, mask and name.
  final Map<String, Account?> accountsByKey = {};

  /// Accounts with a message that waits in Review.
  final Set<int> reviewAccountIds = {};

  /// Earlier spending by party, and earlier entries with a charge by account
  /// and kind, for the "worth a look" questions. Read once and kept up to
  /// date, so that a long inbox does not search the ledger for every message.
  final Map<String, List<EntryRecord>> spendByParty = {};
  final Map<String, List<EntryRecord>> chargedByAccountKind = {};

  /// Bank transfers out that wait in Review for their answer. Money that
  /// arrives in another of the user's accounts within 30 minutes joins one.
  final List<_PendingReviewTransfer> pendingReviewOutflows = [];

  /// False when stored messages are being read again: they were counted as
  /// read the first time.
  bool countsAsRead = true;

  /// Messages of the part being written, read ahead, by fingerprint.
  final Map<String, Reading> readAhead = {};

  /// Entries that carry a reference seen in this part: the reference, then
  /// "account id|layout" and the entry. Null until a part has loaded it, and
  /// again when an entry was made some other way.
  Map<String, Map<String, int>>? entriesByReference;

  /// An entry was changed in place. What is remembered may be out of date.
  void forgetHistory() {
    spendByParty.clear();
    chargedByAccountKind.clear();
    entriesByReference = null;
  }

  int readCount = 0;
  int bookedCount = 0;
  int reviewCount = 0;
  int noticeCount = 0;
  int ignoredCount = 0;
  int joinedTransfers = 0;
  int waitingCount = 0;
  int notConfirmedCount = 0;
  int questionCount = 0;
  int savedRead = 0;
  int savedIgnored = 0;

  SyncReport report() => SyncReport(
        readCount: readCount,
        bookedCount: bookedCount,
        reviewCount: reviewCount,
        noticeCount: noticeCount,
        ignoredCount: ignoredCount,
        joinedTransfers: joinedTransfers,
        waitingCount: waitingCount,
        notConfirmedCount: notConfirmedCount,
        questionCount: questionCount,
      );
}

class _Chain {
  final int? anchorBalanceMinor;
  final int? anchorAtMs;
  final int countedSinceMinor;

  const _Chain({
    this.anchorBalanceMinor,
    this.anchorAtMs,
    this.countedSinceMinor = 0,
  });
}

class _Placement {
  final int? fromId;
  final int? toId;

  /// The other side is an account named in the message (a savings or a
  /// credit account), made when the entry is counted.
  final bool needsSecondAccount;

  const _Placement({this.fromId, this.toId, this.needsSecondAccount = false});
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

    await repos.settings.put(
      'selected_country',
      '${pack.country} (${pack.currency})',
    );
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
        currency: pack.currency,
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
          currency: reading.currency ?? pack.currency,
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
        currency: pack.currency,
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
        currency: pack.currency,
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
