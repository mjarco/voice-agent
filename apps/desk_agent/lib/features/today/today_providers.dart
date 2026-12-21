import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/today.dart';
import 'package:pa_core/features/today/data/api_today_repository.dart';
import 'package:pa_core/features/today/domain/today_repository.dart';

import 'package:desk_agent/core/api_client_provider.dart';

final todayRepositoryProvider = Provider<TodayRepository>((ref) {
  return ApiTodayRepository(ref.watch(apiClientProvider));
});

/// The owner's day, read from personal-agent. Refetched on refresh and whenever
/// the client (address/token) changes.
final todayProvider = FutureProvider.autoDispose<TodayView>((ref) {
  return ref.watch(todayRepositoryProvider).fetchToday();
});
