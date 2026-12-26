import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/testing/fake_chat_settings_repository.dart';
import 'package:pa_core/testing/fake_matters_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/app/desk_keys.dart';
import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/core/chat_settings_provider.dart';
import 'package:desk_agent/core/progress/progress_providers.dart';
import 'package:desk_agent/features/matters/matter_page.dart';
import 'package:desk_agent/features/matters/matters_providers.dart';

/// A pinned matter (personal-agent's ADR-CORE-158) and its chat's settings
/// (ADR-CHAT-159) on the matter's page.

class InMemoryTokenStore implements TokenStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
  @override
  Future<void> delete() async => value = null;
}

FakeMattersRepository _repo({bool standing = false}) {
  final m = MatterSummary.fromMap({
    'id': 'm1',
    'title': 'Trening',
    'status': 'active',
    'standing': standing,
    'state_line': standing ? 'następny: dzień B' : '',
  });
  return FakeMattersRepository(
    matters: [m],
    details: {'m1': MatterDetail(matter: m)},
  );
}

Future<Widget> _host(FakeMattersRepository repo, FakeChatSettingsRepository settings) async {
  SharedPreferences.setMockInitialValues({'pa_api_base_url': 'http://host:8898/api/v1'});
  final service = DeskConfigService(
    prefs: await SharedPreferences.getInstance(),
    tokenStore: InMemoryTokenStore(),
  );
  return ProviderScope(
    overrides: [
      deskConfigServiceProvider.overrideWithValue(service),
      mattersRepositoryProvider.overrideWithValue(repo),
      mattersClockProvider.overrideWithValue(() => DateTime(2026, 12, 26, 10)),
      matterTasksProvider.overrideWith((ref, id) async => const []),
      chatSettingsRepositoryProvider.overrideWithValue(settings),
    ],
    child: const MaterialApp(home: DeskKeys(child: MatterPage(matterId: 'm1'))),
  );
}

Future<void> _wide(WidgetTester t) async {
  t.view.physicalSize = const Size(1400, 1000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

void main() {
  testWidgets('the pin pins the matter; a pinned one shows its line to correct', (t) async {
    await _wide(t);
    final repo = _repo();
    await t.pumpWidget(await _host(repo, FakeChatSettingsRepository()));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('matter-field-state-line')), findsNothing);
    expect(find.byTooltip('Przypnij na Dziś'), findsOneWidget);

    final container = ProviderScope.containerOf(t.element(find.byType(MatterPage)));
    int changes() => container.read(progressChangesProvider);
    final before = changes();
    await t.tap(find.byKey(const Key('matter-pin')));
    await t.pumpAndSettle();
    expect(repo.calls.last, contains('standing=true'));
    expect(find.byTooltip('Odepnij z Dziś'), findsOneWidget);
    expect(find.byKey(const Key('matter-field-state-line')), findsOneWidget);
    expect(changes(), before + 1, reason: 'Dziś reads itself again after a pin');

    await t.tap(find.byKey(const Key('matter-edit-state-line')));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(find.byKey(const Key('matter-text-field'))).maxLength, 120,
        reason: "PA's limit of the line");
    await t.enterText(find.byKey(const Key('matter-text-field')), 'następny: dzień A');
    await t.tap(find.byKey(const Key('matter-text-save')));
    await t.pumpAndSettle();
    expect(repo.calls.last, contains('line=następny: dzień A'));
    expect(find.text('następny: dzień A'), findsOneWidget);
    expect(changes(), before + 2, reason: 'and after a new line');
  });

  testWidgets('unpin takes it off Dziś', (t) async {
    await _wide(t);
    final repo = _repo(standing: true);
    await t.pumpWidget(await _host(repo, FakeChatSettingsRepository()));
    await t.pumpAndSettle();
    expect(find.text('następny: dzień B'), findsOneWidget);
    await t.tap(find.byKey(const Key('matter-pin')));
    await t.pumpAndSettle();
    expect(repo.calls.last, contains('standing=false'));
    expect(find.byKey(const Key('matter-field-state-line')), findsNothing);
  });

  testWidgets('the chat settings: a group added and instructions saved', (t) async {
    await _wide(t);
    final settings = FakeChatSettingsRepository();
    await t.pumpWidget(await _host(_repo(), settings));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('matter-chat-settings')));
    await t.pumpAndSettle();
    expect(find.text('Rozmowa o sprawie: Trening'), findsOneWidget);
    final health = find.byKey(const Key('chat-group-health'));
    expect(t.widget<CheckboxListTile>(health).value, isFalse);
    await t.tap(health);
    await t.enterText(find.byKey(const Key('chat-prompt')), '  Przed wskazówkami sprawdź sen.  ');
    await t.tap(find.byKey(const Key('chat-settings-save')));
    await t.pumpAndSettle();
    expect(settings.saves.single,
        'matter:m1 groups=matters,matter_files,tasks,health prompt=Przed wskazówkami sprawdź sen.');
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('the default groups are sent as the default, not as a list', (t) async {
    await _wide(t);
    final settings = FakeChatSettingsRepository();
    await t.pumpWidget(await _host(_repo(), settings));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('matter-chat-settings')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('chat-group-health')));
    await t.tap(find.byKey(const Key('chat-groups-default')));
    await t.tap(find.byKey(const Key('chat-settings-save')));
    await t.pumpAndSettle();
    expect(settings.saves.single, 'matter:m1 groups=null prompt=');
  });

  testWidgets('a failed read says why and offers no save', (t) async {
    await _wide(t);
    final settings = FakeChatSettingsRepository()..error = Exception('Serwer nie zna tych ustawień');
    await t.pumpWidget(await _host(_repo(), settings));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('matter-chat-settings')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('chat-settings-error')), findsOneWidget);
    expect(t.widget<FilledButton>(find.byKey(const Key('chat-settings-save'))).onPressed, isNull);
  });
}
