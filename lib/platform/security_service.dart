import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

/// Platform wrapper for FLAG_SECURE and biometric/device lock (03-architecture.md).
class SecurityService {
  static const MethodChannel _securityChannel =
      MethodChannel('bengalledger/security');
  static final LocalAuthentication _auth = LocalAuthentication();
  static bool _lastSecure = false;

  /// Sets or clears Android's `FLAG_SECURE` window flag (screenshots/recents).
  static Future<void> setSecure(bool enabled) async {
    if (enabled == _lastSecure) return;
    _lastSecure = enabled;
    try {
      await _securityChannel.invokeMethod<void>('setSecure', {
        'enabled': enabled,
      });
    } on MissingPluginException {
      // Running in unit/widget tests or non-Android host.
    } catch (_) {
      // Ignore platform channel failures on unsupported hosts.
    }
  }

  static Future<bool> isDeviceLockSupported() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  static Future<bool> authenticate({
    required String reason,
  }) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );
    } catch (_) {
      return false;
    }
  }
}
