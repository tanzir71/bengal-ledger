/// Core data models for Bengal Ledger Schema 5.
/// All money values are integer minor units (e.g. paisa, cents, kobo).
library;

/// The party of an entry that stands for money a balance check could not
/// explain and the user chose to leave so.
const String kGapParty = 'Not explained';

/// How the ledger names the far side of a move between the user's own
/// accounts: this, then the account's name.
const String kOwnPartyPrefix = 'Own ';

class AccountType {
  static const String bank = 'bank';
  static const String wallet = 'wallet';
  static const String card = 'card';
  static const String cash = 'cash';
  static const String savings = 'savings';
  static const String credit = 'credit';
}

class AccountState {
  static const String active = 'active';
  static const String asked = 'asked';
  static const String notMine = 'not_mine';
  static const String closed = 'closed';
}

class Purse {
  static const String personal = 'personal';
  static const String work = 'work';
}

class MessageState {
  static const String booked = 'booked';
  static const String review = 'review';
  static const String notice = 'notice';
  static const String notConfirmed = 'not_confirmed';
  static const String notCounted = 'not_counted';
}

class MessageOrigin {
  static const String inbox = 'inbox';
  static const String shared = 'shared';
  static const String pasted = 'pasted';
  static const String statement = 'statement';
}

class EntryKind {
  static const String income = 'income';
  static const String spend = 'spend';
  static const String move = 'move';
  static const String saving = 'saving';
  static const String refund = 'refund';
  static const String lent = 'lent';
  static const String paidBack = 'paid_back';
  static const String borrowed = 'borrowed';
  static const String repaid = 'repaid';
}

class EntrySource {
  static const String sms = 'sms';
  static const String hand = 'hand';
  static const String gap = 'gap';
  static const String old = 'old';
  static const String statement = 'statement';
}

class CheckState {
  static const String ok = 'ok';
  static const String open = 'open';
  static const String explained = 'explained';
  static const String left = 'left';
}

class PlanState {
  static const String active = 'active';
  static const String paused = 'paused';
  static const String done = 'done';
}

class PlanSource {
  static const String found = 'found';
  static const String hand = 'hand';
}

class LayoutOrigin {
  static const String pack = 'pack';
  static const String taught = 'taught';
  static const String file = 'file';
}

class LayoutState {
  static const String tested = 'tested';
  static const String proving = 'proving';
  static const String proved = 'proved';
  static const String off = 'off';
}

class QuestionKind {
  static const String chargeHigher = 'charge_higher';
  static const String paidTwice = 'paid_twice';
  static const String priceChanged = 'price_changed';
}

class QuestionState {
  static const String open = 'open';
  static const String fine = 'fine';
  static const String acted = 'acted';
}

/// Pure integer minor-unit parser and plain formatter (no doubles).
class MoneyMinor {
  /// Parses a numeric string such as "1,03,200.55" or "500" or "-12.5"
  /// into integer minor units (2 decimal places).
  static int parse(String raw) {
    final cleaned = raw.trim().replaceAll(',', '').replaceAll(' ', '');
    if (cleaned.isEmpty) {
      throw FormatException('Empty amount', raw);
    }
    final negative = cleaned.startsWith('-') || cleaned.startsWith('−');
    final unsigned =
        (negative || cleaned.startsWith('+')) ? cleaned.substring(1) : cleaned;
    final parts = unsigned.split('.');
    if (parts.length > 2) {
      throw FormatException('Invalid amount', raw);
    }
    final wholeStr = parts[0].isEmpty ? '0' : parts[0];
    final whole = int.parse(wholeStr);
    int frac = 0;
    if (parts.length == 2 && parts[1].isNotEmpty) {
      final fracStr = parts[1];
      if (fracStr.length == 1) {
        frac = int.parse(fracStr) * 10;
      } else if (fracStr.length == 2) {
        frac = int.parse(fracStr);
      } else {
        // Round half-up on the 3rd decimal digit without using double.
        final base = int.parse(fracStr.substring(0, 2));
        final third = int.parse(fracStr[2]);
        frac = third >= 5 ? base + 1 : base;
      }
    }
    final total = whole * 100 + frac;
    return negative ? -total : total;
  }

  static int? tryParse(String raw) {
    try {
      return parse(raw);
    } catch (_) {
      return null;
    }
  }

  /// Formats integer minor units as plain decimal string, e.g. "103200.55".
  static String formatPlain(int minor) {
    final neg = minor < 0;
    final abs = minor.abs();
    final whole = abs ~/ 100;
    final frac = (abs % 100).toString().padLeft(2, '0');
    return '${neg ? '-' : ''}$whole.$frac';
  }
}

