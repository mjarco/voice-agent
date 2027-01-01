import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:voice_agent/core/providers/progress_changes_provider.dart';
import 'package:pa_core/core/network/nature_port.dart';
import 'package:voice_agent/core/widgets/nature.dart';
import 'package:voice_agent/core/widgets/progress.dart';
import 'package:voice_agent/core/theme/app_colors.dart';
import 'package:voice_agent/core/widgets/app_bar_actions.dart';
import 'package:voice_agent/core/widgets/glass.dart';
import 'package:pa_core/features/matters/domain/matters_state.dart';
import 'package:voice_agent/features/matters/presentation/matter_dialogs.dart';
import 'package:voice_agent/features/matters/presentation/matter_tree.dart';
import 'package:voice_agent/features/matters/presentation/matters_notifier.dart';
import 'package:voice_agent/features/matters/presentation/matters_providers.dart';

/// The owner's matters (ADR-CORE-118 of personal-agent): the proposed ones to
/// review first, then the rest grouped by status. A tab of the bottom bar,
/// in the place Routines had (ADR-ARCH-012).
class MattersScreen extends ConsumerWidget {
  const MattersScreen({super.key});

  /// The order of the groups below the proposed ones, as the server orders.
  static const _groups = [
    (MatterStatus.active, 'Aktywne'),
    (MatterStatus.waiting, 'Czekają'),
    (MatterStatus.paused, 'Wstrzymane'),
    (MatterStatus.closed, 'Zamknięte'),
    (MatterStatus.unknown, 'Inne'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(mattersNotifierProvider);
    final notifier = ref.read(mattersNotifierProvider.notifier);
    ref.listen<int>(progressChangesProvider, (_, _) => notifier.refresh());

    return Scaffold(
      appBar: AppBar(
        title: const Text('Sprawy'),
        actions: const [AppBarActions()],
      ),
      // Above the floating tab bar, not under it (off-roadmap S3).
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: 84),
        child: FloatingActionButton(
          // Own tag: several tabs keep a "+" mounted at once.
          heroTag: 'matters-new',
          key: const Key('matters-add'),
          tooltip: 'Nowa sprawa',
          onPressed: () async {
            await context.push('/matters/new');
            notifier.refresh();
          },
          child: const Icon(Icons.add),
        ),
      ),
      body: switch (state) {
        MattersListLoading() => const Center(
          child: CircularProgressIndicator(),
        ),
        MattersListLoaded(:final proposed, :final matters) => _list(
          context,
          notifier,
          proposed,
          matters,
        ),
        MattersListError(:final message) => _ErrorState(
          message: message,
          onRetry: notifier.refresh,
        ),
      },
    );
  }

  Widget _list(
    BuildContext context,
    MattersNotifier notifier,
    List<MatterSummary> proposed,
    List<MatterSummary> matters,
  ) {
    Future<void> open(MatterSummary m) async {
      await context.push('/matters/${m.id}');
      // ADR-ARCH-011: what the detail changed shows in the list on return.
      notifier.refresh();
    }

    final now = DateTime.now();
    // A mini matter shows on the page of the one it lives in.
    final top = topMatters(matters);
    return RefreshIndicator(
      onRefresh: notifier.refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        // Room for the "+" button, so it covers no row.
        padding: const EdgeInsets.only(top: 4, bottom: 168),
        children: [
          if (proposed.isEmpty && matters.isEmpty) const _EmptyState(),
          if (proposed.isNotEmpty) ...[
            _Header(
              key: const Key('matters-proposed-header'),
              text: 'Do przejrzenia (${proposed.length})',
            ),
            for (final m in proposed)
              _ProposedCard(
                key: Key('matter-proposed-${m.id}'),
                matter: m,
                onTap: () => open(m),
                onAccept: (status) => _run(
                  context,
                  'przyjąć',
                  () => notifier.accept(m.id, status),
                  notifier,
                ),
                onDrop: () async {
                  if (await confirmDrop(context) != true) return;
                  if (!context.mounted) return;
                  await _run(
                    context,
                    'odrzucić',
                    () => notifier.drop(m.id),
                    notifier,
                  );
                },
              ),
          ],
          for (final (status, label) in _groups)
            if (top.where((m) => m.status == status).toList()
                case final group when group.isNotEmpty) ...[
              _Header(text: label),
              for (final m in group)
                _MatterTile(
                  key: Key('matter-tile-${m.id}'),
                  matter: m,
                  now: now,
                  onTap: () => open(m),
                ),
            ],
        ],
      ),
    );
  }

  Future<void> _run(
    BuildContext context,
    String what,
    Future<bool> Function() action,
    MattersNotifier notifier,
  ) async {
    final ok = await action();
    if (ok || !context.mounted) return;
    showMatterError(context, what, notifier.lastActionError);
  }
}

