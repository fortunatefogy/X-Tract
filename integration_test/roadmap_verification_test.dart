import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

import 'package:linky/models/playlist_entry.dart';
import 'package:linky/services/backup_service.dart';
import 'package:linky/services/bookmarks_service.dart';
import 'package:linky/services/cookie_manager_service.dart';
import 'package:linky/services/download_archive_service.dart';
import 'package:linky/services/downloader_utils.dart';
import 'package:linky/services/failed_scan_service.dart';
import 'package:linky/services/history_service.dart';
import 'package:linky/services/media_editor_service.dart';
import 'package:linky/services/observer_service.dart';
import 'package:linky/services/platform_extractor.dart';
import 'package:linky/services/sponsorblock_service.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M1 backup restores into emptied stores', (tester) async {
    await HistoryService.instance.init();
    await BookmarksService.instance.init();
    await DownloadArchiveService.instance.init();

    final historyId = 'verify-${DateTime.now().microsecondsSinceEpoch}';
    await HistoryService.instance.importBackup([
      {
        'id': historyId,
        'url': 'https://example.com/backup-verify',
        'title': 'Backup Verify',
        'visited_at': DateTime.now().toIso8601String(),
        'visit_count': 3,
      },
    ]);
    await BookmarksService.instance.importBackup([
      {
        'id': '$historyId-bm',
        'url': 'https://example.com/bookmark-verify',
        'title': 'Bookmark Verify',
        'created_at': DateTime.now().toIso8601String(),
      },
    ]);
    await DownloadArchiveService.instance.importBackup([
      {
        'url': 'https://example.com/archive-verify',
        'formatId': 'verify',
        'title': 'Archive Verify',
        'path': '/tmp/verify.mp4',
        'hash': 'abc123',
        'savedAt': DateTime.now().toIso8601String(),
      },
    ]);

    final raw = await BackupService.instance.buildBackup();
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    expect(decoded['app'], 'linky');
    expect(decoded['schema'], 2);
    expect((decoded['history'] as List).isNotEmpty, isTrue);
    expect((decoded['bookmarks'] as List).isNotEmpty, isTrue);

    final hadHistory = HistoryService.instance.entries.length;
    final hadBookmarks = BookmarksService.instance.entries.length;

    await HistoryService.instance.clear();
    await BookmarksService.instance.clear();
    await DownloadArchiveService.instance.clear();
    expect(HistoryService.instance.entries.length, 0,
        reason: 'history should be empty before restore');
    expect(BookmarksService.instance.entries.length, 0);
    expect(
      DownloadArchiveService.instance
          .contains('https://example.com/archive-verify', 'verify'),
      isFalse,
    );

    final result = await BackupService.instance.restoreBackup(raw);
    debugPrint(
      'M1 restore -> history=${result.history} bookmarks=${result.bookmarks} '
      'folders=${result.folders} queued=${result.queued} archive=${result.archive}',
    );

    expect(result.history, hadHistory);
    expect(result.bookmarks, hadBookmarks);
    expect(result.archive, greaterThan(0));
    expect(HistoryService.instance.entries.any((e) => e.id == historyId), isTrue);
    expect(
      BookmarksService.instance.entries
          .any((e) => e.url == 'https://example.com/bookmark-verify'),
      isTrue,
    );
    expect(
      DownloadArchiveService.instance
          .contains('https://example.com/archive-verify', 'verify'),
      isTrue,
    );
  });

  testWidgets('M2 queue reorder moves items and clamps at ends', (_) async {
    expect(reorderQueue(['a', 'b', 'c'], 'a', 1), ['b', 'a', 'c']);
    expect(reorderQueue(['a', 'b', 'c'], 'c', -1), ['a', 'c', 'b']);
    expect(reorderQueue(['a', 'b', 'c'], 'a', -1), ['a', 'b', 'c']);
    expect(reorderQueue(['a', 'b', 'c'], 'c', 1), ['a', 'b', 'c']);
  });

  testWidgets('M2 failed scans persist with attempt counts', (_) async {
    await FailedScanService.instance.init();
    const url = 'https://example.com/failed-verify';
    await FailedScanService.instance.remove(url);
    await FailedScanService.instance.record(url, 'network down');
    final first = FailedScanService.instance.entries
        .firstWhere((entry) => entry.url == url);
    expect(first.attempts, 1);
    await FailedScanService.instance.record(url, 'still down');
    final second = FailedScanService.instance.entries
        .firstWhere((entry) => entry.url == url);
    expect(second.attempts, 2);
    await FailedScanService.instance.remove(url);
    expect(
      FailedScanService.instance.entries.any((entry) => entry.url == url),
      isFalse,
    );
  });

  testWidgets('M3 SponsorBlock resolves ids and fetches segments', (_) async {
    expect(
      SponsorBlockService.videoIdFor('https://www.youtube.com/watch?v=dQw4w9WgXcQ'),
      'dQw4w9WgXcQ',
    );
    expect(
      SponsorBlockService.videoIdFor('https://youtu.be/dQw4w9WgXcQ'),
      'dQw4w9WgXcQ',
    );
    expect(
      SponsorBlockService.videoIdFor(
          'https://www.youtube.com/shorts/dQw4w9WgXcQ'),
      'dQw4w9WgXcQ',
    );
    final segments = await SponsorBlockService.instance.segments('dQw4w9WgXcQ');
    debugPrint('M3 sponsor segments: ${segments.length}');
  });

  testWidgets('M3 Media3 trim produces a playable mp4', (_) async {
    final documents = await getApplicationDocumentsDirectory();
    final downloads = Directory('${documents.path}/LinkyDownloads');
    File? source;
    if (await downloads.exists()) {
      await for (final entity in downloads.list(recursive: true)) {
        if (entity is File &&
            entity.path.toLowerCase().endsWith('.mp4') &&
            !entity.path.contains('.linky-parts')) {
          source = entity;
          break;
        }
      }
    }
    if (source == null) {
      debugPrint('M3 trim skipped: no downloaded mp4 on device');
      return;
    }
    final temp = await getTemporaryDirectory();
    final output = File('${temp.path}/verify-trim.mp4');
    final file = await MediaEditorService.instance.trim(
      input: source,
      output: output,
      start: const Duration(seconds: 0),
      end: const Duration(seconds: 2),
    );
    expect(await file.exists(), isTrue);
    final bytes = await file.openRead(0, 12).fold<List<int>>(
          <int>[],
          (all, chunk) => all..addAll(chunk),
        );
    expect(bytes.length >= 8, isTrue);
    expect(utf8.decode(bytes.sublist(4, 8), allowMalformed: true), 'ftyp');
    debugPrint('M3 trim output ${file.path} -> ${await file.length()} bytes');
  });

  testWidgets('M5 observer unseen excludes already seen keys', (_) async {
    final entries = [
      const PlaylistEntry(url: 'u1', title: 'one', id: 'id1'),
      const PlaylistEntry(url: 'u2', title: 'two', id: 'id2'),
      const PlaylistEntry(url: 'u3', title: 'three', id: 'id3'),
    ];
    final fresh = ObserverService.unseen(entries, {'id1', 'id3'});
    expect(fresh.map((e) => e.id), ['id2']);
  });

  testWidgets('M4 playlist extraction returns entries', (_) async {
    final result = await PlatformExtractor().extractPlaylist(
      'https://www.youtube.com/playlist?list=PLFgquLnL59alCl_2TQvOiD5Vgm1hCaGSI',
    );
    debugPrint(
      'M4 playlist "${result.title}" -> ${result.entries.length} entries',
    );
    expect(result.entries, isNotEmpty);
    expect(result.entries.any((entry) => entry.url.isNotEmpty), isTrue);
  });

  testWidgets('M5 netscape cookies export after import', (_) async {
    try {
      final imported = await CookieManagerService.instance.importNetscape(
        '# Netscape HTTP Cookie File\n'
        '.linky-verify.example\tTRUE\t/\tTRUE\t0\tcv\tsecret\n',
      );
      debugPrint('M5 cookies imported: $imported');
      final exported = await CookieManagerService.instance.exportNetscape();
      debugPrint(
        'M5 cookie export has host: '
        '${exported.contains('.linky-verify.example')}',
      );
      expect(exported.contains('.linky-verify.example'), isTrue);
      expect(exported.contains('secret'), isTrue);
      await CookieManagerService.instance.clearHost('linky-verify.example');
    } on UnimplementedError catch (error) {
      debugPrint('M5 cookie check skipped: $error');
    }
  });
}
