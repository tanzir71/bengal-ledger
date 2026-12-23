import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../data/inbox_sync.dart';
import '../data/ledger_database.dart';
import '../data/models.dart';
import '../data/repositories.dart';
import '../ledger/balance_check.dart';
import '../ledger/questions.dart' hide QuestionKind;
import '../ledger/totals.dart';
import '../parsing/message_reader.dart';
import '../parsing/models.dart';
import '../parsing/packs/packs.dart';
import '../parsing/template_reader.dart';
import '../parsing/text_tidy.dart';
import '../platform/inbox_source.dart';
import '../platform/security_service.dart';
import '../platform/sms_access.dart';
import 'review_item.dart';
import 'strings.dart';

const bool kDemoMode = bool.fromEnvironment('DEMO', defaultValue: false);

/// Single ChangeNotifier store for the entire app (per 03-architecture.md).
/// What the store offers once after an answer that made a rule: the same
/// answer for the earlier entries the rule would have read another way.
class RuleOffer {
  final LedgerRule rule;
  final List<EarlierUse> uses;
  const RuleOffer({required this.rule, required this.uses});
}

/// What the update of a ledger kept by version 1 changed, said once:
/// "12 entries are now counted as your own money moving, 3 as refunds".
class UpdateNotice {
  final int moved;
  final int refunds;
  final int turned;

  /// The entries it speaks of, for the link to them in the ledger.
  final Set<int> entryIds;

  const UpdateNotice({
    required this.moved,
    required this.refunds,
    required this.turned,
    required this.entryIds,
  });

  int get total => moved + refunds + turned;

  String text(AppStrings s) {
    final parts = <(int, String)>[
      if (moved > 0) (moved, s.t('update_what_moved')),
      if (refunds > 0)
        (
          refunds,
          s.t(refunds == 1 ? 'update_what_refund_one' : 'update_what_refunds'),
        ),
      if (turned > 0) (turned, s.t('update_what_turned')),
    ];
    if (parts.isEmpty) return '';
    final (firstCount, firstWhat) = parts.first;
    final out = StringBuffer(
      firstCount == 1
          ? s.format('update_lead_one', {'what': firstWhat})
          : s.format('update_lead', {
              'n': s.number(firstCount),
              'what': firstWhat,
            }),
    );
    for (final (count, what) in parts.skip(1)) {
      out
        ..write(', ')
        ..write(s.format('update_tail', {'n': s.number(count), 'what': what}));
    }
    return out.toString();
  }
}

class LedgerStore extends ChangeNotifier {
  LedgerDatabase? _ldb;
  LedgerRepositories? _repos;

  /// The file of a ledger an earlier version kept, which this version
  /// could not read. It is as it was: the update was rolled back.
  String? _oldLedgerPath;
  UpdateNotice? _updateNotice;

  bool _ready = false;
  bool _isDemo = false;
  DateTime _now = DateTime.now();
  String _lang = 'en';
  bool _hideAmounts = false;
  bool _hideOnOpen = false;
  DateTime? _lastBackupAt;
  bool _appLockEnabled = false;
  bool _locked = false;
  String _purseFilter = 'all'; // 'all' | 'personal' | 'work'
  CountryPack _primaryPack = PackRegistry.bangladesh;
  List<CountryPack> _activePacks = [PackRegistry.bangladesh];

  List<Account> _accounts = const [];
  List<LedgerEntry> _entries = const [];
  List<LedgerEntry> _deletedEntries = const [];
  List<LedgerMessage> _messages = const [];
  List<LedgerMessage> _reviewMessages = const [];
  List<LedgerMessage> _notConfirmedMessages = const [];
  List<Person> _people = const [];
  List<Plan> _plans = const [];
  List<BalanceCheck> _checks = const [];
  List<ComputedCheck> _computedChecks = const [];
  List<EntryRecord> _entryRecs = const [];
  List<LedgerRule> _rules = const [];
  List<StoredLayout> _layouts = const [];
  List<LedgerQuestion> _questions = const [];
  Map<int, Set<int>> _entryIdsByMessage = const {};
  Map<int, List<LedgerMessage>> _messagesByEntry = const {};
  Map<int, Reading> _storedReadings = const {};
  List<ReviewItem> _reviewItems = const [];

  // The joins to Android. Tests and the demo put their own in.
  InboxSource _inboxSource = AndroidInboxSource();
  SmsAccess _smsAccess = const AndroidSmsAccess();
  bool _hasFixedClock = false;
  bool _firstRunDone = true;
  bool _readingInbox = false;
  SyncReport _readingSoFar = SyncReport.empty;
  int _readingDone = 0;
  int _readingTotal = 0;

  bool get ready => _ready;

  /// "Your old ledger is safe. This update could not read it."
  bool get oldLedgerUnread => _oldLedgerPath != null;

  /// The old ledger's file, for the option to export it.
  Future<Uint8List?> oldLedgerBytes() async {
    final path = _oldLedgerPath;
    if (path == null) return null;
    return LedgerDatabase.fileBytes(path);
  }

  /// What the update changed, until it has been shown once.
  UpdateNotice? get updateNotice => _updateNotice;

  /// Home has shown the line. The next time the app opens it is gone.
  Future<void> updateNoticeShown() async {
    if (_updateNotice == null) return;
    await _repos?.settings.put('v4_notice_seen', '1');
  }

  /// The user followed the link to the entries, or put the line away.
  Future<void> updateNoticeDone() async {
    if (_updateNotice == null) return;
    _updateNotice = null;
    notifyListeners();
    await _repos?.settings.put('v4_notice_seen', '1');
  }
  bool get isDemo => _isDemo;
  DateTime get now => _now;
  String get lang => _lang;
  AppStrings get strings => AppStrings(_lang);
  bool get hideAmounts => _hideAmounts;

  /// "Hide amounts when opened": the ledger opens with its figures covered.
  /// The eye on Home uncovers them until the app is opened again.
  bool get hideOnOpen => _hideOnOpen;

  /// When the last backup was saved, or null when there has been none.
  DateTime? get lastBackupAt => _lastBackupAt;
  bool get appLockEnabled => _appLockEnabled;
  bool get locked => _locked;
  String get purseFilter => _purseFilter;
  CountryPack get primaryPack => _primaryPack;
  List<CountryPack> get activePacks => _activePacks;
  LedgerDatabase? get ldb => _ldb;
  LedgerRepositories? get repos => _repos;

  List<Account> get accounts => _accounts;
  List<LedgerEntry> get entries => _entries;
  List<LedgerEntry> get deletedEntries => _deletedEntries;
  List<LedgerMessage> get messages => _messages;
  List<LedgerMessage> get reviewMessages => _reviewMessages;
  List<LedgerMessage> get notConfirmedMessages => _notConfirmedMessages;

