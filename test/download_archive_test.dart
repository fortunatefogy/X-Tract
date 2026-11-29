import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:linky/services/download_archive_service.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'test_support/fake_path_provider.dart';

void main() {
  test('archives URL keys and file hashes', () async {
    final temp = await Directory.systemTemp.createTemp('linky_archive_test');
    PathProviderPlatform.instance = FakePathProviderPlatform(temp);
    addTearDown(() async {
      try {
        await temp.delete(recursive: true);
      } catch (_) {}
    });

    final service = DownloadArchiveService.instance;
    await service.init();
    await service.clear();

    final file = File('${temp.path}/movie.mp4');
    await file.writeAsBytes([1, 2, 3, 4]);
    final hash = await service.hashFile(file.path);
    expect(hash, isNotNull);

    await service.record(
      url: 'https://example.com/watch?v=1#fragment',
      formatId: '18',
      title: 'Movie',
      path: file.path,
      hash: hash,
    );

    expect(service.contains('https://example.com/watch?v=1', '18'), isTrue);
    expect(service.contains('https://example.com/watch?v=1', '22'), isFalse);
    expect(service.pathForHash(hash!), file.path);

    final duplicate = File('${temp.path}/movie-copy.mp4');
    await duplicate.writeAsBytes([1, 2, 3, 4]);
    final duplicateHash = await service.hashFile(duplicate.path);
    final existingPath = await service.record(
      url: 'https://example.com/watch?v=2',
      formatId: '18',
      title: 'Movie copy',
      path: duplicate.path,
      hash: duplicateHash,
    );
    expect(existingPath, file.path);
    expect(service.pathForHash(duplicateHash!), file.path);
    expect(service.contains('https://example.com/watch?v=2', '18'), isTrue);

    await service.clear();
    expect(service.contains('https://example.com/watch?v=1', '18'), isFalse);
  });
}
