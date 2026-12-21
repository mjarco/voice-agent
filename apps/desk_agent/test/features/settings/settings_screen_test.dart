import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/features/settings/settings_screen.dart';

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
}