  /// Everything that waits for the user in Review: messages with a question,
  /// messages held as not confirmed, and the "worth a look" questions.
  int get reviewCount =>
      _reviewMessages.length + _notConfirmedMessages.length + _questions.length;

  /// The same, one item each, in the order Review shows them: messages
  /// first, oldest first, then held messages, then questions.
  List<ReviewItem> get reviewItems => _reviewItems;

  /// What a message that waits in Review reads as now.
  Reading? readingFor(LedgerMessage message) =>
      message.id == null ? null : _storedReadings[message.id!];

  SmsAccess get smsAccess => _smsAccess;

  /// False until the user has been through the first screens once. A ledger
  /// that already has something in it never shows them.
  bool get firstRunDone => _firstRunDone;

  /// True while the inbox is being read. [readingSoFar] climbs meanwhile.
  bool get readingInbox => _readingInbox;
  SyncReport get readingSoFar => _readingSoFar;
  int get readingDone => _readingDone;
  int get readingTotal => _readingTotal;

  /// The one service that turns messages into entries, with this ledger's
  /// packs. Null before the ledger is open.
  InboxSyncService? get sync {
    final r = _repos;
    return r == null ? null : _syncOn(r);
  }

  InboxSyncService _syncOn(LedgerRepositories r) => InboxSyncService(
        repos: r,
        inboxSource: _inboxSource,
        reader:
            MessageReader(primaryPack: _primaryPack, activePacks: _activePacks),
      );
  List<Person> get people => _people;
  List<Plan> get plans => _plans;
  List<BalanceCheck> get checks => _checks;
  List<ComputedCheck> get computedChecks => _computedChecks;
  List<LedgerRule> get rules => _rules;
  List<StoredLayout> get layouts => _layouts;
  List<LedgerQuestion> get questions => _questions;

  List<TemplateLayout> get taughtTemplateLayouts => _layouts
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

  Future<void> init({
    bool demo = kDemoMode,
    String? demoJsonOverride,
    LedgerDatabase? databaseOverride,
    InboxSource? inboxSource,
    SmsAccess? smsAccess,
    String? databasePath,
  }) async {
    _isDemo = demo;
    if (inboxSource != null) _inboxSource = inboxSource;
    if (smsAccess != null) _smsAccess = smsAccess;
    if (databaseOverride != null) {
      _ldb = databaseOverride;
    } else if (demo) {
      _ldb = await LedgerDatabase.openInMemory();
    } else {
      final path = databasePath ?? await LedgerDatabase.defaultPath();
      final keptByOlder = await LedgerDatabase.holdsOlderLedger(path);
      try {
        _ldb = await LedgerDatabase.openAtPath(path);
      } catch (_) {
        // Only a ledger an earlier version kept is known to be safe: its
        // update runs in one transaction and was rolled back.
        if (!keptByOlder) rethrow;
        _oldLedgerPath = path;
        _ready = true;
        notifyListeners();
        return;
      }
    }
    _repos = LedgerRepositories(_ldb!);

    if (demo) {
      final rawJson = demoJsonOverride ??
          await rootBundle.loadString('handover/data/demo-month.json');
      final map = jsonDecode(rawJson) as Map<String, dynamic>;
      await DemoMonthLoader.loadFromJson(_repos!, map);
      _now = DateTime.parse(map['now'] as String);
    }

    await reload();
    _ready = true;
    notifyListeners();
  }

  /// Reloads that have started and not ended. [disposeStore] waits for them,
  /// so that none finds the database closed under it.
  final Set<Future<void>> _reloadsOnTheirWay = {};
  int _reloadsDone = 0;

  /// How many reloads have ended, and whether one is on its way. A test
  /// waits on these, not on the clock, for a tap to finish its work.
  int get reloadsDone => _reloadsDone;
  bool get reloading => _reloadsOnTheirWay.isNotEmpty;

  Future<void> reload() {
    final run = _reload();
    _reloadsOnTheirWay.add(run);
    return run.whenComplete(() {
      _reloadsOnTheirWay.remove(run);
      _reloadsDone++;
    });
  }

