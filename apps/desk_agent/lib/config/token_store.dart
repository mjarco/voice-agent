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
///
/// On macOS it uses the file-based login keychain
/// (`useDataProtectionKeyChain: false`) rather than the data-protection
/// keychain, which would demand a `keychain-access-groups` entitlement and so
/// a development signing certificate — unavailable for a locally built,
/// ad-hoc-signed desktop app. The login keychain needs neither.
class SecureTokenStore implements TokenStore {
  const SecureTokenStore([
    this._storage = const FlutterSecureStorage(
      mOptions: MacOsOptions(useDataProtectionKeyChain: false),
    ),
  ]);

  final FlutterSecureStorage _storage;
  static const _key = 'pa_api_token';

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String value) => _storage.write(key: _key, value: value);

  @override
  Future<void> delete() => _storage.delete(key: _key);
}
