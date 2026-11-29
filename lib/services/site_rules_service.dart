import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'persistence/json_file_store.dart';

class SiteRule {
  const SiteRule({
    required this.host,
    this.detectVideos = true,
    this.detectImages = true,
    this.detectAudio = true,
    this.detectDocuments = true,
    this.minSizeBytes = 0,
    this.maxHeight,
    this.folder,
    this.skip = false,
  });

  final String host;
  final bool detectVideos;
  final bool detectImages;
  final bool detectAudio;
  final bool detectDocuments;
  final int minSizeBytes;
  final int? maxHeight;
  final String? folder;
  final bool skip;

  bool allowsType(String type) {
    if (skip) return false;
    return switch (type) {
      'video' => detectVideos,
      'image' => detectImages,
      'audio' => detectAudio,
      'document' => detectDocuments,
      _ => true,
    };
  }

  bool passesSize(int? size) {
    if (minSizeBytes <= 0) return true;
    if (size == null || size <= 0) return true;
    return size >= minSizeBytes;
  }

  SiteRule copyWith({
    String? host,
    bool? detectVideos,
    bool? detectImages,
    bool? detectAudio,
    bool? detectDocuments,
    int? minSizeBytes,
    Object? maxHeight = _unset,
    Object? folder = _unset,
    bool? skip,
  }) =>
      SiteRule(
        host: host ?? this.host,
        detectVideos: detectVideos ?? this.detectVideos,
        detectImages: detectImages ?? this.detectImages,
        detectAudio: detectAudio ?? this.detectAudio,
        detectDocuments: detectDocuments ?? this.detectDocuments,
        minSizeBytes: minSizeBytes ?? this.minSizeBytes,
        maxHeight:
            identical(maxHeight, _unset) ? this.maxHeight : maxHeight as int?,
        folder: identical(folder, _unset) ? this.folder : folder as String?,
        skip: skip ?? this.skip,
      );

  Map<String, dynamic> toJson() => {
        'host': host,
        'detectVideos': detectVideos,
        'detectImages': detectImages,
        'detectAudio': detectAudio,
        'detectDocuments': detectDocuments,
        'minSizeBytes': minSizeBytes,
        'maxHeight': maxHeight,
        'folder': folder,
        'skip': skip,
      };

  factory SiteRule.fromJson(Map<String, dynamic> json) => SiteRule(
        host: normalizeHost(json['host'] as String? ?? ''),
        detectVideos: json['detectVideos'] as bool? ?? true,
        detectImages: json['detectImages'] as bool? ?? true,
        detectAudio: json['detectAudio'] as bool? ?? true,
        detectDocuments: json['detectDocuments'] as bool? ?? true,
        minSizeBytes: (json['minSizeBytes'] as num?)?.toInt() ?? 0,
        maxHeight: (json['maxHeight'] as num?)?.toInt(),
        folder: json['folder'] as String?,
        skip: json['skip'] as bool? ?? false,
      );
}

String normalizeHost(String value) {
  var host = value.trim().toLowerCase();
  if (host.isEmpty) return '';
  if (host.contains('://')) {
    host = Uri.tryParse(host)?.host.toLowerCase() ?? '';
  }
  host = host.split('/').first.split(':').first;
  return host.replaceFirst(RegExp(r'^www\.'), '');
}

class SiteRulesService extends ChangeNotifier {
  SiteRulesService._() {
    _store = JsonFileStore(_storeFile);
  }

  static final SiteRulesService instance = SiteRulesService._();

  late final JsonFileStore _store;

  final Map<String, SiteRule> _rules = {};
  bool _initialized = false;

  List<SiteRule> get rules => List.unmodifiable(
        _rules.values.toList()..sort((a, b) => a.host.compareTo(b.host)),
      );

  bool get isEmpty => _rules.isEmpty;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    final decoded = await _store.readMap();
    final raw = decoded?['rules'];
    if (raw is List) {
      for (final item in raw.whereType<Map>()) {
        final rule = SiteRule.fromJson(Map<String, dynamic>.from(item));
        if (rule.host.isNotEmpty) _rules[rule.host] = rule;
      }
    }
  }

  SiteRule? ruleFor(String value) {
    final host = normalizeHost(value);
    if (host.isEmpty) return null;
    SiteRule? match;
    for (final entry in _rules.entries) {
      if (host == entry.key || host.endsWith('.${entry.key}')) {
        if (match == null || entry.key.length > match.host.length) {
          match = entry.value;
        }
      }
    }
    return match;
  }

  Future<void> saveRule(SiteRule rule) async {
    final host = normalizeHost(rule.host);
    if (host.isEmpty) return;
    _rules[host] = rule.copyWith(host: host);
    notifyListeners();
    await _save();
  }

  Future<void> removeRule(String host) async {
    if (_rules.remove(normalizeHost(host)) == null) return;
    notifyListeners();
    await _save();
  }

  List<Map<String, dynamic>> exportBackup() =>
      [for (final rule in _rules.values) rule.toJson()];

  Future<int> importBackup(List<dynamic> raw) async {
    var added = 0;
    var changed = false;
    for (final item in raw.whereType<Map>()) {
      final rule = SiteRule.fromJson(Map<String, dynamic>.from(item));
      if (rule.host.isEmpty) continue;
      if (!_rules.containsKey(rule.host)) added++;
      _rules[rule.host] = rule;
      changed = true;
    }
    if (changed) {
      notifyListeners();
      await _save();
    }
    return added;
  }

  Future<void> _save() async {
    await _store.write({
      'version': 1,
      'rules': [for (final rule in _rules.values) rule.toJson()],
    });
  }

  Future<File> _storeFile() async {
    final support = await getApplicationSupportDirectory();
    return File('${support.path}/linky_site_rules.json');
  }
}

const _unset = Object();
