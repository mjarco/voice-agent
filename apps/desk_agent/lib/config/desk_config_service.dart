import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/config/desk_config.dart';
import 'package:desk_agent/config/token_store.dart';

/// Sole persistence adapter for [DeskConfig]: the API base URL in
/// SharedPreferences, the token in the keychain ([TokenStore]). No other code
/// reads or writes these keys.
class DeskConfigService {
  DeskConfigService({SharedPreferences? prefs, TokenStore? tokenStore})
      : _prefs = prefs,
        _tokenStore = tokenStore ?? const SecureTokenStore();

  SharedPreferences? _prefs;
  final TokenStore _tokenStore;

  static const _apiBaseUrlKey = 'pa_api_base_url';

  Future<SharedPreferences> get _p async =>
      _prefs ??= await SharedPreferences.getInstance();

  Future<DeskConfig> load() async {
    final prefs = await _p;
    return DeskConfig(
      apiBaseUrl: prefs.getString(_apiBaseUrlKey),
      apiToken: await _tokenStore.read(),
    );
  }

  Future<void> saveApiBaseUrl(String url) async {
    final prefs = await _p;
    await prefs.setString(_apiBaseUrlKey, url.trim());
  }

  Future<void> saveApiToken(String token) async {
    final trimmed = token.trim();
    if (trimmed.isEmpty) {
      await _tokenStore.delete();
    } else {
      await _tokenStore.write(trimmed);
    }
  }
}
