import 'package:flutter/services.dart';

/// What Android handed to the app when it was opened from outside: text
/// shared from the messages app, or the home-screen shortcut.
abstract class IncomingSource {
  /// The shared text, once. Null when there is none.
  Future<String?> takeSharedText();

  /// The shortcut that opened the app, once: `add_entry` or null.
  Future<String?> takeShortcut();
}

class AndroidIncomingSource implements IncomingSource {
  const AndroidIncomingSource();

  static const MethodChannel channel = MethodChannel('bengalledger/share');
  static const String sharedTextMethod = 'consumeSharedText';
  static const String shortcutMethod = 'consumeShortcut';

  Future<String?> _take(String method) async {
    try {
      final value = await channel.invokeMethod<String>(method);
      return (value == null || value.trim().isEmpty) ? null : value;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<String?> takeSharedText() => _take(sharedTextMethod);

  @override
  Future<String?> takeShortcut() => _take(shortcutMethod);
}

/// For tests and the demo.
class FakeIncomingSource implements IncomingSource {
  String? sharedText;
  String? shortcut;

  FakeIncomingSource({this.sharedText, this.shortcut});

  @override
  Future<String?> takeSharedText() async {
    final value = sharedText;
    sharedText = null;
    return value;
  }

  @override
  Future<String?> takeShortcut() async {
    final value = shortcut;
    shortcut = null;
    return value;
  }
}