  Future<void> _reload() async {
    final r = _repos;
    if (r == null) return;

    final savedLang = await r.settings.get('language');
    if (savedLang == 'en' || savedLang == 'bn') {
      _lang = savedLang!;
    }
    final savedPack = await r.settings.get('primary_pack');
    if (savedPack != null && savedPack.isNotEmpty) {
      _primaryPack = PackRegistry.byId(savedPack);
    }
    final savedActive = await r.settings.get('active_packs');
    if (savedActive != null && savedActive.isNotEmpty) {
      _activePacks = savedActive
          .split(',')
          .where((e) => e.trim().isNotEmpty)
          .map(PackRegistry.byId)
          .toList();
      if (!_activePacks.any((p) => p.id == _primaryPack.id)) {
        _activePacks.insert(0, _primaryPack);
      }
    } else {
      _activePacks = [_primaryPack];
    }

    // The demo and the tests fix the clock. A real ledger follows the day.
    final demoNowStr = await r.settings.get('demo_now_ms');
    final fixedMs = demoNowStr == null ? null : int.tryParse(demoNowStr);
    _hasFixedClock = fixedMs != null || _isDemo;
    if (fixedMs != null) {
      _now = DateTime.fromMillisecondsSinceEpoch(fixedMs);
    } else if (!_isDemo) {
      _now = DateTime.now();
    }

    // Before version 2.1 the eye on Home and the setting were one switch.
    final hideOnOpen = await r.settings.get('hide_on_open') ??
        await r.settings.get('hide_amounts');
    _hideOnOpen = hideOnOpen == '1';
    if (!_ready) _hideAmounts = _hideOnOpen;
    final backupMs = int.tryParse(await r.settings.get('last_backup_at') ?? '');
    _lastBackupAt = backupMs == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(backupMs);
    _appLockEnabled = (await r.settings.get('app_lock')) == '1';
    if (!_ready && _appLockEnabled && !_isDemo) {
      _locked = true;
    }
    SecurityService.setSecure(_locked || _hideAmounts);

    _accounts = await r.accounts.listAll();
    _entries = await r.entries.listActive();
    _deletedEntries = await r.entries.listDeleted();
    final msgRows = await r.ldb.db.query('messages', orderBy: 'received_at ASC, id ASC');
    _messages = msgRows.map(LedgerMessage.fromMap).toList();
    _reviewMessages = _messages.where((m) => m.state == MessageState.review).toList();
    _notConfirmedMessages =
        _messages.where((m) => m.state == MessageState.notConfirmed).toList();
    _people = await r.people.listAll();
    _plans = await r.plans.listAll();
    final checkRows = await r.ldb.db.query('checks', orderBy: 'id ASC');
    _checks = checkRows.map(BalanceCheck.fromMap).toList();
    _rules = await r.rules.listAll();
    _layouts = await r.layouts.listAll();
    _questions = await r.questions.listOpen();

    if (_isDemo || (await r.settings.get('first_run_done')) == '1') {
      _firstRunDone = true;
    } else if (!_ready) {
      // A ledger kept by an earlier version has been through the first run.
      // After the first load only the first-run screens say when it is over,
      // so that reading the inbox does not close them under the user.
      _firstRunDone = _entries.isNotEmpty || _messages.isNotEmpty;
      if (_firstRunDone) await r.settings.put('first_run_done', '1');
    }

    final waiting = [..._reviewMessages, ..._notConfirmedMessages];
    _storedReadings =
        // On the repositories this reload began with: the store may have
        // let go of its own while this was on its way.
        waiting.isEmpty ? const {} : await _syncOn(r).readAllStored(waiting);
    final linkRows = await r.ldb.db.query('entry_messages');
    final byMsg = <int, Set<int>>{};
    final msgById = {for (final m in _messages) m.id!: m};
    final byEntry = <int, List<LedgerMessage>>{};
    for (final row in linkRows) {
      final mid = row['message_id'] as int;
      final eid = row['entry_id'] as int;
      byMsg.putIfAbsent(mid, () => <int>{}).add(eid);
      final m = msgById[mid];
      // A row version 1 edited has lost its message's text. Until the
      // inbox shows the message again there is nothing of it to show.
      if (m != null && m.body.isNotEmpty) {
        byEntry.putIfAbsent(eid, () => <LedgerMessage>[]).add(m);
      }
    }
    _entryIdsByMessage = byMsg;
    _messagesByEntry = byEntry;

    // A row kept from version 1 whose message waits in Review.
    final entryById = {for (final e in _entries) e.id!: e};
    LedgerEntry? keptFor(LedgerMessage m) {
      for (final id in byMsg[m.id] ?? const <int>{}) {
        final e = entryById[id];
        if (e != null && e.source == EntrySource.old && e.parentId == null) {
          return e;
        }
      }
      return null;
    }

    ReviewItem waitingItem(LedgerMessage m) {
      final reading = _storedReadings[m.id];
      final kept = keptFor(m);
      if (kept != null && reading != null) {
        // The answer filled in is version 1's: its figures are trusted.
        return ReviewItem.forMessage(
          ReviewItemType.isThisRight,
          m,
          reading.copyWith(
            result: ParseResult.money,
            kind: kept.kind,
            direction: kept.kind == EntryKind.income
                ? FlowDirection.inflow
                : FlowDirection.outflow,
            amountMinor: kept.amountMinor,
            clearAsk: true,
          ),
          kept: kept,
          readAmountMinor: reading.amountMinor,
        );
      }
      return ReviewItem.forMessage(
        _readsInFull(reading)
            ? ReviewItemType.isThisRight
            : ReviewItemType.unsure,
        m,
        reading,
      );
    }

    _reviewItems = [
      for (final m in _reviewMessages) waitingItem(m),
      for (final m in _notConfirmedMessages)
        ReviewItem.forMessage(
          ReviewItemType.notConfirmed,
          m,
          _storedReadings[m.id],
        ),
      for (final q in _questions.reversed) ReviewItem.forQuestion(q),
    ];

    // What the update of a version 1 ledger changed, until it was shown.
    if (!_ready) {
      int count(String? v) => int.tryParse(v ?? '') ?? 0;
      final seen = await r.settings.get('v4_notice_seen');
      final notice = UpdateNotice(
        moved: count(await r.settings.get('v4_reclassified_moves')),
        refunds: count(await r.settings.get('v4_reclassified_refunds')),
        turned: count(await r.settings.get('v4_reclassified_direction')),
        entryIds: {
          for (final id
              in (await r.settings.get('v4_reclassified_ids') ?? '').split(','))
            if (int.tryParse(id) != null) int.parse(id),
        },
      );
      _updateNotice = seen == null && notice.total > 0 ? notice : null;
    }

    // Recompute balance checks across all accounts
    final leftKeys = <String>{};
    for (final c in _checks) {
      if (c.state == CheckState.left &&
          c.fromMessageId != null &&
          c.toMessageId != null) {
        leftKeys.add('${c.accountId}:${c.fromMessageId}:${c.toMessageId}');
      }
    }

    final entryRecs = _entries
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
    final msgRecs = _messages
        .where((m) => m.accountId != null && m.statedBalanceMinor != null)
        .map((m) => BalanceMessageRecord(
              id: m.id!,
              accountId: m.accountId!,
              receivedAtMs: m.receivedAt,
              statedBalanceMinor: m.statedBalanceMinor!,
              state: m.state,
            ))
        .toList();

    _entryRecs = entryRecs;

    // What the database holds for each account, to write only what changed.
    final storedByAccount = <int, List<BalanceCheck>>{};
    for (final c in _checks) {
      storedByAccount.putIfAbsent(c.accountId, () => []).add(c);
    }

    final newComputed = <ComputedCheck>[];
    final persistedChecks = <BalanceCheck>[];
    for (final a in _accounts) {
      if (a.id == null) continue;
      final accChecks = BalanceCheckEngine.checkAccount(
        account: AccountInfo(
          id: a.id!,
          name: a.name,
          type: a.type,
          currency: a.currency,
          state: a.state,
          openingMinor: a.openingMinor,
          openingAtMs: a.openingAt,
          purse: a.purse,
          balanceStepMinor: a.balanceStepMinor,
        ),
        allEntries: entryRecs,
        allMessages: msgRecs,
        entryIdsByMessage: _entryIdsByMessage,
        leftPairKeys: leftKeys,
      );
      newComputed.addAll(accChecks);
      final mapped = accChecks
          .map((c) => BalanceCheck(
                accountId: c.accountId,
                fromMessageId: c.fromMessageId,
                toMessageId: c.toMessageId,
                gapMinor: c.gapMinor,
                state: c.state,
              ))
          .toList();
      if (!_sameChecks(storedByAccount[a.id!] ?? const [], mapped)) {
        await r.checks.replaceForAccount(a.id!, mapped);
      }
      persistedChecks.addAll(mapped);
    }
    _computedChecks = newComputed;
    _checks = persistedChecks;

    notifyListeners();
  }

  static bool _readsInFull(Reading? r) =>
      r != null && r.result == ParseResult.money && r.amountMinor != null;

  // -------------------------------------------------------------------
  // The inbox
  // -------------------------------------------------------------------

  /// The clock for something that happens now: the fixed one in the demo
  /// and in tests, the phone's otherwise.
  int get _clockMs => _hasFixedClock
      ? _now.millisecondsSinceEpoch
      : DateTime.now().millisecondsSinceEpoch;

