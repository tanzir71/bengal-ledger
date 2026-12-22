import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs before every test file. Without it the test binding draws every
/// letter as a black box, so a golden could not be compared by eye with the
/// picture of its screen in `handover/screens/`, and the phone pictures on
/// the landing page, which are made from the goldens, would show no words.
///
/// It loads the fonts the app ships (`pubspec.yaml`) and the icon font from
/// the Flutter SDK, and hides the debug banner.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  WidgetsApp.debugAllowBannerOverride = false;

  await _loadFamily('Anek Bangla', const [
    'assets/fonts/AnekBangla-Regular.ttf',
    'assets/fonts/AnekBangla-Medium.ttf',
    'assets/fonts/AnekBangla-SemiBold.ttf',
  ]);
  await _loadFamily('Anek Latin', const [
    'assets/fonts/AnekLatin-Regular.ttf',
    'assets/fonts/AnekLatin-Medium.ttf',
    'assets/fonts/AnekLatin-SemiBold.ttf',
  ]);

  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot != null) {
    final icons = File(
      '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    if (icons.existsSync()) {
      final loader = FontLoader('MaterialIcons')..addFont(_bytes(icons));
      await loader.load();
    }
  }

  await testMain();
}

Future<void> _loadFamily(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    final file = File(path);
    if (!file.existsSync()) {
      throw StateError('Font file is missing: $path');
    }
    loader.addFont(_bytes(file));
  }
  await loader.load();
}

Future<ByteData> _bytes(File file) async {
  final Uint8List data = await file.readAsBytes();
  return ByteData.view(data.buffer, data.offsetInBytes, data.lengthInBytes);
}
