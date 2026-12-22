import 'dart:convert';
import 'package:crypto/crypto.dart';

/// SHA-256 fingerprint for an inbox SMS: sender + received time in ms + body.
String inboxFingerprint({
  required String sender,
  required int receivedAtMs,
  required String body,
}) {
  final payload = '$sender|$receivedAtMs|$body';
  return sha256.convert(utf8.encode(payload)).toString();
}

/// SHA-256 fingerprint for pasted, shared, or statement inputs: origin + body.
String nonInboxFingerprint({
  required String origin,
  required String body,
}) {
  final payload = '$origin|$body';
  return sha256.convert(utf8.encode(payload)).toString();
}
