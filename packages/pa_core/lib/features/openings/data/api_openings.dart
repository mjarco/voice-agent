import 'dart:convert';

import 'package:pa_core/core/models/opened.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/core/network/openings_port.dart';

/// `ApiClient`-backed [OpeningsPort]; [client] is `desk` or `phone`.
class ApiOpenings implements OpeningsPort {
  ApiOpenings(this._api, {required this.client});

  final ApiClient _api;
  final String client;

  @override
  Future<OpeningsSent> send(List<Opening> openings) async {
    final result = await _api.postJson(
      '/openings',
      data: {
        'client': client,
        'openings': [for (final o in openings) o.toMap()],
      },
    );
    return switch (result) {
      ApiSuccess() => OpeningsSent.settled,
      // A token may be corrected; anything else refused, an older PA without
      // the log too, stays refused.
      ApiPermanentFailure(statusCode: 401 || 403) => OpeningsSent.later,
      ApiPermanentFailure() => OpeningsSent.settled,
      ApiTransientFailure() || ApiNotConfigured() => OpeningsSent.later,
    };
  }

  @override
  Future<List<OpenedRow>> recent() async {
    final result = await _api.get('/activity/opened');
    // The screen keeps the list it has.
    if (result is ApiTransientFailure) throw OpeningsUnread();
    if (result is! ApiSuccess) return const [];
    try {
      final json = jsonDecode(result.body ?? '');
      final data = json is Map<String, dynamic> ? json['data'] : null;
      return data is List
          ? data.map(OpenedRow.tryFromMap).nonNulls.toList()
          : const [];
    } on FormatException {
      return const [];
    }
  }
}
