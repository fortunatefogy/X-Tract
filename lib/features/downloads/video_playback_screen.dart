import 'package:hugeicons/hugeicons.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import 'dart:convert';

import '../../models/media_chapter.dart';
import '../../services/device_media_channel.dart';
import '../../services/device_resources.dart';
import '../../services/lyrics_service.dart';
import '../../services/playback_position_service.dart';
import '../../services/settings_service.dart';
import '../../services/background_audio_handler.dart';
import '../../services/sponsorblock_service.dart';
import '../../services/subtitle_service.dart';
import '../../services/video_thumbnail_service.dart';
import '../../theme/app_theme.dart';
import 'media_editor_screen.dart';

class VideoPlaybackScreen extends StatefulWidget {
  const VideoPlaybackScreen({required this.file, super.key});

  final File file;

  @override
  State<VideoPlaybackScreen> createState() => _VideoPlaybackScreenState();
}

class _VideoPlaybackScreenState extends State<VideoPlaybackScreen> {
  static const _speeds = <double>[0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
  static const _audioExtensions = {
    'mp3',
    'm4a',
    'aac',
    'ogg',
    'oga',
    'opus',
    'wav',
    'flac',
    'weba',
    'amr',
  };

  bool get _isAudio {
    final name = widget.file.path.toLowerCase();
    final dot = name.lastIndexOf('.');
    return dot > 0 && _audioExtensions.contains(name.substring(dot + 1));
  }

  late final VideoPlayerController _controller;
  Object? _error;
  double _speed = 1.0;
  bool _fill = false;
  bool _showChrome = true;
  int _lastSavedSecond = -1;
  List<SponsorSegment> _sponsorSegments = const [];
  List<MediaChapter> _chapters = const [];
  List<SubtitleCue> _cues = const [];
  List<SubtitleTrack> _subtitleTracks = const [];
  int _subtitleIndex = 0;
  bool _subtitlesEnabled = true;
  String? _activeSubtitle;
  String? _mediaTitle;
  String? _mediaArtist;
  Duration? _lastSkipEnd;
  int _lastTimedTick = -1;
  int _lastRenderTick = -1;
  bool? _lastRenderedPlaying;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.file(widget.file)
      ..addListener(_onChanged);
    unawaited(_loadSidecar());
    _controller.initialize().then((_) async {
      if (!mounted) return;
      final duration = _controller.value.duration;
      final saved =
          PlaybackPositionService.instance.positionFor(widget.file.path);
      if (saved != null &&
          saved.inMilliseconds > 3000 &&
          saved < duration - const Duration(seconds: 3)) {
        await _controller.seekTo(saved);
      }
      await _controller.setPlaybackSpeed(_speed);
      if (!mounted) return;
      setState(() {});
      await _controller.play();
    }).catchError((Object error) {
      if (mounted) setState(() => _error = error);
    });
  }

  Future<void> _loadSidecar() async {
    try {
      final tracks = await SubtitleService.tracksForVideo(widget.file);
      if (mounted && tracks.isNotEmpty) {
        setState(() {
          _subtitleTracks = tracks;
          _subtitleIndex = 0;
          _cues = tracks.first.cues;
        });
      }
      final sidecar = File('${widget.file.path}.linky.json');
      if (!await sidecar.exists()) return;
      final decoded = jsonDecode(await sidecar.readAsString());
      if (decoded is! Map) return;
      if (mounted) {
        setState(() {
          _mediaTitle = decoded['title']?.toString();
          _mediaArtist = decoded['uploader']?.toString();
        });
      }
      final rawChapters = decoded['chapters'];
      final chapters = rawChapters is List
          ? rawChapters
              .whereType<Map>()
              .map((item) => MediaChapter.fromJson(
                    Map<String, dynamic>.from(item),
                  ))
              .toList(growable: false)
          : const <MediaChapter>[];
      if (mounted && chapters.isNotEmpty) {
        setState(() => _chapters = chapters);
      }
      if (!SettingsService.instance.sponsorBlockEnabled) return;
      final source = (decoded['sourcePage'] ?? decoded['url'])?.toString();
      final videoId = SponsorBlockService.videoIdFor(source);
      if (videoId == null) return;
      final segments = await SponsorBlockService.instance.segments(videoId);
      if (!mounted) return;
      setState(() => _sponsorSegments = segments);
    } catch (_) {}
  }

