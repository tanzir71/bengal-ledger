import 'dart:convert';
import 'models.dart';
import 'text_tidy.dart';

class BlpackValidationException implements Exception {
  final String message;
  const BlpackValidationException(this.message);
  @override
  String toString() => message;
}

class TemplateLayout {
  final int? id;
  final String country;
  final String sender;
  final String template;
  final String kind; // spend | income | move
  final String direction; // out | in
  final String origin; // taught | file
  final String state; // proving | proved | off
  final int agreed;
  final String safeCopy;

  const TemplateLayout({
    this.id,
    required this.country,
    required this.sender,
    required this.template,
    required this.kind,
    required this.direction,
    this.origin = 'taught',
    this.state = 'proving',
    this.agreed = 0,
    required this.safeCopy,
  });

  Map<String, dynamic> toBlpackMap() => {
        'format': 1,
        'country': country,
        'sender': sender,
        'kind': kind,
        'direction': direction,
        'template': template,
        'safeCopy': safeCopy,
      };

  String toBlpackJson() => jsonEncode(toBlpackMap());
}

/// Pure-Dart user-taught template builder, matcher, safe-copy generator, and .blpack validator.
/// Imports neither Flutter nor sqflite.
class TemplateReader {
  static const int maxTemplateLength = 2000;
  static const int minFixedWords = 3;

  static final _dateTokenRe = RegExp(
    r'^(?:\d{1,2}[-/][A-Za-z]{3}[-/]\d{2,4}|\d{1,2}[-/]\d{1,2}[-/]\d{2,4}|\d{4}[-/]\d{1,2}[-/]\d{1,2}|\d{1,2}[A-Za-z]{3}\d{2,4})$',
  );
  static final _accountPrefixRe = RegExp(
    r'\b(?:A/C|AC|Acct|Account)\s*:?$',
    caseSensitive: false,
  );

  /// Builds a template from [message] and user [picks] (`amount`, `balance`, `party`, `charge`, `reference`).
  static String buildTemplate({
    required String message,
    required Map<String, String> picks,
  }) {
    final cleaned = tidyMessage(message);

    // 1. Locate non-overlapping picked spans in left-to-right order
    final spans = <({int start, int end, String slot})>[];
    const orderedSlots = [
      'amount',
      'balance',
      'party',
      'charge',
      'reference',
    ];
    for (final slot in orderedSlots) {
      final val = picks[slot]?.trim();
      if (val == null || val.isEmpty) continue;
      int searchFrom = 0;
      while (searchFrom < cleaned.length) {
        final idx = cleaned.indexOf(val, searchFrom);
        if (idx < 0) break;
        final end = idx + val.length;
        final overlaps = spans.any((s) => !(end <= s.start || idx >= s.end));
        if (!overlaps) {
          spans.add((start: idx, end: end, slot: '{$slot}'));
          break;
        }
        searchFrom = idx + 1;
      }
    }
    spans.sort((a, b) => a.start.compareTo(b.start));

    // 2. Replace picked spans, and generalize digit runs in untouched segments
    final out = StringBuffer();
    int cursor = 0;
    int nCounter = 1;

    String generalizeSegment(String seg, String fullPrefix) {
      final buf = StringBuffer();
      final tokenRe = RegExp(r'\S+');
      int pos = 0;
      for (final m in tokenRe.allMatches(seg)) {
        buf.write(seg.substring(pos, m.start));
        final rawTok = m.group(0)!;

        // Strip trailing full stop or comma (not part of the digit run per 04-reading-messages.md)
        var core = rawTok;
        var trailing = '';
        while (core.isNotEmpty && (core.endsWith('.') || core.endsWith(','))) {
          trailing = core[core.length - 1] + trailing;
          core = core.substring(0, core.length - 1);
        }

        if (RegExp(r'\d').hasMatch(core)) {
          final beforeText = (fullPrefix + seg.substring(0, m.start)).trimRight();
          if (_dateTokenRe.hasMatch(core)) {
            buf.write('{date}');
          } else if (core.contains('*') || _accountPrefixRe.hasMatch(beforeText)) {
            buf.write('{account}');
          } else {
            buf.write('{n${nCounter++}}');
          }
          buf.write(trailing);
        } else {
          buf.write(rawTok);
        }
        pos = m.end;
      }
      buf.write(seg.substring(pos));
      return buf.toString();
    }

    for (final sp in spans) {
      final seg = cleaned.substring(cursor, sp.start);
      out.write(generalizeSegment(seg, cleaned.substring(0, cursor)));
      out.write(sp.slot);
      cursor = sp.end;
    }
    if (cursor < cleaned.length) {
      out.write(
        generalizeSegment(
          cleaned.substring(cursor),
          cleaned.substring(0, cursor),
        ),
      );
    }

    return out.toString();
  }

  /// Replaces party with `NAME` and every digit with `0`, keeping month names and fixed words.
  static String buildSafeCopy({
    required String message,
    String? party,
  }) {
    var s = tidyMessage(message);
    final p = party?.trim();
    if (p != null && p.isNotEmpty) {
      s = s.replaceFirst(p, 'NAME');
    }
    return s.replaceAll(RegExp(r'[0-9]'), '0');
  }

