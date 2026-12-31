import 'dart:convert';

import 'package:pa_core/core/models/not_done.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/features/routines/domain/routines_repository.dart';

class ApiRoutinesRepository implements RoutinesRepository {
  ApiRoutinesRepository(this._apiClient);

  final ApiClient _apiClient;

  @override
  Future<List<Routine>> fetchRoutines() async {
    final result = await _apiClient.get(
      '/routines',
      queryParameters: {'status': 'all'},
    );
    return _parseList(result, Routine.fromMap);
  }

  @override
  Future<Routine> fetchRoutineDetail(String id) async {
    final result = await _apiClient.get('/routines/$id');
    return _parseSingle(result, Routine.fromMap);
  }

  @override
  Future<List<RoutineOccurrence>> fetchOccurrences(String id) async {
    final result = await _apiClient.get('/routines/$id/occurrences');
    return _parseList(result, RoutineOccurrence.fromMap);
  }

  @override
  Future<Routine> createRoutine(RoutineInput input) async {
    final result =
        await _apiClient.postJson('/routines', data: input.toCreateMap());
    return _parseSingle(result, Routine.fromMap);
  }

  @override
  Future<Routine> editRoutine(String id, RoutinePatch patch) async {
    final result = await _apiClient.patch('/routines/$id', data: patch.toMap());
    return _parseSingle(result, Routine.fromMap);
  }

  @override
  Future<void> resolve(
    String routineId,
    OccurrenceStatus status, {
    String? scheduledFor,
    NotDoneWhy why = NotDoneWhy.none,
  }) async {
    final result = await _apiClient.postJson(
      '/routines/$routineId/resolve',
      data: {
        'scheduled_for': ?scheduledFor,
        'status': status.toJson(),
        if (status == OccurrenceStatus.skipped) ...why.toMap(),
      },
    );
    _throwOnFailure(result);
  }

  @override
  Future<void> postpone(
    String routineId,
    String to, {
    NotDoneWhy why = NotDoneWhy.none,
  }) async => _throwOnFailure(
    await _apiClient.postJson(
      '/routines/$routineId/postpone',
      data: {'to': to, ...why.toMap()},
    ),
  );

  @override
  Future<void> undoPostpone(String routineId) async => _throwOnFailure(
    await _apiClient.delete('/routines/$routineId/postpone'),
  );

  @override
  Future<List<Postponement>> fetchPostponements(String id) async {
    final result = await _apiClient.get('/routines/$id/postponements');
    if (result case ApiPermanentFailure(statusCode: 404)) return const [];
    return _parseList(result, Postponement.fromMap);
  }

  @override
  Future<void> unresolve(String routineId, {String? scheduledFor}) async {
    final query = scheduledFor == null ? '' : '?scheduled_for=$scheduledFor';
    final result =
        await _apiClient.delete('/routines/$routineId/resolve$query');
    _throwOnFailure(result);
  }

  @override
  Future<void> tickStep(
    String routineId,
    String stepId, {
    required bool done,
    String? scheduledFor,
  }) async {
    final path = '/routines/$routineId/steps/$stepId/tick';
    _throwOnFailure(done
        ? await _apiClient
            .postJson(path, data: {'scheduled_for': ?scheduledFor})
        : await _apiClient.delete(scheduledFor == null
            ? path
            : '$path?scheduled_for=$scheduledFor'));
  }

  @override
  Future<void> activateRoutine(String id) async {
    final result = await _apiClient.postJson('/routines/$id/activate');
    _throwOnFailure(result);
  }

  @override
  Future<void> pauseRoutine(String id) async {
    final result = await _apiClient.postJson('/routines/$id/pause');
    _throwOnFailure(result);
  }

  @override
  Future<void> archiveRoutine(String id) async {
    final result = await _apiClient.postJson('/routines/$id/archive');
    _throwOnFailure(result);
  }

