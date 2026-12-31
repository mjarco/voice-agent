import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/pin.dart';
import 'package:pa_core/core/network/pin_writer.dart';
import 'package:pa_core/features/pins/domain/pins_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/core/pin_writer_provider.dart';
import 'package:desk_agent/features/pins/pin_form.dart';
import 'package:desk_agent/features/pins/pins_providers.dart';
import 'package:desk_agent/features/pins/pins_screen.dart';

import 'pin_fakes.dart';
import 'package:flutter/services.dart';
import 'package:desk_agent/app/desk_keys.dart';
import '../../app/keys.dart';

class InMemoryTokenStore implements TokenStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
  @override
  Future<void> delete() async => value = null;
}

Future<Widget> _host({
  required String? apiBaseUrl,
  required FakePinsRepository repo,
  PinWriter? writer,
}) async {
  SharedPreferences.setMockInitialValues(
    apiBaseUrl == null ? {} : {'pa_api_base_url': apiBaseUrl},
  );
  final service = DeskConfigService(
    prefs: await SharedPreferences.getInstance(),
    tokenStore: InMemoryTokenStore(),
  );
  return ProviderScope(
    overrides: [
      deskConfigServiceProvider.overrideWithValue(service),
      pinsRepositoryProvider.overrideWithValue(repo),
      deskPinWriterProvider.overrideWithValue(writer ?? FakePinWriter(repo)),
    ],
    child: const MaterialApp(
      home: DeskKeys(child: Scaffold(body: PinsScreen())),
    ),
  );
}

