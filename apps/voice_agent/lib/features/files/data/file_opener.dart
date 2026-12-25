import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';

/// Hands a file of the owner's tree to another app on the phone (F7): a
/// local copy is put in the app's cache and shown through an `ACTION_VIEW`
/// intent, read access granted by the app's FileProvider (`MainActivity`'s
/// `com.voiceagent/open_file`). An edit made in the other app stays in the
/// copy: it is not sent back.
abstract class FileOpener {
  /// Opens [content]; false when no app on the phone takes its type.
  Future<bool> open(FileContent content);
}

class ChannelFileOpener implements FileOpener {
  const ChannelFileOpener();

  static const _channel = MethodChannel('com.voiceagent/open_file');

  @override
  Future<bool> open(FileContent content) async {
    final file = await localCopyOf(content);
    final opened = await _channel.invokeMethod<bool>('open', {
      'path': file.path,
      'mime': mimeOf(content),
    });
    return opened ?? false;
  }
}

final fileOpenerProvider = Provider<FileOpener>(
  (ref) => const ChannelFileOpener(),
);

/// The type PA served, without its parameters; `*/*` when it gave none.
String mimeOf(FileContent content) {
  final t = (content.contentType ?? '').split(';').first.trim().toLowerCase();
  return t.isEmpty ? '*/*' : t;
}

/// The copy of a tree file in the cache, at its tree path under
/// `tree-files/` (the folder the FileProvider shares), so two files of one
/// name do not meet.
Future<File> localCopyOf(FileContent content, {Directory? cache}) async {
  final base = cache ?? await getTemporaryDirectory();
  final safe = content.path
      .split('/')
      .where((s) => s.isNotEmpty && s != '.' && s != '..')
      .join('/');
  final file = File('${base.path}/tree-files/$safe');
  await file.parent.create(recursive: true);
  await file.writeAsBytes(content.bytes, flush: true);
  return file;
}
