import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'device_resources.dart';
import 'storage_service.dart';

class ExportService {
  ExportService._();

  static final ExportService instance = ExportService._();

  Future<String?> saveText({
    required String name,
    required String text,
  }) async {
    final temporary = await getTemporaryDirectory();
    final file = File('${temporary.path}/$name');
    await file.writeAsString(text);
    try {
      return await _save(file, name);
    } finally {
      try {
        await file.delete();
      } catch (_) {}
    }
  }

  Future<String?> saveFile({
    required File file,
    required String name,
  }) =>
      _save(file, name);

  Future<String?> _save(File file, String name) async {
    final copied =
        await DeviceResources.instance.saveToPublicDownloads(file.path, name);
    if (copied) return 'Download/Comet/$name';
    try {
      final directory = await StorageService.instance.downloadDirectory();
      final target = File('${directory.path}/$name');
      await file.copy(target.path);
      return target.path;
    } catch (_) {
      return null;
    }
  }
}
