import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:pa_core/features/metrics/domain/metrics.dart';

import 'package:desk_agent/features/charts/charts_providers.dart';
import 'package:desk_agent/features/charts/metric_words.dart';

/// One day: its numbers beside the usual ones, the places, and the way on a
/// map. A click on a chart brings a day here.
class DayPanel extends ConsumerWidget {
  const DayPanel({super.key, required this.day, required this.report});

  final DateTime day;
  final MetricsReport report;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final value = ref.watch(metricsDayProvider(day));
    void show(DateTime d) => ref.read(chartsDayProvider.notifier).state = d;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${fullDay(day)}${day == report.asOf ? ', jak dotąd' : ''}',
                    key: const Key('charts-day'),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Dzień wcześniej',
                  onPressed: () =>
                      show(DateTime(day.year, day.month, day.day - 1)),
                  icon: const Icon(Icons.chevron_left),
                ),
                IconButton(
                  tooltip: 'Wybierz dzień',
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: day,
                      firstDate: DateTime(2015),
                      lastDate: report.asOf,
                    );
                    if (picked != null && context.mounted) show(picked);
                  },
                  icon: const Icon(Icons.calendar_today_outlined, size: 20),
                ),
                IconButton(
                  tooltip: 'Dzień później',
                  onPressed: day.isBefore(report.asOf)
                      ? () => show(DateTime(day.year, day.month, day.day + 1))
                      : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            const SizedBox(height: 8),
            value.when(
              // Keeps what it shows while it reads again (a change notice, ⌘R).
              skipLoadingOnReload: true,
              loading: () => const SizedBox(
                height: 320,
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Row(
                  children: [
                    Expanded(child: Text('$e')),
                    TextButton(
                      onPressed: () => ref.invalidate(metricsDayProvider(day)),
                      child: const Text('Spróbuj ponownie'),
                    ),
                  ],
                ),
              ),
              data: (d) => LayoutBuilder(
                builder: (context, box) {
                  final numbers = _Numbers(day: d, report: report);
                  if (d.track.isEmpty) return numbers;
                  final map = SizedBox(height: 320, child: _Track(day: d));
                  if (box.maxWidth < 700) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [numbers, const SizedBox(height: 12), map],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 2, child: numbers),
                      const SizedBox(width: 16),
                      Expanded(flex: 3, child: map),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Numbers extends StatelessWidget {
  const _Numbers({required this.day, required this.report});

  final MetricsDay day;
  final MetricsReport report;

  /// The usual day of a metric; the cost's usual is of 30 days.
  double? _usual(String key) {
    for (final m in report.metrics) {
      if (m.key != key) continue;
      final usual = m.headline.usual;
      return usual != null && m.bucket == 'month' ? usual / 30 : usual;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    final numbers = [
      for (final n in day.numbers)
        if (metricNames.containsKey(n.key) && metricUnits.containsKey(n.unit))
          n,
    ];
    final hours = switch (day.hours) {
      null => null,
      final h => awakeParts(h, day.asleep),
    };
    final places = [
      for (final p in day.places)
        if (p.hours >= 1 / 12) p,
    ];
    TableRow row(List<String> cells, [TextStyle? style]) => TableRow(
      children: [
        for (final (i, c) in cells.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Text(
              c,
              style: style,
              textAlign: i == 0 ? TextAlign.start : TextAlign.end,
            ),
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (numbers.isEmpty)
          Text('Brak liczb z tego dnia.', style: small)
        else
          Table(
            columnWidths: const {0: FlexColumnWidth(1.6)},
            children: [
              row(['', 'Ten dzień', 'Zwykle'], small),
              for (final n in numbers)
                row([
                  metricNames[n.key]!.$1,
                  metricUnits[n.unit]!.value(n.value),
                  switch (_usual(n.key)) {
                    null => '–',
                    final u => metricUnits[n.unit]!.value(u),
                  },
                ]),
            ],
          ),
        const SizedBox(height: 12),
        Text(
          hours == null
              ? 'Brak położenia telefonu z tego dnia.'
              : 'Od północy do północy: '
                '${[
                  for (final (key, name) in placeParts)
                    if ((hours[key] ?? 0) >= 1 / 60)
                      '$name ${hoursText(hours[key]!)}',
                ].join(' · ')}',
        ),
        if (places.isNotEmpty) ...[
          const SizedBox(height: 8),
          Table(
            columnWidths: const {0: FlexColumnWidth(1.6)},
            children: [
              row(['Miejsce', 'Czas'], small),
              for (final p in places) row([p.name, hoursText(p.hours)]),
            ],
          ),
        ],
      ],
    );
  }
}

/// The day's positions on OpenStreetMap's tiles, as on Miejsca: the tile
/// server sees the area looked at, never a position.
class _Track extends ConsumerWidget {
  const _Track({required this.day});

  final MetricsDay day;

  /// On the tiles, which are light in either theme.
  static const _line = Color(0xFF1B64BE);
  static const _dot = Color(0xFFE76624);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final points = [
      for (final p in day.track) LatLng(p.latitude, p.longitude),
    ];
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: FlutterMap(
        // Another day fits its own way.
        key: ValueKey(day.day),
        options: MapOptions(
          initialCameraFit: CameraFit.coordinates(
            coordinates: points,
            padding: const EdgeInsets.all(28),
            maxZoom: 15,
          ),
          // The wheel scrolls the page over the map, and so do two fingers
          // on a trackpad (_TrackpadScrollsPage); +/- is a double click or a
          // pinch.
          interactionOptions: const InteractionOptions(
            flags:
                InteractiveFlag.all &
                ~InteractiveFlag.scrollWheelZoom &
                ~InteractiveFlag.rotate,
          ),
        ),
        children: [
          if (ref.watch(chartsMapTilesProvider))
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'casa.jarco.deskAgent',
              maxZoom: 19,
            ),
          PolylineLayer(
            polylines: [
              Polyline(
                points: points,
                color: _line.withValues(alpha: 0.75),
                strokeWidth: 3,
              ),
            ],
          ),
          CircleLayer(
            circles: [
              for (final p in points)
                CircleMarker(
                  point: p,
                  radius: 3,
                  color: _dot.withValues(alpha: 0.8),
                ),
            ],
          ),
          SimpleAttributionLayer.singleLink(
            text: '© OpenStreetMap contributors',
          ),
          const _TrackpadScrollsPage(),
        ],
      ),
    );
  }
}