class Account {
  final int? id;
  final String provider;
  final String mask;
  final String name;
  final String type;
  final String currency;
  final String state;
  final int openingMinor;
  final int? openingAt;
  final int sort;
  final String purse;
  final int balanceStepMinor;

  const Account({
    this.id,
    required this.provider,
    required this.mask,
    required this.name,
    required this.type,
    required this.currency,
    this.state = AccountState.active,
    this.openingMinor = 0,
    this.openingAt,
    this.sort = 0,
    this.purse = Purse.personal,
    this.balanceStepMinor = 1,
  });

  Account copyWith({
    int? id,
    String? provider,
    String? mask,
    String? name,
    String? type,
    String? currency,
    String? state,
    int? openingMinor,
    int? openingAt,
    int? sort,
    String? purse,
    int? balanceStepMinor,
  }) {
    return Account(
      id: id ?? this.id,
      provider: provider ?? this.provider,
      mask: mask ?? this.mask,
      name: name ?? this.name,
      type: type ?? this.type,
      currency: currency ?? this.currency,
      state: state ?? this.state,
      openingMinor: openingMinor ?? this.openingMinor,
      openingAt: openingAt ?? this.openingAt,
      sort: sort ?? this.sort,
      purse: purse ?? this.purse,
      balanceStepMinor: balanceStepMinor ?? this.balanceStepMinor,
    );
  }

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'provider': provider,
        'mask': mask,
        'name': name,
        'type': type,
        'currency': currency,
        'state': state,
        'opening_minor': openingMinor,
        'opening_at': openingAt,
        'sort': sort,
        'purse': purse,
        'balance_step_minor': balanceStepMinor,
      };

  factory Account.fromMap(Map<String, Object?> map) => Account(
        id: map['id'] as int?,
        provider: map['provider'] as String,
        mask: map['mask'] as String,
        name: map['name'] as String,
        type: map['type'] as String,
        currency: map['currency'] as String,
        state: (map['state'] as String?) ?? AccountState.active,
        openingMinor: (map['opening_minor'] as int?) ?? 0,
        openingAt: map['opening_at'] as int?,
        sort: (map['sort'] as int?) ?? 0,
        purse: (map['purse'] as String?) ?? Purse.personal,
        balanceStepMinor: (map['balance_step_minor'] as int?) ?? 1,
      );
}

class LedgerMessage {
  final int? id;
  final String fingerprint;
  final String sender;
  final String body;
  final int receivedAt;
  final String state;
  final String origin;
  final String? layout;
  final int? statedBalanceMinor;
  final int? accountId;

  const LedgerMessage({
    this.id,
    required this.fingerprint,
    required this.sender,
    required this.body,
    required this.receivedAt,
    required this.state,
    this.origin = MessageOrigin.inbox,
    this.layout,
    this.statedBalanceMinor,
    this.accountId,
  });

  LedgerMessage copyWith({
    int? id,
    String? fingerprint,
    String? sender,
    String? body,
    int? receivedAt,
    String? state,
    String? origin,
    String? layout,
    int? statedBalanceMinor,
    int? accountId,
  }) {
    return LedgerMessage(
      id: id ?? this.id,
      fingerprint: fingerprint ?? this.fingerprint,
      sender: sender ?? this.sender,
      body: body ?? this.body,
      receivedAt: receivedAt ?? this.receivedAt,
      state: state ?? this.state,
      origin: origin ?? this.origin,
      layout: layout ?? this.layout,
      statedBalanceMinor: statedBalanceMinor ?? this.statedBalanceMinor,
      accountId: accountId ?? this.accountId,
    );
  }

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'fingerprint': fingerprint,
        'sender': sender,
        'body': body,
        'received_at': receivedAt,
        'state': state,
        'origin': origin,
        'layout': layout,
        'stated_balance_minor': statedBalanceMinor,
        'account_id': accountId,
      };

  factory LedgerMessage.fromMap(Map<String, Object?> map) => LedgerMessage(
        id: map['id'] as int?,
        fingerprint: map['fingerprint'] as String,
        sender: map['sender'] as String,
        body: map['body'] as String,
        receivedAt: map['received_at'] as int,
        state: map['state'] as String,
        origin: (map['origin'] as String?) ?? MessageOrigin.inbox,
        layout: map['layout'] as String?,
        statedBalanceMinor: map['stated_balance_minor'] as int?,
        accountId: map['account_id'] as int?,
      );
}

class LedgerEntry {
  final int? id;
  final String kind;
  final int amountMinor;
  final int feeMinor;
  final String currency;
  final int? accountId;
  final int? toAccountId;
  final int? personId;
  final String? party;
  final String? category;
  final int occurredAt;
  final String? reference;
  final String? note;
  final String source;
  final String purse;
  final int? parentId;
  final int? deletedAt;
  final int createdAt;
  final int updatedAt;

