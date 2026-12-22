import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:desk_agent/main.dart' as app;

/// A live, driven demo of desk-agent against a real personal-agent: launch the
/// app, enter the PA URL/token in Settings, and read the day on Dziś. It
/// asserts the day actually rendered — the end-to-end proof. Run with:
///   flutter drive --driver=test_driver/integration_test.dart \
///     --target=integration_test/dzis_live_test.dart -d macos \
///     --dart-define=PA_URL=http://localhost:8898/api/v1 --dart-define=PA_TOKEN=...
///
/// integration_test cannot screenshot on desktop, so screenshots are taken out
/// of band: with `--dart-define=DEMO_HOLD=true` the test pauses at each state
/// and hands off to an external `screencapture` loop through files under
/// `/tmp/desk-demo` (a `ready-<name>` file it writes, a `shot-<name>` file the
/// capturer writes back). Without DEMO_HOLD it just drives and asserts.
const _paUrl = String.fromEnvironment('PA_URL',
    defaultValue: 'http://localhost:8898/api/v1');
const _paToken = String.fromEnvironment('PA_TOKEN');
const _demoHold = bool.fromEnvironment('DEMO_HOLD');
const _demoDir = '/tmp/desk-demo';

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() done, {
  Duration step = const Duration(milliseconds: 400),
  int maxSteps = 75,
}) async {
  for (var i = 0; i < maxSteps; i++) {
    if (done()) return;
    await tester.pump(step);
  }
}

/// When DEMO_HOLD, hold this state on screen until the external capturer
/// signals it has taken the shot (or a timeout). A no-op otherwise.
Future<void> _demoPause(WidgetTester tester, String name) async {
  if (!_demoHold) return;
  final ready = File('$_demoDir/ready-$name');
  final shot = File('$_demoDir/shot-$name');
  if (shot.existsSync()) shot.deleteSync();
  ready.createSync(recursive: true);
  for (var i = 0; i < 60; i++) {
    if (shot.existsSync()) break;
    await tester.pump(const Duration(milliseconds: 250));
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  if (ready.existsSync()) ready.deleteSync();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('desk-agent reads Dziś from a live personal-agent', (tester) async {
    app.main();
    await tester.pumpAndSettle();

    // 1) The shell on launch (unconfigured on a clean machine; already on Dziś
    //    if a previous run saved the connection — the demo clears it first).
    await _demoPause(tester, '01-shell');

    // Open Settings and (re)enter the connection — idempotent either way.
    await tester.tap(find.byTooltip('Ustawienia'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), _paUrl);
    if (_paToken.isNotEmpty) {
      await tester.enterText(find.byType(TextField).at(1), _paToken);
    }
    await _demoPause(tester, '02-settings-filled');

    await tester.tap(find.text('Zapisz'));
    await tester.pumpAndSettle();

    // Back on Dziś: wait for the day's cards (or an error) to render.
    await _pumpUntil(tester, () =>
        find.byType(Card).evaluate().isNotEmpty ||
        find.text('Spróbuj ponownie').evaluate().isNotEmpty);

    // The end-to-end proof: the live day rendered as cards, no error.
    expect(find.text('Spróbuj ponownie'), findsNothing);
    expect(find.byType(Card), findsWidgets);
    await _demoPause(tester, '03-dzis-live');
  });
}
