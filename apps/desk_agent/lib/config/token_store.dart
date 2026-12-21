import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Where the bearer token is kept. An interface so the config service can be
/// tested without the platform keychain plugin.
abstract class TokenStore {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> delete();
}

/// The real store: the OS keychain (macOS Keychain, Linux libsecret) via
/// flutter_secure_storage.
class SecureTokenStore implements TokenStore {
  const SecureTokenStore([this._storage = const FlutterSecureStorage()]);

  final FlutterSecureStorage _storage;
  static const _key = 'pa_api_token';

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String value) => _storage.write(key: _key, value: value);

  @override
  Future<void> delete() => _storage.delete(key: _key);
}
