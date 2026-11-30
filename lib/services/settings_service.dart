import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'adblock/adblock_defaults.dart';
import 'persistence/json_file_store.dart';

class SettingsService extends ChangeNotifier {
  SettingsService._() {
    _store = JsonFileStore(_storeFile);
  }

  static final SettingsService instance = SettingsService._();

  late final JsonFileStore _store;

  static const defaultSupportedHosts = <String>{
    'youtube.com',
    'youtu.be',
    'youtube-nocookie.com',
    'vimeo.com',
    'player.vimeo.com',
    'dailymotion.com',
    'twitch.tv',
    'clips.twitch.tv',
    'tiktok.com',
    'facebook.com',
    'fb.watch',
    'instagram.com',
    'twitter.com',
    'x.com',
    'spotify.com',
    'open.spotify.com',
    'soundcloud.com',
    'bandcamp.com',
    'mixcloud.com',
    'audiomack.com',
    'podcasts.apple.com',
    'anchor.fm',
    'docs.google.com',
    'drive.google.com',
    'dropbox.com',
    'scribd.com',
    'slideshare.net',
    'issuu.com',
    'box.com',
    'sharepoint.com',
  };

  static const minMediaSizePresets = <int>[
    0,
    10 * 1024,
    50 * 1024,
    100 * 1024,
    500 * 1024,
    1024 * 1024,
  ];

  static const downloadThreadPresets = <int>[1, 2, 4, 6, 8, 12];
  static const simultaneousDownloadPresets = <int>[1, 2, 3, 4, 6, 8];

  ThemeMode _themeMode = ThemeMode.system;
  String _accentColor = 'violet';
  bool _matchSystemAccent = false;
  bool _onlyPlayingVideo = true;
  bool _filterJunkMedia = true;
  bool _detectImages = true;
  bool _detectVideos = true;
  bool _detectAudio = true;
  bool _detectDocuments = true;
  int _minMediaSizeBytes = 0;
  int _galleryMinShortSide = 0;
  int _galleryMaxItems = 0;
  bool _onlySupportedSites = false;
  String _supportedSitesUrl = '';
  List<String> _remoteSupportedHosts = const [];
  int _downloadThreadCount = 4;
  int _maxSimultaneousDownloads = 3;
  bool _remuxDownloads = false;
  bool _fastStartDownloads = false;
  bool _repairStreams = false;
  bool _webDavEnabled = false;
  String _webDavUrl = '';
  String _webDavUsername = '';
  String _webDavPassword = '';
  String _webDavFolder = 'Linky';
  bool _sponsorBlockEnabled = true;
  bool _embedMediaTags = false;
  bool _audioOnlyDownloads = false;
  String _downloadLocation = 'app';
  String _downloadFolder = '';
  String _autoFolderMode = 'off';
  String _formatSort = 'quality';
  bool _copyToPublicDownloads = false;
  bool _desktopMode = false;
  String _engineChannel = 'stable';
  String _engineAutoCheck = 'off';
  String _engineLastCheck = '';
  bool _incognito = false;
  bool _appLockEnabled = false;
  bool _libraryLockEnabled = false;
  bool _redirectPromptEnabled = true;
  bool _blockPopups = true;
  bool _clipboardPrompt = true;
  bool _showDownloadsTab = true;
  bool _showLibraryTab = true;
  bool _showSettingsTab = true;
  String _searchEngine = 'google';
  String _language = 'system';
  String _youtubePoToken = '';
  String _youtubeVisitorData = '';
  String _customSearchUrl = '';
  String _customHomeUrl = '';
  String _suggestionListUrl = '';
  bool _adBlockEnabled = true;
  bool _adBlockSeeded = false;
  bool _adBlockBuiltInEnabled = true;
  Set<String> _adBlockDisabledListUrls = <String>{};
  List<String> _adBlockListUrls = AdblockDefaults.recommendedListUrls;
  bool _proxyEnabled = false;
  List<String> _proxyChain = const [];
  String _secureDnsMode = 'off';
  String _secureDnsCustom = '';
  bool _initialized = false;

