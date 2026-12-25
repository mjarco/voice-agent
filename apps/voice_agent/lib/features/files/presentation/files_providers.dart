import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/files/data/api_files_repository.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';
import 'package:voice_agent/core/providers/api_client_provider.dart';

/// The owner's file tree in personal-agent (F7, ADR-API-144/145/146): the
/// folder of a matter or a commitment, and the tree its links reach.
final filesRepositoryProvider = Provider<FilesRepository>(
  (ref) => ApiFilesRepository(ref.watch(apiClientProvider)),
);

/// A folder of the tree.
final folderListingProvider = FutureProvider.autoDispose
    .family<FolderListing, String>(
      (ref, path) => ref.watch(filesRepositoryProvider).list(path),
    );

/// The folder of a matter or a commitment (path null while it has none).
final ownerFolderProvider = FutureProvider.autoDispose
    .family<OwnerFolder, FilesOwner>(
      (ref, owner) => ref.watch(filesRepositoryProvider).folderOf(owner),
    );

/// A file's bytes, for an image in a markdown file.
final fileContentProvider = FutureProvider.autoDispose
    .family<FileContent, String>(
      (ref, path) => ref.watch(filesRepositoryProvider).read(path),
    );

/// The clock a photo's name is taken from; replaced in tests.
final filesClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);
