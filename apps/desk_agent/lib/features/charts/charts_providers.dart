import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/metrics/data/api_metrics_repository.dart';
import 'package:pa_core/features/metrics/domain/metrics.dart';

import 'package:desk_agent/core/changes/pa_changes_provider.dart';
import 'package:desk_agent/core/api_client_provider.dart';

final metricsRepositoryProvider = Provider<MetricsRepository>(
  (ref) => ApiMetricsRepository(ref.watch(apiClientProvider)),
);

/// How many days the charts show; kept while the app runs.
final chartsRangeProvider = StateProvider<int>((ref) => 90);

/// The metrics over the chosen range (`GET /metrics`).
final metricsReportProvider = FutureProvider.autoDispose<MetricsReport>((ref) {
  watchAreas(ref, [PaArea.health]);
  return ref
      .watch(metricsRepositoryProvider)
      .report(ref.watch(chartsRangeProvider));
});

/// The day shown under the charts; null until one is picked: yesterday.
final chartsDayProvider = StateProvider.autoDispose<DateTime?>((ref) => null);

/// One day's numbers, places and track (`GET /metrics/days/{day}`).
final metricsDayProvider = FutureProvider.autoDispose
    .family<MetricsDay, DateTime>(
      (ref, day) => ref.watch(metricsRepositoryProvider).day(day),
    );

/// Whether the day's map draws OpenStreetMap's tiles; off in widget tests,
/// which have no network.
final chartsMapTilesProvider = Provider<bool>((ref) => true);
