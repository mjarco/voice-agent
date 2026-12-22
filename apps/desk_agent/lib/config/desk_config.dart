/// The desk-agent window's connection to personal-agent. The URL is the API
/// base the client talks to (e.g. `http://host:8898/api/v1`); the token is the
/// bearer token, kept in the OS keychain, never in plain preferences.
class DeskConfig {
  const DeskConfig({
    this.apiBaseUrl,
    this.apiToken,
    this.remindersEnabled = true,
    this.reminderLeadMinutes = defaultReminderLeadMinutes,
  });

  final String? apiBaseUrl;
  final String? apiToken;

  /// A6: whether desk-agent sounds the agenda reminders, and how long before a
  /// timed event or commitment (minutes). Owner's Settings.
  final bool remindersEnabled;
  final int reminderLeadMinutes;

  static const defaultReminderLeadMinutes = 3;

  /// Minutes the Settings stepper allows; keeps the lead sane.
  static const minReminderLeadMinutes = 0;
  static const maxReminderLeadMinutes = 60;

  /// True once an address is set; the sections stay behind a prompt until then.
  bool get isConfigured => apiBaseUrl != null && apiBaseUrl!.trim().isNotEmpty;

  static const _sentinel = Object();

  DeskConfig copyWith({
    Object? apiBaseUrl = _sentinel,
    Object? apiToken = _sentinel,
    bool? remindersEnabled,
    int? reminderLeadMinutes,
  }) {
    return DeskConfig(
      apiBaseUrl:
          apiBaseUrl == _sentinel ? this.apiBaseUrl : apiBaseUrl as String?,
      apiToken: apiToken == _sentinel ? this.apiToken : apiToken as String?,
      remindersEnabled: remindersEnabled ?? this.remindersEnabled,
      reminderLeadMinutes: reminderLeadMinutes ?? this.reminderLeadMinutes,
    );
  }
}