  List<T> _parseList<T>(
    ApiResult result,
    T Function(Map<String, dynamic>) fromMap,
  ) {
    switch (result) {
      case ApiSuccess(body: final body):
        if (body == null) throw RoutinesGeneralException('Empty response');
        final json = jsonDecode(body) as Map<String, dynamic>;
        final data = json['data'] as List<dynamic>?;
        if (data == null) throw RoutinesGeneralException('Missing data envelope');
        return data
            .map((e) => fromMap(e as Map<String, dynamic>))
            .toList();
      case ApiPermanentFailure(message: final msg, statusCode: final code):
        throw RoutinesGeneralException('Server error $code: $msg');
      case ApiTransientFailure(reason: final reason):
        throw RoutinesGeneralException(reason);
      case ApiNotConfigured():
        throw RoutinesGeneralException('API not configured');
    }
  }

  T _parseSingle<T>(
    ApiResult result,
    T Function(Map<String, dynamic>) fromMap,
  ) {
    switch (result) {
      case ApiSuccess(body: final body):
        if (body == null) throw RoutinesGeneralException('Empty response');
        final json = jsonDecode(body) as Map<String, dynamic>;
        final data = json['data'] as Map<String, dynamic>?;
        if (data == null) throw RoutinesGeneralException('Missing data envelope');
        return fromMap(data);
      case ApiPermanentFailure():
      case ApiTransientFailure():
      case ApiNotConfigured():
        throw _failure(result);
    }
  }

  void _throwOnFailure(ApiResult result) {
    if (result is ApiSuccess) return;
    throw _failure(result);
  }

  /// The exception for a failed write. The server's own message is shown
  /// when its error envelope has one (it names what to fix); a
  /// `409 overdue_occurrence` carries the owed day.
  RoutinesException _failure(ApiResult result) {
    switch (result) {
      case ApiPermanentFailure(statusCode: final code, body: final body):
        final envelope = _errorEnvelope(body);
        final serverMessage = envelope?.message;
        if (code == 409) {
          final data = envelope?.data;
          final message = serverMessage ?? 'Operation conflict';
          switch (envelope?.code) {
            case 'overdue_occurrence'
                when data?['routine_id'] is String &&
                    data?['scheduled_for'] is String:
              return RoutineOverdueException(
                serverMessage ?? 'An overdue occurrence is still open',
                routineId: data!['routine_id'] as String,
                scheduledFor: data['scheduled_for'] as String,
              );
            case 'already_resolved':
              return RoutineAlreadyResolvedException(message);
            case 'routine_not_active':
              return RoutineNotActiveException(message);
            case 'name_taken':
              return RoutineNameTakenException(message);
          }
          return RoutineConflictException(message);
        }
        if (code == 404) {
          return RoutineNotFoundException(
              serverMessage ?? 'Server error $code: ${result.message}');
        }
        if (envelope?.code == 'invalid_rrule') {
          return RoutineInvalidRRuleException(
              serverMessage ?? 'The schedule has no day left');
        }
        return RoutinesGeneralException(
            serverMessage ?? 'Server error $code: ${result.message}');
      case ApiTransientFailure(reason: final reason):
        return RoutinesGeneralException(reason);
      case ApiNotConfigured():
        return RoutinesGeneralException('API not configured');
      case ApiSuccess():
        return RoutinesGeneralException('Unexpected success');
    }
  }

  static ({String? code, String? message, Map<String, dynamic>? data})?
      _errorEnvelope(String? body) {
    if (body == null || body.isEmpty) return null;
    try {
      final json = jsonDecode(body);
      if (json is! Map<String, dynamic>) return null;
      final error = json['error'];
      final data = json['data'];
      final code = error is Map ? error['code'] : null;
      final message = error is Map ? error['message'] : null;
      return (
        code: code is String ? code : null,
        message: message is String && message.isNotEmpty ? message : null,
        data: data is Map<String, dynamic> ? data : null,
      );
    } on FormatException {
      return null;
    }
  }
}