  ThemeMode get themeMode => _themeMode;
  String get accentColor => _accentColor;
  bool get matchSystemAccent => _matchSystemAccent;
  bool get onlyPlayingVideo => _onlyPlayingVideo;
  bool get filterJunkMedia => _filterJunkMedia;
  bool get detectImages => _detectImages;
  bool get detectVideos => _detectVideos;
  bool get detectAudio => _detectAudio;
  bool get detectDocuments => _detectDocuments;
  int get minMediaSizeBytes => _minMediaSizeBytes;
  int get galleryMinShortSide => _galleryMinShortSide;
  int get galleryMaxItems => _galleryMaxItems;
  bool get onlySupportedSites => _onlySupportedSites;
  String get supportedSitesUrl => _supportedSitesUrl;
  List<String> get remoteSupportedHosts =>
      List.unmodifiable(_remoteSupportedHosts);
  int get downloadThreadCount => _downloadThreadCount;
  int get maxSimultaneousDownloads => _maxSimultaneousDownloads;
  bool get remuxDownloads => _remuxDownloads;
  bool get fastStartDownloads => _fastStartDownloads;
  bool get repairStreams => _repairStreams;
  bool get webDavEnabled => _webDavEnabled;
  String get webDavUrl => _webDavUrl;
  String get webDavUsername => _webDavUsername;
  String get webDavPassword => _webDavPassword;
  String get webDavFolder => _webDavFolder;
  bool get sponsorBlockEnabled => _sponsorBlockEnabled;
  bool get embedMediaTags => _embedMediaTags;
  bool get audioOnlyDownloads => _audioOnlyDownloads;
  String get downloadLocation => _downloadLocation;
  String get downloadFolder => _downloadFolder;
  String get autoFolderMode => _autoFolderMode;
  String get formatSort => _formatSort;
  bool get copyToPublicDownloads => _copyToPublicDownloads;
  bool get desktopMode => _desktopMode;
  bool get appLockEnabled => _appLockEnabled;
  bool get libraryLockEnabled => _libraryLockEnabled;
  bool get redirectPromptEnabled => _redirectPromptEnabled;
  bool get blockPopups => _blockPopups;
  String get searchEngine => _searchEngine;
  bool get clipboardPrompt => _clipboardPrompt;
  String get customSearchUrl => _customSearchUrl;
  String get customHomeUrl => _customHomeUrl;
  String get suggestionListUrl => _suggestionListUrl;
  String get engineChannel => _engineChannel;
  String get engineAutoCheck => _engineAutoCheck;
  String get engineLastCheck => _engineLastCheck;
  bool get incognito => _incognito;
  bool get showDownloadsTab => _showDownloadsTab;
  bool get showLibraryTab => _showLibraryTab;
  bool get showSettingsTab => _showSettingsTab;
  String get language => _language;
  String get youtubePoToken => _youtubePoToken;
  String get youtubeVisitorData => _youtubeVisitorData;

  static const searchEnginePresets = <String>[
    'google',
    'duckduckgo',
    'bing',
    'custom',
  ];

  static const searchEngineLabel = <String, String>{
    'google': 'Google',
    'duckduckgo': 'DuckDuckGo',
    'bing': 'Bing',
    'custom': 'Custom',
  };

  String get searchEngineName => searchEngineLabel[_searchEngine] ?? 'Google';

  String get startPageUrl {
    switch (_searchEngine) {
      case 'duckduckgo':
        return 'https://duckduckgo.com/';
      case 'bing':
        return 'https://www.bing.com/';
      case 'custom':
        final uri = Uri.tryParse(_customHomeUrl.trim());
        if (uri != null &&
            {'http', 'https'}.contains(uri.scheme.toLowerCase()) &&
            uri.hasAuthority) {
          return uri.toString();
        }
        return 'https://www.google.com/';
      default:
        return 'https://www.google.com/';
    }
  }

  Uri searchUri(String query) {
    final encoded = Uri.encodeQueryComponent(query);
    switch (_searchEngine) {
      case 'duckduckgo':
        return Uri.parse('https://duckduckgo.com/?q=$encoded');
      case 'bing':
        return Uri.parse('https://www.bing.com/search?q=$encoded');
      case 'custom':
        final template = _customSearchUrl.trim();
        if (template.isNotEmpty) {
          final replaced = template.contains('{query}')
              ? template.replaceAll('{query}', encoded)
              : template.contains('%s')
                  ? template.replaceAll('%s', encoded)
                  : '$template$encoded';
          final uri = Uri.tryParse(replaced);
          if (uri != null &&
              {'http', 'https'}.contains(uri.scheme.toLowerCase()) &&
              uri.hasAuthority) {
            return uri;
          }
        }
        return Uri.parse('https://www.google.com/search?q=$encoded');
      default:
        return Uri.parse('https://www.google.com/search?q=$encoded');
    }
  }

