import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'persistence/json_file_store.dart';

class FailedScanEntry {
  const FailedScanEntry({
    required this.url,
    required this.error,
    required this.failedAt,
    this.attempts = 1,
  });

  final String url;
  final String error;
  final DateTime failedAt;
  final int attempts;

  FailedScanEntry nextAttempt(String message) => FailedScanEntry(
        url: url,
        error: message,
        failedAt: DateTime.now(),
        attempts: attempts + 1,
      );

  Map<String, dynamic> toJson() => {
        'url': url,
        'error': error,
        'failedAt': failedAt.toIso8601String(),
        'attempts': attempts,
      };

  factory FailedScanEntry.fromJson(Map<String, dynamic> json) =>
      FailedScanEntry(
        url: json['url'] as String? ?? '',
        error: json['error'] as String? ?? '',
        failedAt: DateTime.tryParse(json['failedAt'] as String? ?? '') ??
            DateTime.now(),
        attempts: (json['attempts'] as num?)?.toInt() ?? 1,
      );
}

class FailedScanService extends ChangeNotifier {
  FailedScanService._() {
    _store = JsonFileStore(_storeFile);
  }

  static final FailedScanService instance = FailedScanService._();

  static const _maxEntries = 100;

  late final JsonFileStore _store;

  final List<FailedScanEntry> _entries = [];
  bool _initialized = false;

  List<FailedScanEntry> get entries =>
      List.unmodifiable(_entries.reversed.toList(growable: false));
  bool get isEmpty => _entries.isEmpty;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    final decoded = await _store.readMap();
    final raw = decoded?['entries'];
    if (raw is List) {
      for (final item in raw.whereType<Map>()) {
        final entry = FailedScanEntry.fromJson(
          Map<String, dynamic>.from(item),
        );
        if (entry.url.isNotEmpty) _entries.add(entry);
      }
    }
  }

  Future<void> record(String url, Object error) async {
    final normalized = url.trim();
    if (normalized.isEmpty) return;
    final index = _entries.indexWhere((entry) => entry.url == normalized);
    final message = error.toString();
    if (index >= 0) {
      _entries[index] = _entries[index].nextAttempt(message);
    } else {
      _entries.add(
        FailedScanEntry(
            url: normalized, error: message, failedAt: DateTime.now()),
      );
    }
    while (_entries.length > _maxEntries) {
      _entries.removeAt(0);
    }
    notifyListeners();
    await _save();
  }

  Future<void> remove(String url) async {
    final before = _entries.length;
    _entries.removeWhere((entry) => entry.url == url);
    if (_entries.length == before) return;
    notifyListeners();
    await _save();
  }

  Future<void> clear() async {
    if (_entries.isEmpty) return;
    _entries.clear();
    notifyListeners();
    await _save();
  }

  Future<void> _save() async {
    await _store.write({
      'version': 1,
      'entries': [for (final entry in _entries) entry.toJson()],
    });
  }

  Future<File> _storeFile() async {
    final support = await getApplicationSupportDirectory();
    return File('${support.path}/linky_failed_scans.json');
  }
}