  const LedgerEntry({
    this.id,
    required this.kind,
    required this.amountMinor,
    this.feeMinor = 0,
    required this.currency,
    this.accountId,
    this.toAccountId,
    this.personId,
    this.party,
    this.category,
    required this.occurredAt,
    this.reference,
    this.note,
    required this.source,
    this.purse = Purse.personal,
    this.parentId,
    this.deletedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  LedgerEntry copyWith({
    int? id,
    String? kind,
    int? amountMinor,
    int? feeMinor,
    String? currency,
    int? accountId,
    int? toAccountId,
    int? personId,
    String? party,
    String? category,
    int? occurredAt,
    String? reference,
    String? note,
    String? source,
    String? purse,
    int? parentId,
    int? deletedAt,
    bool clearDeletedAt = false,
    int? createdAt,
    int? updatedAt,
  }) {
    return LedgerEntry(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      amountMinor: amountMinor ?? this.amountMinor,
      feeMinor: feeMinor ?? this.feeMinor,
      currency: currency ?? this.currency,
      accountId: accountId ?? this.accountId,
      toAccountId: toAccountId ?? this.toAccountId,
      personId: personId ?? this.personId,
      party: party ?? this.party,
      category: category ?? this.category,
      occurredAt: occurredAt ?? this.occurredAt,
      reference: reference ?? this.reference,
      note: note ?? this.note,
      source: source ?? this.source,
      purse: purse ?? this.purse,
      parentId: parentId ?? this.parentId,
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'kind': kind,
        'amount_minor': amountMinor,
        'fee_minor': feeMinor,
        'currency': currency,
        'account_id': accountId,
        'to_account_id': toAccountId,
        'person_id': personId,
        'party': party,
        'category': category,
        'occurred_at': occurredAt,
        'reference': reference,
        'note': note,
        'source': source,
        'purse': purse,
        'parent_id': parentId,
        'deleted_at': deletedAt,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  factory LedgerEntry.fromMap(Map<String, Object?> map) => LedgerEntry(
        id: map['id'] as int?,
        kind: map['kind'] as String,
        amountMinor: map['amount_minor'] as int,
        feeMinor: (map['fee_minor'] as int?) ?? 0,
        currency: map['currency'] as String,
        accountId: map['account_id'] as int?,
        toAccountId: map['to_account_id'] as int?,
        personId: map['person_id'] as int?,
        party: map['party'] as String?,
        category: map['category'] as String?,
        occurredAt: map['occurred_at'] as int,
        reference: map['reference'] as String?,
        note: map['note'] as String?,
        source: map['source'] as String,
        purse: (map['purse'] as String?) ?? Purse.personal,
        parentId: map['parent_id'] as int?,
        deletedAt: map['deleted_at'] as int?,
        createdAt: map['created_at'] as int,
        updatedAt: map['updated_at'] as int,
      );
}

class EntrySplit {
  final int amountMinor;
  final String? kind;
  final String? category;
  final String? party;
  final String? note;
  final int? personId;
  final String? purse;

  const EntrySplit({
    required this.amountMinor,
    this.kind,
    this.category,
    this.party,
    this.note,
    this.personId,
    this.purse,
  });
}

class Person {
  final int? id;
  final String name;
  final String? number;
  final String? defaultKind;
  final String? defaultCategory;

  const Person({
    this.id,
    required this.name,
    this.number,
    this.defaultKind,
    this.defaultCategory,
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'name': name,
        'number': number,
        'default_kind': defaultKind,
        'default_category': defaultCategory,
      };

  factory Person.fromMap(Map<String, Object?> map) => Person(
        id: map['id'] as int?,
        name: map['name'] as String,
        number: map['number'] as String?,
        defaultKind: map['default_kind'] as String?,
        defaultCategory: map['default_category'] as String?,
      );
}

class LedgerRule {
  final int? id;
  final String? provider;
  final String? sender;
  final String? layout;
  final String? party;
  final String? kind;
  final String? category;
  final int? personId;
  final int uses;
  final int createdAt;

  const LedgerRule({
    this.id,
    this.provider,
    this.sender,
    this.layout,
    this.party,
    this.kind,
    this.category,
    this.personId,
    this.uses = 1,
    required this.createdAt,
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'provider': provider,
        'sender': sender,
        'layout': layout,
        'party': party,
        'kind': kind,
        'category': category,
        'person_id': personId,
        'uses': uses,
        'created_at': createdAt,
      };

  factory LedgerRule.fromMap(Map<String, Object?> map) => LedgerRule(
        id: map['id'] as int?,
        provider: map['provider'] as String?,
        sender: map['sender'] as String?,
        layout: map['layout'] as String?,
        party: map['party'] as String?,
        kind: map['kind'] as String?,
        category: map['category'] as String?,
        personId: map['person_id'] as int?,
        uses: (map['uses'] as int?) ?? 1,
        createdAt: map['created_at'] as int,
      );
}

class BalanceCheck {
  final int? id;
  final int accountId;
  final int? fromMessageId;
  final int? toMessageId;
  final int gapMinor;
  final String state;
  final int? entryId;

  const BalanceCheck({
    this.id,
    required this.accountId,
    this.fromMessageId,
    this.toMessageId,
    required this.gapMinor,
    required this.state,
    this.entryId,
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'account_id': accountId,
        'from_message_id': fromMessageId,
        'to_message_id': toMessageId,
        'gap_minor': gapMinor,
        'state': state,
        'entry_id': entryId,
      };

  factory BalanceCheck.fromMap(Map<String, Object?> map) => BalanceCheck(
        id: map['id'] as int?,
        accountId: map['account_id'] as int,
        fromMessageId: map['from_message_id'] as int?,
        toMessageId: map['to_message_id'] as int?,
        gapMinor: map['gap_minor'] as int,
        state: map['state'] as String,
        entryId: map['entry_id'] as int?,
      );
}

class Plan {
  final int? id;
  final String party;
  final String? category;
  final String kind;
  final int amountMinor;
  final bool amountVaries;
  final String rhythm;
  final int nextAt;
  final String state;
  final String source;

  const Plan({
    this.id,
    required this.party,
    this.category,
    required this.kind,
    required this.amountMinor,
    this.amountVaries = false,
    required this.rhythm,
    required this.nextAt,
    this.state = PlanState.active,
    this.source = PlanSource.found,
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'party': party,
        'category': category,
        'kind': kind,
        'amount_minor': amountMinor,
        'amount_varies': amountVaries ? 1 : 0,
        'rhythm': rhythm,
        'next_at': nextAt,
        'state': state,
        'source': source,
      };

  factory Plan.fromMap(Map<String, Object?> map) => Plan(
        id: map['id'] as int?,
        party: map['party'] as String,
        category: map['category'] as String?,
        kind: map['kind'] as String,
        amountMinor: map['amount_minor'] as int,
        amountVaries: ((map['amount_varies'] as int?) ?? 0) != 0,
        rhythm: map['rhythm'] as String,
        nextAt: map['next_at'] as int,
        state: (map['state'] as String?) ?? PlanState.active,
        source: (map['source'] as String?) ?? PlanSource.found,
      );
}

class StoredLayout {
  final int? id;
  final String country;
  final String provider;
  final String sender;
  final String template;
  final String kind;
  final String direction;
  final String origin;
  final String state;
  final int agreed;
  final String? safeCopy;
  final int createdAt;

  const StoredLayout({
    this.id,
    required this.country,
    required this.provider,
    required this.sender,
    required this.template,
    required this.kind,
    required this.direction,
    required this.origin,
    required this.state,
    this.agreed = 0,
    this.safeCopy,
    required this.createdAt,
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'country': country,
        'provider': provider,
        'sender': sender,
        'template': template,
        'kind': kind,
        'direction': direction,
        'origin': origin,
        'state': state,
        'agreed': agreed,
        'safe_copy': safeCopy,
        'created_at': createdAt,
      };

  factory StoredLayout.fromMap(Map<String, Object?> map) => StoredLayout(
        id: map['id'] as int?,
        country: map['country'] as String,
        provider: map['provider'] as String,
        sender: map['sender'] as String,
        template: map['template'] as String,
        kind: map['kind'] as String,
        direction: map['direction'] as String,
        origin: map['origin'] as String,
        state: map['state'] as String,
        agreed: (map['agreed'] as int?) ?? 0,
        safeCopy: map['safe_copy'] as String?,
        createdAt: map['created_at'] as int,
      );
}

class LedgerQuestion {
  final int? id;
  final String kind;
  final int entryId;
  final int? otherEntryId;
  final String state;
  final int createdAt;

  const LedgerQuestion({
    this.id,
    required this.kind,
    required this.entryId,
    this.otherEntryId,
    this.state = QuestionState.open,
    required this.createdAt,
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'kind': kind,
        'entry_id': entryId,
        'other_entry_id': otherEntryId,
        'state': state,
        'created_at': createdAt,
      };

  factory LedgerQuestion.fromMap(Map<String, Object?> map) => LedgerQuestion(
        id: map['id'] as int?,
        kind: map['kind'] as String,
        entryId: map['entry_id'] as int,
        otherEntryId: map['other_entry_id'] as int?,
        state: (map['state'] as String?) ?? QuestionState.open,
        createdAt: map['created_at'] as int,
      );
}
