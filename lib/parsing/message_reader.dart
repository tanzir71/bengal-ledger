import 'general_reader.dart';
import 'models.dart';
import 'packs/packs.dart';
import 'template_reader.dart';
import 'text_tidy.dart';

/// User-learned rule used in step 7 of message reading.
class ParsingRule {
  final String? provider;
  final String? sender;
  final String? layout;
  final String? party;
  final String? kind;
  final String? category;
  final int? personId;

  const ParsingRule({
    this.provider,
    this.sender,
    this.layout,
    this.party,
    this.kind,
    this.category,
    this.personId,
  });
}

/// Coordinates steps 1-7 of message reading (pure Dart).
class MessageReader {
  final CountryPack primaryPack;
  final List<CountryPack> activePacks;
  final GeneralReader _generalReader = GeneralReader();

  MessageReader({
    CountryPack? primaryPack,
    List<CountryPack>? activePacks,
  })  : primaryPack = primaryPack ?? PackRegistry.bangladesh,
        activePacks = activePacks ?? [primaryPack ?? PackRegistry.bangladesh];

  static final _failedPattern = RegExp(
    r'\b(failed|declined|insufficient\s+funds?|insufficient\s+balance|unsuccessful)\b',
    caseSensitive: false,
  );

  Reading read({
    required String sender,
    required String body,
    required int receivedAtMs,
    Set<String> customSendersLower = const {},
    List<ParsingRule> rules = const [],
    List<TemplateLayout> taughtLayouts = const [],
  }) {
    // 1. Tidy
    final cleaned = tidyMessage(body);
    if (cleaned.isEmpty) return const Reading.ignore();

    // 2. Codes: ignore before anything else, even when an amount is present.
    if (isVerificationCode(cleaned)) {
      return const Reading.ignore();
    }

    final isCustom = customSendersLower.contains(sender.trim().toLowerCase());

    // 3. Match sender across active packs
    ProviderSpec? matchedProvider;
    CountryPack? matchedPack;
    for (final pack in activePacks) {
      final match = pack.matchSender(sender);
      if (match == null) continue;
      if (match.forceIgnore) {
        return const Reading.ignore();
      }
      if (match.provider != null) {
        matchedProvider = match.provider;
        matchedPack = pack;
        break;
      }
    }

    Reading? reading;

    // 4. Try provider's layouts in order
    if (matchedProvider != null && matchedPack != null) {
      reading = matchedPack.parseForProvider(
        matchedProvider,
        cleaned,
        receivedAtMs,
      );

      // 4b. Try user-taught & imported layouts for this sender
      if (reading == null && taughtLayouts.isNotEmpty) {
        for (final tl in taughtLayouts) {
          final m = TemplateReader.match(
            layout: tl,
            sender: sender,
            body: cleaned,
            currency: matchedPack.currency,
            receivedAtMs: receivedAtMs,
          );
          if (m != null) {
            reading = m;
            break;
          }
        }
      }

      // 5. Known sender, no layout
      if (reading == null) {
        if (!isCustom && _failedPattern.hasMatch(cleaned)) {
          return const Reading.ignore();
        }
        reading = _generalReader.read(
          rawSender: sender,
          cleanedBody: cleaned,
          primaryPack: matchedPack,
          activePacks: activePacks,
          isCustomSender: isCustom,
          knownProvider: matchedProvider.name,
        );
      }
    } else {
      // Try user-taught & imported layouts for unknown senders
      if (taughtLayouts.isNotEmpty) {
        for (final tl in taughtLayouts) {
          final m = TemplateReader.match(
            layout: tl,
            sender: sender,
            body: cleaned,
            currency: primaryPack.currency,
            receivedAtMs: receivedAtMs,
          );
          if (m != null) {
            reading = m;
            break;
          }
        }
      }

      // 6. General reader for every other sender
      reading ??= _generalReader.read(
        rawSender: sender,
        cleanedBody: cleaned,
        primaryPack: primaryPack,
        activePacks: activePacks,
        isCustomSender: isCustom,
      );
    }

    if (reading.result == ParseResult.ignore ||
        reading.result == ParseResult.notice) {
      return reading;
    }

    // 7. Apply user's rules (most exact match wins)
    if (rules.isNotEmpty) {
      final best = _matchBestRule(
        rules: rules,
        provider: reading.provider,
        sender: sender,
        layout: reading.layoutId,
        party: reading.party,
        direction: reading.direction,
      );
      if (best != null) {
        reading = reading.copyWith(
          result: ParseResult.money,
          kind: best.kind ?? reading.kind,
          // A message that names nobody takes the name the user gave.
          party: reading.party ?? best.party,
          personId: best.personId,
          categoryHint: best.category ?? reading.categoryHint,
          clearAsk: true,
        );
      }
    }

    return reading;
  }

  /// Tries every layout of every active pack without knowing the sender (used
  /// for pasted/shared messages in M14 and spoof/phone-number checks in M13).
  Reading? readBodyWithoutSender({
    required String body,
    required int receivedAtMs,
  }) {
    final cleaned = tidyMessage(body);
    if (cleaned.isEmpty || isVerificationCode(cleaned)) return null;
    for (final pack in activePacks) {
      for (final p in pack.providers) {
        final r = pack.parseForProvider(p, cleaned, receivedAtMs);
        if (r != null && r.result != ParseResult.ignore) {
          return r;
        }
      }
    }
    return null;
  }

  /// Whether [rule] is one this reader would use for a message it read as
  /// [raw], with no rules, from [sender].
  bool ruleApplies(ParsingRule rule, Reading raw, String sender) =>
      _matchBestRule(
        rules: [rule],
        provider: raw.provider,
        sender: sender,
        layout: raw.layoutId,
        party: raw.party,
        direction: raw.direction,
      ) !=
      null;

  /// The way the money goes for a kind: out, in, or null for a move, which
  /// has both.
  static bool? goesOut(String? kind) => _outKinds.contains(kind)
      ? true
      : _inKinds.contains(kind)
          ? false
          : null;

  static const Set<String> _outKinds = {'spend', 'lent', 'saving', 'repaid'};
  static const Set<String> _inKinds = {
    'income',
    'paid_back',
    'borrowed',
    'refund',
  };

  ParsingRule? _matchBestRule({
    required List<ParsingRule> rules,
    required String? provider,
    required String sender,
    required String? layout,
    required String? party,
    FlowDirection? direction,
  }) {
    ParsingRule? best;
    int bestScore = 0;

    final senderLower = sender.trim().toLowerCase();
    final provLower = provider?.trim().toLowerCase();
    final partyLower = party?.trim().toLowerCase();

    for (final r in rules) {
      int score = 0;
      // An answer about money that went out says nothing about money that
      // came in from the same sender.
      if (direction == FlowDirection.inflow && _outKinds.contains(r.kind)) {
        continue;
      }
      if (direction == FlowDirection.outflow && _inKinds.contains(r.kind)) {
        continue;
      }
      if (r.provider != null) {
        if (provLower == null || r.provider!.toLowerCase() != provLower) continue;
        score += 1;
      }
      if (r.sender != null) {
        if (r.sender!.toLowerCase() != senderLower) continue;
        score += 2;
      }
      if (r.layout != null) {
        if (layout == null || r.layout != layout) continue;
        score += 4;
      }
      if (r.party != null && partyLower != null) {
        // The message names somebody: the rule is for that name only. When
        // it names nobody, the rule's party is the user's own answer.
        if (r.party!.toLowerCase() != partyLower) continue;
        score += 8;
      }
      if (score > bestScore) {
        bestScore = score;
        best = r;
      }
    }
    return best;
  }
}
