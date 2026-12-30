import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/network/nature_port.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/features/matters/domain/matters_repository.dart';

import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/features/common/nature.dart';
import 'package:desk_agent/features/common/progress.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/matters/matter_dialogs.dart';
import 'package:desk_agent/features/matters/matter_page.dart';
import 'package:desk_agent/features/matters/matter_tree.dart';
import 'package:desk_agent/features/matters/matters_providers.dart';

/// Sprawy — the owner's matters (things that run over days with a state).
/// Since A11 a place to write from: "Nowa" opens a matter, the review's
/// proposals are accepted or dropped on their cards, and a card opens the
/// matter's page. Since A27 a tree: each top-level matter's card holds its
/// mini matters below it, and every matter shows the progress of its whole
/// tree (an older server sends no parents: the flat list as before).
class MattersScreen extends ConsumerWidget {
  const MattersScreen({super.key, this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configured = ref.watch(deskConfigProvider).isConfigured;
    if (!configured) {
      return NotConnected(onOpenSettings: onOpenSettings);
    }

    final matters = ref.watch(mattersProvider);
    // ⌘N a new matter, ⌘R read again (A24 D3).
    return ShortcutScope(
      newLabel: 'Nowa sprawa',
      onNew: () => _newMatter(context, ref),
      onRefresh: () => ref.invalidate(mattersProvider),
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Sprawy',
          onRefresh: () => ref.invalidate(mattersProvider),
          busy: matters.isLoading,
          actions: [
            FilledButton.icon(
              key: const Key('matters-new'),
              onPressed: () => _newMatter(context, ref),
              icon: const Icon(Icons.add),
              label: const Text('Nowa'),
            ),
            const SizedBox(width: 4),
          ],
        ),
        const Divider(height: 1),
        Expanded(
          child: matters.when(
            // Read again after a word on a row, the page stays.
            skipLoadingOnReload: true,
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => SectionError(
              message: '$e',
              onRetry: () => ref.invalidate(mattersProvider),
            ),
            data: (lists) =>
                _MattersBody(proposed: lists.proposed, items: lists.matters),
          ),
        ),
      ],
      ),
    );
  }
}

/// Opens a matter's page; the list is read again on return.
Future<void> openMatter(BuildContext context, WidgetRef ref, String id) async {
  await pushDeskPage<void>(
    context,
    MatterPageRequest(id),
    (_) => MatterPage(matterId: id),
  );
  ref.invalidate(mattersProvider);
}

Future<void> _newMatter(BuildContext context, WidgetRef ref) async {
  final form = await askNewMatter(context);
  if (form == null || !context.mounted) return;
  try {
    final saved = await ref
        .read(mattersRepositoryProvider)
        .createMatter(
          title: form.title,
          keywords: form.keywords,
          nextStep: form.nextStep,
        );
    ref.invalidate(mattersProvider);
    if (context.mounted) await openMatter(context, ref, saved.id);
  } catch (e) {
    if (context.mounted) {
      showMatterError(
        context,
        'otworzyć sprawy',
        e is MattersException ? e.message : '$e',
      );
    }
  }
}

class _MattersBody extends ConsumerWidget {
  const _MattersBody({required this.proposed, required this.items});