  bool get adBlockEnabled => _adBlockEnabled;
  bool get adBlockSeeded => _adBlockSeeded;
  bool get adBlockBuiltInEnabled => _adBlockBuiltInEnabled;
  Set<String> get adBlockDisabledListUrls =>
      Set.unmodifiable(_adBlockDisabledListUrls);
  bool isAdBlockListEnabled(String url) =>
      !_adBlockDisabledListUrls.contains(url);
  List<String> get adBlockListUrls => List.unmodifiable(_adBlockListUrls);
  bool get proxyEnabled => _proxyEnabled;
  List<String> get proxyChain => List.unmodifiable(_proxyChain);
  String get secureDnsMode => _secureDnsMode;
  String get secureDnsCustom => _secureDnsCustom;
  bool get isInitialized => _initialized;

  bool isTypeEnabled(String type) {
    final base = type.startsWith('platform-')
        ? type.substring('platform-'.length)
        : type;
    return switch (base) {
      'image' => _detectImages,
      'video' => _detectVideos,
      'audio' => _detectAudio,
      'document' => _detectDocuments,
      _ => true,
    };
  }

  bool passesSizeThreshold(int? size) {
    if (_minMediaSizeBytes <= 0) return true;
    if (size == null || size <= 0) return true;
    return size >= _minMediaSizeBytes;
  }

  bool passesGalleryThreshold(int? width, int? height) {
    if (_galleryMinShortSide <= 0) return true;
    if (width == null || height == null || width <= 0 || height <= 0) {
      return true;
    }
    final shortSide = width < height ? width : height;
    return shortSide >= _galleryMinShortSide;
  }

