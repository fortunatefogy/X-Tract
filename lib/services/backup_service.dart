import 'dart:convert';

import 'bookmarks_service.dart';
import 'download_archive_service.dart';
import 'download_service.dart';
import 'history_service.dart';
import 'library_folders.dart';
import 'observer_service.dart';
import 'preset_service.dart';
import 'settings_service.dart';
import 'site_rules_service.dart';

class BackupRestoreResult {
  const BackupRestoreResult({
    required this.history,
    required this.bookmarks,
    required this.folders,
    required this.queued,
    this.presets = 0,
    this.siteRules = 0,
    this.observers = 0,
    this.archive = 0,
  });

  final int history;
  final int bookmarks;
  final int folders;
  final int queued;
  final int presets;
  final int siteRules;
  final int observers;
  final int archive;

  int get total =>
      history + bookmarks + folders + queued + presets + siteRules + observers + archive;
}

class BackupService {
  BackupService._();

  static final BackupService instance = BackupService._();

  static const _schema = 2;

  Future<String> buildBackup() async {
    final settings =
        Map<String, dynamic>.from(SettingsService.instance.toJson());
    // Do not leak proxy credentials into a plain-text backup.
    settings.remove('proxy_chain');
    settings['proxy_enabled'] = false;
    settings.remove('webdav_password');
    settings['webdav_enabled'] = false;
    settings.remove('youtube_po_token');
    settings.remove('youtube_visitor_data');

    final data = <String, dynamic>{
      'app': 'linky',
      'schema': _schema,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'settings': settings,
      'history': HistoryService.instance.exportBackup(),
      'bookmarks': BookmarksService.instance.exportBackup(),
      'folders': await LibraryFolders.instance.exportBackup(),
      'queue': jsonDecode(DownloadService.instance.exportQueuedTasks()),
      'presets': PresetService.instance.exportBackup(),
      'siteRules': SiteRulesService.instance.exportBackup(),
      'observers': ObserverService.instance.exportBackup(),
      'archive': DownloadArchiveService.instance.exportBackup(),
    };
    return const JsonEncoder.withIndent('  ').convert(data);
  }

  Future<BackupRestoreResult> restoreBackup(String raw) async {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException('This is not a Linky backup file.');
    }
    if (decoded['app'] != 'linky') {
      throw const FormatException('This backup was created by another app.');
    }
    final schema = (decoded['schema'] as num?)?.toInt() ?? 0;
    if (schema < 1 || schema > _schema) {
      throw const FormatException(
        'This backup was created by an unsupported Linky version.',
      );
    }

    final settings = decoded['settings'];
    if (settings is Map) {
      await SettingsService.instance
          .restoreFromJson(Map<String, dynamic>.from(settings));
    }
    final history = await HistoryService.instance.importBackup(
      decoded['history'] is List ? decoded['history'] as List : const [],
    );
    final bookmarks = await BookmarksService.instance.importBackup(
      decoded['bookmarks'] is List ? decoded['bookmarks'] as List : const [],
    );
    final folders = await LibraryFolders.instance.importBackup(
      decoded['folders'] is List ? decoded['folders'] as List : const [],
    );
    final queue = decoded['queue'] is List
        ? await DownloadService.instance
            .importQueuedTasks(jsonEncode(decoded['queue']))
        : 0;
    final presets = decoded['presets'] is Map
        ? await PresetService.instance
            .importBackup(Map<String, dynamic>.from(decoded['presets']))
        : 0;
    final siteRules = decoded['siteRules'] is List
        ? await SiteRulesService.instance
            .importBackup(decoded['siteRules'] as List)
        : 0;
    final observers = decoded['observers'] is List
        ? await ObserverService.instance
            .importBackup(decoded['observers'] as List)
        : 0;
    final archive = decoded['archive'] is List
        ? await DownloadArchiveService.instance
            .importBackup(decoded['archive'] as List)
        : 0;

    return BackupRestoreResult(
      history: history,
      bookmarks: bookmarks,
      folders: folders,
      queued: queue,
      presets: presets,
      siteRules: siteRules,
      observers: observers,
      archive: archive,
    );
  }
}