  /// Validates and parses a `.blpack` JSON string. Always returns a layout starting as `proving`.
  static TemplateLayout parseBlpackJson(String rawJson) {
    Map<String, dynamic> map;
    try {
      map = jsonDecode(rawJson) as Map<String, dynamic>;
    } catch (_) {
      throw const BlpackValidationException('This layout file is not valid JSON.');
    }

    final format = map['format'];
    if (format != 1) {
      throw BlpackValidationException(
        'Unsupported layout file format ($format). Expected format 1.',
      );
    }

    final sender = (map['sender'] as String?)?.trim() ?? '';
    final country = (map['country'] as String?)?.trim() ?? 'bd';
    final kind = (map['kind'] as String?)?.trim() ?? '';
    final direction = (map['direction'] as String?)?.trim() ?? '';
    final template = (map['template'] as String?)?.trim() ?? '';
    final safeCopy = (map['safeCopy'] as String?)?.trim() ?? '';

    if (sender.isEmpty || kind.isEmpty || direction.isEmpty) {
      throw const BlpackValidationException(
        'This layout file is missing sender, kind, or direction.',
      );
    }
    if (template.length > maxTemplateLength) {
      throw const BlpackValidationException(
        'This layout template is too long (maximum 2,000 characters).',
      );
    }
    if (!template.contains('{amount}')) {
      throw const BlpackValidationException(
        'This layout template must include an {amount} slot.',
      );
    }

    // Count fixed words outside {...} slots
    final withoutSlots = template.replaceAll(RegExp(r'\{[a-zA-Z0-9_]+\}'), ' ');
    final fixedWords = RegExp(r'[A-Za-z]{2,}|[A-Za-z]/[A-Za-z]')
        .allMatches(withoutSlots)
        .length;
    if (fixedWords < minFixedWords) {
      throw const BlpackValidationException(
        'This layout template needs at least three fixed words.',
      );
    }

    return TemplateLayout(
      country: country,
      sender: sender,
      template: template,
      kind: kind,
      direction: direction,
      origin: 'file',
      state: 'proving',
      agreed: 0,
      safeCopy: safeCopy.isEmpty ? template : safeCopy,
    );
  }

  /// Tries to match [body] from [sender] against [layout]. Returns null if not matched.
  static Reading? match({
    required TemplateLayout layout,
    required String sender,
    required String body,
    required String currency,
    required int receivedAtMs,
  }) {
    if (layout.state == 'off') return null;
    if (sender.trim().toLowerCase() != layout.sender.trim().toLowerCase()) {
      return null;
    }

    final cleaned = tidyMessage(body);
    if (cleaned.isEmpty || isVerificationCode(cleaned)) return null;

    final compiled = _compileTemplate(layout.template);
    final m = compiled.regex.firstMatch(cleaned);
    if (m == null) return null;

    final values = <String, String>{};
    for (int i = 0; i < compiled.slots.length; i++) {
      final val = m.group(i + 1)?.trim();
      if (val != null) {
        values[compiled.slots[i]] = val;
      }
    }

    final amtStr = values['amount'];
    final amountMinor = amtStr != null ? parseAmountMinor(amtStr) : null;
    if (amountMinor == null) return null;

    final balStr = values['balance'];
    final balanceMinor = balStr != null ? parseAmountMinor(balStr) : null;
    final feeStr = values['charge'];
    final feeMinor = feeStr != null ? (parseAmountMinor(feeStr) ?? 0) : 0;

    return Reading(
      result: ParseResult.money,
      kind: layout.kind,
      direction: layout.direction == 'in'
          ? FlowDirection.inflow
          : FlowDirection.outflow,
      amountMinor: amountMinor,
      feeMinor: feeMinor,
      balanceMinor: balanceMinor,
      currency: currency,
      party: values['party'],
      reference: values['reference'],
      accountMask: values['account'],
      accountType: 'bank',
      accountName: layout.sender,
      provider: layout.sender,
      layoutId: 'taught:${layout.sender}:${layout.id ?? 0}',
    );
  }

  static ({RegExp regex, List<String> slots}) _compileTemplate(String template) {
    final slotRe = RegExp(r'\{([a-zA-Z0-9_]+)\}');
    final buf = StringBuffer('^');
    final slots = <String>[];
    int cursor = 0;

    for (final m in slotRe.allMatches(template)) {
      final fixed = template.substring(cursor, m.start);
      if (fixed.isNotEmpty) {
        buf.write(_escapeFixed(fixed));
      }
      final slot = m.group(1)!;
      slots.add(slot);
      switch (slot) {
        case 'amount':
        case 'balance':
        case 'charge':
          buf.write(r'([0-9][0-9,]*(?:\.[0-9]+)?)');
          break;
        case 'party':
          buf.write(r'(.+?)');
          break;
        case 'reference':
          buf.write(r'([A-Za-z0-9\-]+)');
          break;
        default:
          buf.write(r'([^\s.,]+)');
          break;
      }
      cursor = m.end;
    }

    if (cursor < template.length) {
      buf.write(_escapeFixed(template.substring(cursor)));
    }
    buf.write(r'$');

    return (
      regex: RegExp(buf.toString(), caseSensitive: false),
      slots: slots,
    );
  }

  static String _escapeFixed(String text) {
    final escaped = RegExp.escape(text);
    return escaped.replaceAll(RegExp(r'\s+'), r'\s+');
  }
}
