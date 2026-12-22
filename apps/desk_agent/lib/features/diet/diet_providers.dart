import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/diet/data/api_diet_repository.dart';
import 'package:pa_core/features/diet/domain/diet_models.dart';
import 'package:pa_core/features/diet/domain/diet_repository.dart';

import 'package:desk_agent/core/api_client_provider.dart';

final dietRepositoryProvider = Provider<DietRepository>((ref) {
  return ApiDietRepository(ref.watch(apiClientProvider));
});

String _today([DateTime? now]) {
  final d = now ?? DateTime.now();
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '${d.year}-$m-$day';
}

/// The owner's diet for today, read from personal-agent (`GET /diet/day`):
/// what was eaten, what's planned, and how it sits against the target.
/// Read-only in this slice (A3 D10); logging a meal comes later.
final dietDayProvider = FutureProvider.autoDispose<DietDay>((ref) {
  return ref.watch(dietRepositoryProvider).day(_today());
});
