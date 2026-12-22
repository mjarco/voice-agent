import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';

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
  TestWidgetsFlutterBinding.ensureInitialized();

  test('saves and loads URL (prefs) and token (keychain)', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final tokens = InMemoryTokenStore();
    final service = DeskConfigService(prefs: prefs, tokenStore: tokens);

    await service.saveApiBaseUrl('  http://host:8898/api/v1  ');
    await service.saveApiToken('secret');

    final loaded = await service.load();
    expect(loaded.apiBaseUrl, 'http://host:8898/api/v1'); // trimmed
    expect(loaded.apiToken, 'secret');
    expect(loaded.isConfigured, isTrue);
    // The token is never written to plain preferences.
    expect(prefs.getString('pa_api_token'), isNull);
  });

  test('empty token clears the keychain entry', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final tokens = InMemoryTokenStore()..value = 'old';
    final service = DeskConfigService(prefs: prefs, tokenStore: tokens);

    await service.saveApiToken('   ');
    expect(tokens.value, isNull);
    expect((await service.load()).apiToken, isNull);
  });

  test('a fresh install is not configured', () async {
    SharedPreferences.setMockInitialValues({});
    final service = DeskConfigService(
      prefs: await SharedPreferences.getInstance(),
      tokenStore: InMemoryTokenStore(),
    );
    expect((await service.load()).isConfigured, isFalse);
  });

  test('reminder settings default on, 3 min (A6)', () async {
    SharedPreferences.setMockInitialValues({});
    final service = DeskConfigService(
      prefs: await SharedPreferences.getInstance(),
      tokenStore: InMemoryTokenStore(),
    );
    final loaded = await service.load();
    expect(loaded.remindersEnabled, isTrue);
    expect(loaded.reminderLeadMinutes, 3);
  });

  test('reminder settings round-trip (A6)', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final service =
        DeskConfigService(prefs: prefs, tokenStore: InMemoryTokenStore());

    await service.saveRemindersEnabled(false);
    await service.saveReminderLeadMinutes(10);

    final loaded = await service.load();
    expect(loaded.remindersEnabled, isFalse);
    expect(loaded.reminderLeadMinutes, 10);
  });
}
