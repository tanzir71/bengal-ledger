import 'package:flutter/services.dart';

/// What Android reports about this app's own package.
class AppProofData {
  final List<String> requestedPermissions;
  final String versionName;

  /// SHA-256 of the first signing certificate as "AA:BB:…", or empty when
  /// Android gave none.
  final String signingSha256;

  const AppProofData({
    required this.requestedPermissions,
    required this.versionName,
    required this.signingSha256,
  });

  static const String internetPermission = 'android.permission.INTERNET';

  bool get hasInternetPermission =>
      requestedPermissions.contains(internetPermission);

  bool get hasSignature => signingSha256.trim().isNotEmpty;

  /// The first two and the last two bytes of the signature ("A1:4F … 9C:27").
  String get shortSignature {
    final parts = signingSha256
        .split(':')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (parts.length <= 4) return signingSha256.trim();
    return '${parts[0]}:${parts[1]} \u2026 '
        '${parts[parts.length - 2]}:${parts[parts.length - 1]}';
  }
}

/// Reads Android's own list of what this app may do (03-architecture.md).
/// Returns null when Android gave no answer. It never makes a list up.
abstract class ProofSource {
  Future<AppProofData?> readProof();
}

/// The real source: the `bengalledger/proof` Kotlin channel. It reads only
/// this app's own package, which needs no permission.
class AndroidProofSource implements ProofSource {
  static const MethodChannel _channel = MethodChannel('bengalledger/proof');

  const AndroidProofSource();

  @override
  Future<AppProofData?> readProof() async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('getProof');
      final perms = raw?['requestedPermissions'];
      if (raw == null || perms is! List) return null;
      return AppProofData(
        requestedPermissions: perms.map((e) => e.toString()).toList(),
        versionName: (raw['versionName'] as String?) ?? '',
        signingSha256: (raw['signingSha256'] as String?) ?? '',
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}

/// A fixed answer, for tests and demo mode.
class FakeProofSource implements ProofSource {
  final AppProofData? data;

  const FakeProofSource(this.data);

  /// What the release build of the demo shows on screen 28.
  static const FakeProofSource demo = FakeProofSource(AppProofData(
    requestedPermissions: [
      'android.permission.READ_SMS',
      'android.permission.USE_BIOMETRIC',
    ],
    versionName: '2.1.0',
    signingSha256: 'A1:4F:3B:92:0D:5E:77:C4:18:6A:E3:50:9B:2F:D1:84:'
        '6C:07:F5:3A:B8:21:4D:9E:60:13:CA:75:8F:E2:9C:27',
  ));

  @override
  Future<AppProofData?> readProof() async => data;
}
