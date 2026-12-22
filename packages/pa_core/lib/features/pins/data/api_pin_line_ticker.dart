import 'dart:convert';

import 'package:pa_core/core/models/pin.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/features/pins/data/pin_api_failure.dart';
import 'package:pa_core/features/pins/domain/pin_lines.dart';
import 'package:pa_core/features/pins/domain/pins_repository.dart';

/// `ApiClient`-backed [PinLineTicker]: one call per tick, which personal-agent
/// applies to the pin's current text under its own lock, rather than the
/// client sending the whole text back (an edit made meanwhile would be lost).
class ApiPinLineTicker implements PinLineTicker {
  ApiPinLineTicker(this._apiClient);

  final ApiClient _apiClient;

  @override
  Future<PinDetail> setLine(
    String recordId,
    PinLine line, {
    required bool done,
  }) async {
    final verb = done ? 'check' : 'uncheck';
    final result = await _apiClient.postJson(
      '/pins/$recordId/lines/${line.n}/$verb',
      data: {'text': line.text},
    );
    if (result case ApiSuccess(body: final body)) {
      if (body == null) throw PinsGeneralException('Empty response');
      final data = (jsonDecode(body) as Map<String, dynamic>)['data'];
      final pin = data is Map<String, dynamic> ? data['pin'] : null;
      if (pin is! Map<String, dynamic>) {
        throw PinsGeneralException('Missing data envelope');
      }
      return PinDetail.fromMap(pin);
    }
    throw pinFailure(result);
  }
}
