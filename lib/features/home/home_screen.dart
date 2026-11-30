import 'package:file_selector/file_selector.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/download_options.dart';
import '../../models/media_item.dart';
import '../../l10n/app_localizations.dart';
import '../../services/bookmarks_service.dart';
import '../../services/detection_log_service.dart';
import '../../services/download_service.dart';
import '../../services/failed_scan_service.dart';
import '../../services/history_service.dart';
import '../../services/media_extractor.dart';
import '../../services/preset_service.dart';
import '../../services/platform_extractor.dart';
import '../../services/settings_service.dart';
import '../../services/site_rules_service.dart';
import '../../services/tiktok_resolver.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_ui.dart';
import '../../widgets/media_thumbnail.dart';
import '../../widgets/motion.dart';
import '../bookmarks/bookmarks_screen.dart';
import '../downloads/download_options_sheet.dart';
import '../browser/media_browser_screen.dart';
import '../history/history_screen.dart';
import '../library/folder_picker.dart';
import '../playlists/playlist_picker_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.onOpenTab});

  final ValueChanged<int>? onOpenTab;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final _urlController = TextEditingController();
  final _extractor = MediaExtractor();
  final Set<String> _selectedGroups = {};
  final Map<String, MediaItem> _chosenQuality = {};
  List<MediaItem> _media = [];
  DownloadOptions? _optionsOverride;
  String? _clipboardUrl;
  String? _lastClipboardUrl;
  bool _loading = false;
  bool _queueing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    HistoryService.instance.addListener(_refresh);
    BookmarksService.instance.addListener(_refresh);
    SettingsService.instance.addListener(_refresh);
    PresetService.instance.addListener(_refresh);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkClipboard());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkClipboard();
  }

  Future<void> _checkClipboard() async {
    if (!mounted ||
        !SettingsService.instance.clipboardPrompt ||
        SettingsService.instance.incognito) {
      return;
    }
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    final match = RegExp(r'''https?://[^\s<>"']+''', caseSensitive: false)
        .firstMatch(text);
    if (match == null) return;
    final url = match.group(0)!.replaceAll(RegExp(r'[),.\]}!?;:]+$'), '');
    if (url == _lastClipboardUrl || url == _clipboardUrl) return;
    if (!mounted) return;
    setState(() => _clipboardUrl = url);
  }

  @override
  void dispose() {
    HistoryService.instance.removeListener(_refresh);
    BookmarksService.instance.removeListener(_refresh);
    SettingsService.instance.removeListener(_refresh);
    PresetService.instance.removeListener(_refresh);
    WidgetsBinding.instance.removeObserver(this);
    _urlController.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  List<String> _extractUrls(String text) {
    final matches = RegExp(r"""https?://[^\s<>"']+""", caseSensitive: false)
        .allMatches(text);
    final urls = <String>{};
    for (final match in matches) {
      final value = match.group(0)!.replaceAll(RegExp(r'[),.\]}!?;:]+$'), '');
      final uri = Uri.tryParse(value);
      if (uri != null && uri.hasAuthority) urls.add(uri.toString());
    }
    return urls.take(20).toList();
  }

  void _openBrowser() {
    final urls = _extractUrls(_urlController.text);
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 240),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (context, animation, secondaryAnimation) =>
            MediaBrowserScreen(initialUrl: urls.isEmpty ? '' : urls.first),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );
          return SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.06),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          );
        },
      ),
    );
  }

  Future<void> _openPlaylist() async {
    final urls = _extractUrls(_urlController.text);
    final controller =
        TextEditingController(text: urls.isEmpty ? '' : urls.first);
    final url = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Open playlist'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Playlist or channel URL',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Open'),
          ),
        ],
      ),
    );
    controller.dispose();
    final target = url == null ? '' : _extractUrls(url).firstOrNull ?? '';
    if (!mounted || target.isEmpty) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlaylistPickerScreen(url: target),
      ),
    );
  }

  void _clearResults() {
    setState(() {
      _media = [];
      _selectedGroups.clear();
      _chosenQuality.clear();
      _error = null;
    });
  }

  Future<void> _pasteFromClipboard() async {
    HapticFeedback.selectionClick();
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (!mounted) return;
    if (text == null || text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Clipboard is empty.')),
      );
      return;
    }
    setState(() => _urlController.text = text);
  }

  Future<void> _importLinks() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Link list', extensions: ['txt', 'csv', 'md']),
      ],
    );
    if (file == null) return;
    final raw = await file.readAsString();
    final urls = _extractUrls(raw);
    if (!mounted) return;
    if (urls.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No links found in this file.')),
      );
      return;
    }
    _urlController.text = urls.join('\n');
    await _extract();
  }

  Future<DownloadOptions?> _chooseOptions() async {
    final preview = _groups().isEmpty ? null : _groups().first.defaultItem;
    final options = await showDownloadOptionsSheet(
      context,
      initial: _optionsOverride ?? PresetService.instance.effectiveOptions,
      previewItem: preview,
    );
    if (options != null) setState(() => _optionsOverride = options);
    return options;
  }

  Future<void> _extractWithOptions() async {
    final preset = PresetService.instance.active.options;
    if (preset.mode != 'ask') {
      setState(() => _optionsOverride = preset);
      await _extract();
      return;
    }
    final options = await _chooseOptions();
    if (options == null) return;
    await _extract();
  }

  Future<void> _extract() async {
    HapticFeedback.lightImpact();
    final urls = _extractUrls(_urlController.text);
    if (urls.isEmpty) {
      setState(() => _error = 'Enter a valid http or https link.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _media = [];
      _selectedGroups.clear();
      _chosenQuality.clear();
    });
    try {
      final settings = SettingsService.instance;
      final found = <String, MediaItem>{};
      var failed = 0;
      var skippedBySiteFilter = 0;
      var engineUnavailable = false;
      var galleryImages = 0;
      for (final url in urls) {
        try {
          var extracted = <MediaItem>[];
          final siteAllowed =
              !settings.onlySupportedSites || settings.isSupportedSite(url);
          if (!siteAllowed) skippedBySiteFilter++;
          try {
            if (!siteAllowed) throw const FormatException('site filtered');
            final platformExtractor = PlatformExtractor();
            final cookieText = await platformExtractor.cookieTextFor(url);
            extracted = await platformExtractor.extract(
              url,
              cookieText: cookieText,
            );
          } catch (error) {
            if (siteAllowed) engineUnavailable = true;
            DetectionLogService.instance.log(
              'home',
              'yt-dlp failed',
              url,
              detail: error.toString(),
            );
          }
          if (extracted.isEmpty && !MediaExtractor.skipHtmlFallback(url)) {
            extracted = await _extractor.extract(url);
          }
          if (extracted.isEmpty && TiktokResolver.isTiktok(url)) {
            final item = await TiktokResolver.instance.resolve(url);
            if (item != null) extracted = [item];
          }
          for (final item in extracted) {
            if (!settings.isTypeEnabled(item.type)) continue;
            if (!settings.passesSizeThreshold(item.size)) continue;
            if (item.type == 'image' &&
                !settings.passesGalleryThreshold(item.width, item.height)) {
              continue;
            }
            final rule =
                SiteRulesService.instance.ruleFor(item.sourcePage ?? item.url);
            if (rule != null &&
                (!rule.allowsType(item.type) || !rule.passesSize(item.size))) {
              continue;
            }
            if (!found.containsKey(item.url) && item.type == 'image') {
              final cap = settings.galleryMaxItems;
              if (cap > 0 && galleryImages >= cap) continue;
              galleryImages++;
            }
            found.putIfAbsent(item.url, () => item);
          }
          DetectionLogService.instance.log(
            'home',
            extracted.isEmpty ? 'no media' : 'media found',
            url,
            detail:
                '${extracted.length} item(s) · ${extracted.map((e) => e.type).toSet().join(', ')}',
          );
        } catch (error) {
          failed++;
          DetectionLogService.instance.log(
            'home',
            'extract failed',
            url,
            detail: error.toString(),
          );
          await FailedScanService.instance.record(url, error);
        }
        if (mounted) setState(() => _media = found.values.toList());
      }
      if (!mounted) return;
      setState(() {
        if (found.isEmpty) {
          _error = skippedBySiteFilter == urls.length
              ? 'Only supported sites is on and none of these links are on the list.'
              : failed == urls.length
                  ? 'Could not inspect these links. Check the connection and try again.'
                  : 'No public media was found at these links.';
        } else if (found.values.every((item) => !item.isDownloadable) &&
            engineUnavailable) {
          _error =
              'On-device yt-dlp could not extract this page. The source may not be supported, or may require access Comet cannot use.';
        } else if (found.values.every((item) => !item.isDownloadable)) {
          _error =
              'No playable format was found. If the page needs a login, open it in the Comet browser, sign in, then scan again.';
        } else if (failed > 0) {
          _error =
              'Found media from ${urls.length - failed} of ${urls.length} links.';
        } else if (urls.length > 1) {
          _error =
              'Checked ${urls.length} links. Duplicate media was combined.';
        }
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<_MediaGroup> _groups() {
    final buckets = <String, List<MediaItem>>{};
    for (final item in _media) {
      final key = item.groupTitle != null
          ? '${item.sourcePage ?? ''}|${item.type}|${item.groupTitle}'
          : '${item.type}|${item.url}';
      buckets.putIfAbsent(key, () => []).add(item);
    }
    final groups = buckets.entries.map((entry) {
      final items = entry.value;
      items.sort(_compareOptions);
      final first = items.first;
      return _MediaGroup(
        key: entry.key,
        title: first.groupTitle ??
            first.title ??
            Uri.tryParse(first.url)?.pathSegments.lastOrNull ??
            'Media',
        type: first.type,
        items: items,
      );
    }).toList();
    groups.sort((a, b) {
      final rank = _typeRank(a.type).compareTo(_typeRank(b.type));
      if (rank != 0) return rank;
      return a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });
    return groups;
  }

  static int _typeRank(String type) => switch (type) {
        'video' => 0,
        'audio' => 1,
        'image' => 2,
        'document' => 3,
        _ => 4,
      };

  static int _compareOptions(MediaItem a, MediaItem b) {
    final mode = SettingsService.instance.formatSort;
    if (mode == 'size') {
      return (b.size ?? 0).compareTo(a.size ?? 0);
    }
    if (mode == 'title') {
      return (a.title ?? '').compareTo(b.title ?? '');
    }
    if (a.type == 'video') {
      final height = (b.height ?? 0).compareTo(a.height ?? 0);
      if (height != 0) return height;
    }
    final size = (b.size ?? 0).compareTo(a.size ?? 0);
    if (size != 0) return size;
    return (a.qualityLabel ?? a.title ?? '')
        .compareTo(b.qualityLabel ?? b.title ?? '');
  }

  String _optionLabel(MediaItem item) {
    final label = item.qualityLabel ??
        (item.height != null ? '${item.height}p' : 'Original');
    final size = item.size;
    if (size == null || size <= 0) return label;
    return '$label · ${_formatBytes(size)}';
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  Future<void> _downloadSelected() async {
    final groups = _groups()
        .where((group) =>
            group.downloadable && _selectedGroups.contains(group.key))
        .toList(growable: false);
    if (groups.isEmpty) return;
    HapticFeedback.mediumImpact();
    setState(() => _queueing = true);
    var queued = 0;
    var duplicates = 0;
    String? failure;
    final duplicateGroups = <_MediaGroup>[];
    final options = _optionsOverride ?? PresetService.instance.effectiveOptions;
    for (final group in groups) {
      final item = _chosenQuality[group.key] ?? group.defaultItem;
      try {
        await DownloadService.instance.enqueue(item, options: options);
        queued++;
      } on DuplicateDownloadException {
        duplicates++;
        duplicateGroups.add(group);
      } catch (error) {
        failure ??= '$error';
      }
    }
    if (!mounted) return;
    setState(() {
      _queueing = false;
      _selectedGroups.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          queued == 0
              ? duplicates > 0
                  ? 'Already downloaded $duplicates item(s).'
                  : 'Could not queue the downloads. $failure'
              : 'Queued $queued download(s)'
                  '${duplicates > 0 ? ' · $duplicates already saved' : ''}.',
        ),
        action: duplicates > 0
            ? SnackBarAction(
                label: 'Download anyway',
                onPressed: () => _forceDownload(duplicateGroups, options),
              )
            : queued > 0
                ? SnackBarAction(
                    label: 'View',
                    onPressed: () => widget.onOpenTab?.call(1),
                  )
                : null,
      ),
    );
  }

  Future<void> _forceDownload(
    List<_MediaGroup> groups,
    DownloadOptions options,
  ) async {
    setState(() => _queueing = true);
    var queued = 0;
    String? failure;
    for (final group in groups) {
      final item = _chosenQuality[group.key] ?? group.defaultItem;
      try {
        await DownloadService.instance.enqueue(
          item,
          options: options,
          allowDuplicate: true,
        );
        queued++;
      } catch (error) {
        failure ??= '$error';
      }
    }
    if (!mounted) return;
    setState(() => _queueing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          queued > 0
              ? 'Queued $queued re-download(s).'
              : 'Could not queue the downloads. $failure',
        ),
        action: queued > 0
            ? SnackBarAction(
                label: 'View',
                onPressed: () => widget.onOpenTab?.call(1),
              )
            : null,
      ),
    );
  }

  int _selectedBytesOf(List<_MediaGroup> groups) => groups
      .where(
          (group) => _selectedGroups.contains(group.key) && group.downloadable)
      .map(
          (group) => (_chosenQuality[group.key] ?? group.defaultItem).size ?? 0)
      .fold(0, (sum, size) => sum + size);

  String _groupMeta(_MediaGroup group) {
    final item = group.defaultItem;
    if (!group.downloadable) {
      return '${group.type.toUpperCase()} · platform page';
    }
    final details = <String>[
      _typeTag(group.type),
      if (group.items.length > 1)
        '${group.items.length} qualities'
      else
        _optionLabel(item),
      if (item.durationSeconds != null) _formatDuration(item.durationSeconds!),
    ];
    return details.join(' · ');
  }

  String _typeTag(String type) => switch (type) {
        'video' => 'MP4',
        'audio' => 'Audio',
        'image' => 'Image',
        'document' => 'File',
        _ => 'Media',
      };

  String _typeLabel(String type) => switch (type) {
        'video' => 'Videos',
        'audio' => 'Audio',
        'image' => 'Images',
        'document' => 'Documents',
        _ => 'Media',
      };

  String _formatDuration(int seconds) {
    final duration = Duration(seconds: seconds);
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final remaining =
        duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return duration.inHours > 0
        ? '${duration.inHours}:$minutes:$remaining'
        : '$minutes:$remaining';
  }

  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 18) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = AppLocalizations.of(context);
    final groups = _groups();
    final selectable =
        groups.where((group) => group.downloadable).toList(growable: false);
    final allSelected =
        selectable.isNotEmpty && _selectedGroups.length == selectable.length;
    final showActionBar = _selectedGroups.isNotEmpty;
    Widget? status;
    String statusKey = 'none';
    if (_loading) {
      statusKey = 'loading';
      status = const _StatusPill(
        color: AppColors.teal,
        icon: HugeIcons.strokeRoundedRefresh,
        message: 'Scanning page for media…',
      );
    } else if (_media.isNotEmpty) {
      statusKey = 'detected';
      status = _StatusPill(
        color: AppColors.teal,
        icon: HugeIcons.strokeRoundedCheckmarkCircle02,
        message:
            'Link detected · ${groups.length} media item${groups.length == 1 ? '' : 's'}',
        actionLabel: 'CLEAR',
        onAction: _clearResults,
      );
    } else if (_error != null) {
      statusKey = 'error';
      status = _StatusPill(
        color: AppColors.amber,
        icon: HugeIcons.strokeRoundedInformationCircle,
        message: _error!,
      );
    }
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            ListView(
              key: const PageStorageKey('home-scroll'),
              padding:
                  EdgeInsets.fromLTRB(20, 16, 20, showActionBar ? 120 : 32),
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$_greeting, ${l10n.homeWelcome}',
                            style: AppText.body(13,
                                color: palette.mutedForeground),
                          ),
                          const SizedBox(height: 4),
                          Text(l10n.homeFindMedia,
                              style: AppText.display(32,
                                  color: palette.foreground)),
                        ],
                      ),
                    ),
                    RoundIconButton(
                      icon: HugeIcons.strokeRoundedPlaylist01,
                      tooltip: l10n.homePlaylist,
                      size: 44,
                      onPressed: _openPlaylist,
                    ),
                    const SizedBox(width: 8),
                    if (SettingsService.instance.incognito) ...[
                      Container(
                        height: 30,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: palette.card,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: palette.border),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            HugeIcon(
                              icon: HugeIcons.strokeRoundedIncognito,
                              size: 14,
                              color: palette.mutedForeground,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              l10n.homeIncognito,
                              style: AppText.body(
                                10,
                                weight: FontWeight.w700,
                                color: palette.mutedForeground,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    RoundIconButton(
                      icon: HugeIcons.strokeRoundedBookmark01,
                      tooltip: l10n.homeBookmarks,
                      size: 44,
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const BookmarksScreen(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                _HeroCard(
                  controller: _urlController,
                  loading: _loading,
                  onPaste: _pasteFromClipboard,
                  onExtract: _extract,
                  onLongPressExtract: _extractWithOptions,
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 36,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final preset in PresetService.instance.presets)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(preset.name),
                            selected: _optionsOverride == null &&
                                PresetService.instance.activeId == preset.id,
                            onSelected: (_) {
                              setState(() => _optionsOverride = null);
                              PresetService.instance.setActive(preset.id);
                            },
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ActionChip(
                          avatar: const HugeIcon(
                            icon: HugeIcons.strokeRoundedSettings02,
                            size: 14,
                          ),
                          label: const Text('Options'),
                          onPressed: _chooseOptions,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ActionChip(
                          avatar: const HugeIcon(
                            icon: HugeIcons.strokeRoundedFileImport,
                            size: 14,
                          ),
                          label: const Text('Import links'),
                          onPressed: _loading ? null : _importLinks,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_clipboardUrl != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
                      decoration: BoxDecoration(
                        color: palette.accent,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: palette.border),
                      ),
                      child: Row(
                        children: [
                          HugeIcon(
                            icon: HugeIcons.strokeRoundedClipboard,
                            size: 16,
                            color: palette.mutedForeground,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Link copied: ${_clipboardUrl!}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.body(
                                12,
                                color: palette.mutedForeground,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              final url = _clipboardUrl;
                              if (url == null) return;
                              _urlController.text = url;
                              setState(() {
                                _clipboardUrl = null;
                                _lastClipboardUrl = url;
                              });
                              _extract();
                            },
                            child: const Text('USE'),
                          ),
                          IconButton(
                            tooltip: 'Dismiss',
                            iconSize: 16,
                            onPressed: () => setState(() {
                              _lastClipboardUrl = _clipboardUrl;
                              _clipboardUrl = null;
                            }),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                    ),
                  ),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) => SizeTransition(
                    sizeFactor: animation,
                    axisAlignment: -1,
                    child: FadeTransition(opacity: animation, child: child),
                  ),
                  child: status == null
                      ? const SizedBox(key: ValueKey('no-status'))
                      : Padding(
                          key: ValueKey(statusKey),
                          padding: const EdgeInsets.only(top: 14),
                          child: status,
                        ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: _QuickAction(
                        icon: HugeIcons.strokeRoundedGlobe,
                        label: 'Browser',
                        tint: AppColors.primarySoft,
                        foreground: AppColors.primarySoftForeground,
                        onTap: _openBrowser,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _QuickAction(
                        icon: HugeIcons.strokeRoundedDownload01,
                        label: 'Downloads',
                        tint: AppColors.tealSoft,
                        foreground: AppColors.tealDeep,
                        onTap: () => widget.onOpenTab?.call(1),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _QuickAction(
                        icon: HugeIcons.strokeRoundedHistory,
                        label: 'History',
                        tint: AppColors.amberSoft,
                        foreground: AppColors.amberDeep,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const HistoryScreen(),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _QuickAction(
                        icon: HugeIcons.strokeRoundedFolder02,
                        label: 'Library',
                        tint: AppColors.redSoft,
                        foreground: AppColors.redDeep,
                        onTap: () => widget.onOpenTab?.call(2),
                      ),
                    ),
                  ],
                ),
                const _ActiveDownloadsCard(),
                if (groups.isNotEmpty) ...[
                  const SizedBox(height: 26),
                  Row(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Text('Detected media',
                                style: AppText.heading(20,
                                    color: palette.foreground)),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: palette.accent,
                                borderRadius:
                                    BorderRadius.circular(AppRadius.pill),
                              ),
                              child: Text(
                                '${groups.length}',
                                style: AppText.body(11,
                                    weight: FontWeight.w700,
                                    color: palette.accentForeground),
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () => setState(() {
                          if (allSelected) {
                            _selectedGroups.clear();
                          } else {
                            _selectedGroups
                              ..clear()
                              ..addAll(selectable.map((group) => group.key));
                          }
                        }),
                        child: Text(allSelected ? 'Clear' : 'Select all'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ..._buildTypeSections(groups),
                ],
                const SizedBox(height: 22),
                _InfoPanel(
                  icon: HugeIcons.strokeRoundedShield01,
                  message:
                      'Only public media the source makes accessible can be downloaded. Comet does not bypass logins, DRM, or access controls.',
                ),
              ],
            ),
            if (showActionBar)
              Positioned(
                left: 20,
                right: 20,
                bottom: 16,
                child: _DownloadBar(
                  count: _selectedGroups.length,
                  sizeLabel: _selectedBytesOf(groups) > 0
                      ? _formatBytes(_selectedBytesOf(groups))
                      : null,
                  busy: _queueing,
                  onDownload: _queueing ? null : _downloadSelected,
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildTypeSections(List<_MediaGroup> groups) {
    final palette = context.palette;
    final byType = <String, List<_MediaGroup>>{};
    for (final group in groups) {
      byType.putIfAbsent(group.type, () => []).add(group);
    }
    final types = byType.keys.toList()
      ..sort((a, b) => _typeRank(a).compareTo(_typeRank(b)));
    return [
      for (final type in types) ...[
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 8),
          child: Text(
            '${_typeLabel(type)} · ${byType[type]!.length}',
            style: AppText.label(11, color: palette.mutedForeground),
          ),
        ),
        for (final group in byType[type]!)
          FadeSlideIn(
            duration: const Duration(milliseconds: 240),
            child: _groupTile(group),
          ),
      ],
    ];
  }

  List<MediaItem> _audioOnlyOptions(_MediaGroup group) {
    if (group.type != 'video') return const [];
    final options = <String, MediaItem>{};
    final hasGroupTitle = group.items.any((item) => item.groupTitle != null);
    for (final item in _media) {
      if (item.type != 'audio') continue;
      final sameGroup = hasGroupTitle && item.groupTitle == group.title;
      final samePage = !hasGroupTitle &&
          item.sourcePage != null &&
          item.sourcePage == group.items.first.sourcePage;
      if (!sameGroup && !samePage) continue;
      final key = '${item.formatId ?? ''}|${item.audioUrl ?? item.url}';
      options.putIfAbsent(key, () => item);
    }
    if (options.isEmpty) {
      final paired = _audioOnlyOption(group);
      if (paired != null) options['paired|${paired.url}'] = paired;
    }
    final list = options.values.toList(growable: false)
      ..sort((a, b) => (a.qualityLabel ?? '').compareTo(b.qualityLabel ?? ''));
    return list;
  }

  Future<void> _chooseAudioOnly(_MediaGroup group) async {
    final options = _audioOnlyOptions(group);
    if (options.isEmpty) return;
    if (options.length == 1) {
      await _queueAudioOnly(options.first);
      return;
    }
    final chosen = await showModalBottomSheet<MediaItem>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Text('Choose audio format', style: AppText.heading(18)),
            ),
            ...options.map((item) {
              final details = <String>[
                if (item.qualityLabel != null) item.qualityLabel!,
                if (item.size != null && item.size! > 0)
                  _formatBytes(item.size!),
                if (item.durationSeconds != null)
                  _formatDuration(item.durationSeconds!),
              ];
              return ListTile(
                leading:
                    const HugeIcon(icon: HugeIcons.strokeRoundedMusicNote01),
                title: Text(
                  details.isEmpty ? 'Audio' : details.first,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: details.length > 1
                    ? Text(details.skip(1).join(' · '))
                    : null,
                onTap: () => Navigator.of(sheetContext).pop(item),
              );
            }),
          ],
        ),
      ),
    );
    if (chosen != null) await _queueAudioOnly(chosen);
  }

  MediaItem? _audioOnlyOption(_MediaGroup group) {
    if (group.type != 'video') return null;
    for (final item in group.items) {
      final audioUrl = item.audioUrl;
      final audioFormatId = item.audioFormatId;
      if (audioUrl == null && audioFormatId == null) continue;
      final direct =
          audioFormatId == null || audioFormatId.startsWith('direct-');
      return MediaItem(
        url: audioUrl ?? item.url,
        type: 'audio',
        title: '${group.title} (audio)',
        mimeType: item.audioMimeType ?? 'audio/mp4',
        thumbnail: item.thumbnail,
        sourcePage: item.sourcePage,
        foundIn: 'audio only',
        requestHeaders: item.requestHeaders,
        durationSeconds: item.durationSeconds,
        uploader: item.uploader,
        formatId: direct ? null : audioFormatId,
        groupTitle: group.title,
        qualityLabel: 'Audio only',
        requiresExtractor: !direct,
      );
    }
    return null;
  }

  Future<void> _queueAudioOnly(MediaItem item) async {
    try {
      await DownloadService.instance.enqueue(item);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Audio-only download queued.'),
          action: SnackBarAction(
            label: 'View',
            onPressed: () => widget.onOpenTab?.call(1),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not queue audio download: $error')),
      );
    }
  }

  Widget _groupTile(_MediaGroup group) {
    final palette = context.palette;
    final selected = _selectedGroups.contains(group.key);
    final chosen = _chosenQuality[group.key] ?? group.defaultItem;
    final item = chosen;
    final previewUrl =
        item.thumbnail ?? (item.type == 'image' ? item.url : null);
    final showQualityPicker = group.items.length > 1;
    final audioOptions = _audioOnlyOptions(group);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        padding: const EdgeInsets.all(12),
        onTap: group.downloadable
            ? () {
                HapticFeedback.selectionClick();
                setState(() {
                  if (selected) {
                    _selectedGroups.remove(group.key);
                  } else {
                    _selectedGroups.add(group.key);
                  }
                });
              }
            : null,
        color: selected ? palette.accent : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _thumb(item, previewUrl),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.body(14, weight: FontWeight.w700),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _groupMeta(group),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.body(12, color: palette.mutedForeground),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                _SelectBox(
                  selected: selected,
                  enabled: group.downloadable,
                  onTap: group.downloadable
                      ? () {
                          HapticFeedback.selectionClick();
                          setState(() {
                            if (selected) {
                              _selectedGroups.remove(group.key);
                            } else {
                              _selectedGroups.add(group.key);
                            }
                          });
                        }
                      : null,
                ),
              ],
            ),
            if (showQualityPicker)
              Padding(
                padding: const EdgeInsets.only(top: 8, left: 68),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<MediaItem>(
                    value: item,
                    isDense: true,
                    isExpanded: true,
                    borderRadius: BorderRadius.circular(AppRadius.inner),
                    style: AppText.body(12, color: palette.foreground),
                    icon: HugeIcon(
                        icon: HugeIcons.strokeRoundedArrowDown01,
                        size: 18,
                        color: palette.mutedForeground),
                    items: group.items
                        .map((option) => DropdownMenuItem<MediaItem>(
                              value: option,
                              child: Text(
                                _optionLabel(option),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ))
                        .toList(growable: false),
                    onChanged: group.downloadable
                        ? (option) {
                            if (option == null) return;
                            setState(() => _chosenQuality[group.key] = option);
                          }
                        : null,
                  ),
                ),
              ),
            if (audioOptions.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 60),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => _chooseAudioOnly(group),
                    icon: const HugeIcon(
                        icon: HugeIcons.strokeRoundedMusicNote01, size: 16),
                    label: Text(audioOptions.length > 1
                        ? 'Audio only (${audioOptions.length} formats)'
                        : 'Download audio only'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      minimumSize: const Size(0, 44),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _thumb(MediaItem item, String? previewUrl) {
    if (item.type == 'image' || item.type == 'video') {
      return MediaThumbnail(
        type: item.type,
        url: item.url,
        poster: item.thumbnail,
        headers: item.requestHeaders,
        size: 56,
        fallback: _mediaIcon(item),
      );
    }
    if (previewUrl != null) {
      final cacheWidth = (56 * MediaQuery.devicePixelRatioOf(context)).round();
      return ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.inner),
        child: Image.network(
          previewUrl,
          width: 56,
          height: 56,
          cacheWidth: cacheWidth,
          filterQuality: FilterQuality.medium,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => _mediaIcon(item),
        ),
      );
    }
    return _mediaIcon(item);
  }

  Widget _mediaIcon(MediaItem item) => Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          color: context.palette.muted,
          borderRadius: BorderRadius.circular(AppRadius.inner),
        ),
        child: HugeIcon(
          icon: item.type == 'image'
              ? HugeIcons.strokeRoundedImage01
              : item.type == 'audio'
                  ? HugeIcons.strokeRoundedMusicNote01
                  : item.type == 'document'
                      ? HugeIcons.strokeRoundedFile02
                      : HugeIcons.strokeRoundedFilm01,
          color: context.palette.mutedForeground,
        ),
      );
}

