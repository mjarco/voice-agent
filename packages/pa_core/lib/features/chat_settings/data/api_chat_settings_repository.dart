import 'dart:convert';

import 'package:pa_core/core/models/chat_settings.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/features/chat_settings/domain/chat_settings_repository.dart';

/// `ApiClient`-backed chat settings: `/chat-settings/{day|diet}` and
/// `/matters/{id}/chat-settings`.
class ApiChatSettingsRepository implements ChatSettingsRepository {
  ApiChatSettingsRepository(this._apiClient);

  final ApiClient _apiClient;

  static String _path(ChatRef chat) => switch (chat) {
    DayChat() => '/chat-settings/day',
    DietChat() => '/chat-settings/diet',
    MatterChat(:final matterId) =>
      '/matters/${Uri.encodeComponent(matterId)}/chat-settings',
  };

  @override
  Future<ChatSettings> fetch(ChatRef chat) async =>
      _settings(await _apiClient.get(_path(chat)));

  @override
  Future<ChatSettings> save(
    ChatRef chat, {
    List<String>? groups,
    String prompt = '',
  }) async => _settings(
    await _apiClient.request(
      'PUT',
      _path(chat),
      data: {'groups': groups, 'prompt': prompt},
    ),
  );

  ChatSettings _settings(ApiResult result) {
    switch (result) {
      case ApiSuccess(:final body):
        final json = body == null ? null : jsonDecode(body);
        final data = json is Map<String, dynamic> ? json['data'] : null;
        if (data is! Map<String, dynamic>) {
          throw ChatSettingsException('Brak danych w odpowiedzi');
        }
        return ChatSettings.fromMap(data);
      case ApiPermanentFailure(:final statusCode, :final message, :final body):
        throw ChatSettingsException(
          _serverMessage(body) ??
              (statusCode == 404
                  ? 'Serwer nie zna tych ustawień (starsza wersja PA?)'
                  : message),
        );
      case ApiTransientFailure(:final reason):
        throw ChatSettingsException('Nie udało się połączyć: $reason');
      case ApiNotConfigured():
        throw ChatSettingsException('Brak adresu serwera');
    }
  }

  static String? _serverMessage(String? body) {
    if (body == null) return null;
    try {
      final json = jsonDecode(body);
      final error = json is Map<String, dynamic> ? json['error'] : null;
      final msg = error is Map<String, dynamic> ? error['message'] : null;
      return msg is String && msg.isNotEmpty ? msg : null;
    } on FormatException {
      return null;
    }
  }
}
