import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../data/inbox_sync.dart';
import '../data/ledger_database.dart';
import '../data/models.dart';
import '../data/repositories.dart';
import '../ledger/balance_check.dart';
import '../ledger/totals.dart';
import '../parsing/message_reader.dart';
import '../parsing/models.dart';
import '../parsing/packs/packs.dart';
import '../parsing/template_reader.dart';
import '../platform/inbox_source.dart';
import '../platform/security_service.dart';
import 'strings.dart';

const bool kDemoMode = bool.fromEnvironment('DEMO', defaultValue: false);

/// Single ChangeNotifier store for the entire app (per 03-architecture.md).
class LedgerStore extends ChangeNotifier {
  LedgerDatabase? _ldb;
  LedgerRepositories? _repos;

  bool _ready = false;
  bool _isDemo = false;
  DateTime _now = DateTime.now();
  String _lang = 'en';
  bool _hideAmounts = false;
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
  List<LedgerRule> _rules = const [];
  List<StoredLayout> _layouts = const [];
  List<LedgerQuestion> _questions = const [];
  Map<int, Set<int>> _entryIdsByMessage = const {};
  Map<int, List<LedgerMessage>> _messagesByEntry = const {};

  bool get ready => _ready;
  bool get isDemo => _isDemo;
  DateTime get now => _now;
  String get lang => _lang;
  AppStrings get strings => AppStrings(_lang);
  bool get hideAmounts => _hideAmounts;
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
  }) async {
    _isDemo = demo;
    if (databaseOverride != null) {
      _ldb = databaseOverride;
    } else if (demo) {
      _ldb = await LedgerDatabase.openInMemory();
    } else {
      _ldb = await LedgerDatabase.openDefault();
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

  Future<void> reload() async {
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

    final demoNowStr = await r.settings.get('demo_now_ms');
    if (demoNowStr != null) {
      final ms = int.tryParse(demoNowStr);
      if (ms != null) {
        _now = DateTime.fromMillisecondsSinceEpoch(ms);
      }
    }

    _hideAmounts = (await r.settings.get('hide_amounts')) == '1';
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

    final linkRows = await r.ldb.db.query('entry_messages');
    final byMsg = <int, Set<int>>{};
    final msgById = {for (final m in _messages) m.id!: m};
    final byEntry = <int, List<LedgerMessage>>{};
    for (final row in linkRows) {
      final mid = row['message_id'] as int;
      final eid = row['entry_id'] as int;
      byMsg.putIfAbsent(mid, () => <int>{}).add(eid);
      final m = msgById[mid];
      if (m != null) {
        byEntry.putIfAbsent(eid, () => <LedgerMessage>[]).add(m);
      }
    }
    _entryIdsByMessage = byMsg;
    _messagesByEntry = byEntry;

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
      await r.checks.replaceForAccount(a.id!, mapped);
      persistedChecks.addAll(mapped);
    }
    _computedChecks = newComputed;
    _checks = persistedChecks;

    notifyListeners();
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
      party: 'Not explained',
      occurredAt: check.midAtMs,
      source: EntrySource.gap,
      createdAt: nowMs,
      updatedAt: nowMs,
    ));
    await reload();
  }

  /// Parses a pasted/shared SMS body (from screen 09, Review, or Settings) and books it.
  /// Extracts the timestamp from the message text when [occurredAtMs] is not provided.
  Future<bool> ingestPastedMessage({
    required String body,
    Account? accountHint,
    int? occurredAtMs,
  }) async {
    final r = _repos;
    if (r == null || body.trim().isEmpty) return false;
    final reader = MessageReader(
      primaryPack: _primaryPack,
      activePacks: _activePacks,
    );
    final extractedTs = _extractDateTimeMs(body);
    final ts = occurredAtMs ?? extractedTs ?? _now.millisecondsSinceEpoch;
    final reading = reader.readBodyWithoutSender(body: body, receivedAtMs: ts);
    if (reading == null || reading.amountMinor == null) {
      return false;
    }

    Account? target = accountHint;
    if (target == null && reading.provider != null) {
      final matching = _accounts
          .where((a) =>
              a.provider.toLowerCase() == reading.provider!.toLowerCase() ||
              a.name.toLowerCase() == reading.provider!.toLowerCase())
          .toList();
      if (matching.length == 1) {
        target = matching.first;
      }
    }

    final sync = InboxSyncService(
      repos: r,
      inboxSource: FakeInboxSource(const []),
      reader: reader,
    );
    final sender = reading.provider ?? target?.provider ?? 'pasted';
    final report = await sync.ingestMessages(
      [InboxSms(sender: sender, body: body.trim(), receivedAtMs: ts)],
      nowMs: _now.millisecondsSinceEpoch,
      origin: MessageOrigin.pasted,
    );
    await reload();
    return report.bookedCount > 0 || report.reviewCount > 0;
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

  Future<void> toggleHideAmounts() async {
    _hideAmounts = !_hideAmounts;
    await _repos?.settings.put('hide_amounts', _hideAmounts ? '1' : '0');
    await SecurityService.setSecure(_locked || _hideAmounts);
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
    await r.ldb.db.delete('rules', where: 'id = ?', whereArgs: [id]);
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
    await _ldb?.close();
    _ldb = null;
    _repos = null;
  }
}
