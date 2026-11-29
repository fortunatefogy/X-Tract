import 'package:hugeicons/hugeicons.dart';
import 'package:flutter/material.dart';

import '../../models/download_options.dart';
import '../../models/media_item.dart';
import '../../models/playlist_entry.dart';
import '../../services/download_service.dart';
import '../../services/platform_extractor.dart';
import '../../services/preset_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_ui.dart';
import '../downloads/download_options_sheet.dart';

class PlaylistPickerScreen extends StatefulWidget {
  const PlaylistPickerScreen({super.key, required this.url});

  final String url;

  @override
  State<PlaylistPickerScreen> createState() => _PlaylistPickerScreenState();
}

class _PlaylistPickerScreenState extends State<PlaylistPickerScreen> {
  final _extractor = PlatformExtractor();
  PlaylistResult? _result;
  final Set<String> _selected = {};
  String? _error;
  String? _progress;
  bool _loading = true;
  bool _downloading = false;
  DownloadOptions? _options;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final cookie = await _extractor.cookieTextFor(widget.url);
      final result = await _extractor.extractPlaylist(
        widget.url,
        cookieText: cookie,
      );
      if (!mounted) return;
      setState(() {
        _result = result;
        _selected
          ..clear()
          ..addAll(result.entries.map((entry) => entry.url));
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _chooseOptions() async {
    final options = await showDownloadOptionsSheet(
      context,
      initial: _options ?? PresetService.instance.effectiveOptions,
    );
    if (options != null && mounted) setState(() => _options = options);
  }

  Future<void> _downloadSelected() async {
    final entries = _result?.entries
            .where((entry) => _selected.contains(entry.url))
            .toList(growable: false) ??
        const <PlaylistEntry>[];
    if (entries.isEmpty) return;
    setState(() {
      _downloading = true;
      _error = null;
    });
    final options = _options ?? PresetService.instance.effectiveOptions;
    var queued = 0;
    var duplicates = 0;
    var failed = 0;
    for (var i = 0; i < entries.length; i++) {
      final entry = entries[i];
      if (mounted) {
        setState(
            () => _progress = '${i + 1}/${entries.length}: ${entry.title}');
      }
      try {
        final cookie = await _extractor.cookieTextFor(entry.url);
        final items = await _extractor.extract(entry.url, cookieText: cookie);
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
    if (!mounted) return;
    setState(() {
      _downloading = false;
      _progress = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Queued $queued'
          '${duplicates > 0 ? ' · $duplicates already saved' : ''}'
          '${failed > 0 ? ' · $failed failed' : ''}.',
        ),
      ),
    );
  }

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

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final entries = _result?.entries ?? const <PlaylistEntry>[];
    final selectedCount = _selected.length;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
              child: Row(
                children: [
                  RoundIconButton(
                    icon: HugeIcons.strokeRoundedArrowLeft01,
                    tooltip: 'Back',
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _result?.title ?? 'Playlist',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.display(22, color: palette.foreground),
                        ),
                        Text(
                          '${entries.length} item(s) · $selectedCount selected',
                          style: AppText.body(
                            12,
                            color: palette.mutedForeground,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: _downloading ? null : _chooseOptions,
                    tooltip: 'Download options',
                    icon: HugeIcon(
                      icon: HugeIcons.strokeRoundedSettings02,
                      size: 18,
                      color: palette.foreground,
                    ),
                  ),
                  TextButton(
                    onPressed: entries.isEmpty || _downloading
                        ? null
                        : () => setState(() {
                              if (selectedCount == entries.length) {
                                _selected.clear();
                              } else {
                                _selected
                                  ..clear()
                                  ..addAll(entries.map((entry) => entry.url));
                              }
                            }),
                    child: Text(
                      selectedCount == entries.length ? 'None' : 'All',
                    ),
                  ),
                ],
              ),
            ),
            if (_loading)
              const Expanded(child: Center(child: CircularProgressIndicator()))
            else if (_error != null)
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: AppText.body(13, color: palette.destructive),
                    ),
                  ),
                ),
              )
            else
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  itemCount: entries.length,
                  itemBuilder: (context, index) {
                    final entry = entries[index];
                    final selected = _selected.contains(entry.url);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: AppCard(
                        padding: const EdgeInsets.all(10),
                        onTap: _downloading
                            ? null
                            : () => setState(() {
                                  if (selected) {
                                    _selected.remove(entry.url);
                                  } else {
                                    _selected.add(entry.url);
                                  }
                                }),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: SizedBox(
                                width: 72,
                                height: 48,
                                child: entry.thumbnail == null
                                    ? ColoredBox(color: palette.accent)
                                    : Image.network(
                                        entry.thumbnail!,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) =>
                                            ColoredBox(color: palette.accent),
                                      ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    entry.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppText.body(
                                      13,
                                      weight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    [
                                      if (entry.uploader != null)
                                        entry.uploader!,
                                      if (entry.durationSeconds != null)
                                        _duration(entry.durationSeconds!),
                                    ].join(' · '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppText.body(
                                      11,
                                      color: palette.mutedForeground,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Checkbox(
                              value: selected,
                              onChanged: _downloading
                                  ? null
                                  : (_) => setState(() {
                                        if (selected) {
                                          _selected.remove(entry.url);
                                        } else {
                                          _selected.add(entry.url);
                                        }
                                      }),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            if (_progress != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  _progress!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.body(11, color: palette.mutedForeground),
                ),
              ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: selectedCount == 0 || _downloading
                        ? null
                        : _downloadSelected,
                    icon: _downloading
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const HugeIcon(
                            icon: HugeIcons.strokeRoundedDownload01,
                            size: 18,
                          ),
                    label: Text(
                      _downloading
                          ? 'Preparing…'
                          : 'Download $selectedCount item(s)',
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _duration(int seconds) {
    final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
    final rest = (seconds % 60).toString().padLeft(2, '0');
    return '$minutes:$rest';
  }
}
