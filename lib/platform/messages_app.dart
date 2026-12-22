import 'package:flutter/services.dart';

/// The phone's own messages app, opened with a text ready. The user picks
/// who gets it and sends it. The app sends nothing itself and needs no
/// permission for this.
abstract class MessagesApp {
  /// Opens the messages app with [body] written. A [number] is put in only
  /// when it is a whole one. True when the app opened.
  Future<bool> compose({required String body, String? number});
}

class AndroidMessagesApp implements MessagesApp {
  const AndroidMessagesApp();

  static const MethodChannel channel = MethodChannel('bengalledger/messages');
  static const String composeMethod = 'compose';

  static final RegExp _whole = RegExp(r'^\+?[0-9]{7,15}$');

  /// The number as the messages app can take it, or an empty text for one
  /// the SMS printed with stars in it.
  static String sendable(String? number) {
    final n = (number ?? '').replaceAll(RegExp(r'[\s-]'), '');
    return _whole.hasMatch(n) ? n : '';
  }

  @override
  Future<bool> compose({required String body, String? number}) async {
    try {
      final opened = await channel.invokeMethod<bool>(composeMethod, {
        'body': body,
        'number': sendable(number),
      });
      return opened ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
