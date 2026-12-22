import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/features/pins/data/api_pin_line_ticker.dart';
import 'package:pa_core/features/pins/domain/pin_lines.dart';
import 'package:pa_core/features/pins/domain/pins_repository.dart';

class _StubApiClient extends ApiClient {
  _StubApiClient(this.next) : super(baseUrl: 'https://test.com/api/v1');

  final ApiResult next;
  String? lastPath;
  Map<String, dynamic>? lastData;

  @override
  Future<ApiResult> postJson(String path, {Map<String, dynamic>? data}) async {
    lastPath = path;
    lastData = data;
    return next;
  }
}

String _pinBody(String text) => jsonEncode({
  'data': {
    'pin': {
      'record_id': 'p1',
      'pin_name': 'Zakupy',
      'text': text,
      'created_at': '2026-12-22T10:00:00Z',
    },
  },
});

void main() {
  final line = pinLines('# Zakupy\n- [ ] mleko')[1];

  test(
    'a tick posts check on the line with its text and reads the pin',
    () async {
      final api = _StubApiClient(
        ApiSuccess(body: _pinBody('# Zakupy\n- [x] mleko')),
      );
      final pin = await ApiPinLineTicker(api).setLine('p1', line, done: true);
      expect(api.lastPath, '/pins/p1/lines/1/check');
      expect(api.lastData, {'text': 'mleko'});
      expect(pin.text, '# Zakupy\n- [x] mleko');
    },
  );

  test('an untick posts uncheck', () async {
    final api = _StubApiClient(ApiSuccess(body: _pinBody('x')));
    await ApiPinLineTicker(api).setLine('p1', line, done: false);
    expect(api.lastPath, '/pins/p1/lines/1/uncheck');
  });

  test('a moved line is a refusal with PA\'s message', () async {
    final api = _StubApiClient(
      ApiPermanentFailure(
        statusCode: 409,
        message: 'conflict',
        body: jsonEncode({
          'error': {
            'code': 'line_moved',
            'message': 'Pinezka zmieniła się, odśwież ją',
          },
        }),
      ),
    );
    await expectLater(
      ApiPinLineTicker(api).setLine('p1', line, done: true),
      throwsA(
        isA<PinRefusedException>()
            .having((e) => e.code, 'code', 'line_moved')
            .having(
              (e) => e.message,
              'message',
              'Pinezka zmieniła się, odśwież ją',
            ),
      ),
    );
  });

  test('a gone pin is PinNotFoundException', () async {
    final api = _StubApiClient(
      const ApiPermanentFailure(
        statusCode: 404,
        message: 'not found',
        body: '',
      ),
    );
    await expectLater(
      ApiPinLineTicker(api).setLine('p1', line, done: true),
      throwsA(isA<PinNotFoundException>()),
    );
  });
}