  /// Reads what is new in the SMS inbox, when Android allows it. Never in
  /// the demo. [readingSoFar] climbs while it runs.
  Future<SyncReport> readInbox() async {
    final service = sync;
    if (service == null || _isDemo || _readingInbox) return SyncReport.empty;
    if (await _smsAccess.state() != SmsAccessState.granted) {
      return SyncReport.empty;
    }
    _readingInbox = true;
    _readingSoFar = SyncReport.empty;
    _readingDone = 0;
    _readingTotal = 0;
    notifyListeners();
    try {
      final report = await service.syncInbox(
        nowMs: _clockMs,
        onProgress: (soFar, done, total) {
          _readingSoFar = soFar;
          _readingDone = done;
          _readingTotal = total;
          notifyListeners();
        },
      );
      _readingSoFar = report;
      return report;
    } catch (_) {
      // Android took the permission back, or the inbox could not be opened.
      // What was read before stays as it is.
      return _readingSoFar;
    } finally {
      _readingInbox = false;
      await reload();
    }
  }

  Future<void> finishFirstRun() async {
    await _repos?.settings.put('first_run_done', '1');
    _firstRunDone = true;
    notifyListeners();
  }

  /// What screen 03 settles: the accounts the user unticked are not theirs,
  /// an account gets the name the user gave it, and the cash in hand is set.
  Future<void> settleFirstRun({
    Set<int> notMine = const {},
    Map<int, String> names = const {},
    int? cashMinor,
  }) async {
    final r = _repos;
    final service = sync;
    if (r == null || service == null) return;
    for (final id in notMine) {
      await service.markAccountNotMine(id, nowMs: _clockMs);
    }
    for (final e in names.entries) {
      final name = e.value.trim();
      if (name.isNotEmpty) await r.accounts.rename(e.key, name);
    }
    if (cashMinor != null) {
      final cash = await r.accounts.ensureCashAccount(_primaryPack.currency);
      await r.accounts.updateOpening(cash.id!, cashMinor, openingAt: _clockMs);
    }
    await reload();
  }

  /// The newest message of an account that prints a balance.
  LedgerMessage? lastBalanceMessage(int accountId) {
    for (var i = _messages.length - 1; i >= 0; i--) {
      final m = _messages[i];
      if (m.accountId == accountId &&
          m.statedBalanceMinor != null &&
          m.state == MessageState.booked) {
        return m;
      }
    }
    return null;
  }

  // -------------------------------------------------------------------
  // Answers from Review
  // -------------------------------------------------------------------

  /// "Yes, count it" on a message that asks "Is this right?".
  Future<void> confirmWaitingMessage(LedgerMessage message) async {
    await sync?.confirmWaitingMessage(message.id!, nowMs: _clockMs);
    await reload();
  }

  /// The answers to a message that waits in Review with a question of its
  /// own, or that the user chose to change. [inflow] is the way the money
  /// went, [otherAccountId] the other side of a move. A changed amount, way
  /// or balance counts as a correction of the layout that read it.
  Future<void> answerReviewMessage(
    LedgerMessage message, {
    required String kind,
    required bool inflow,
    String? party,
    int? otherAccountId,
    bool remember = true,
    int? amountMinor,
    int? balanceMinor,
  }) async {
    final service = sync;
    final r = _repos;
    final reading = readingFor(message);
    if (service == null || r == null || reading == null || message.id == null) {
      return;
    }
    final clock = _clockMs;

    // Those of this sender that wait unread, which a new rule may now read.
    final unread = [
      for (final m in _reviewMessages)
        if (m.id != null &&
            m.id != message.id &&
            m.sender == message.sender &&
            readingFor(m)?.result != ParseResult.money)
          m.id!,
    ];

    var ownAccountId = message.accountId;
    if (ownAccountId == null) {
      final account = await service.answerAccountQuestion(
        message.id!,
        state: AccountState.active,
        nowMs: clock,
      );
      ownAccountId = account?.id;
    }

    // With no name given, an entry is called after the sender, so that its
    // row in the ledger has a title.
    final name = party?.trim();
    final who = name != null && name.isNotEmpty
        ? name
        : reading.party ?? (kind == EntryKind.move ? null : message.sender);

    int? personId = reading.personId;
    const withPerson = {
      EntryKind.lent,
      EntryKind.paidBack,
      EntryKind.borrowed,
      EntryKind.repaid,
    };
    if (withPerson.contains(kind) && who != null && who.isNotEmpty) {
      final known = _people
          .where((p) => p.name.trim().toLowerCase() == who.toLowerCase())
          .firstOrNull;
      personId = known?.id ?? await r.people.insert(Person(name: who));
    }

    String? category;
    if (kind == EntryKind.spend) {
      category = reading.categoryHint ??
          (who == null ? null : _primaryPack.categoryForParty(who)) ??
          (who == null ? null : _pastCategoryOf(who)) ??
          'Other';
    }

    int? fromId = ownAccountId;
    int? toId;
    if (kind == EntryKind.move) {
      if (inflow) {
        fromId = otherAccountId;
        toId = ownAccountId;
      } else {
        toId = otherAccountId;
      }
    }

    final amount = amountMinor ?? reading.amountMinor ?? 0;
    final readInflow = reading.direction == FlowDirection.inflow;
    final corrected = amount != (reading.amountMinor ?? 0) ||
        (reading.direction != null && readInflow != inflow) ||
        (balanceMinor != null && balanceMinor != reading.balanceMinor);

    _ruleOffer = null;
    final entryId = await service.answerReviewMessage(
      messageId: message.id!,
      kind: kind,
      amountMinor: amount,
      feeMinor: reading.feeMinor,
      currency: reading.currency ?? _primaryPack.currency,
      accountId: fromId,
      toAccountId: toId,
      messageAccountId: ownAccountId,
      personId: personId,
      party: who,
      category: category,
      reference: reading.reference,
      balanceMinor: balanceMinor,
      rememberRule: remember,
      corrected: corrected,
      nowMs: clock,
    );
    if (remember && unread.isNotEmpty) {
      await service.readWaitingAgain(
        sender: message.sender,
        ids: unread,
        nowMs: clock,
      );
    }
    if (service.lastAnswerMadeRule) {
      final rule = LedgerRule(
        sender: message.sender,
        layout: message.layout,
        party: who,
        kind: kind,
        category: category,
        personId: personId,
        createdAt: clock,
      );
      final uses = await service.earlierEntriesFor(rule, exceptEntryId: entryId);
      if (uses.isNotEmpty) _ruleOffer = RuleOffer(rule: rule, uses: uses);
    }
    await reload();
  }

  RuleOffer? _ruleOffer;

  /// "Also use this for 6 earlier entries?" It is offered once, after the
  /// answer that made the rule, and is gone with the next answer.
  RuleOffer? get ruleOffer => _ruleOffer;