  Future<void> _toggleSubtitles() async {
    if (_subtitleTracks.length <= 1) {
      setState(() => _subtitlesEnabled = !_subtitlesEnabled);
      return;
    }
    final palette = context.palette;
    final selected = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
        decoration: BoxDecoration(
          color: palette.card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Subtitles',
                  style: AppText.display(20, color: palette.foreground)),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.subtitles_off_rounded),
                title: const Text('Off'),
                selected: !_subtitlesEnabled,
                onTap: () => Navigator.of(context).pop(-1),
              ),
              for (var i = 0; i < _subtitleTracks.length; i++)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.subtitles_rounded),
                  title: Text(_subtitleTracks[i].label),
                  selected: _subtitlesEnabled && _subtitleIndex == i,
                  onTap: () => Navigator.of(context).pop(i),
                ),
            ],
          ),
        ),
      ),
    );
    if (selected == null || !mounted) return;
    setState(() {
      if (selected < 0) {
        _subtitlesEnabled = false;
      } else {
        _subtitlesEnabled = true;
        _subtitleIndex = selected;
        _cues = _subtitleTracks[selected].cues;
      }
    });
  }

  Future<void> _showChapters() async {
    final palette = context.palette;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.7,
        ),
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
        decoration: BoxDecoration(
          color: palette.card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          top: false,
          child: ListView(
            shrinkWrap: true,
            children: [
              Text('Chapters',
                  style: AppText.display(20, color: palette.foreground)),
              const SizedBox(height: 10),
              for (final chapter in _chapters)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.play_circle_outline_rounded),
                  title: Text(chapter.title),
                  subtitle: Text(_time(
                    Duration(seconds: chapter.startSeconds),
                  )),
                  onTap: () {
                    _controller.seekTo(
                      Duration(seconds: chapter.startSeconds),
                    );
                    Navigator.of(context).pop();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  String? _subtitleAt(Duration position) {
    var low = 0;
    var high = _cues.length - 1;
    var found = -1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      if (_cues[mid].start <= position) {
        found = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    if (found < 0) return null;
    final cue = _cues[found];
    return position < cue.end ? cue.text : null;
  }

  void _maybeSkip() {
    if (!SettingsService.instance.sponsorBlockEnabled ||
        _sponsorSegments.isEmpty ||
        !_controller.value.isPlaying) {
      return;
    }
    final position = _controller.value.position;
    if (_lastSkipEnd != null) {
      if (position >= _lastSkipEnd! ||
          position < _lastSkipEnd! - const Duration(seconds: 2)) {
        _lastSkipEnd = null;
      } else {
        return;
      }
    }
    for (final segment in _sponsorSegments) {
      if (position < segment.start || position >= segment.end) continue;
      _lastSkipEnd = segment.end;
      final before = position;
      unawaited(_controller.seekTo(segment.end));
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger?.showSnackBar(
        SnackBar(
          content: Text('Skipped ${segment.category.replaceAll('_', ' ')}'),
          duration: const Duration(seconds: 4),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => _controller.seekTo(before),
          ),
        ),
      );
      break;
    }
  }

  void _onChanged() {
    if (!mounted) return;
    final value = _controller.value;
    if (value.isInitialized && value.isPlaying) {
      final second = value.position.inSeconds;
      if (second > 0 && second != _lastSavedSecond && second % 5 == 0) {
        _lastSavedSecond = second;
        unawaited(
          PlaybackPositionService.instance
              .save(widget.file.path, value.position),
        );
      }
    }
    final tick = value.position.inMilliseconds ~/ 200;
    if (tick != _lastTimedTick) {
      _lastTimedTick = tick;
      _maybeSkip();
      if (_cues.isNotEmpty && _subtitlesEnabled) {
        _activeSubtitle = _subtitleAt(value.position);
      } else {
        _activeSubtitle = null;
      }
    }
    final renderTick = value.position.inMilliseconds ~/ 100;
    if (renderTick != _lastRenderTick ||
        value.isPlaying != _lastRenderedPlaying) {
      _lastRenderTick = renderTick;
      _lastRenderedPlaying = value.isPlaying;
      setState(() {});
    }
  }

  @override
  void dispose() {
    final value = _controller.value;
    if (value.isInitialized) {
      unawaited(
        PlaybackPositionService.instance.save(widget.file.path, value.position),
      );
    }
    _controller
      ..removeListener(_onChanged)
      ..dispose();
    super.dispose();
  }

  String _time(Duration duration) {
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    final hours = duration.inHours;
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }

  Future<void> _enterPip() async {
    final entered = await DeviceResources.instance.enterPip();
    if (!entered && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Picture-in-picture is unavailable.')),
      );
    }
  }

  Future<void> _editClip() async {
    final result = await Navigator.of(context).push<File>(
      MaterialPageRoute<File>(
        builder: (_) => MediaEditorScreen(file: widget.file),
      ),
    );
    if (!mounted || result == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Saved clip: ${result.path}')),
    );
  }

  Future<void> _exportSubtitles() async {
    if (_subtitleTracks.isEmpty) return;
    final palette = context.palette;
    final format = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
        decoration: BoxDecoration(
          color: palette.card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final format in ['srt', 'vtt', 'ass'])
                ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: Text(format.toUpperCase()),
                  onTap: () => Navigator.of(context).pop(format),
                ),
            ],
          ),
        ),
      ),
    );
    if (format == null || !mounted) return;
    final track = _subtitleIndex >= 0 && _subtitleIndex < _subtitleTracks.length
        ? _subtitleTracks[_subtitleIndex]
        : _subtitleTracks.first;
    final content = switch (format) {
      'vtt' => SubtitleService.toVtt(track.cues),
      'ass' => SubtitleService.toAss(track.cues),
      _ => SubtitleService.toSrt(track.cues),
    };
    final stem = widget.file.uri.pathSegments.last.replaceFirst(
      RegExp(r'\.[^.]+$'),
      '',
    );
    final label = track.label.replaceAll(RegExp(r'[^\w.-]+'), '_');
    final output = File(
      '${widget.file.parent.path}${Platform.pathSeparator}'
      '$stem.$label.$format',
    );
    try {
      await output.writeAsString(content);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Subtitles saved: ${output.path}'),
          action: SnackBarAction(
            label: 'Share',
            onPressed: () => DeviceMediaChannel().shareFile(output.path),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not export subtitles: $error')),
      );
    }
  }

  Future<void> _saveThumbnail() async {
    final path = await VideoThumbnailService.instance.thumbnailFor(
      widget.file,
      maxSize: 1920,
    );
    if (!mounted) return;
    if (path == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not generate a thumbnail.')),
      );
      return;
    }
    try {
      await DeviceMediaChannel().saveToGallery(path);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Thumbnail saved to the gallery.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save the thumbnail: $error')),
      );
    }
  }

  Future<void> _shareThumbnail() async {
    final path = await VideoThumbnailService.instance.thumbnailFor(
      widget.file,
      maxSize: 1920,
    );
    if (!mounted) return;
    if (path == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not generate a thumbnail.')),
      );
      return;
    }
    try {
      await DeviceMediaChannel().shareFile(path);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not share the thumbnail: $error')),
      );
    }
  }

  Future<void> _playInBackground() async {
    final handler = BackgroundAudioHandler.instance;
    if (handler == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Background audio is unavailable.')),
      );
      return;
    }
    final title = _mediaTitle?.trim().isNotEmpty == true
        ? _mediaTitle!.trim()
        : widget.file.uri.pathSegments.last;
    try {
      await _controller.pause();
      await handler.playFile(
        widget.file,
        title: title,
        artist: _mediaArtist,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Playing audio in the background.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not play in the background: $error')),
      );
    }
  }

  Future<void> _extractAudioFromFile() async {
    final stem = widget.file.uri.pathSegments.last.replaceFirst(
      RegExp(r'\.[^.]+$'),
      '',
    );
    final output = File(
      '${widget.file.parent.path}${Platform.pathSeparator}$stem-audio.m4a',
    );
    final path = await DeviceResources.instance.extractAudio(
      widget.file.path,
      output.path,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          path == null
              ? 'Could not extract the audio track.'
              : 'Audio saved: $path',
        ),
      ),
    );
  }

  Future<void> _showLyrics() async {
    final stem = widget.file.uri.pathSegments.last.replaceFirst(
      RegExp(r'\.[^.]+$'),
      '',
    );
    final title =
        (_mediaTitle?.trim().isNotEmpty ?? false) ? _mediaTitle!.trim() : stem;
    final artist = _mediaArtist?.trim();
    final duration = _controller.value.isInitialized
        ? _controller.value.duration.inSeconds
        : null;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Searching for lyrics...')),
    );
    final result = await LyricsService.instance.lookup(
      title: title,
      artist: artist,
      durationSeconds: duration,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    if (result == null || !result.hasLyrics) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No lyrics found for this file.')),
      );
      return;
    }
    final lrc = result.lrc;
    final palette = context.palette;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        height: MediaQuery.of(context).size.height * 0.7,
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
        decoration: BoxDecoration(
          color: palette.card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                result.trackName ?? title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.display(20, color: palette.foreground),
              ),
              if (result.artistName != null)
                Text(
                  result.artistName!,
                  style: AppText.body(
                    12,
                    color: palette.mutedForeground,
                  ),
                ),
              const SizedBox(height: 12),
              Expanded(
                child: SingleChildScrollView(
                  child: SelectableText(
                    lrc,
                    style: AppText.body(
                      13,
                      color: palette.foreground,
                    ).copyWith(height: 1.45),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final navigator = Navigator.of(context);
                        final messenger = ScaffoldMessenger.of(this.context);
                        await Clipboard.setData(ClipboardData(text: lrc));
                        if (!mounted) return;
                        navigator.pop();
                        messenger.showSnackBar(
                          const SnackBar(content: Text('Lyrics copied.')),
                        );
                      },
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      label: const Text('Copy'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () async {
                        final navigator = Navigator.of(context);
                        final messenger = ScaffoldMessenger.of(this.context);
                        final output =
                            File('${widget.file.parent.path}/$stem.lrc');
                        await output.writeAsString(lrc);
                        if (!mounted) return;
                        navigator.pop();
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text('Lyrics saved: ${output.path}'),
                            action: SnackBarAction(
                              label: 'Share',
                              onPressed: () =>
                                  DeviceMediaChannel().shareFile(output.path),
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.save_alt_rounded, size: 18),
                      label: const Text('Save .lrc'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _setAsRingtone(String kind) async {
    try {
      await DeviceMediaChannel().setAsRingtone(widget.file.path, kind: kind);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            kind == 'notification'
                ? 'Set as the notification sound.'
                : 'Set as the ringtone.',
          ),
        ),
      );
    } on PlatformException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error.code == 'write_settings'
                ? 'Allow modifying system settings, then try again.'
                : 'Could not set the sound: ${error.message}',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not set the sound: $error')),
      );
    }
  }

  Future<void> _showMoreActions() async {
    final palette = context.palette;
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
        decoration: BoxDecoration(
          color: palette.card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!_isAudio)
                ListTile(
                  leading: const Icon(Icons.content_cut_rounded),
                  title: const Text('Trim clip'),
                  onTap: () => Navigator.of(context).pop('trim'),
                ),
              if (_chapters.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.list_rounded),
                  title: const Text('Chapters'),
                  onTap: () => Navigator.of(context).pop('chapters'),
                ),
              ListTile(
                leading: const Icon(Icons.lyrics_rounded),
                title: const Text('Find lyrics'),
                onTap: () => Navigator.of(context).pop('lyrics'),
              ),
              if (_subtitleTracks.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.subtitles_rounded),
                  title: const Text('Subtitles'),
                  onTap: () => Navigator.of(context).pop('subtitles'),
                ),
              if (_subtitleTracks.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.file_download_rounded),
                  title: const Text('Export subtitles'),
                  onTap: () => Navigator.of(context).pop('exportSubs'),
                ),
              ListTile(
                leading: const Icon(Icons.image_rounded),
                title: const Text('Save thumbnail'),
                onTap: () => Navigator.of(context).pop('thumbnail'),
              ),
              ListTile(
                leading: const Icon(Icons.share_rounded),
                title: const Text('Share thumbnail'),
                onTap: () => Navigator.of(context).pop('shareThumbnail'),
              ),
              if (!_isAudio)
                ListTile(
                  leading: const Icon(Icons.audiotrack_rounded),
                  title: const Text('Extract audio file'),
                  onTap: () => Navigator.of(context).pop('audio'),
                ),
              if (_isAudio)
                ListTile(
                  leading: const Icon(Icons.headphones_rounded),
                  title: const Text('Play in background'),
                  onTap: () => Navigator.of(context).pop('backgroundAudio'),
                ),
              if (_isAudio)
                ListTile(
                  leading: const Icon(Icons.ring_volume_rounded),
                  title: const Text('Set as ringtone'),
                  onTap: () => Navigator.of(context).pop('ringtone'),
                ),
              if (_isAudio)
                ListTile(
                  leading: const Icon(Icons.notifications_active_rounded),
                  title: const Text('Set as notification sound'),
                  onTap: () => Navigator.of(context).pop('notificationSound'),
                ),
              ListTile(
                leading: const Icon(Icons.share_rounded),
                title: const Text('Share file'),
                onTap: () => Navigator.of(context).pop('share'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    switch (action) {
      case 'trim':
        await _editClip();
      case 'chapters':
        await _showChapters();
      case 'lyrics':
        await _showLyrics();
      case 'subtitles':
        await _toggleSubtitles();
      case 'exportSubs':
        await _exportSubtitles();
      case 'thumbnail':
        await _saveThumbnail();
      case 'shareThumbnail':
        await _shareThumbnail();
      case 'audio':
        await _extractAudioFromFile();
      case 'backgroundAudio':
        await _playInBackground();
      case 'ringtone':
        await _setAsRingtone('ringtone');
      case 'notificationSound':
        await _setAsRingtone('notification');
      case 'share':
        await _share();
    }
  }

  Future<void> _share() async {
    try {
      await DeviceMediaChannel().shareFile(widget.file.path);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not share the file: $error')),
      );
    }
  }

  void _toggleChrome() => setState(() => _showChrome = !_showChrome);

  Future<void> _pickSpeed() async {
    final speed = await showModalBottomSheet<double>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text('Playback speed', style: AppText.heading(18)),
            ),
            for (final option in _speeds)
              ListTile(
                title: Text(option == option.roundToDouble()
                    ? '${option.toInt()}x'
                    : '${option}x'),
                trailing: option == _speed
                    ? HugeIcon(
                        icon: HugeIcons.strokeRoundedTick02,
                        color: AppColors.primary)
                    : null,
                onTap: () => Navigator.of(sheetContext).pop(option),
              ),
          ],
        ),
      ),
    );
    if (speed == null) return;
    setState(() => _speed = speed);
    await _controller.setPlaybackSpeed(speed);
  }

  @override
  Widget build(BuildContext context) {
    final value = _controller.value;
    return Scaffold(
      backgroundColor: AppColors.forest,
      body: GestureDetector(
        onTap: _toggleChrome,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_error != null)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    _isAudio
                        ? 'This audio could not be played. Its format or codec may not be supported.'
                        : 'This video could not be played. Its format or codec may not be supported.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
              )
            else if (!value.isInitialized)
              Center(
                child: CircularProgressIndicator(color: AppColors.primary),
              )
            else if (_isAudio)
              Center(
                child: Container(
                  width: 220,
                  height: 220,
                  decoration: BoxDecoration(
                    color: AppColors.forestSurface,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.forestBorder),
                  ),
                  child: HugeIcon(
                    icon: HugeIcons.strokeRoundedMusicNote01,
                    size: 96,
                    color: AppColors.primary,
                  ),
                ),
              )
            else
              _fill
                  ? SizedBox.expand(
                      child: FittedBox(
                        fit: BoxFit.cover,
                        child: SizedBox(
                          width: value.size.width,
                          height: value.size.height,
                          child: VideoPlayer(_controller),
                        ),
                      ),
                    )
                  : Center(
                      child: AspectRatio(
                        aspectRatio:
                            value.aspectRatio > 0 ? value.aspectRatio : 16 / 9,
                        child: VideoPlayer(_controller),
                      ),
                    ),
            AnimatedOpacity(
              opacity: _showChrome ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: IgnorePointer(
                ignoring: !_showChrome,
                child: _chrome(value),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chrome(VideoPlayerValue value) {
    return Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.55),
                  Colors.transparent,
                  Colors.transparent,
                  Colors.black.withValues(alpha: 0.75),
                ],
                stops: const [0, 0.25, 0.6, 1],
              ),
            ),
          ),
        ),
        if (_activeSubtitle != null && _subtitlesEnabled)
          Positioned(
            left: 24,
            right: 24,
            bottom: 150,
            child: IgnorePointer(
              child: Text(
                _activeSubtitle!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  height: 1.25,
                  fontWeight: FontWeight.w600,
                  shadows: [
                    Shadow(
                      color: Colors.black,
                      blurRadius: 6,
                      offset: Offset(0, 1),
                    ),
                  ],
                ),
              ),
            ),
          ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              children: [
                Row(
                  children: [
                    _CircleButton(
                      icon: HugeIcons.strokeRoundedArrowLeft01,
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        widget.file.uri.pathSegments.last,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    _CircleButton(
                      icon: HugeIcons.strokeRoundedMoreVertical,
                      onPressed: _showMoreActions,
                    ),
                    const SizedBox(width: 8),
                    if (!_isAudio) ...[
                      const SizedBox(width: 8),
                      _CircleButton(
                        icon: _fill
                            ? HugeIcons.strokeRoundedExpand
                            : HugeIcons.strokeRoundedAspectRatio,
                        onPressed: () => setState(() => _fill = !_fill),
                      ),
                      const SizedBox(width: 8),
                      _CircleButton(
                        icon: HugeIcons.strokeRoundedPictureInPicture,
                        onPressed: _enterPip,
                      ),
                    ],
                  ],
                ),
                const Spacer(),
                if (value.isInitialized)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _CircleButton(
                        icon: HugeIcons.strokeRoundedGoBackward10Sec,
                        size: 48,
                        onPressed: () => _controller.seekTo(
                          value.position - const Duration(seconds: 10),
                        ),
                      ),
                      const SizedBox(width: 20),
                      GestureDetector(
                        onTap: () => value.isPlaying
                            ? _controller.pause()
                            : _controller.play(),
                        child: Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            shape: BoxShape.circle,
                          ),
                          child: HugeIcon(
                            icon: value.isPlaying
                                ? HugeIcons.strokeRoundedPause
                                : HugeIcons.strokeRoundedPlay,
                            size: 38,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 20),
                      _CircleButton(
                        icon: HugeIcons.strokeRoundedGoForward10Sec,
                        size: 48,
                        onPressed: () => _controller.seekTo(
                          value.position + const Duration(seconds: 10),
                        ),
                      ),
                    ],
                  ),
                const Spacer(),
                if (value.isInitialized) ...[
                  Row(
                    children: [
                      Text(_time(value.position),
                          style: const TextStyle(
                              color: Colors.white, fontSize: 12)),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 3,
                            thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 7),
                            activeTrackColor: AppColors.primary,
                            inactiveTrackColor: Colors.white24,
                            thumbColor: Colors.white,
                          ),
                          child: Slider(
                            value: value.duration.inMilliseconds == 0
                                ? 0
                                : value.position.inMilliseconds
                                    .clamp(0, value.duration.inMilliseconds)
                                    .toDouble(),
                            min: 0,
                            max: value.duration.inMilliseconds == 0
                                ? 1
                                : value.duration.inMilliseconds.toDouble(),
                            onChanged: value.duration.inMilliseconds == 0
                                ? null
                                : (position) => _controller.seekTo(
                                      Duration(
                                        milliseconds: position.round(),
                                      ),
                                    ),
                          ),
                        ),
                      ),
                      Text(_time(value.duration),
                          style: const TextStyle(
                              color: Colors.white, fontSize: 12)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _Pill(
                        icon: HugeIcons.strokeRoundedGauge,
                        label: _speed == _speed.roundToDouble()
                            ? '${_speed.toInt()}x'
                            : '${_speed}x',
                        onTap: _pickSpeed,
                      ),
                      if (!_isAudio) ...[
                        const SizedBox(width: 10),
                        _Pill(
                          icon: _fill
                              ? HugeIcons.strokeRoundedExpand
                              : HugeIcons.strokeRoundedAspectRatio,
                          label: _fill ? 'Fill' : 'Fit',
                          onTap: () => setState(() => _fill = !_fill),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _CircleButton extends StatelessWidget {
  const _CircleButton({
    required this.icon,
    required this.onPressed,
    this.size = 40,
  });

  final List<List<dynamic>> icon;
  final VoidCallback onPressed;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: Material(
          color: AppColors.forestSurface,
          shape: const CircleBorder(
            side: BorderSide(color: AppColors.forestBorder),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: Center(
              child: HugeIcon(
                  icon: icon, size: size * 0.45, color: AppColors.forestText),
            ),
          ),
        ),
      );
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final List<List<dynamic>> icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: AppColors.forestSurface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: AppColors.forestBorder),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          child: InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  HugeIcon(icon: icon, size: 16, color: AppColors.forestText),
                  const SizedBox(width: 6),
                  Text(label,
                      style: AppText.body(12,
                          weight: FontWeight.w600,
                          color: AppColors.forestText)),
                ],
              ),
            ),
          ),
        ),
      );
}
