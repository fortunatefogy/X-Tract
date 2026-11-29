import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'persistence/json_file_store.dart';
import 'settings_service.dart';

class BrowserSessionTab {
  const BrowserSessionTab({
    required this.url,
    required this.title,
    this.desktopMode = false,
  });

  final String url;
  final String title;
  final bool desktopMode;

  Map<String, dynamic> toJson() => {
        'url': url,
        'title': title,
        'desktop_mode': desktopMode,
      };

  factory BrowserSessionTab.fromJson(Map<String, dynamic> json) =>
      BrowserSessionTab(
        url: json['url'] as String? ?? '',
        title: json['title'] as String? ?? '',
        desktopMode: json['desktop_mode'] as bool? ?? false,
      );
}

/// Persists the browser's tabs and the new-tab feed position so they survive
/// an app restart. Writes are debounced; [flush] forces an immediate write.
class BrowserSessionService {
  BrowserSessionService._() {
    _store = JsonFileStore(
      _storeFile,
      debounce: const Duration(milliseconds: 400),
    );
  }

  static final BrowserSessionService instance = BrowserSessionService._();

  late final JsonFileStore _store;

  List<BrowserSessionTab> _tabs = const [];
  int _activeIndex = 0;
  double _homeScrollOffset = 0;
  bool _loaded = false;
  Future<void>? _loading;

  List<BrowserSessionTab> get tabs => List.unmodifiable(_tabs);
  int get activeIndex => _activeIndex;
  double get homeScrollOffset => _homeScrollOffset;

  Future<void> load() {
    if (_loaded) return Future.value();
    return _loading ??= _load();
  }

  Future<void> _load() async {
    final decoded = await _store.readMap();
    if (decoded != null) {
      final rawTabs = decoded['tabs'];
      if (rawTabs is List) {
        _tabs = rawTabs
            .whereType<Map>()
            .map((raw) => BrowserSessionTab.fromJson(
                  Map<String, dynamic>.from(raw),
                ))
            .where((tab) => tab.url.trim().isNotEmpty)
            .toList(growable: false);
      }
      _activeIndex = (decoded['active_index'] as num?)?.toInt() ?? 0;
      _homeScrollOffset = (decoded['home_scroll'] as num?)?.toDouble() ?? 0;
    }
    if (_activeIndex < 0 || _activeIndex >= _tabs.length) _activeIndex = 0;
    if (_homeScrollOffset < 0) _homeScrollOffset = 0;
    _loaded = true;
  }

  void saveTabs({
    required List<BrowserSessionTab> tabs,
    required int activeIndex,
  }) {
    _tabs = List.unmodifiable(tabs.where((tab) => tab.url.trim().isNotEmpty));
    _activeIndex = tabs.isEmpty
        ? 0
        : activeIndex.clamp(0, _tabs.isEmpty ? 0 : _tabs.length - 1).toInt();
    _scheduleSave();
  }

  void updateHomeScroll(double offset) {
    if (!offset.isFinite || offset < 0) return;
    if ((_homeScrollOffset - offset).abs() < 1) return;
    _homeScrollOffset = offset;
    _scheduleSave();
  }

  void _scheduleSave() {
    if (SettingsService.instance.incognito) return;
    _store.scheduleWrite(_snapshot());
  }

  Future<void> flush() {
    if (SettingsService.instance.incognito) return Future.value();
    return _store.flush();
  }

  Map<String, dynamic> _snapshot() => {
        'version': 1,
        'tabs': [for (final tab in _tabs) tab.toJson()],
        'active_index': _activeIndex,
        'home_scroll': _homeScrollOffset,
      };

  Future<File> _storeFile() async {
    final support = await getApplicationSupportDirectory();
    return File('${support.path}/linky_browser_session.json');
  }
}