  Future<void> useRuleOffer() async {
    final offer = _ruleOffer;
    final service = sync;
    _ruleOffer = null;
    if (offer == null || service == null) return;
    await service.useForEarlier(offer.rule, offer.uses, nowMs: _clockMs);
    await reload();
  }

  void dismissRuleOffer() {
    if (_ruleOffer == null) return;
    _ruleOffer = null;
    notifyListeners();
  }

  /// Whether the money of [entry] came in. A move has both ways: it came in
  /// when every message it was read from is the receiving account's, and
  /// went out when it was made by hand or read from the paying account.
  Future<bool> entryCameIn(LedgerEntry entry) async {
    final out = MessageReader.goesOut(entry.kind);
    if (out != null) return !out;
    final r = _repos;
    if (r == null || entry.id == null || entry.toAccountId == null) {
      return false;
    }
    if (entry.accountId == null) return true;
    final messages = await r.messages.forEntry(entry.id!);
    return messages.isNotEmpty &&
        messages.every((m) => m.accountId == entry.toAccountId);
  }

  /// The account [entry] left or reached, on the side its message speaks of.
  int? _ownSideOf(LedgerEntry entry, bool cameIn) =>
      entry.kind == EntryKind.move && cameIn
          ? entry.toAccountId
          : entry.accountId;

  /// "Change kind" in the ledger: the kinds Review offers for money going
  /// the same way. Money out is never offered a kind for money in.
  Future<List<String>> kindsFor(LedgerEntry entry) async {
    final cameIn = await entryCameIn(entry);
    final own = _ownSideOf(entry, cameIn);
    final canMove = entry.kind == EntryKind.move ||
        activeAccounts.any((a) => a.id != own);
    final kinds = cameIn
        ? [
            EntryKind.income,
            if (canMove) EntryKind.move,
            EntryKind.paidBack,
            EntryKind.borrowed,
          ]
        : [
            EntryKind.spend,
            if (canMove) EntryKind.move,
            EntryKind.lent,
            EntryKind.saving,
          ];
    if (!kinds.contains(entry.kind)) kinds.add(entry.kind);
    return kinds;
  }

  /// Gives [entry] another kind. The amount, the day and the account its
  /// message speaks of stay. A move takes [otherAccountId] as its far side.
  Future<void> changeEntryKind(
    LedgerEntry entry,
    String kind, {
    int? otherAccountId,
  }) async {
    final r = _repos;
    if (r == null || entry.id == null) return;
    final cameIn = await entryCameIn(entry);
    final own = _ownSideOf(entry, cameIn);
    final wasMove = entry.kind == EntryKind.move;
    final farSide = wasMove
        ? (cameIn ? entry.accountId : entry.toAccountId)
        : null;

    int? fromId = own;
    int? toId;
    if (kind == EntryKind.move) {
      final other = otherAccountId ?? farSide;
      if (cameIn) {
        fromId = other;
        toId = own;
      } else {
        toId = other;
      }
    }
    if (kind == entry.kind &&
        fromId == entry.accountId &&
        toId == entry.toAccountId) {
      return;
    }

    final who = entry.party?.trim();
    int? personId = entry.personId;
    const withPerson = {
      EntryKind.lent,
      EntryKind.paidBack,
      EntryKind.borrowed,
      EntryKind.repaid,
    };
    if (withPerson.contains(kind) &&
        personId == null &&
        who != null &&
        who.isNotEmpty) {
      final known = _people
          .where((p) => p.name.trim().toLowerCase() == who.toLowerCase())
          .firstOrNull;
      personId = known?.id ?? await r.people.insert(Person(name: who));
    }

    String? category;
    if (kind == EntryKind.spend) {
      category = entry.category ??
          (who == null || who.isEmpty
              ? null
              : _primaryPack.categoryForParty(who) ?? _pastCategoryOf(who)) ??
          'Other';
    }

    await r.exec.update(
      'entries',
      {
        'kind': kind,
        'account_id': fromId,
        'to_account_id': toId,
        'person_id': personId,
        'category': category,
        'updated_at': _clockMs,
      },
      where: 'id = ?',
      whereArgs: [entry.id],
    );
    await forgetRulesAgainst(entry, kind: kind, personId: personId);
    await reload();
  }

  /// The user has changed what a counted entry is. A rule that read its
  /// message another way is removed, so the next one like it is asked about.
  /// The caller reloads.
  Future<int> forgetRulesAgainst(
    LedgerEntry entry, {
    required String kind,
    int? personId,
  }) async {
    final service = sync;
    if (service == null) return 0;
    return service.forgetRulesAgainst(entry, kind: kind, personId: personId);
  }

  /// "Not mine" or "Closed account" on a message from an account no pack
  /// knows. The message and the others that wait from that account are no
  /// longer counted, and nor are its later ones.
  Future<void> answerAccountNotCounted(
    LedgerMessage message, {
    required bool closed,
  }) async {
    final service = sync;
    if (service == null || message.id == null) return;
    await service.answerAccountQuestion(
      message.id!,
      state: closed ? AccountState.closed : AccountState.notMine,
      nowMs: _clockMs,
    );
    await reload();
  }

  /// Names to offer under "Who or where": the user's remembered answers
  /// first, then the names their money most often went to, or came from.
  List<String> partySuggestions({required bool inflow, int max = 3}) {
    const outKinds = {EntryKind.spend, EntryKind.lent, EntryKind.repaid};
    const inKinds = {
      EntryKind.income,
      EntryKind.paidBack,
      EntryKind.borrowed,
    };
    final kinds = inflow ? inKinds : outKinds;
    final out = <String>[];
    final seen = <String>{};
    void offer(String? name) {
      final n = name?.trim() ?? '';
      if (n.isEmpty || out.length >= max) return;
      if (seen.add(n.toLowerCase())) out.add(n);
    }

    for (final rule in _rules.reversed) {
      if (kinds.contains(rule.kind)) offer(rule.party);
    }

    final own = {for (final a in _accounts) a.name.trim().toLowerCase()};
    final counts = <String, int>{};
    final latest = <String, int>{};
    final shown = <String, String>{};
    for (final e in _entries) {
      if (!kinds.contains(e.kind)) continue;
      final n = e.party?.trim() ?? '';
      if (n.isEmpty) continue;
      final key = n.toLowerCase();
      // A move to an account of the user's own is not a name to offer.
      if (own.any((a) => key == a || key.endsWith(' $a'))) continue;
      counts[key] = (counts[key] ?? 0) + 1;
      if (e.occurredAt >= (latest[key] ?? 0)) {
        latest[key] = e.occurredAt;
        shown[key] = n;
      }
    }
    final ranked = counts.keys.toList()
      ..sort((a, b) {
        final byCount = counts[b]!.compareTo(counts[a]!);
        return byCount != 0 ? byCount : latest[b]!.compareTo(latest[a]!);
      });
    for (final key in ranked) {
      offer(shown[key]);
    }
    return out;
  }

