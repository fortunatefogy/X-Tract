import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'persistence/json_file_store.dart';

class ArchiveEntry {
  const ArchiveEntry({
    required this.url,
    required this.formatId,
    required this.title,
    required this.path,
    required this.hash,
    required this.savedAt,
  });

  final String url;
  final String? formatId;
  final String title;
  final String path;
  final String? hash;
  final DateTime savedAt;

  Map<String, dynamic> toJson() => {
        'url': url,
        'formatId': formatId,
        'title': title,
        'path': path,
        'hash': hash,
        'savedAt': savedAt.toIso8601String(),
      };

  factory ArchiveEntry.fromJson(Map<String, dynamic> json) => ArchiveEntry(
        url: json['url'] as String? ?? '',
        formatId: json['formatId'] as String?,
        title: json['title'] as String? ?? '',
        path: json['path'] as String? ?? '',
        hash: json['hash'] as String?,
        savedAt: DateTime.tryParse(json['savedAt'] as String? ?? '') ??
            DateTime.now(),
      );
}

class DownloadArchiveService extends ChangeNotifier {
  DownloadArchiveService._() {
    _store = JsonFileStore(_storeFile);
  }

  static final DownloadArchiveService instance = DownloadArchiveService._();

  static const _maxEntries = 5000;

  late final JsonFileStore _store;

  final Map<String, ArchiveEntry> _byKey = {};
  final Map<String, String> _pathByHash = {};
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    final decoded = await _store.readMap();
    final raw = decoded?['entries'];
    if (raw is List) {
      for (final item in raw.whereType<Map>()) {
        final entry = ArchiveEntry.fromJson(
          Map<String, dynamic>.from(item),
        );
        if (entry.url.isEmpty) continue;
        _byKey[keyFor(entry.url, entry.formatId)] = entry;
        final hash = entry.hash;
        if (hash != null && hash.isNotEmpty) {
          _pathByHash[hash] = entry.path;
        }
      }
    }
  }

  String keyFor(String url, String? formatId) {
    final uri = Uri.tryParse(url.trim());
    final normalized =
        uri == null ? url.trim() : uri.replace(fragment: '').toString();
    return formatId == null || formatId.isEmpty
        ? normalized
        : '$normalized|$formatId';
  }

  bool contains(String url, String? formatId) =>
      _byKey.containsKey(keyFor(url, formatId));

  ArchiveEntry? entryFor(String url, String? formatId) =>
      _byKey[keyFor(url, formatId)];

  String? pathForHash(String hash) => _pathByHash[hash];

  Future<String?> record({
    required String url,
    required String? formatId,
    required String title,
    required String path,
    required String? hash,
  }) async {
    final entry = ArchiveEntry(
      url: url,
      formatId: formatId,
      title: title,
      path: path,
      hash: hash,
      savedAt: DateTime.now(),
    );
    _byKey[keyFor(url, formatId)] = entry;
    String? duplicatePath;
    if (hash != null && hash.isNotEmpty) {
      final existing = _pathByHash[hash];
      if (existing != null && existing != path) {
        if (await File(existing).exists()) {
          duplicatePath = existing;
        } else {
          _pathByHash[hash] = path;
        }
      } else {
        _pathByHash[hash] = path;
      }
    }
    if (_byKey.length > _maxEntries) {
      final ordered = _byKey.entries.toList()
        ..sort((a, b) => a.value.savedAt.compareTo(b.value.savedAt));
      for (final old in ordered.take(_byKey.length - _maxEntries)) {
        _byKey.remove(old.key);
        final oldHash = old.value.hash;
        if (oldHash != null && _pathByHash[oldHash] == old.value.path) {
          _pathByHash.remove(oldHash);
        }
      }
    }
    notifyListeners();
    await _save();
    return duplicatePath;
  }

  List<Map<String, dynamic>> exportBackup() =>
      [for (final entry in _byKey.values) entry.toJson()];

  Future<int> importBackup(List<dynamic> raw) async {
    var added = 0;
    var changed = false;
    for (final item in raw.whereType<Map>()) {
      final entry = ArchiveEntry.fromJson(Map<String, dynamic>.from(item));
      if (entry.url.isEmpty) continue;
      final key = keyFor(entry.url, entry.formatId);
      if (!_byKey.containsKey(key)) added++;
      _byKey[key] = entry;
      final hash = entry.hash;
      if (hash != null && hash.isNotEmpty) {
        _pathByHash.putIfAbsent(hash, () => entry.path);
      }
      changed = true;
    }
    if (!changed) return 0;
    _trim();
    notifyListeners();
    await _save();
    return added;
  }

  void _trim() {
    if (_byKey.length <= _maxEntries) return;
    final ordered = _byKey.entries.toList()
      ..sort((a, b) => a.value.savedAt.compareTo(b.value.savedAt));
    for (final old in ordered.take(_byKey.length - _maxEntries)) {
      _byKey.remove(old.key);
      final oldHash = old.value.hash;
      if (oldHash != null && _pathByHash[oldHash] == old.value.path) {
        _pathByHash.remove(oldHash);
      }
    }
  }

  Future<void> clear() async {
    if (_byKey.isEmpty) return;
    _byKey.clear();
    _pathByHash.clear();
    notifyListeners();
    await _store.write({'version': 1, 'entries': const []});
  }

  Future<String?> hashFile(String path) async {
    final file = File(path);
    if (!await file.exists()) return null;
    try {
      final digest = await sha256.bind(file.openRead()).first;
      return digest.toString();
    } catch (_) {
      return null;
    }
  }

  Future<void> _save() async {
    await _store.write({
      'version': 1,
      'entries': [for (final entry in _byKey.values) entry.toJson()],
    });
  }

  Future<File> _storeFile() async {
    final support = await getApplicationSupportDirectory();
    return File('${support.path}/linky_archive.json');
  }
}
