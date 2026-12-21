/// The desk-agent window's connection to personal-agent. The URL is the API
/// base the client talks to (e.g. `http://host:8898/api/v1`); the token is the
/// bearer token, kept in the OS keychain, never in plain preferences.
class DeskConfig {
  const DeskConfig({this.apiBaseUrl, this.apiToken});

  final String? apiBaseUrl;
  final String? apiToken;

  /// True once an address is set; the sections stay behind a prompt until then.
  bool get isConfigured => apiBaseUrl != null && apiBaseUrl!.trim().isNotEmpty;

  static const _sentinel = Object();

  DeskConfig copyWith({Object? apiBaseUrl = _sentinel, Object? apiToken = _sentinel}) {
    return DeskConfig(
      apiBaseUrl:
          apiBaseUrl == _sentinel ? this.apiBaseUrl : apiBaseUrl as String?,
      apiToken: apiToken == _sentinel ? this.apiToken : apiToken as String?,
    );
  }
}
