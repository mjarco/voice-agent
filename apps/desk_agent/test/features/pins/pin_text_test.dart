import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/features/pins/domain/pins_repository.dart';

import 'package:desk_agent/features/pins/pin_view.dart';
import 'package:desk_agent/features/pins/pins_providers.dart';

import 'pin_fakes.dart';

Widget _host(FakePinsRepository repo, FakePinLineTicker ticker) =>
    ProviderScope(
      overrides: [
        pinsRepositoryProvider.overrideWithValue(repo),
        pinLineTickerProvider.overrideWithValue(ticker),
      ],
      child: const MaterialApp(
        home: Scaffold(body: PinView(recordId: 'c1')),
      ),
    );

Checkbox _box(WidgetTester t, int n) =>
    t.widget<Checkbox>(find.byKey(Key('pin-line-$n')));

void main() {
  testWidgets('task items are boxes, the rest is text', (t) async {
    final repo = FakePinsRepository([checklistPin()]);
    await t.pumpWidget(_host(repo, FakePinLineTicker(repo)));
    await t.pumpAndSettle();
    expect(find.text('Wyjazd'), findsOneWidget);
    expect(_box(t, 1).value, isFalse);
    expect(_box(t, 2).value, isTrue);
    expect(_box(t, 3).value, isFalse);
    expect(find.text('Koniec.'), findsOneWidget);
    expect(find.byType(Checkbox), findsNWidgets(3));
  });

  testWidgets('a tick sends the line and its text, and shows the answer', (
    t,
  ) async {
    final repo = FakePinsRepository([checklistPin()]);
    final ticker = FakePinLineTicker(repo);
    await t.pumpWidget(_host(repo, ticker));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pin-line-1')));
    await t.pumpAndSettle();
    expect(ticker.calls.single, ('c1', 1, 'paszport', true));
    expect(_box(t, 1).value, isTrue);
    expect(repo.pins.single.text, contains('- [x] paszport'));
  });

  testWidgets('an untick of a nested item sends uncheck', (t) async {
    final repo = FakePinsRepository([checklistPin()]);
    final ticker = FakePinLineTicker(repo);
    await t.pumpWidget(_host(repo, ticker));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pin-line-2')));
    await t.pumpAndSettle();
    expect(ticker.calls.single, ('c1', 2, 'ładowarka', false));
    expect(_box(t, 2).value, isFalse);
  });

  testWidgets('a moved line shows PA\'s message and the box goes back', (
    t,
  ) async {
    final repo = FakePinsRepository([checklistPin()]);
    final ticker = FakePinLineTicker(
      repo,
      refuse: PinRefusedException(
        'line_moved',
        'Pinezka zmieniła się, odśwież ją',
      ),
    );
    await t.pumpWidget(_host(repo, ticker));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pin-line-1')));
    await t.pumpAndSettle();
    expect(find.text('Pinezka zmieniła się, odśwież ją'), findsOneWidget);
    expect(_box(t, 1).value, isFalse);
  });
}