  final List<MatterSummary> proposed;
  final List<MatterSummary> items;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (items.isEmpty && proposed.isEmpty) {
      final theme = Theme.of(context);
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.topic_outlined,
              size: 40,
              color: theme.colorScheme.outline,
            ),
            const SizedBox(height: 12),
            Text('Brak spraw.', style: theme.textTheme.bodyLarge),
          ],
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      children: [
        if (proposed.isNotEmpty) ...[
          const _GroupTitle('Do przejrzenia'),
          // The list keys (A24 D4): Enter opens the matter. No ⌘⌫: a matter
          // is closed or dropped on its page, after a question.
          for (final (i, m) in proposed.indexed)
            KeyRow(
              index: i,
              id: m.id,
              onOpen: () => openMatter(context, ref, m.id),
              child: _MatterCard(
              matter: m,
              actions: ProposedActions(
                idSuffix: m.id,
                onAccept: (s) =>
                    _write(context, ref, 'przyjąć', (r) => r.accept(m.id, s)),
                onDrop: () async {
                  if (await confirmDrop(context) != true) return;
                  if (context.mounted) {
                    await _write(context, ref, 'odrzucić', (r) => r.drop(m.id));
                  }
                },
              ),
            ),
            ),
          if (items.isNotEmpty) const _GroupTitle('Sprawy'),
        ],
        // The arrows walk the top-level matters (A24's keys); a mini matter
        // opens by a click on its row, or from its top-level matter's page.
        for (final (i, node) in buildMatterTree(items).indexed)
          KeyRow(
            index: proposed.length + i,
            id: node.matter.id,
            onOpen: () => openMatter(context, ref, node.matter.id),
            onEdit: () => _edit(context, node.matter),
            child: _MatterCard(matter: node.matter, children: node.children),
          ),
      ],
    );
  }

  Future<void> _edit(BuildContext context, MatterSummary m) async {
    // Taken now: the list may be read again, and gone, under the window.
    final container = ProviderScope.containerOf(context, listen: false);
    final saved = await editMatterFields(
      context,
      m,
      (e) => container
          .read(mattersRepositoryProvider)
          .editMatter(
            m.id,
            title: e.title,
            nextStep: e.nextStep,
            waitingFor: e.waitingFor,
            keywords: e.keywords,
          ),
    );
    if (saved) container.invalidate(mattersProvider);
  }

  Future<void> _write(
    BuildContext context,
    WidgetRef ref,
    String what,
    Future<void> Function(MattersRepository r) call,
  ) async {
    try {
      await call(ref.read(mattersRepositoryProvider));
    } catch (e) {
      if (context.mounted) {
        showMatterError(
          context,
          what,
          e is MattersException ? e.message : '$e',
        );
      }
    }
    ref.invalidate(mattersProvider);
  }
}

class _GroupTitle extends StatelessWidget {
  const _GroupTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: Text(
        text.toUpperCase(),
        style: theme.textTheme.labelMedium?.copyWith(
          fontWeight: FontWeight.w600,
          color: theme.colorScheme.onSurfaceVariant,
          letterSpacing: 1.4,
        ),
      ),
    );
  }
}

class _MatterCard extends ConsumerWidget {
  const _MatterCard({
    required this.matter,
    this.actions,
    this.children = const [],
  });

  final MatterSummary matter;
  final Widget? actions;

  /// Its mini matters, with theirs below them (A27).
  final List<MatterTreeNode> children;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Card(
      key: Key('matter-row-${matter.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openMatter(context, ref, matter.id),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // A mini matter whose parent is not listed stands at the top:
              // the path says where it lives.
              if (matter.path.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    '${pathLabel(matter.path.map((p) => p.title))} ›',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      matter.title,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: 12),
                  MatterStatusBadge(status: matter.status),
                ],
              ),
              if (matter.nature != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: NatureMark(
                    subject: NatureSubject.matter,
                    id: matter.id,
                    nature: matter.nature,
                  ),
                ),
              ..._detail(theme),
              if (matter.moved case final m?)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: MovedLine(m),
                ),
              MatterProgressView(matter: matter),
              if (children.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: MiniMatterRows(
                    nodes: children,
                    onOpen: (id) => openMatter(context, ref, id),
                  ),
                ),
              if (actions != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: actions,
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _detail(ThemeData theme) {
    final rows = <Widget>[];
    if (matter.nextStep.isNotEmpty) {
      rows.add(_line(theme, Icons.arrow_forward, matter.nextStep));
    } else if (matter.status == MatterStatus.waiting &&
        matter.waitingFor.isNotEmpty) {
      rows.add(
        _line(theme, Icons.hourglass_empty, 'Czeka na: ${matter.waitingFor}'),
      );
    } else if (matter.lastEntry.isNotEmpty) {
      rows.add(_line(theme, Icons.notes, matter.lastEntry, muted: true));
    }
    if (matter.standingStill) {
      rows.add(
        _line(theme, Icons.pause_circle_outline, 'Stoi w miejscu', muted: true),
      );
    }
    return rows;
  }

  Widget _line(
    ThemeData theme,
    IconData icon,
    String text, {
    bool muted = false,
  }) {
    final color = muted ? theme.colorScheme.outline : null;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color ?? theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}
