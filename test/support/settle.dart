import 'package:bengal_ledger/app/ledger_store.dart';
import 'package:flutter_test/flutter_test.dart';

/// Taps [what] and waits for the store to finish what the tap began.
Future<void> tapAndSettle(
  WidgetTester tester,
  LedgerStore store,
  Finder what,
) async {
  final since = store.reloadsDone;
  await tester.tap(what);
  await untilReloaded(tester, store, since: since);
}

/// Waits until the store has reloaded after [since] and no reload is on its
/// way, then lets the screen settle. Every action that writes ends with a
/// reload, and the store tells its listeners at the end of one.
///
/// The database answers in real time, so a fixed wait is too short when
/// every test file runs at once. This waits for the store instead of the
/// clock, and fails if the store never reloads.
Future<void> untilReloaded(
  WidgetTester tester,
  LedgerStore store, {
  required int since,
}) async {
  var quiet = 0;
  for (var i = 0; i < 2000 && quiet < 2; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
    quiet = store.reloadsDone > since && !store.reloading ? quiet + 1 : 0;
  }
  if (quiet < 2) fail('The store did not reload within 10 seconds');
  await tester.pumpAndSettle();
}