  String? _pastCategoryOf(String party) {
    final key = party.trim().toLowerCase();
    LedgerEntry? best;
    for (final e in _entries) {
      if (e.kind != EntryKind.spend || e.category == null) continue;
      if ((e.party ?? '').trim().toLowerCase() != key) continue;
      if (best == null || e.occurredAt > best.occurredAt) best = e;
    }
    return best?.category;
  }

  /// "It is in my balance" or "It never came" on a held message.
  Future<void> answerHeldMessage(LedgerMessage message, {required bool came}) async {
    final service = sync;
    if (service == null) return;
    if (came) {
      await service.heldMessageCame(message.id!, nowMs: _clockMs);
    } else {
      await service.heldMessageNeverCame(message.id!);
    }
    await reload();
  }

  /// Closes a "worth a look" question. [acted] is the second answer: the
  /// user wrote to the provider, or stopped expecting the bill.
  Future<void> answerQuestion(LedgerQuestion question, {required bool acted}) async {
    final r = _repos;
    if (r == null || question.id == null) return;
    await r.questions.updateState(
      question.id!,
      acted ? QuestionState.acted : QuestionState.fine,
    );
    if (acted && question.kind == QuestionKind.priceChanged) {
      final entry = _entries.where((e) => e.id == question.entryId).firstOrNull;
      final party = entry?.party?.trim().toLowerCase();
      if (party != null && party.isNotEmpty) {
        for (final plan in _plans) {
          if (plan.state == PlanState.active &&
              plan.party.trim().toLowerCase() == party) {
            await r.plans.update(Plan(
              id: plan.id,
              party: plan.party,
              category: plan.category,
              kind: plan.kind,
              amountMinor: plan.amountMinor,
              amountVaries: plan.amountVaries,
              rhythm: plan.rhythm,
              nextAt: plan.nextAt,
              state: PlanState.done,
              source: plan.source,
            ));
          }
        }
      }
    }
    await reload();
  }

  /// The sum behind a message held as not confirmed. Null when the message
  /// no longer reads as money or its account is gone.
  HeldMessageView? heldView(LedgerMessage message) {
    final reading = readingFor(message);
    final account =
        _accounts.where((a) => a.id == message.accountId).firstOrNull;
    if (reading == null || reading.amountMinor == null || account == null) {
      return null;
    }
    final before = accountBalanceMinor(account, asOfMs: message.receivedAt);
    var beforeAt = account.openingAt ?? message.receivedAt;
    for (final m in _messages) {
      if (m.accountId == account.id &&
          m.state == MessageState.booked &&
          m.statedBalanceMinor != null &&
          m.receivedAt <= message.receivedAt &&
          m.receivedAt > beforeAt) {
        beforeAt = m.receivedAt;
      }
    }
    for (final e in _entries) {
      if ((e.accountId == account.id || e.toAccountId == account.id) &&
          e.occurredAt <= message.receivedAt &&
          e.occurredAt > beforeAt) {
        beforeAt = e.occurredAt;
      }
    }
    final prints = reading.balanceMinor;
    final shouldPrint =
        prints == null ? null : before + reading.amountMinor! - reading.feeMinor;
    final step = account.balanceStepMinor > reading.balanceStepMinor
        ? account.balanceStepMinor
        : reading.balanceStepMinor;
    final diff = prints == null ? 0 : (shouldPrint! - prints).abs();
    return HeldMessageView(
      message: message,
      account: account,
      party: reading.party ?? message.sender,
      amountMinor: reading.amountMinor!,
      balanceBeforeMinor: before,
      balanceBeforeDate: DateTime.fromMillisecondsSinceEpoch(beforeAt),
      shouldPrintMinor: shouldPrint,
      printsMinor: prints,
      senderIsPhoneNumber: isPhoneNumberSender(message.sender),
      balanceDoesNotFollow: prints != null && (step > 1 ? diff >= step : diff != 0),
    );
  }

