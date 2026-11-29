import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:linky/services/download_service.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'test_support/fake_path_provider.dart';

void main() {
  test('imports download history from JSON and CSV once', () async {
    final temp = await Directory.systemTemp.createTemp('linky_history_test');
    PathProviderPlatform.instance = FakePathProviderPlatform(temp);
    addTearDown(() async {
      await Future<void>.delayed(const Duration(milliseconds: 600));
      try {
        await temp.delete(recursive: true);
      } catch (_) {}
    });

    final json = jsonEncode([
      {
        'taskId': 'json-1',
        'url': 'https://example.com/a.mp4',
        'title': 'A',
        'type': 'video',
        'createdAt': '2026-01-01T00:00:00Z',
      },
    ]);
    expect(await DownloadService.instance.importHistory(json), 1);
    expect(await DownloadService.instance.importHistory(json), 0);

    const csv = 'url,title,filename,type,date\n'
        'https://example.com/b.mp3,B song,b.mp3,audio,2026-01-02T00:00:00Z\n';
    expect(await DownloadService.instance.importHistory(csv), 1);

    final records = DownloadService.instance.records;
    expect(records.any((record) => record.title == 'A'), isTrue);
    final song = records.firstWhere((record) => record.title == 'B song');
    expect(song.state, DownloadState.complete);
    expect(song.filename, 'b.mp3');
  });
}