class _Header extends StatelessWidget {
  const _Header({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 18, 16, 8),
      child: Text(
        text,
        style: theme.textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: 0.8,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _ProposedCard extends StatelessWidget {
  const _ProposedCard({
    super.key,
    required this.matter,
    required this.onTap,
    required this.onAccept,
    required this.onDrop,
  });

  final MatterSummary matter;
  final VoidCallback onTap;
  final void Function(MatterStatus status) onAccept;
  final VoidCallback onDrop;

  @override
  Widget build(BuildContext context) {
    // A proposal is glass with a dashed accent border (off-roadmap S3).
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: CustomPaint(
        foregroundPainter: _DashedBorder(
          color: Theme.of(context).colorScheme.primary,
          radius: 24,
        ),
        child: GlassSurface(
          radius: 24,
          shadow: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                title: Text(
                  matter.title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: matter.lastEntry.isEmpty
                    ? null
                    : Text(
                        matter.lastEntry,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                onTap: onTap,
              ),
              ProposedActions(
                idSuffix: matter.id,
                onAccept: onAccept,
                onDrop: onDrop,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MatterTile extends StatelessWidget {
  const _MatterTile({
    super.key,
    required this.matter,
    required this.now,
    required this.onTap,
  });

  final MatterSummary matter;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final detail = matter.nextStep.isNotEmpty
        ? 'Następny krok: ${matter.nextStep}'
        : matter.lastEntry;
    final muted = theme.colorScheme.onSurfaceVariant;
    // A glass card per matter, so the matters read apart (off-roadmap S3).
    return GlassCard(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.fromLTRB(20, 14, 16, 14),
      onTap: onTap,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        matter.title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (matter.standing)
                      Icon(
                        Icons.push_pin,
                        key: Key('matter-pinned-${matter.id}'),
                        size: 16,
                        color: muted,
                        semanticLabel: 'Przypięta na Dziś',
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  [
                    matter.status.label,
                    if (matter.children.isNotEmpty)
                      miniMattersCount(matter.children.length),
                    if (detail.isNotEmpty) detail,
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
                NatureMark(
                  subject: NatureSubject.matter,
                  id: matter.id,
                  title: matter.title,
                  nature: matter.nature,
                ),
                MatterProgressView(
                  matter: matter,
                  // One next step a card: the owner's own word first.
                  next: matter.nextStep.isEmpty,
                ),
                if (matter.moved case final m?) MovedLine(m),
              ],
            ),
          ),
          if (matter.standingStill) ...[
            const SizedBox(width: 8),
            Text(
              standingStillLabel(matter.daysStill(now)),
              key: Key('matter-still-${matter.id}'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.of(context).warning,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// "stoi od N dni", or "stoi" when the server sent no time to count from.
String standingStillLabel(int? days) => switch (days) {
  null => 'stoi',
  1 => 'stoi od 1 dnia',
  final n => 'stoi od $n dni',
};

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.fromLTRB(32, 96, 32, 0),
      child: Text(
        'Nie ma jeszcze spraw. Stuknij +, by otworzyć nową, albo powiedz o '
        'niej w czacie.',
        textAlign: TextAlign.center,
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.error_outline,
            size: 64,
            color: Theme.of(context).colorScheme.error,
          ),
          const SizedBox(height: 16),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          ElevatedButton(
            key: const Key('matters-retry-button'),
            onPressed: onRetry,
            child: const Text('Spróbuj ponownie'),
          ),
        ],
      ),
    );
  }
}

/// A dashed rounded border: a proposal not yet taken.
class _DashedBorder extends CustomPainter {
  _DashedBorder({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          Radius.circular(radius),
        ).deflate(0.75),
      );
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 10) {
        canvas.drawPath(metric.extractPath(d, d + 6), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) =>
      old.color != color || old.radius != radius;
}