  /// What a "worth a look" question is about. Null when its entry is gone.
  QuestionView? questionView(LedgerQuestion question) {
    final entry = _entries.where((e) => e.id == question.entryId).firstOrNull;
    if (entry == null) return null;
    final other = question.otherEntryId == null
        ? null
        : _entries.where((e) => e.id == question.otherEntryId).firstOrNull;
    final account = _accounts.where((a) => a.id == entry.accountId).firstOrNull;
    final rec = _entryRecs.where((e) => e.id == entry.id).firstOrNull;
    if (rec == null) return null;
    final earlier = _entryRecs
        .where((e) => e.id != entry.id && e.occurredAtMs <= entry.occurredAt)
        .toList()
      ..sort((a, b) => a.occurredAtMs.compareTo(b.occurredAtMs));

    ChargeHigherFinding? charge;
    PaidTwiceFinding? twice;
    PriceChangedFinding? price;
    var history = const <LedgerEntry>[];
    switch (question.kind) {
      case QuestionKind.chargeHigher:
        charge = QuestionEngine.checkChargeHigher(
          entry: rec,
          earlierEntries: earlier,
        );
      case QuestionKind.paidTwice:
        if (other != null) {
          twice = PaidTwiceFinding(
            entryId: entry.id!,
            otherEntryId: other.id!,
            party: (entry.party ?? '').trim(),
            amountMinor: entry.amountMinor,
            minutesApart: divideRounded(
              (entry.occurredAt - other.occurredAt).abs(),
              60000,
            ),
          );
        }
      case QuestionKind.priceChanged:
        price = QuestionEngine.checkPriceChanged(
          entry: rec,
          earlierEntries: earlier,
        );
        final party = (entry.party ?? '').trim().toLowerCase();
        history = _entries
            .where((e) =>
                e.kind == EntryKind.spend &&
                (e.party ?? '').trim().toLowerCase() == party &&
                e.occurredAt <= entry.occurredAt)
            .toList()
          ..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));
    }

    LedgerMessage? first(LedgerEntry? e) =>
        e?.id == null ? null : messagesForEntry(e!.id!).firstOrNull;
    return QuestionView(
      question: question,
      entry: entry,
      other: other,
      account: account,
      entryMessage: first(entry),
      otherMessage: first(other),
      chargeHigher: charge,
      paidTwice: twice,
      priceChanged: price,
      history: history,
    );
  }

  static bool _sameChecks(List<BalanceCheck> stored, List<BalanceCheck> now) {
    if (stored.length != now.length) return false;
    for (var i = 0; i < now.length; i++) {
      final a = stored[i];
      final b = now[i];
      if (a.fromMessageId != b.fromMessageId ||
          a.toMessageId != b.toMessageId ||
          a.gapMinor != b.gapMinor ||
          a.state != b.state) {
        return false;
      }
    }
    return true;
  }

  /// Marks an open balance gap as "left as not explained" by recording a gap entry.
  Future<void> leaveGapUnexplained(ComputedCheck check) async {
    final r = _repos;
    if (r == null) return;
    final acc = _accounts.firstWhere((a) => a.id == check.accountId);
    final nowMs = _now.millisecondsSinceEpoch;
    // Mark check left in DB so recomputation preserves it
    await r.ldb.db.update(
      'checks',
      {'state': CheckState.left},
      where: 'account_id = ? AND from_message_id = ? AND to_message_id = ?',
      whereArgs: [check.accountId, check.fromMessageId, check.toMessageId],
    );
    await r.entries.insert(LedgerEntry(
      kind: check.gapMinor > 0 ? EntryKind.spend : EntryKind.income,
      amountMinor: check.gapMinor.abs(),
      currency: acc.currency,
      accountId: acc.id,
      party: kGapParty,
      occurredAt: check.midAtMs,
      source: EntrySource.gap,
      createdAt: nowMs,
      updatedAt: nowMs,
    ));
    await reload();
  }

  /// Takes a message the user pasted, or shared from the messages app, and
  /// puts it through the same reading as the inbox. The time comes from the
  /// text when it prints one. Returns what became of it.
  Future<SyncReport> ingestText({
    required String body,
    String origin = MessageOrigin.pasted,
    Account? accountHint,
    int? occurredAtMs,
  }) async {
    final service = sync;
    final text = body.trim();
    if (service == null || text.isEmpty) return SyncReport.empty;
    final reader = MessageReader(
      primaryPack: _primaryPack,
      activePacks: _activePacks,
    );
    // The time the message prints comes first. A time from the caller, such
    // as the middle of a gap, stands in only when the text prints none.
    final ts = _extractDateTimeMs(text) ?? occurredAtMs ?? _clockMs;
    final reading = reader.readBodyWithoutSender(body: text, receivedAtMs: ts);

    Account? target = accountHint;
    if (target == null && reading?.provider != null) {
      final provider = reading!.provider!.toLowerCase();
      final matching = _accounts
          .where((a) =>
              a.provider.toLowerCase() == provider ||
              a.name.toLowerCase() == provider)
          .toList();
      if (matching.length == 1) target = matching.first;
    }

    // Pasted text has no sender. The provider the wording belongs to stands
    // in for it, so that the pack's own layouts read it.
    final sender = reading?.provider ?? target?.provider ?? origin;
    final report = await service.ingestMessages(
      [InboxSms(sender: sender, body: text, receivedAtMs: ts)],
      nowMs: _clockMs,
      origin: origin,
    );
    await reload();
    return report;
  }

  /// As [ingestText], for the callers that only ask whether it was kept.
  Future<bool> ingestPastedMessage({
    required String body,
    Account? accountHint,
    int? occurredAtMs,
  }) async {
    final report = await ingestText(
      body: body,
      accountHint: accountHint,
      occurredAtMs: occurredAtMs,
    );
    return report.bookedCount > 0 ||
        report.reviewCount > 0 ||
        report.waitingCount > 0 ||
        report.notConfirmedCount > 0;
  }

  static int? _extractDateTimeMs(String body) {
    // e.g. "at 20/12/2026 14:10" or "20/12/2026 14:10"
    final m = RegExp(r'\b(\d{1,2})/(\d{1,2})/(\d{4})\s+(\d{1,2}):(\d{2})\b')
        .firstMatch(body);
    if (m != null) {
      return DateTime(
        int.parse(m.group(3)!),
        int.parse(m.group(2)!),
        int.parse(m.group(1)!),
        int.parse(m.group(4)!),
        int.parse(m.group(5)!),
      ).millisecondsSinceEpoch;
    }
    return null;
  }

  List<LedgerMessage> messagesForEntry(int entryId) =>
      _messagesByEntry[entryId] ?? const [];

  Map<int, Set<int>> get entryIdsByMessage => _entryIdsByMessage;

  Future<void> setLanguage(String langCode) async {
    _lang = langCode == 'bn' ? 'bn' : 'en';
    await _repos?.settings.put('language', _lang);
    notifyListeners();
  }

  /// The eye on Home: covers or uncovers the figures until the app is
  /// opened again.
  Future<void> toggleHideAmounts() async {
    _hideAmounts = !_hideAmounts;
    await SecurityService.setSecure(_locked || _hideAmounts);
    notifyListeners();
  }

  /// "Hide amounts when opened" in Settings. It also covers or uncovers
  /// the figures now, so that the switch shows what it does.
  Future<void> setHideOnOpen(bool hide) async {
    _hideOnOpen = hide;
    _hideAmounts = hide;
    await _repos?.settings.put('hide_on_open', hide ? '1' : '0');
    await SecurityService.setSecure(_locked || _hideAmounts);
    notifyListeners();
  }

  /// A backup file was saved just now.
  Future<void> noteBackupSaved() async {
    final at = _clockMs;
    _lastBackupAt = DateTime.fromMillisecondsSinceEpoch(at);
    await _repos?.settings.put('last_backup_at', '$at');
    notifyListeners();
  }

  Future<void> setAppLock(bool enabled) async {
    _appLockEnabled = enabled;
    if (!enabled) _locked = false;
    await _repos?.settings.put('app_lock', enabled ? '1' : '0');
    await SecurityService.setSecure(_locked || _hideAmounts);
    notifyListeners();
  }

  Future<void> lockApp() async {
    if (!_appLockEnabled) return;
    _locked = true;
    await SecurityService.setSecure(true);
    notifyListeners();
  }

  Future<void> unlockApp() async {
    _locked = false;
    await SecurityService.setSecure(_hideAmounts);
    notifyListeners();
  }

  Future<void> restoreDeletedEntry(int id) async {
    final r = _repos;
    if (r == null) return;
    await r.entries.restore(id, updatedAt: _now.millisecondsSinceEpoch);
    await reload();
  }

  Future<void> clearDeletedEntries() async {
    final r = _repos;
    if (r == null) return;
    await r.entries.clearDeleted();
    await reload();
  }

  Future<void> deleteRule(int id) async {
    final r = _repos;
    if (r == null) return;
    await r.rules.delete(id);
    await reload();
  }

  Future<int?> saveTaughtLayout(TemplateLayout layout) async {
    final r = _repos;
    if (r == null) return null;
    final id = await r.layouts.insert(StoredLayout(
      country: layout.country,
      provider: layout.sender,
      sender: layout.sender,
      template: layout.template,
      kind: layout.kind,
      direction: layout.direction,
      origin: layout.origin,
      state: LayoutState.proving,
      agreed: 0,
      safeCopy: layout.safeCopy,
      createdAt: _now.millisecondsSinceEpoch,
    ));
    // The sender's messages that no layout could read are read again.
    final unread = [
      for (final m in _reviewMessages)
        if (m.id != null &&
            m.sender.trim().toLowerCase() ==
                layout.sender.trim().toLowerCase() &&
            readingFor(m)?.result != ParseResult.money)
          m.id!,
    ];
    if (unread.isNotEmpty) {
      await sync?.readWaitingAgain(ids: unread, nowMs: _clockMs);
    }
    await reload();
    return id;
  }

  Future<int?> importBlpackJson(String rawJson) async {
    final parsed = TemplateReader.parseBlpackJson(rawJson);
    return saveTaughtLayout(parsed);
  }

  Future<void> setLayoutState(int id, String state) async {
    final r = _repos;
    if (r == null) return;
    await r.ldb.db.update(
      'layouts',
      {'state': state},
      where: 'id = ?',
      whereArgs: [id],
    );
    await reload();
  }

  Future<void> deleteLayout(int id) async {
    final r = _repos;
    if (r == null) return;
    await r.ldb.db.delete('layouts', where: 'id = ?', whereArgs: [id]);
    await reload();
  }

  void setPurseFilter(String purse) {
    _purseFilter = purse;
    notifyListeners();
  }

  Future<void> setPrimaryPack(CountryPack pack) async {
    _primaryPack = pack;
    if (!_activePacks.any((p) => p.id == pack.id)) {
      _activePacks = [pack, ..._activePacks];
    }
    await _repos?.settings.put('primary_pack', pack.id);
    await _repos?.settings.put('selected_country', '${pack.country} (${pack.currency})');
    await _repos?.settings.put('active_packs', _activePacks.map((p) => p.id).join(','));
    notifyListeners();
  }

  Future<void> setPacks({
    required CountryPack primary,
    required List<CountryPack> active,
  }) async {
    _primaryPack = primary;
    final list = <CountryPack>[primary];
    for (final p in active) {
      if (!list.any((x) => x.id == p.id)) list.add(p);
    }
    _activePacks = list;
    await _repos?.settings.put('primary_pack', primary.id);
    await _repos?.settings.put('selected_country', '${primary.country} (${primary.currency})');
    await _repos?.settings.put('active_packs', _activePacks.map((p) => p.id).join(','));
    notifyListeners();
  }

  bool get hasWorkItems =>
      _accounts.any((a) => a.purse == Purse.work) ||
      _entries.any((e) => e.purse == Purse.work);

  List<LedgerEntry> get filteredEntries {
    if (_purseFilter == 'all') return _entries;
    return _entries.where((e) => e.purse == _purseFilter).toList();
  }

  List<Account> get activeAccounts =>
      _accounts.where((a) => a.state == AccountState.active).toList();

  /// An account's name in the language on screen. Cash and an account that
  /// still has its provider's name are translated. A name the user gave is
  /// shown as they wrote it.
  String accountLabel(Account account) {
    if (account.type == AccountType.cash && account.name == 'Cash') {
      return strings.t('cash_name');
    }
    final bangla = strings.isBangla;
    for (final pack in _activePacks) {
      final shown = pack.accountName(account.name, bangla: bangla);
      if (shown != account.name) return shown;
    }
    return account.name;
  }

  /// A party as a row shows it: a common name the pack knows is written the
  /// way people write it, and every other party is shown as printed.
  String partyLabel(String? party) {
    if (party == null || party.isEmpty) return '';
    // Two names the ledger itself gives, written in the user's language.
    if (party == kGapParty) return strings.t('not_explained');
    if (party.startsWith(kOwnPartyPrefix)) {
      final stored = party.substring(kOwnPartyPrefix.length);
      Account? own;
      for (final a in _accounts) {
        if (a.name == stored) own = a;
      }
      return strings.format('own_account', {
        'account': own == null ? stored : accountLabel(own),
      });
    }
    for (final pack in _activePacks) {
      final shown = pack.partyName(party);
      if (shown != party) return shown;
    }
    return party;
  }

  int accountBalanceMinor(Account account, {int? asOfMs}) {
    final info = AccountInfo(
      id: account.id!,
      name: account.name,
      type: account.type,
      currency: account.currency,
      state: account.state,
      openingMinor: account.openingMinor,
      openingAtMs: account.openingAt,
      purse: account.purse,
      balanceStepMinor: account.balanceStepMinor,
    );
    final entryRecs = _entryRecs;
    final msgRecs = _messages
        .where((m) => m.accountId == account.id && m.statedBalanceMinor != null)
        .map((m) => BalanceMessageRecord(
              id: m.id!,
              accountId: m.accountId!,
              receivedAtMs: m.receivedAt,
              statedBalanceMinor: m.statedBalanceMinor!,
              state: m.state,
            ))
        .toList();
    return computeAccountBalance(
      account: info,
      entries: entryRecs,
      printedMessages: msgRecs,
      asOfMs: asOfMs,
      entryIdsByMessage: _entryIdsByMessage,
    );
  }

  int get totalBalanceMinor {
    int sum = 0;
    for (final a in activeAccounts) {
      if (a.currency != _primaryPack.currency) continue;
      if (_purseFilter != 'all' && a.purse != _purseFilter) continue;
      if (a.type == AccountType.bank ||
          a.type == AccountType.wallet ||
          a.type == AccountType.cash) {
        sum += accountBalanceMinor(a);
      }
    }
    return sum;
  }

  /// Latest balance of every active savings account (outside Total balance).
  int get putAwayMinor {
    int sum = 0;
    for (final a in activeAccounts) {
      if (a.currency != _primaryPack.currency) continue;
      if (_purseFilter != 'all' && a.purse != _purseFilter) continue;
      if (a.type == AccountType.savings) {
        sum += accountBalanceMinor(a);
      }
    }
    return sum;
  }

  /// Total owed to credit providers (outside Total balance).
  int get creditOwedMinor {
    int sum = 0;
    for (final a in activeAccounts) {
      if (a.currency != _primaryPack.currency) continue;
      if (_purseFilter != 'all' && a.purse != _purseFilter) continue;
      if (a.type == AccountType.credit) {
        final owed = accountBalanceMinor(a);
        if (owed > 0) sum += owed;
      }
    }
    return sum;
  }

  Future<void> disposeStore() async {
    // Let go first, so that a reading still on its way finds nothing to
    // reload instead of a closed database.
    final ldb = _ldb;
    _ldb = null;
    _repos = null;
    // One that has already started still reads: it ends first. What it
    // throws is for whoever asked for it, not for the one who closes.
    await Future.wait([
      for (final run in _reloadsOnTheirWay.toList())
        run.then<void>((_) {}, onError: (Object _) {}),
    ]);
    await ldb?.close();
  }
}
