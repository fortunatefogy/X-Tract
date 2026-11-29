import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/download_options.dart';
import 'persistence/json_file_store.dart';

class PresetService extends ChangeNotifier {
  PresetService._() {
    _store = JsonFileStore(_storeFile);
  }

  static final PresetService instance = PresetService._();

  late final JsonFileStore _store;

  List<DownloadPreset> _presets = DownloadPreset.defaults;
  String _activeId = 'ask';
  DownloadOptions _lastOptions = DownloadOptions.ask;
  bool _initialized = false;

  List<DownloadPreset> get presets => List.unmodifiable(_presets);
  String get activeId => _activeId;
  DownloadPreset get active => _presets.firstWhere(
        (preset) => preset.id == _activeId,
        orElse: () => DownloadPreset.defaults.first,
      );
  DownloadOptions get lastOptions => _lastOptions;
  DownloadOptions get effectiveOptions =>
      _lastOptions.mode == 'ask' ? active.options : _lastOptions;

  DownloadOptions optionsFor(String? id) {
    if (id == null || id.isEmpty) return effectiveOptions;
    for (final preset in _presets) {
      if (preset.id == id) return preset.options;
    }
    return effectiveOptions;
  }

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    final decoded = await _store.readMap();
    if (decoded != null) {
      final raw = decoded['presets'];
      if (raw is List) {
        final parsed = raw
            .whereType<Map>()
            .map((item) => DownloadPreset.fromJson(
                  Map<String, dynamic>.from(item),
                ))
            .where((preset) => preset.id.isNotEmpty)
            .toList(growable: false);
        if (parsed.isNotEmpty) _presets = parsed;
      }
      final active = decoded['active'] as String?;
      if (active != null && _presets.any((preset) => preset.id == active)) {
        _activeId = active;
      }
      final last = decoded['last'];
      if (last is Map) {
        _lastOptions = DownloadOptions.fromJson(
          Map<String, dynamic>.from(last),
        );
      }
    }
  }

  Future<void> setActive(String id) async {
    if (!_presets.any((preset) => preset.id == id) || _activeId == id) {
      return;
    }
    _activeId = id;
    notifyListeners();
    await _save();
  }

  Future<void> setLastOptions(DownloadOptions options) async {
    _lastOptions = options;
    notifyListeners();
    await _save();
  }

  Map<String, dynamic> exportBackup() => {
        'active': _activeId,
        'last': _lastOptions.toJson(),
        'presets': [for (final preset in _presets) preset.toJson()],
      };

  Future<int> importBackup(Map<String, dynamic> raw) async {
    var added = 0;
    final incoming = <String, DownloadPreset>{};
    for (final item in (raw['presets'] as List? ?? const []).whereType<Map>()) {
      final preset = DownloadPreset.fromJson(Map<String, dynamic>.from(item));
      if (preset.id.isEmpty) continue;
      incoming[preset.id] = preset;
    }
    if (incoming.isNotEmpty) {
      final existing = _presets.map((preset) => preset.id).toSet();
      added = incoming.keys.where((id) => !existing.contains(id)).length;
      _presets = <DownloadPreset>[
        for (final preset in _presets) incoming.remove(preset.id) ?? preset,
        ...incoming.values,
      ];
    }
    final active = raw['active'] as String?;
    if (active != null && _presets.any((preset) => preset.id == active)) {
      _activeId = active;
    }
    final last = raw['last'];
    if (last is Map) {
      _lastOptions = DownloadOptions.fromJson(Map<String, dynamic>.from(last));
    }
    notifyListeners();
    await _save();
    return added;
  }

  Future<void> _save() async {
    await _store.write({
      'version': 1,
      'active': _activeId,
      'last': _lastOptions.toJson(),
      'presets': [for (final preset in _presets) preset.toJson()],
    });
  }

  Future<File> _storeFile() async {
    final support = await getApplicationSupportDirectory();
    return File('${support.path}/linky_presets.json');
  }
}
