import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/download_options.dart';
import '../models/media_item.dart';
import '../models/observer_source.dart';
import '../models/playlist_entry.dart';
import 'download_service.dart';
import 'persistence/json_file_store.dart';
import 'platform_extractor.dart';
import 'preset_service.dart';

class ObserverCheckResult {
  const ObserverCheckResult({
    this.queued = 0,
    this.duplicates = 0,
    this.failed = 0,
    this.newItems = 0,
    this.baselined = false,
  });

  final int queued;
  final int duplicates;
  final int failed;
  final int newItems;
  final bool baselined;

  int get found => queued + duplicates + failed;
}

class ObserverService extends ChangeNotifier {
  ObserverService._() {
    _store = JsonFileStore(_storeFile);
  }

  static final ObserverService instance = ObserverService._();

  late final JsonFileStore _store;
  final _extractor = PlatformExtractor();
  final _checking = <String>{};
  List<ObserverSource> _sources = const [];
  bool _initialized = false;

  List<ObserverSource> get sources => List.unmodifiable(_sources);
  bool isChecking(String id) => _checking.contains(id);

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    final decoded = await _store.readMap();
    if (decoded == null) return;
    final raw = decoded['sources'];
    if (raw is! List) return;
    _sources = raw
        .whereType<Map>()
        .map((item) => ObserverSource.fromJson(
              Map<String, dynamic>.from(item),
            ))
        .where((source) => source.id.isNotEmpty && source.url.isNotEmpty)
        .toList(growable: false);
    notifyListeners();
  }

  Future<ObserverCheckResult> add({
    required String url,
    String interval = 'daily',
    String? presetId,
  }) async {
    await init();
    final normalized = url.trim();
    if (normalized.isEmpty) {
      throw const FormatException('Enter a playlist or channel URL.');
    }
    final cookie = await _cookie(normalized);
    final result = await _extractor.extractPlaylist(
      normalized,
      cookieText: cookie,
    );
    if (result.entries.isEmpty) {
      throw StateError('No playlist items were found at this URL.');
    }
    final seen = <String>{
      for (final entry in result.entries)
        if (_key(entry).isNotEmpty) _key(entry),
    };
    final source = ObserverSource(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      url: normalized,
      title: result.title.isEmpty ? _hostOf(normalized) : result.title,
      interval: interval,
      presetId: presetId,
      lastCheck: DateTime.now(),
      seenKeys: seen.toList(growable: false),
      baselined: true,
    );
    _sources = [..._sources, source];
    notifyListeners();
    await _save();
    return ObserverCheckResult(
      newItems: result.entries.length,
      baselined: true,
    );
  }

  Future<void> remove(String id) async {
    _sources = _sources.where((source) => source.id != id).toList();
    notifyListeners();
    await _save();
  }

  Future<void> setInterval(String id, String interval) async {
    _sources = [
      for (final source in _sources)
        if (source.id == id) source.copyWith(interval: interval) else source,
    ];
    notifyListeners();
    await _save();
  }

  Future<ObserverCheckResult> check(String id) async {
    await init();
    final index = _sources.indexWhere((source) => source.id == id);
    if (index < 0 || !_checking.add(id)) return const ObserverCheckResult();
    final source = _sources[index];
    final options = PresetService.instance.optionsFor(source.presetId);
    var queued = 0;
    var duplicates = 0;
    var failed = 0;
    var newItems = 0;
    String? error;
    try {
      final cookie = await _cookie(source.url);
      final result = await _extractor.extractPlaylist(
        source.url,
        cookieText: cookie,
      );
      final keys = <String>{
        for (final entry in result.entries)
          if (_key(entry).isNotEmpty) _key(entry),
      };
      if (!source.baselined) {
        _replace(
          id,
          source.copyWith(
            title: result.title.isEmpty ? source.title : result.title,
            seenKeys: keys.toList(growable: false),
            baselined: true,
            lastCheck: DateTime.now(),
            lastError: null,
          ),
        );
        await _save();
        return ObserverCheckResult(
          newItems: result.entries.length,
          baselined: true,
        );
      }
      final known = source.seenKeys.toSet();
      final fresh = unseen(result.entries, known);
      newItems = fresh.length;
      for (final entry in fresh) {
        try {
          final itemCookie = await _cookie(entry.url);
          final items = await _extractor.extract(
            entry.url,
            cookieText: itemCookie,
          );
          final item = _pick(items, options);
          if (item == null) {
            failed++;
            continue;
          }
          await DownloadService.instance.enqueue(item, options: options);
          queued++;
        } on DuplicateDownloadException {
          duplicates++;
        } catch (_) {
          failed++;
        }
      }
      final nextSeen = <String>{...keys, ...known}.toList(growable: false);
      _replace(
        id,
        source.copyWith(
          title: result.title.isEmpty ? source.title : result.title,
          seenKeys: nextSeen.length > 1000
              ? nextSeen.sublist(nextSeen.length - 1000)
              : nextSeen,
          lastCheck: DateTime.now(),
          lastError: null,
        ),
      );
    } catch (caught) {
      error = '$caught';
      _replace(id, source.copyWith(lastError: error));
    } finally {
      _checking.remove(id);
    }
    await _save();
    return ObserverCheckResult(
      queued: queued,
      duplicates: duplicates,
      failed: failed,
      newItems: newItems,
      baselined: false,
    );
  }

  Future<List<ObserverCheckResult>> checkAll({bool onlyDue = false}) async {
    await init();
    final targets = _sources
        .where((source) => !onlyDue || source.isDue)
        .toList(growable: false);
    final results = <ObserverCheckResult>[];
    for (final source in targets) {
      results.add(await check(source.id));
    }
    return results;
  }

  List<Map<String, dynamic>> exportBackup() =>
      [for (final source in _sources) source.toJson()];

  Future<int> importBackup(List<dynamic> raw) async {
    final existing = _sources.map((source) => source.id).toSet();
    final incoming = <ObserverSource>[
      for (final item in raw.whereType<Map>())
        ObserverSource.fromJson(Map<String, dynamic>.from(item)),
    ].where((source) =>
        source.id.isNotEmpty &&
        source.url.isNotEmpty &&
        !existing.contains(source.id));
    final added = incoming.length;
    if (added == 0) return 0;
    _sources = [..._sources, ...incoming];
    notifyListeners();
    await _save();
    return added;
  }

  Future<void> _save() => _store.write({
        'version': 1,
        'sources': [for (final source in _sources) source.toJson()],
      });

  Future<File> _storeFile() async {
    final support = await getApplicationSupportDirectory();
    return File('${support.path}/linky_observers.json');
  }

  void _replace(String id, ObserverSource source) {
    _sources = [
      for (final item in _sources)
        if (item.id == id) source else item,
    ];
    notifyListeners();
  }

  Future<String> _cookie(String url) async {
    try {
      return await _extractor.cookieTextFor(url);
    } catch (_) {
      return '';
    }
  }

  static String keyFor(PlaylistEntry entry) =>
      (entry.id?.isNotEmpty ?? false) ? entry.id! : entry.url;

  static List<PlaylistEntry> unseen(
    Iterable<PlaylistEntry> entries,
    Set<String> seenKeys,
  ) =>
      entries
          .where((entry) => !seenKeys.contains(keyFor(entry)))
          .toList(growable: false);

  String _key(PlaylistEntry entry) => keyFor(entry);

  String _hostOf(String url) => Uri.tryParse(url)?.host ?? url;

  MediaItem? _pick(List<MediaItem> items, DownloadOptions options) {
    final downloadable =
        items.where((item) => item.isDownloadable).toList(growable: false);
    if (downloadable.isEmpty) return null;
    if (options.audioOnly || options.mode == 'audio') {
      for (final item in downloadable) {
        if (item.type == 'audio') return item;
      }
    }
    final videos = downloadable.where((item) => item.type == 'video').toList()
      ..sort((a, b) => (b.height ?? 0).compareTo(a.height ?? 0));
    if (videos.isEmpty) return downloadable.first;
    final maxHeight = options.maxHeight;
    if (maxHeight != null) {
      for (final item in videos) {
        if ((item.height ?? 0) <= maxHeight) return item;
      }
    }
    return videos.first;
  }
}