class _MediaGroup {
  const _MediaGroup({
    required this.key,
    required this.title,
    required this.type,
    required this.items,
  });

  final String key;
  final String title;
  final String type;
  final List<MediaItem> items;

  bool get downloadable => items.any((item) => item.isDownloadable);

  MediaItem get defaultItem => items.first;
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.tint,
    required this.foreground,
    required this.onTap,
  });

  final List<List<dynamic>> icon;
  final String label;
  final Color tint;
  final Color foreground;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: tint,
              borderRadius: BorderRadius.circular(11),
            ),
            child: HugeIcon(icon: icon, size: 18, color: foreground),
          ),
          const SizedBox(height: 9),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.body(11, weight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.controller,
    required this.loading,
    required this.onPaste,
    required this.onExtract,
    required this.onLongPressExtract,
  });

  final TextEditingController controller;
  final bool loading;
  final Future<void> Function() onPaste;
  final Future<void> Function() onExtract;
  final Future<void> Function() onLongPressExtract;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [AppColors.heroStart, AppColors.heroEnd],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
            ),
          ),
          Positioned(
            top: -46,
            right: -30,
            child: Container(
              width: 150,
              height: 150,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.10),
              ),
            ),
          ),
          Positioned(
            bottom: -40,
            left: -40,
            child: Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.07),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.heroLabel,
                  style: AppText.label(11,
                      color: Colors.white.withValues(alpha: 0.85)),
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.heroTitle,
                  style: AppText.display(20, color: Colors.white),
                ),
                const SizedBox(height: 14),
                Container(
                  height: 54,
                  padding: const EdgeInsets.only(left: 14, right: 6),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      HugeIcon(
                          icon: HugeIcons.strokeRoundedLink01,
                          size: 18,
                          color: AppColors.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: controller,
                          keyboardType: TextInputType.url,
                          textInputAction: TextInputAction.newline,
                          minLines: 1,
                          maxLines: 3,
                          onSubmitted: (_) => onExtract(),
                          style: AppText.body(13),
                          decoration: InputDecoration(
                            isDense: true,
                            filled: false,
                            contentPadding:
                                const EdgeInsets.symmetric(vertical: 14),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            hintText: l10n.heroHint,
                            hintStyle:
                                AppText.body(13, color: AppColors.slateLight),
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: onPaste,
                        style: TextButton.styleFrom(
                          backgroundColor: AppColors.primarySoft,
                          foregroundColor: AppColors.primarySoftForeground,
                          shape: const RoundedRectangleBorder(
                            borderRadius: BorderRadius.all(Radius.circular(11)),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          minimumSize: const Size(0, 36),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          l10n.heroPaste,
                          style: AppText.body(12,
                              weight: FontWeight.w700,
                              color: AppColors.primarySoftForeground),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: loading ? null : onExtract,
                    onLongPress: loading ? null : onLongPressExtract,
                    child: SizedBox(
                      height: 50,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (loading)
                            SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.primaryDeep,
                              ),
                            )
                          else
                            HugeIcon(
                                icon: HugeIcons.strokeRoundedSearch01,
                                size: 18,
                                color: AppColors.primaryDeep),
                          const SizedBox(width: 8),
                          Text(
                            loading ? 'Looking for media…' : 'Find media',
                            style: AppText.body(15,
                                weight: FontWeight.w700,
                                color: AppColors.primaryDeep),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.color,
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final Color color;
  final List<List<dynamic>> icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: HugeIcon(icon: icon, size: 16, color: color),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppText.body(12, weight: FontWeight.w600),
            ),
          ),
          if (actionLabel != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              child: Text(
                actionLabel!,
                style: AppText.label(11, color: palette.mutedForeground),
              ),
            ),
        ],
      ),
    );
  }
}

