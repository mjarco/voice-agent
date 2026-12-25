import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/core/files_provider.dart';
import 'package:desk_agent/features/common/files/file_pages.dart';
import 'package:desk_agent/features/common/section_view.dart';

/// The Pliki section (F5): the owner's one tree, `docs` and `matters` side by
/// side (ADR-API-144). A folder opens over the section; Back goes up the
/// way it came.
class FilesScreen extends ConsumerWidget {
  const FilesScreen({super.key, this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(deskConfigProvider).isConfigured) {
      return NotConnected(onOpenSettings: onOpenSettings);
    }
    return Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Pliki',
            onRefresh: () => ref.invalidate(folderListingProvider),
          ),
          const Expanded(child: FolderBrowser(path: '')),
        ],
      ),
    );
  }
}
