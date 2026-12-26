import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/chat_settings.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/core/models/today.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/features/chat_settings/data/api_chat_settings_repository.dart';
import 'package:pa_core/features/chat_settings/domain/chat_settings_repository.dart';
import 'package:pa_core/features/matters/data/api_matters_repository.dart';

class _StubApiClient extends ApiClient {
  _StubApiClient() : super(baseUrl: 'https://test.com/api/v1');

  ApiResult next = const ApiSuccess(body: '{"data":{}}');
  final requests = <(String, String, Map<String, dynamic>?)>[];

  @override
  Future<ApiResult> get(String path, {Map<String, dynamic>? queryParameters}) async {
    requests.add(('GET', path, null));
    return next;
  }

  @override
  Future<ApiResult> patch(String path, {Map<String, dynamic>? data}) async {
    requests.add(('PATCH', path, data));
    return next;
  }

  @override
  Future<ApiResult> request(String method, String path,
      {Map<String, dynamic>? data, Map<String, dynamic>? queryParameters}) async {
    requests.add((method, path, data));
    return next;
  }
}

const _settings = {
  'subject': 'matter',
  'matter_id': 'm1',
  'default': false,
  'groups': ['matters', 'health'],
  'default_groups': ['matters', 'matter_files', 'tasks'],
  'prompt': 'Przed wskazówkami sprawdź sen.',
  'max_prompt': 4000,
  'updated_at': '2026-12-26T12:00:00Z',
  'tool_groups': [
    {'id': 'matters', 'label': 'Sprawy', 'tools': ['get_matter']},
    {'id': 'health', 'label': 'Zdrowie z zegarka', 'tools': ['get_health']},
  ],
};

void main() {
  group('pinned matters (ADR-CORE-158 of personal-agent)', () {
    test('a matter carries its pin and its line of state', () {
      final m = MatterSummary.fromMap({
        'id': 'm1',
        'title': 'Trening',
        'standing': true,
        'standing_at': '2026-12-01T12:00:00Z',
        'state_line': 'następny: dzień B',
        'state_line_at': '2026-12-02T08:00:00Z',
      });
      expect(m.standing, isTrue);
      expect(m.standingAt, DateTime.utc(2026, 12, 1, 12));
      expect(m.stateLine, 'następny: dzień B');
      expect(m.stateLineAt, isNotNull);
      final old = MatterSummary.fromMap({'id': 'm2', 'title': 'Stara'});
      expect(old.standing, isFalse);
      expect(old.stateLine, '');
    });

    test('Dziś lists pinned matters apart, none from an older server', () {
      final ms = TodayMatters.fromMap({
        'in_progress': 1,
        'items': [
          {'id': 'a', 'title': 'Zwykła', 'line': 'x'},
        ],
        'more': 0,
        'pinned': [
          {'id': 't', 'title': 'Trening', 'line': 'następny: dzień B', 'line_at': '2026-12-02T08:00:00Z'},
        ],
      });
      expect(ms.pinned.single.title, 'Trening');
      expect(ms.pinned.single.lineAt, isNotNull);
      expect(ms.items.single.id, 'a');
      expect(TodayMatters.fromMap({'in_progress': 0, 'items': [], 'more': 0}).pinned, isEmpty);
    });

    test('editMatter sends only the pin and the line it was given', () async {
      final api = _StubApiClient()
        ..next = const ApiSuccess(body: '{"data":{"id":"m1","title":"Trening","standing":true}}');
      final repo = ApiMattersRepository(api);
      final d = await repo.editMatter('m1', standing: true, stateLine: 'dzień B');
      expect(d.matter.standing, isTrue);
      expect(api.requests.single.$3, {'standing': true, 'state_line': 'dzień B', 'source': 'phone'});
    });
  });

  group('chat settings (ADR-CHAT-159 of personal-agent)', () {
    test('reads a chat by its path', () async {
      final api = _StubApiClient()..next = ApiSuccess(body: jsonEncode({'data': _settings}));
      final repo = ApiChatSettingsRepository(api);
      final s = await repo.fetch(const MatterChat('m 1'));
      expect(api.requests.single.$2, '/matters/m%201/chat-settings');
      expect(s.isDefault, isFalse);
      expect(s.groups, ['matters', 'health']);
      expect(s.toolGroups.map((g) => g.label), ['Sprawy', 'Zdrowie z zegarka']);
      expect(s.prompt, 'Przed wskazówkami sprawdź sen.');
      await repo.fetch(const DayChat());
      await repo.fetch(const DietChat());
      expect(api.requests.map((r) => r.$2).skip(1), ['/chat-settings/day', '/chat-settings/diet']);
    });

    test('save PUTs the whole configuration, null groups for the default', () async {
      final api = _StubApiClient()..next = ApiSuccess(body: jsonEncode({'data': _settings}));
      final repo = ApiChatSettingsRepository(api);
      await repo.save(const DayChat(), prompt: 'Mów krótko.');
      final (method, path, data) = api.requests.single;
      expect((method, path), ('PUT', '/chat-settings/day'));
      expect(data, {'groups': null, 'prompt': 'Mów krótko.'});
    });

    test('a refusal shows the server message; 404 says the server is older', () async {
      final api = _StubApiClient()
        ..next = const ApiPermanentFailure(
            statusCode: 422,
            message: 'Unprocessable',
            body: '{"error":{"code":"invalid_request","message":"unknown tool group \\"x\\""}}');
      final repo = ApiChatSettingsRepository(api);
      await expectLater(
          repo.save(const DietChat(), groups: ['x']),
          throwsA(isA<ChatSettingsException>()
              .having((e) => e.message, 'message', 'unknown tool group "x"')));
      api.next = const ApiPermanentFailure(statusCode: 404, message: 'Not Found');
      await expectLater(
          repo.fetch(const DayChat()),
          throwsA(isA<ChatSettingsException>()
              .having((e) => e.message, 'message', contains('starsza wersja'))));
    });

    test('an older answer without groups still reads', () {
      final s = ChatSettings.fromMap({'subject': 'day'});
      expect(s.isDefault, isTrue);
      expect(s.groups, isEmpty);
      expect(s.maxPrompt, 4000);
    });
  });
}