  bool isSupportedSite(String value) {
    var host = value.trim().toLowerCase();
    if (host.isEmpty) return false;
    if (host.contains('://')) {
      host = Uri.tryParse(host)?.host.toLowerCase() ?? host;
    }
    host = host.replaceFirst(RegExp(r'^www\.'), '');
    if (host.isEmpty) return false;
    final hosts = <String>{
      ...defaultSupportedHosts,
      ..._remoteSupportedHosts,
    };
    for (final supported in hosts) {
      if (host == supported || host.endsWith('.$supported')) return true;
    }
    return false;
  }

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    final decoded = await _store.readMap();
    if (decoded != null) _apply(decoded);
    notifyListeners();
  }

  void _apply(Map<String, dynamic> decoded) {
    _themeMode = switch (decoded['theme_mode']) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    _accentColor = decoded['accent_color'] as String? ?? 'violet';
    _matchSystemAccent = decoded['match_system_accent'] as bool? ?? false;
    _onlyPlayingVideo = decoded['only_playing_video'] as bool? ?? true;
    _filterJunkMedia = decoded['filter_junk_media'] as bool? ?? true;
    _detectImages = decoded['detect_images'] as bool? ?? true;
    _detectVideos = decoded['detect_videos'] as bool? ?? true;
    _detectAudio = decoded['detect_audio'] as bool? ?? true;
    _detectDocuments = decoded['detect_documents'] as bool? ?? true;
    _minMediaSizeBytes =
        (decoded['min_media_size_bytes'] as num?)?.toInt() ?? 0;
    _galleryMinShortSide =
        (decoded['gallery_min_short_side'] as num?)?.toInt() ?? 0;
    _galleryMaxItems = (decoded['gallery_max_items'] as num?)?.toInt() ?? 0;
    _onlySupportedSites = decoded['only_supported_sites'] as bool? ?? false;
    _supportedSitesUrl = decoded['supported_sites_url'] as String? ?? '';
    _downloadThreadCount =
        (decoded['download_thread_count'] as num?)?.toInt() ?? 4;
    _maxSimultaneousDownloads =
        (decoded['max_simultaneous_downloads'] as num?)?.toInt() ?? 3;
    _remuxDownloads = decoded['remux_downloads'] as bool? ?? false;
    _fastStartDownloads = decoded['fast_start_downloads'] as bool? ?? false;
    _repairStreams = decoded['repair_streams'] as bool? ?? false;
    _webDavEnabled = decoded['webdav_enabled'] as bool? ?? false;
    _webDavUrl = decoded['webdav_url'] as String? ?? '';
    _webDavUsername = decoded['webdav_username'] as String? ?? '';
    _webDavPassword = decoded['webdav_password'] as String? ?? '';
    _webDavFolder = decoded['webdav_folder'] as String? ?? 'Linky';
    _sponsorBlockEnabled = decoded['sponsorblock_enabled'] as bool? ?? true;
    _embedMediaTags = decoded['embed_media_tags'] as bool? ?? false;
    _audioOnlyDownloads = decoded['audio_only_downloads'] as bool? ?? false;
    _downloadLocation = decoded['download_location'] as String? ?? 'app';
    if (!{'app', 'external', 'sd'}.contains(_downloadLocation)) {
      _downloadLocation = 'app';
    }
    _downloadFolder = _normalizeFolder(
      decoded['download_folder'] as String? ?? '',
    );
    _autoFolderMode = decoded['auto_folder_mode'] as String? ?? 'off';
    if (!{'off', 'site', 'type', 'site-type'}.contains(_autoFolderMode)) {
      _autoFolderMode = 'off';
    }
    _formatSort = decoded['format_sort'] as String? ?? 'quality';
    if (!{'quality', 'size', 'title'}.contains(_formatSort)) {
      _formatSort = 'quality';
    }
    _copyToPublicDownloads =
        decoded['copy_to_public_downloads'] as bool? ?? false;
    _desktopMode = decoded['desktop_mode'] as bool? ?? false;
    _engineChannel = decoded['engine_channel'] as String? ?? 'stable';
    if (!{'stable', 'nightly'}.contains(_engineChannel)) {
      _engineChannel = 'stable';
    }
    _engineAutoCheck = decoded['engine_auto_check'] as String? ?? 'off';
    if (!{'off', 'daily', 'weekly'}.contains(_engineAutoCheck)) {
      _engineAutoCheck = 'off';
    }
    _engineLastCheck = decoded['engine_last_check'] as String? ?? '';
    _incognito = decoded['incognito'] as bool? ?? false;
    _appLockEnabled = decoded['app_lock_enabled'] as bool? ?? false;
    _libraryLockEnabled = decoded['library_lock_enabled'] as bool? ?? false;
    _redirectPromptEnabled =
        decoded['redirect_prompt_enabled'] as bool? ?? true;
    _blockPopups = decoded['block_popups'] as bool? ?? true;
    _clipboardPrompt = decoded['clipboard_prompt'] as bool? ?? true;
    _showDownloadsTab = decoded['show_downloads_tab'] as bool? ?? true;
    _showLibraryTab = decoded['show_library_tab'] as bool? ?? true;
    _showSettingsTab = decoded['show_settings_tab'] as bool? ?? true;
    _language = decoded['language'] as String? ?? 'system';
    _youtubePoToken = decoded['youtube_po_token'] as String? ?? '';
    _youtubeVisitorData = decoded['youtube_visitor_data'] as String? ?? '';
    if (!{'system', 'en', 'es'}.contains(_language)) _language = 'system';
    _searchEngine = decoded['search_engine'] as String? ?? 'google';
    if (!searchEnginePresets.contains(_searchEngine)) {
      _searchEngine = 'google';
    }
    _customSearchUrl = decoded['custom_search_url'] as String? ?? '';
    _customHomeUrl = decoded['custom_home_url'] as String? ?? '';
    _suggestionListUrl = decoded['suggestion_list_url'] as String? ?? '';
    _adBlockEnabled = decoded['adblock_enabled'] as bool? ?? true;
    _adBlockSeeded = decoded['adblock_seeded'] as bool? ?? false;
    _adBlockBuiltInEnabled =
        decoded['adblock_builtin_enabled'] as bool? ?? true;
    final disabledLists = decoded['adblock_disabled_lists'];
    if (disabledLists is List) {
      _adBlockDisabledListUrls = disabledLists
          .whereType<String>()
          .map((value) => value.trim())
          .where((value) => value.isNotEmpty)
          .toSet();
    }
    final adBlockUrls = decoded['adblock_list_urls'];
    if (adBlockUrls is List) {
      _adBlockListUrls = adBlockUrls
          .whereType<String>()
          .map((value) => value.trim())
          .where((value) => value.isNotEmpty)
          .toList(growable: false);
    }
    if (!_adBlockSeeded) {
      if (_adBlockListUrls.isEmpty) {
        _adBlockListUrls = AdblockDefaults.recommendedListUrls;
      }
      _adBlockSeeded = true;
    }
    if (AdblockDefaults.matchesLegacyDefaults(_adBlockListUrls)) {
      _adBlockListUrls = AdblockDefaults.recommendedListUrls;
      _adBlockDisabledListUrls.clear();
    }
    _proxyEnabled = decoded['proxy_enabled'] as bool? ?? false;
    final proxies = decoded['proxy_chain'];
    if (proxies is List) {
      _proxyChain = proxies
          .whereType<String>()
          .map((value) => value.trim())
          .where((value) => value.isNotEmpty)
          .toList(growable: false);
    }
    _secureDnsMode = decoded['secure_dns_mode'] as String? ?? 'off';
    if (!{
      'off',
      'cloudflare',
      'google',
      'quad9',
      'adguard',
      'custom',
    }.contains(_secureDnsMode)) {
      _secureDnsMode = 'off';
    }
    _secureDnsCustom = decoded['secure_dns_custom'] as String? ?? '';
    if (_downloadThreadCount < 1 || _downloadThreadCount > 32) {
      _downloadThreadCount = 4;
    }
    if (_maxSimultaneousDownloads < 1 || _maxSimultaneousDownloads > 16) {
      _maxSimultaneousDownloads = 3;
    }
    final remote = decoded['remote_supported_hosts'];
    if (remote is List) {
      _remoteSupportedHosts = remote
          .whereType<String>()
          .map(_normalizeHost)
          .where((host) => host.isNotEmpty)
          .toSet()
          .toList(growable: false);
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
    await _save();
  }

  Future<void> setAccentColor(String id) async {
    if (_accentColor == id) return;
    _accentColor = id;
    notifyListeners();
    await _save();
  }

  Future<void> setMatchSystemAccent(bool value) async {
    if (_matchSystemAccent == value) return;
    _matchSystemAccent = value;
    notifyListeners();
    await _save();
  }

  Future<void> setOnlyPlayingVideo(bool value) async {
    if (_onlyPlayingVideo == value) return;
    _onlyPlayingVideo = value;
    notifyListeners();
    await _save();
  }

  Future<void> setFilterJunkMedia(bool value) async {
    if (_filterJunkMedia == value) return;
    _filterJunkMedia = value;
    notifyListeners();
    await _save();
  }

  Future<void> setDetectImages(bool value) async {
    if (_detectImages == value) return;
    _detectImages = value;
    notifyListeners();
    await _save();
  }

  Future<void> setDetectVideos(bool value) async {
    if (_detectVideos == value) return;
    _detectVideos = value;
    notifyListeners();
    await _save();
  }

  Future<void> setDetectAudio(bool value) async {
    if (_detectAudio == value) return;
    _detectAudio = value;
    notifyListeners();
    await _save();
  }

  Future<void> setDetectDocuments(bool value) async {
    if (_detectDocuments == value) return;
    _detectDocuments = value;
    notifyListeners();
    await _save();
  }

  Future<void> setMinMediaSizeBytes(int value) async {
    final normalized = value < 0 ? 0 : value;
    if (_minMediaSizeBytes == normalized) return;
    _minMediaSizeBytes = normalized;
    notifyListeners();
    await _save();
  }

  Future<void> setGalleryMinShortSide(int value) async {
    final normalized = value < 0 ? 0 : (value > 10000 ? 10000 : value);
    if (_galleryMinShortSide == normalized) return;
    _galleryMinShortSide = normalized;
    notifyListeners();
    await _save();
  }

  Future<void> setGalleryMaxItems(int value) async {
    final normalized = value < 0 ? 0 : (value > 1000 ? 1000 : value);
    if (_galleryMaxItems == normalized) return;
    _galleryMaxItems = normalized;
    notifyListeners();
    await _save();
  }

  Future<void> setOnlySupportedSites(bool value) async {
    if (_onlySupportedSites == value) return;
    _onlySupportedSites = value;
    notifyListeners();
    await _save();
  }

  Future<void> setSupportedSitesUrl(String value) async {
    final normalized = value.trim();
    if (_supportedSitesUrl == normalized) return;
    _supportedSitesUrl = normalized;
    notifyListeners();
    await _save();
  }

  Future<void> setDownloadThreadCount(int value) async {
    final normalized = value.clamp(1, 32);
    if (_downloadThreadCount == normalized) return;
    _downloadThreadCount = normalized;
    notifyListeners();
    await _save();
  }

  Future<void> setMaxSimultaneousDownloads(int value) async {
    final normalized = value.clamp(1, 16);
    if (_maxSimultaneousDownloads == normalized) return;
    _maxSimultaneousDownloads = normalized;
    notifyListeners();
    await _save();
  }

  Future<void> setRemuxDownloads(bool value) async {
    if (_remuxDownloads == value) return;
    _remuxDownloads = value;
    notifyListeners();
    await _save();
  }

  Future<void> setFastStartDownloads(bool value) async {
    if (_fastStartDownloads == value) return;
    _fastStartDownloads = value;
    notifyListeners();
    await _save();
  }

  Future<void> setRepairStreams(bool value) async {
    if (_repairStreams == value) return;
    _repairStreams = value;
    notifyListeners();
    await _save();
  }

  Future<void> setWebDavEnabled(bool value) async {
    if (_webDavEnabled == value) return;
    _webDavEnabled = value;
    notifyListeners();
    await _save();
  }

  Future<void> setWebDavUrl(String value) async {
    final next = value.trim();
    if (_webDavUrl == next) return;
    _webDavUrl = next;
    notifyListeners();
    await _save();
  }

  Future<void> setWebDavUsername(String value) async {
    final next = value.trim();
    if (_webDavUsername == next) return;
    _webDavUsername = next;
    notifyListeners();
    await _save();
  }

  Future<void> setWebDavPassword(String value) async {
    if (_webDavPassword == value) return;
    _webDavPassword = value;
    notifyListeners();
    await _save();
  }

  Future<void> setWebDavFolder(String value) async {
    final next = value.trim();
    if (_webDavFolder == next) return;
    _webDavFolder = next;
    notifyListeners();
    await _save();
  }

  Future<void> setSponsorBlockEnabled(bool value) async {
    if (_sponsorBlockEnabled == value) return;
    _sponsorBlockEnabled = value;
    notifyListeners();
    await _save();
  }

  Future<void> setEmbedMediaTags(bool value) async {
    if (_embedMediaTags == value) return;
    _embedMediaTags = value;
    notifyListeners();
    await _save();
  }

  Future<void> setAudioOnlyDownloads(bool value) async {
    if (_audioOnlyDownloads == value) return;
    _audioOnlyDownloads = value;
    notifyListeners();
    await _save();
  }

  static String _normalizeFolder(String value) => value
      .split('/')
      .map((segment) => segment.trim())
      .where((segment) => segment.isNotEmpty && segment != '.')
      .join('/');

  Future<void> setDownloadFolder(String value) async {
    final normalized = _normalizeFolder(value);
    if (_downloadFolder == normalized) return;
    _downloadFolder = normalized;
    notifyListeners();
    await _save();
  }

  Future<void> setAutoFolderMode(String value) async {
    if (!{'off', 'site', 'type', 'site-type'}.contains(value) ||
        _autoFolderMode == value) {
      return;
    }
    _autoFolderMode = value;
    notifyListeners();
    await _save();
  }

  Future<void> setFormatSort(String value) async {
    if (!{'quality', 'size', 'title'}.contains(value) || _formatSort == value) {
      return;
    }
    _formatSort = value;
    notifyListeners();
    await _save();
  }

  Future<void> setDownloadLocation(String value) async {
    if (!{'app', 'external', 'sd'}.contains(value)) return;
    if (_downloadLocation == value) return;
    _downloadLocation = value;
    notifyListeners();
    await _save();
  }

  Future<void> setCopyToPublicDownloads(bool value) async {
    if (_copyToPublicDownloads == value) return;
    _copyToPublicDownloads = value;
    notifyListeners();
    await _save();
  }

  Future<void> setDesktopMode(bool value) async {
    if (_desktopMode == value) return;
    _desktopMode = value;
    notifyListeners();
    await _save();
  }

  Future<void> setEngineChannel(String value) async {
    if (!{'stable', 'nightly'}.contains(value) || _engineChannel == value) {
      return;
    }
    _engineChannel = value;
    notifyListeners();
    await _save();
  }

  Future<void> setEngineAutoCheck(String value) async {
    if (!{'off', 'daily', 'weekly'}.contains(value) ||
        _engineAutoCheck == value) {
      return;
    }
    _engineAutoCheck = value;
    notifyListeners();
    await _save();
  }

  Future<void> setEngineLastCheck(String value) async {
    if (_engineLastCheck == value) return;
    _engineLastCheck = value;
    await _save();
  }

  Future<void> setIncognito(bool value) async {
    if (_incognito == value) return;
    _incognito = value;
    notifyListeners();
    await _save();
  }

  Future<void> setAppLockEnabled(bool value) async {
    if (_appLockEnabled == value) return;
    _appLockEnabled = value;
    notifyListeners();
    await _save();
  }

  Future<void> setLibraryLockEnabled(bool value) async {
    if (_libraryLockEnabled == value) return;
    _libraryLockEnabled = value;
    notifyListeners();
    await _save();
  }

  Future<void> setRedirectPromptEnabled(bool value) async {
    if (_redirectPromptEnabled == value) return;
    _redirectPromptEnabled = value;
    notifyListeners();
    await _save();
  }

  Future<void> setBlockPopups(bool value) async {
    if (_blockPopups == value) return;
    _blockPopups = value;
    notifyListeners();
    await _save();
  }

  Future<void> setClipboardPrompt(bool value) async {
    if (_clipboardPrompt == value) return;
    _clipboardPrompt = value;
    notifyListeners();
    await _save();
  }

  Future<void> setShowDownloadsTab(bool value) async {
    if (_showDownloadsTab == value) return;
    _showDownloadsTab = value;
    notifyListeners();
    await _save();
  }

  Future<void> setShowLibraryTab(bool value) async {
    if (_showLibraryTab == value) return;
    _showLibraryTab = value;
    notifyListeners();
    await _save();
  }

  Future<void> setShowSettingsTab(bool value) async {
    if (_showSettingsTab == value) return;
    _showSettingsTab = value;
    notifyListeners();
    await _save();
  }

  Future<void> setLanguage(String value) async {
    if (!{'system', 'en', 'es'}.contains(value) || _language == value) {
      return;
    }
    _language = value;
    notifyListeners();
    await _save();
  }

  Future<void> setYoutubePoToken(String value) async {
    final next = value.trim();
    if (_youtubePoToken == next) return;
    _youtubePoToken = next;
    notifyListeners();
    await _save();
  }

  Future<void> setYoutubeVisitorData(String value) async {
    final next = value.trim();
    if (_youtubeVisitorData == next) return;
    _youtubeVisitorData = next;
    notifyListeners();
    await _save();
  }

  Future<void> setSearchEngine(String value) async {
    if (!searchEnginePresets.contains(value)) return;
    if (_searchEngine == value) return;
    _searchEngine = value;
    notifyListeners();
    await _save();
  }

  Future<void> setCustomSearchUrl(String value) async {
    final normalized = value.trim();
    if (_customSearchUrl == normalized) return;
    _customSearchUrl = normalized;
    notifyListeners();
    await _save();
  }

  Future<void> setCustomHomeUrl(String value) async {
    final normalized = value.trim();
    if (_customHomeUrl == normalized) return;
    _customHomeUrl = normalized;
    notifyListeners();
    await _save();
  }

  Future<void> setSuggestionListUrl(String value) async {
    final normalized = value.trim();
    if (_suggestionListUrl == normalized) return;
    _suggestionListUrl = normalized;
    notifyListeners();
    await _save();
  }

  Future<void> setAdBlockEnabled(bool value) async {
    if (_adBlockEnabled == value) return;
    _adBlockEnabled = value;
    notifyListeners();
    await _save();
  }

  Future<void> setAdBlockListUrls(List<String> value) async {
    final normalized = value
        .map((entry) => entry.trim())
        .where((entry) => entry.isNotEmpty)
        .toList(growable: false);
    if (_adBlockListUrls.length == normalized.length &&
        List.generate(normalized.length, (index) {
          return _adBlockListUrls[index] == normalized[index];
        }).every((matches) => matches)) {
      return;
    }
    _adBlockListUrls = normalized;
    _adBlockSeeded = true;
    _adBlockDisabledListUrls.removeWhere((url) => !normalized.contains(url));
    notifyListeners();
    await _save();
  }

  Future<void> setAdBlockListEnabled(String url, bool enabled) async {
    final normalized = url.trim();
    if (normalized.isEmpty) return;
    final changed = enabled
        ? _adBlockDisabledListUrls.remove(normalized)
        : _adBlockDisabledListUrls.add(normalized);
    if (!changed) return;
    notifyListeners();
    await _save();
  }

  Future<void> setAdBlockBuiltInEnabled(bool value) async {
    if (_adBlockBuiltInEnabled == value) return;
    _adBlockBuiltInEnabled = value;
    notifyListeners();
    await _save();
  }

  Future<void> setProxyEnabled(bool value) async {
    if (_proxyEnabled == value) return;
    _proxyEnabled = value;
    notifyListeners();
    await _save();
  }

  Future<void> setProxyChain(List<String> value) async {
    final normalized = value
        .map((entry) => entry.trim())
        .where((entry) => entry.isNotEmpty)
        .toList(growable: false);
    _proxyChain = normalized;
    notifyListeners();
    await _save();
  }

  Future<void> setSecureDnsMode(String value) async {
    if (!{
      'off',
      'cloudflare',
      'google',
      'quad9',
      'adguard',
      'custom',
    }.contains(value)) {
      return;
    }
    if (_secureDnsMode == value) return;
    _secureDnsMode = value;
    notifyListeners();
    await _save();
  }

  Future<void> setSecureDnsCustom(String value) async {
    final normalized = value.trim();
    if (_secureDnsCustom == normalized) return;
    _secureDnsCustom = normalized;
    notifyListeners();
    await _save();
  }

  Future<int> refreshSupportedSites() async {
    final url = Uri.tryParse(_supportedSitesUrl);
    if (url == null ||
        !url.hasAuthority ||
        !{'http', 'https'}.contains(url.scheme.toLowerCase())) {
      throw const FormatException('Enter a valid http or https list URL.');
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..userAgent = 'Comet Android';
    try {
      final request = await client.getUrl(url).timeout(
            const Duration(seconds: 20),
          );
      final response = await request.close().timeout(
            const Duration(seconds: 20),
          );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException('The list server returned HTTP '
            '${response.statusCode}.');
      }
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(body);
      final raw = decoded is List
          ? decoded
          : decoded is Map
              ? (decoded['sites'] ?? decoded['hosts'] ?? const [])
              : const [];
      if (raw is! List) {
        throw const FormatException('The list must be a JSON array.');
      }
      final hosts = raw
          .whereType<String>()
          .map(_normalizeHost)
          .where((host) => host.isNotEmpty)
          .toSet()
          .toList(growable: false);
      _remoteSupportedHosts = hosts;
      notifyListeners();
      await _save();
      return hosts.length;
    } finally {
      client.close(force: true);
    }
  }

  String _normalizeHost(String value) {
    var host = value.trim().toLowerCase();
    if (host.isEmpty) return '';
    if (host.contains('://')) {
      host = Uri.tryParse(host)?.host.toLowerCase() ?? '';
    }
    host = host.split('/').first.split(':').first;
    return host.replaceFirst(RegExp(r'^www\.'), '');
  }

  Future<File> _storeFile() async {
    final documents = await getApplicationDocumentsDirectory();
    final directory = Directory('${documents.path}/LinkyDownloads');
    await directory.create(recursive: true);
    return File('${directory.path}/linky_settings.json');
  }

  Map<String, dynamic> toJson() => {
        'version': 1,
        'theme_mode': switch (_themeMode) {
          ThemeMode.light => 'light',
          ThemeMode.dark => 'dark',
          ThemeMode.system => 'system',
        },
        'accent_color': _accentColor,
        'match_system_accent': _matchSystemAccent,
        'only_playing_video': _onlyPlayingVideo,
        'filter_junk_media': _filterJunkMedia,
        'detect_images': _detectImages,
        'detect_videos': _detectVideos,
        'detect_audio': _detectAudio,
        'detect_documents': _detectDocuments,
        'min_media_size_bytes': _minMediaSizeBytes,
        'gallery_min_short_side': _galleryMinShortSide,
        'gallery_max_items': _galleryMaxItems,
        'only_supported_sites': _onlySupportedSites,
        'supported_sites_url': _supportedSitesUrl,
        'remote_supported_hosts': _remoteSupportedHosts,
        'download_thread_count': _downloadThreadCount,
        'max_simultaneous_downloads': _maxSimultaneousDownloads,
        'remux_downloads': _remuxDownloads,
        'fast_start_downloads': _fastStartDownloads,
        'repair_streams': _repairStreams,
        'webdav_enabled': _webDavEnabled,
        'webdav_url': _webDavUrl,
        'webdav_username': _webDavUsername,
        'webdav_password': _webDavPassword,
        'webdav_folder': _webDavFolder,
        'sponsorblock_enabled': _sponsorBlockEnabled,
        'embed_media_tags': _embedMediaTags,
        'audio_only_downloads': _audioOnlyDownloads,
        'download_location': _downloadLocation,
        'download_folder': _downloadFolder,
        'auto_folder_mode': _autoFolderMode,
        'format_sort': _formatSort,
        'copy_to_public_downloads': _copyToPublicDownloads,
        'desktop_mode': _desktopMode,
        'engine_channel': _engineChannel,
        'engine_auto_check': _engineAutoCheck,
        'engine_last_check': _engineLastCheck,
        'incognito': _incognito,
        'app_lock_enabled': _appLockEnabled,
        'library_lock_enabled': _libraryLockEnabled,
        'redirect_prompt_enabled': _redirectPromptEnabled,
        'block_popups': _blockPopups,
        'clipboard_prompt': _clipboardPrompt,
        'show_downloads_tab': _showDownloadsTab,
        'show_library_tab': _showLibraryTab,
        'show_settings_tab': _showSettingsTab,
        'language': _language,
        'youtube_po_token': _youtubePoToken,
        'youtube_visitor_data': _youtubeVisitorData,
        'search_engine': _searchEngine,
        'custom_search_url': _customSearchUrl,
        'custom_home_url': _customHomeUrl,
        'suggestion_list_url': _suggestionListUrl,
        'adblock_enabled': _adBlockEnabled,
        'adblock_seeded': _adBlockSeeded,
        'adblock_builtin_enabled': _adBlockBuiltInEnabled,
        'adblock_disabled_lists': _adBlockDisabledListUrls.toList()..sort(),
        'adblock_list_urls': _adBlockListUrls,
        'proxy_enabled': _proxyEnabled,
        'proxy_chain': _proxyChain,
        'secure_dns_mode': _secureDnsMode,
        'secure_dns_custom': _secureDnsCustom,
      };

  Future<void> _save() => _store.write(toJson());

  Future<void> restoreFromJson(Map<String, dynamic> json) async {
    _apply(json);
    notifyListeners();
    await _save();
  }
}
