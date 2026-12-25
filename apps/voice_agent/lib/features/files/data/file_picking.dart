import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

export 'package:file_selector/file_selector.dart' show XFile;

/// Where an upload comes from.
enum UploadSource { camera, gallery, files }

/// The system's camera, photo picker and document picker; replaced in tests.
abstract class FilePicking {
  Future<List<XFile>> pick(UploadSource source);
}

class SystemFilePicking implements FilePicking {
  const SystemFilePicking();

  @override
  Future<List<XFile>> pick(UploadSource source) async {
    final picker = ImagePicker();
    switch (source) {
      case UploadSource.camera:
        final shot = await picker.pickImage(source: ImageSource.camera);
        return shot == null ? const [] : [shot];
      case UploadSource.gallery:
        return picker.pickMultipleMedia();
      case UploadSource.files:
        return openFiles(confirmButtonText: 'Wgraj');
    }
  }
}

final filePickingProvider = Provider<FilePicking>(
  (ref) => const SystemFilePicking(),
);