class _SelectBox extends StatelessWidget {
  const _SelectBox({
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final bool selected;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.all(9),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: selected ? AppColors.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? AppColors.primary : palette.border,
              width: 1.6,
            ),
          ),
          child: selected
              ? const HugeIcon(
                  icon: HugeIcons.strokeRoundedTick02,
                  size: 16,
                  color: Colors.white)
              : enabled
                  ? null
                  : HugeIcon(
                      icon: HugeIcons.strokeRoundedLock,
                      size: 13,
                      color: palette.mutedForeground),
        ),
      ),
    );
  }
}

class _DownloadBar extends StatelessWidget {
  const _DownloadBar({
    required this.count,
    required this.sizeLabel,
    required this.busy,
    required this.onDownload,
  });

  final int count;
  final String? sizeLabel;
  final bool busy;
  final VoidCallback? onDownload;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: FolderSelector(),
          ),
          Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$count selected${sizeLabel != null ? ' · $sizeLabel' : ''}',
                        style: AppText.body(13, weight: FontWeight.w700),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 1),
                      Text('Ready to queue',
                          style:
                              AppText.body(11, color: palette.mutedForeground)),
                    ],
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: onDownload,
                icon: busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const HugeIcon(
                        icon: HugeIcons.strokeRoundedDownload01, size: 18),
                label: const Text('Download'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ActiveDownloadsCard extends StatelessWidget {
  const _ActiveDownloadsCard();

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: DownloadService.instance,
        builder: (context, _) {
          final all = DownloadService.instance.records;
          final active = all.where((record) => record.state.isActive).toList(
                growable: false,
              );
          if (active.isEmpty) return const SizedBox.shrink();
          final palette = context.palette;
          final overall =
              active.map((record) => record.progress).reduce((a, b) => a + b) /
                  active.length;
          final first = active.first;
          final percent = (overall * 100).clamp(0, 100).round();
          final sizeDetail = first.expectedBytes > 0
              ? '${_formatSize(first.expectedBytes * overall)} of ${_formatSize(first.expectedBytes)}'
              : 'Starting…';
          return Padding(
            padding: const EdgeInsets.only(top: 18),
            child: AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text('Active downloads',
                            style:
                                AppText.heading(16, weight: FontWeight.w600)),
                      ),
                      Text(
                        '${active.length} of ${all.where((r) => !r.state.isFinal).length}',
                        style: AppText.body(12,
                            weight: FontWeight.w700,
                            color: palette.accentForeground),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      _ProgressRing(progress: overall, label: '$percent%'),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              first.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.body(14, weight: FontWeight.w600),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              sizeDetail,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.body(12,
                                  color: palette.mutedForeground),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      );

  static String _formatSize(num bytes) {
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}

class _ProgressRing extends StatelessWidget {
  const _ProgressRing({required this.progress, required this.label});

  final double progress;
  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SizedBox(
      width: 56,
      height: 56,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: 56,
            height: 56,
            child: CircularProgressIndicator(
              value: progress,
              strokeWidth: 5,
              backgroundColor: palette.muted,
              strokeCap: StrokeCap.round,
            ),
          ),
          Text(label, style: AppText.body(11, weight: FontWeight.w800)),
        ],
      ),
    );
  }
}

class _InfoPanel extends StatelessWidget {
  const _InfoPanel({required this.icon, required this.message});
  final List<List<dynamic>> icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(AppRadius.inner),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          HugeIcon(icon: icon, size: 20, color: palette.mutedForeground),
          const SizedBox(width: 10),
          Expanded(
            child: Text(message,
                style: AppText.body(12, color: palette.mutedForeground)),
          ),
        ],
      ),
    );
  }
}
