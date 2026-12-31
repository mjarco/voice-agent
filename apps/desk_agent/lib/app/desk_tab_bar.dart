import 'package:flutter/gestures.dart' show kMiddleMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';

import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/tabs/desk_tabs.dart';
import 'package:desk_agent/features/common/routines/routines_providers.dart';
import 'package:desk_agent/features/conversations/conversations_providers.dart';
import 'package:desk_agent/features/diet/diet_providers.dart';
import 'package:desk_agent/features/matters/matters_providers.dart';

/// The tab bar (Z2 D5): above the rail and the section, the window's full
/// width, drawn only while there are two tabs or more, as Safari, Finder
/// and Terminal do. A tab shows its section's icon and its page's name; a
/// click shows it, × or a middle click closes it, + opens a new one.
class DeskTabBar extends ConsumerWidget {
  const DeskTabBar({super.key, required this.onNewTab});

  /// What + does: ⌘T's new tab with the picker.
  final VoidCallback onNewTab;

  static const height = 34.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tabs = ref.watch(deskTabsProvider);
    if (tabs.tabs.length < 2) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    // Out of Tab and of the focus, as the rail is (A29): the keys move
    // between tabs.
    return ExcludeFocus(
      child: Material(
        color: scheme.surfaceContainerHighest,
        child: Container(
          key: const Key('desk-tab-bar'),
          height: height,
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
          ),
          child: Row(
            children: [
              for (final (i, tab) in tabs.tabs.indexed)
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 240),
                    child: _TabChip(
                      key: ValueKey(tab.id),
                      tab: tab,
                      shown: i == tabs.activeIndex,
                      onTap: () => tabs.activate(i),
                      onClose: () => tabs.closeAsked(tab),
                    ),
                  ),
                ),
              IconButton(
                key: const Key('desk-tab-new'),
                tooltip: 'Nowa zakładka (⌘T)',
                iconSize: 18,
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.add),
                onPressed: onNewTab,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TabChip extends ConsumerStatefulWidget {
  const _TabChip({
    super.key,
    required this.tab,
    required this.shown,
    required this.onTap,
    required this.onClose,
  });

  final DeskTab tab;
  final bool shown;
  final VoidCallback onTap;
  final VoidCallback onClose;

  @override
  ConsumerState<_TabChip> createState() => _TabChipState();
}

class _TabChipState extends ConsumerState<_TabChip> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tab = widget.tab;
    final title = tabTitle(ref, tab);
    final shown = widget.shown;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Listener(
        // A middle click closes, as in a browser.
        onPointerDown: (e) {
          if (e.buttons & kMiddleMouseButton != 0) widget.onClose();
        },
        child: Semantics(
          selected: shown,
          button: true,
          label: 'Zakładka: $title',
          child: InkWell(
            onTap: widget.onTap,
            child: Container(
              padding: const EdgeInsets.only(left: 10, right: 2),
              decoration: BoxDecoration(
                color: shown ? scheme.surface : null,
                border: Border(
                  right: BorderSide(color: scheme.outlineVariant),
                  top: BorderSide(
                    color: shown ? scheme.primary : Colors.transparent,
                    width: 2,
                  ),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    tab.section.icon,
                    size: 16,
                    color: shown ? scheme.primary : scheme.outline,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Tooltip(
                      message: title,
                      waitDuration: const Duration(milliseconds: 600),
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: shown ? FontWeight.w600 : null,
                          color: shown ? null : scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                  // × on the shown tab and under the mouse, as Safari.
                  Opacity(
                    opacity: shown || _hover ? 1 : 0,
                    child: IconButton(
                      key: Key('desk-tab-close-${tab.id}'),
                      tooltip: 'Zamknij zakładkę (⌘W)',
                      iconSize: 14,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close),
                      onPressed: widget.onClose,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A tab's name (Z2 D5): the name of the page it shows (the matter's title,
/// the conversation's first message, the folder's name), else its section's.
/// What PA has not given yet is named by the section until it comes.
String tabTitle(WidgetRef ref, DeskTab tab) {
  final pages = tab.pages;
  final fallback = tab.section.label;
  if (pages.isEmpty) return fallback;
  final name = switch (pages.last) {
    MatterPageRequest(:final matterId) =>
      ref.watch(matterDetailProvider(matterId)).valueOrNull?.matter.title,
    TalkPageRequest() => 'Nowa rozmowa',
    ConversationPageRequest(:final conversation) => conversationTitle(
      conversation,
    ),
    ConversationByIdPageRequest(:final conversationId) => () {
      final all = ref.watch(conversationsProvider).valueOrNull ?? const [];
      for (final c in all) {
        if (c.conversationId == conversationId) return conversationTitle(c);
      }
      return null;
    }(),
    RoutinePageRequest(:final routineId) =>
      ref.watch(routineDetailProvider(routineId)).valueOrNull?.routine.name,
    RoutinesPageRequest() => 'Rutyny',
    MenuPageRequest() => 'Jadłospis',
    RecipesPageRequest() => 'Przepisy',
    RecipePageRequest(:final id, :final initial) =>
      initial?.name ??
          () {
            final all = ref.watch(ownMealsProvider).valueOrNull ?? const [];
            for (final m in all) {
              if (m.id == id) return m.name;
            }
            return null;
          }(),
    TargetPageRequest() => 'Cel',
    FolderPageRequest(:final path) =>
      path.isEmpty ? 'Pliki' : baseTreeName(path),
    FilePageRequest(:final path) => baseTreeName(path),
    SettingsPageRequest() => 'Ustawienia',
  };
  final t = name?.trim() ?? '';
  return t.isEmpty ? fallback : t;
}