void main() {
  const url = 'http://host:8898/api/v1';

  testWidgets('↓ Enter shows the pin, ⌘⌫ asks before unpinning (A24 D4)',
      (t) async {
    final repo = FakePinsRepository(samplePins());
    await t.pumpWidget(await _host(apiBaseUrl: url, repo: repo));
    await t.pumpAndSettle();
    await press(t, LogicalKeyboardKey.arrowDown);
    await press(t, LogicalKeyboardKey.enter);
    expect(find.byKey(const Key('pin-unpin')), findsOneWidget);
    await press(t, LogicalKeyboardKey.backspace, meta: true);
    expect(find.text('Odpiąć pinezkę?'), findsOneWidget);
    await t.tap(find.text('Anuluj'));
    await t.pumpAndSettle();
    expect(find.text('Odpiąć pinezkę?'), findsNothing);
  });

  testWidgets('unconfigured shows the connect prompt, not the pins', (t) async {
    await t.pumpWidget(
      await _host(apiBaseUrl: null, repo: FakePinsRepository(samplePins())),
    );
    await t.pumpAndSettle();
    expect(find.text('Najpierw połącz z personal-agent'), findsOneWidget);
    expect(find.text('Numer do hydraulika'), findsNothing);
  });

  testWidgets('configured renders pins with their date', (t) async {
    await t.pumpWidget(
      await _host(apiBaseUrl: url, repo: FakePinsRepository(samplePins())),
    );
    await t.pumpAndSettle();
    expect(find.text('Numer do hydraulika'), findsOneWidget);
    expect(find.text('Rozmiar buta córki'), findsOneWidget);
    expect(find.text('2026-12-20'), findsOneWidget);
    expect(
      find.text('Wybierz pinezkę z listy albo dodaj nową.'),
      findsOneWidget,
    );
  });

  testWidgets('empty shows the no-pins state', (t) async {
    await t.pumpWidget(
      await _host(apiBaseUrl: url, repo: FakePinsRepository(const [])),
    );
    await t.pumpAndSettle();
    expect(find.text('Brak pinezek.'), findsOneWidget);
  });

  testWidgets('an error shows the message and a retry', (t) async {
    await t.pumpWidget(
      await _host(
        apiBaseUrl: url,
        repo: FakePinsRepository(
          const [],
          listError: PinsGeneralException('Brak sieci'),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('Brak sieci'), findsOneWidget);
    expect(find.text('Spróbuj ponownie'), findsOneWidget);
  });

  testWidgets('a row opens the pin with its text', (t) async {
    await t.pumpWidget(
      await _host(apiBaseUrl: url, repo: FakePinsRepository(samplePins())),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pin-row-r1')));
    await t.pumpAndSettle();
    expect(find.textContaining('600 100 200'), findsOneWidget);
    expect(find.byKey(const Key('pin-edit')), findsOneWidget);
  });

  testWidgets('a new pin takes PA\'s title, saves, and opens', (t) async {
    final repo = FakePinsRepository(samplePins());
    final writer = FakePinWriter(repo, proposal: 'Kod do bramy');
    await t.pumpWidget(
      await _host(apiBaseUrl: url, repo: repo, writer: writer),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pins-new')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('pin-form-text')), 'Brama: 1234#');
    await t.pump(PinForm.proposalDelay);
    await t.pumpAndSettle();
    expect(
      t
          .widget<TextField>(find.byKey(const Key('pin-form-title')))
          .controller!
          .text,
      'Kod do bramy',
    );
    await t.tap(find.byKey(const Key('pin-form-save')));
    await t.pumpAndSettle();
    expect(writer.created.single.name, 'Kod do bramy');
    expect(writer.created.single.text, 'Brama: 1234#');
    expect(writer.created.single.aliases, ['brama']);
    // The saved pin is open on the right, and in the list.
    expect(find.byKey(const Key('pin-edit')), findsOneWidget);
    expect(find.text('Kod do bramy'), findsWidgets);
  });

  testWidgets('a typed title is not replaced by a proposal', (t) async {
    final repo = FakePinsRepository(samplePins());
    final writer = FakePinWriter(repo, proposal: 'Propozycja');
    await t.pumpWidget(
      await _host(apiBaseUrl: url, repo: repo, writer: writer),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pins-new')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('pin-form-title')), 'Mój tytuł');
    await t.enterText(find.byKey(const Key('pin-form-text')), 'coś');
    await t.pump(PinForm.proposalDelay);
    await t.pumpAndSettle();
    expect(
      t
          .widget<TextField>(find.byKey(const Key('pin-form-title')))
          .controller!
          .text,
      'Mój tytuł',
    );
  });

  testWidgets('an edit sends only what changed', (t) async {
    final repo = FakePinsRepository(samplePins());
    final writer = FakePinWriter(repo);
    await t.pumpWidget(
      await _host(apiBaseUrl: url, repo: repo, writer: writer),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pin-row-r1')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pin-edit')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('pin-form-title')), 'Hydraulik');
    await t.tap(find.byKey(const Key('pin-form-save')));
    await t.pumpAndSettle();
    expect(writer.edits.single, ('r1', 'Hydraulik', null));
    expect(find.text('Hydraulik'), findsWidgets);
  });

  testWidgets('a refused save keeps the form and shows PA\'s message', (
    t,
  ) async {
    final repo = FakePinsRepository(samplePins());
    final writer = FakePinWriter(
      repo,
      refuse: PinRefusedException(
        'name_taken',
        'Pinezka „Rozmiar buta córki” już istnieje, wybierz inny tytuł',
      ),
    );
    await t.pumpWidget(
      await _host(apiBaseUrl: url, repo: repo, writer: writer),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pin-row-r1')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pin-edit')));
    await t.pumpAndSettle();
    await t.enterText(
      find.byKey(const Key('pin-form-title')),
      'Rozmiar buta córki',
    );
    await t.tap(find.byKey(const Key('pin-form-save')));
    await t.pumpAndSettle();
    expect(find.textContaining('już istnieje'), findsOneWidget);
    expect(find.byKey(const Key('pin-form-save')), findsOneWidget);
  });

  testWidgets('a form left for another pin comes back as a draft', (t) async {
    final repo = FakePinsRepository(samplePins());
    await t.pumpWidget(await _host(apiBaseUrl: url, repo: repo));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pins-new')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('pin-form-title')), 'Szkic');
    await t.enterText(find.byKey(const Key('pin-form-text')), 'pół myśli');
    await t.tap(find.byKey(const Key('pin-row-r2')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pins-new')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('pin-form-draft')), findsOneWidget);
    expect(find.text('pół myśli'), findsOneWidget);
    await t.tap(find.byKey(const Key('pin-form-draft-discard')));
    await t.pumpAndSettle();
    expect(find.text('pół myśli'), findsNothing);
  });

  testWidgets('Anuluj drops the draft', (t) async {
    final repo = FakePinsRepository(samplePins());
    await t.pumpWidget(await _host(apiBaseUrl: url, repo: repo));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pins-new')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('pin-form-title')), 'Szkic');
    await t.tap(find.byKey(const Key('pin-form-cancel')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pins-new')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('pin-form-draft')), findsNothing);
  });

  testWidgets('Odepnij asks, unpins and leaves the list', (t) async {
    final repo = FakePinsRepository(samplePins());
    await t.pumpWidget(await _host(apiBaseUrl: url, repo: repo));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pin-row-r1')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pin-unpin')));
    await t.pumpAndSettle();
    expect(find.text('Odpiąć pinezkę?'), findsOneWidget);
    await t.tap(find.byKey(const Key('pin-unpin-confirm')));
    await t.pumpAndSettle();
    expect(repo.unpinned, ['r1']);
    expect(find.byKey(const Key('pin-row-r1')), findsNothing);
    expect(
      find.text('Wybierz pinezkę z listy albo dodaj nową.'),
      findsOneWidget,
    );
  });

  testWidgets('E on a row opens the form; a slow one does not replace what was '
      'opened meanwhile (Z7 D6)', (t) async {
    final repo = FakePinsRepository(samplePins());
    await t.pumpWidget(await _host(apiBaseUrl: url, repo: repo));
    await t.pumpAndSettle();
    final container = ProviderScope.containerOf(
      t.element(find.byType(PinsScreen)),
    );
    await press(t, LogicalKeyboardKey.arrowDown);
    await press(t, LogicalKeyboardKey.keyE);
    expect(container.read(pinPaneProvider), isA<PinPaneForm>());

    final id = samplePins().last.recordId;
    container.read(pinPaneProvider.notifier).state = PinPaneView(id);
    await t.pumpAndSettle();
    final row = t
        .widgetList<KeyRow>(find.byType(KeyRow))
        .firstWhere((r) => r.id == id);
    container.invalidate(pinDetailProvider(id));
    row.onEdit!();
    final other = PinPaneView(samplePins().first.recordId);
    container.read(pinPaneProvider.notifier).state = other;
    await t.pumpAndSettle();
    expect(container.read(pinPaneProvider), same(other));
  });

  testWidgets('the open pin stands beside the list, its boxes counted; a form '
      'typed in stays as the window narrows (Z13)', (t) async {
    t.view.physicalSize = const Size(1300, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final day = DateTime.utc(2026, 12, 20, 12);
    final repo = FakePinsRepository([
      PinDetail(
        recordId: 'r9',
        pinName: 'Na wyjazd',
        text: 'Spakować:\n- [x] bilety\n- [ ] ładowarka\n- [ ] kurtka',
        createdAt: day,
      ),
    ]);
    await t.pumpWidget(await _host(apiBaseUrl: url, repo: repo));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pin-row-r9')));
    await t.pumpAndSettle();
    expect(find.text('1 z 3'), findsOneWidget);
    expect(find.text('przypięte 2026-12-20'), findsOneWidget);
    expect(t.getTopLeft(find.byKey(const Key('pin-edit'))).dx,
        greaterThan(t.getTopRight(find.byKey(const Key('pin-row-r9'))).dx));

    await t.tap(find.byKey(const Key('pins-new')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('pin-form-text')), 'pół myśli');
    t.view.physicalSize = const Size(800, 800);
    await t.pumpAndSettle();
    expect(find.text('pół myśli'), findsOneWidget);
    await t.pump(PinForm.proposalDelay);
    await t.pumpAndSettle();
  });
}
