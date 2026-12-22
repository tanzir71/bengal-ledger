import 'package:permission_handler/permission_handler.dart';

/// Whether Android lets the app read the SMS inbox.
enum SmsAccessState {
  /// The app may read the inbox.
  granted,

  /// Not allowed yet. Android will show its question when asked.
  denied,

  /// Android will not ask again. Only the app's settings page can change it.
  blockedForGood,
}

/// The one place that asks Android about `READ_SMS`.
abstract class SmsAccess {
  /// What Android says now. Shows nothing.
  Future<SmsAccessState> state();

  /// Shows Android's question when it can still be shown.
  Future<SmsAccessState> ask();

  /// Opens this app's page in Android's settings.
  Future<void> openSettings();
}

class AndroidSmsAccess implements SmsAccess {
  const AndroidSmsAccess();

  static SmsAccessState _from(PermissionStatus status) {
    if (status.isGranted) return SmsAccessState.granted;
    if (status.isPermanentlyDenied || status.isRestricted) {
      return SmsAccessState.blockedForGood;
    }
    return SmsAccessState.denied;
  }

  @override
  Future<SmsAccessState> state() async {
    try {
      return _from(await Permission.sms.status);
    } catch (_) {
      // No Android to ask, as on a desktop build.
      return SmsAccessState.denied;
    }
  }

  @override
  Future<SmsAccessState> ask() async {
    try {
      return _from(await Permission.sms.request());
    } catch (_) {
      return SmsAccessState.denied;
    }
  }

  @override
  Future<void> openSettings() async {
    try {
      await openAppSettings();
    } catch (_) {
      // Nothing to open.
    }
  }
}

/// For tests and the demo: answers what it is told to.
class FakeSmsAccess implements SmsAccess {
  SmsAccessState current;

  /// What [ask] changes [current] to. Null leaves it as it is.
  SmsAccessState? afterAsk;
  int asked = 0;
  int openedSettings = 0;

  FakeSmsAccess(this.current, {this.afterAsk});

  @override
  Future<SmsAccessState> state() async => current;

  @override
  Future<SmsAccessState> ask() async {
    asked++;
    current = afterAsk ?? current;
    return current;
  }

  @override
  Future<void> openSettings() async {
    openedSettings++;
  }
}
