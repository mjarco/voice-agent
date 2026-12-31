import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/core/chat_settings_provider.dart';
import 'package:desk_agent/features/settings/settings_screen.dart';
import 'package:pa_core/testing/fake_chat_settings_repository.dart';

class InMemoryTokenStore implements TokenStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
  @override
  Future<void> delete() async => value = null;
}

void main() {
  testWidgets('Zapisz persists the URL to prefs and the token to the keychain',
      (t) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final tokens = InMemoryTokenStore();
    final service = DeskConfigService(prefs: prefs, tokenStore: tokens);

    await t.pumpWidget(ProviderScope(
      overrides: [deskConfigServiceProvider.overrideWithValue(service)],
      child: const MaterialApp(home: SettingsScreen()),
    ));
    await t.pumpAndSettle();

    // Field 0 is the API URL, field 1 the token.
    await t.enterText(find.byType(TextField).at(0), 'http://host:8898/api/v1');
    await t.enterText(find.byType(TextField).at(1), 'tok-123');
    await t.tap(find.text('Zapisz'));
    await t.pumpAndSettle();

    expect(prefs.getString('pa_api_base_url'), 'http://host:8898/api/v1');
    expect(tokens.value, 'tok-123');

    final container =
        ProviderScope.containerOf(t.element(find.byType(MaterialApp)));
    expect(container.read(deskConfigProvider).apiBaseUrl,
        'http://host:8898/api/v1');
    expect(container.read(deskConfigProvider).apiToken, 'tok-123');
  });

  // ADR-CHAT-159 of personal-agent: the chats Dzień and Jedzenie are set
  // here, each with its tools and instructions.
  testWidgets('Rozmowy opens the settings of Jedzenie and saves them', (t) async {
    t.view.physicalSize = const Size(1200, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    final service = DeskConfigService(
      prefs: await SharedPreferences.getInstance(),
      tokenStore: InMemoryTokenStore(),
    );
    final settings = FakeChatSettingsRepository(defaults: const ['matters']);
    await t.pumpWidget(ProviderScope(
      overrides: [
        deskConfigServiceProvider.overrideWithValue(service),
        chatSettingsRepositoryProvider.overrideWithValue(settings),
      ],
      child: const MaterialApp(home: SettingsScreen()),
    ));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('settings-chat-day')), findsOneWidget);
    await t.tap(find.byKey(const Key('settings-chat-diet')));
    await t.pumpAndSettle();
    expect(find.text('Rozmowa: Jedzenie'), findsOneWidget);
    await t.enterText(find.byKey(const Key('chat-prompt')), 'Liczę białko, nie kalorie.');
    await t.tap(find.byKey(const Key('chat-settings-save')));
    await t.pumpAndSettle();
    expect(settings.saves.single, 'diet groups=null prompt=Liczę białko, nie kalorie.');
  });

  testWidgets('two columns; what is typed stays when the window turns narrow',
      (t) async {
    t.view.physicalSize = const Size(1100, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    final service = DeskConfigService(
      prefs: await SharedPreferences.getInstance(),
      tokenStore: InMemoryTokenStore(),
    );
    await t.pumpWidget(ProviderScope(
      overrides: [deskConfigServiceProvider.overrideWithValue(service)],
      child: const MaterialApp(home: SettingsScreen()),
    ));
    await t.pumpAndSettle();
    expect(find.text('brak adresu'), findsOneWidget);
    final field = find.byType(TextField).first;
    double left(String key) => t.getTopLeft(find.byKey(Key(key))).dx;
    expect(left('settings-chat-day'), greaterThan(500));
    await t.enterText(field, 'http://host');
    t.view.physicalSize = const Size(700, 900);
    await t.pumpAndSettle();
    expect(left('settings-chat-day'), lessThan(100));
    expect(find.text('http://host'), findsOneWidget);
  });
}