/// Hands a vertical two-finger scroll over the map to the page around it.
///
/// Flutter sends such a scroll as a drag, which the map would take for its
/// own. This layer lies on the map, so its recognizer decides first; a pinch
/// and a mouse drag still reach the map.
class _TrackpadScrollsPage extends StatefulWidget {
  const _TrackpadScrollsPage();

  @override
  State<_TrackpadScrollsPage> createState() => _TrackpadScrollsPageState();
}

class _TrackpadScrollsPageState extends State<_TrackpadScrollsPage> {
  Drag? _drag;

  @override
  void dispose() {
    _drag?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      gestures: {
        VerticalDragGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<VerticalDragGestureRecognizer>(
              () => VerticalDragGestureRecognizer(
                debugOwner: this,
                supportedDevices: {PointerDeviceKind.trackpad},
              ),
              (recognizer) => recognizer
                ..onStart = (details) {
                  _drag = Scrollable.maybeOf(
                    context,
                    axis: Axis.vertical,
                  )?.position.drag(details, () => _drag = null);
                }
                ..onUpdate = ((details) => _drag?.update(details))
                ..onEnd = ((details) => _drag?.end(details))
                ..onCancel = (() => _drag?.cancel()),
            ),
      },
      child: const SizedBox.expand(),
    );
  }
}
