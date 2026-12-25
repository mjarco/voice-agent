import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/core/file_favourites.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/features/common/files/file_pages.dart';

/// Pliki with its Ulubione beside it (F10): the panel stands left of the
/// section's pages, so it stays while folders and files open and close next
/// to it. Other sections, and Pliki not connected, get [child] alone.
class FilesWithFavourites extends ConsumerWidget {
  const FilesWithFavourites({
    super.key,
    required this.section,
    required this.child,
  });

  final DeskSection section;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (section != DeskSection.pliki ||
        !ref.watch(deskConfigProvider).isConfigured) {
      return child;
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(width: 240, child: FavouritesPanel()),
        const VerticalDivider(width: 1),
        Expanded(child: child),
      ],
    );
  }
}

/// Opens a saved path in Pliki, from wherever the owner is: Pliki is shown,
/// then the folder or the file goes on its pages (Back leads to where it was
/// opened in Pliki).
void openFavourite(WidgetRef ref, FileFavourite f) {
  final navigators = ref.read(sectionNavigatorKeysProvider);
  void push() {
    final nav = navigators[DeskSection.pliki]?.currentState;
    // The navigator's own context: the palette that asked may be gone.
    if (nav == null || !nav.mounted) return;
    openTreePath(nav.context, ref, f.path, isDir: f.isDir, navigator: nav);
  }

  if (ref.read(selectedSectionProvider) == DeskSection.pliki) {
    push();
  } else {
    selectSection(ref, DeskSection.pliki);
    WidgetsBinding.instance.addPostFrameCallback((_) => push());
  }
}

/// How a saved path is named: its last segment, and the folder it is in.
(String, String) favouriteName(FileFavourite f) {
  final name = baseTreeName(f.path);
  final parent = parentTreePath(f.path);
  return (name.isEmpty ? f.path : name, parent.isEmpty ? '/' : '/$parent');
}

/// The Ulubione list, the most recently visited first.
class FavouritesPanel extends ConsumerWidget {
  const FavouritesPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final list = ref.watch(fileFavouritesProvider);
    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 8, 8),
            child: Row(
              children: [
                Icon(Icons.star, size: 18, color: Colors.amber.shade600),
                const SizedBox(width: 8),
                Text('Ulubione', style: theme.textTheme.titleSmall),
              ],
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      'Gwiazdka przy folderze lub pliku albo ⌘D zapisuje '
                      'tu jego ścieżkę.',
                      key: const Key('favourites-empty'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.outline,
                      ),
                    ),
                  )
                : ListView(
                    key: const Key('favourites-list'),
                    padding: const EdgeInsets.only(bottom: 16),
                    children: [
                      for (final f in list) _FavouriteRow(favourite: f),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _FavouriteRow extends ConsumerWidget {
  const _FavouriteRow({required this.favourite});

  final FileFavourite favourite;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (name, folder) = favouriteName(favourite);
    final theme = Theme.of(context);
    return ListTile(
      key: Key('favourite-${favourite.path}'),
      dense: true,
      visualDensity: VisualDensity.compact,
      contentPadding: const EdgeInsets.only(left: 16, right: 4),
      leading: Icon(
        favourite.isDir ? Icons.folder_outlined : Icons.description_outlined,
        size: 20,
      ),
      minLeadingWidth: 20,
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        folder,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.outline,
        ),
      ),
      trailing: IconButton(
        key: Key('favourite-remove-${favourite.path}'),
        tooltip: 'Usuń z ulubionych',
        iconSize: 16,
        visualDensity: VisualDensity.compact,
        icon: const Icon(Icons.close),
        onPressed: () =>
            ref.read(fileFavouritesProvider.notifier).remove(favourite.path),
      ),
      onTap: () => openFavourite(ref, favourite),
    );
  }
}
