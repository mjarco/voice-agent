import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/files/domain/file_writes.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';
import 'package:voice_agent/core/widgets/glass.dart';
import 'package:voice_agent/features/files/presentation/file_screens.dart';
import 'package:voice_agent/features/files/presentation/files_providers.dart';

/// The files of a matter or a commitment (F7, ADR-API-146), on its page: its
/// folder's entries, and Dodaj (a note, a photo, from the gallery, from the
/// files app). PA makes the folder on the first file. The app puts this on
/// the matter's and the routine's page, as features do not import each
/// other.
class OwnerFilesSection extends ConsumerWidget {
  const OwnerFilesSection({super.key, required this.owner});

  final FilesOwner owner;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final folder = ref.watch(ownerFolderProvider(owner));
    final theme = Theme.of(context);
    final path = folder.valueOrNull?.path;
    return Column(
      key: const Key('owner-files'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 14, 12, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'PLIKI',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurfaceVariant,
                    letterSpacing: 1.4,
                  ),
                ),
              ),
              if (path != null)
                IconButton(
                  key: const Key('owner-files-folder'),
                  tooltip: 'Otwórz folder',
                  icon: const Icon(Icons.folder_open_outlined, size: 20),
                  onPressed: () =>
                      openTreePath(context, ref, path, isDir: true),
                ),
              TextButton.icon(
                key: const Key('owner-files-add'),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Dodaj'),
                onPressed: () => addTo(context, ref, OwnerTarget(owner)),
              ),
            ],
          ),
        ),
        GlassList(
          children: folder.when(
            loading: () => const [
              ListTile(dense: true, title: Text('Wczytuję pliki…')),
            ],
            error: (e, _) => [
              ListTile(
                dense: true,
                leading: const Icon(Icons.error_outline),
                title: Text(filesErrorText(e)),
                trailing: IconButton(
                  icon: const Icon(Icons.refresh),
                  onPressed: () => ref.invalidate(ownerFolderProvider(owner)),
                ),
              ),
            ],
            data: (f) => [
              if (f.entries.isEmpty)
                const ListTile(
                  dense: true,
                  title: Text('Brak plików. Dodaj notatkę, zdjęcie albo plik.'),
                ),
              for (final e in f.entries)
                FileEntryTile(folder: f.path ?? '', entry: e, writable: true),
            ],
          ),
        ),
      ],
    );
  }
}
