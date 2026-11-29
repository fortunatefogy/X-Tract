import 'dart:convert';
import 'dart:io';

import 'package:hugeicons/hugeicons.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../models/media_chapter.dart';
import '../../services/media_editor_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_ui.dart';

class MediaEditorScreen extends StatefulWidget {
  const MediaEditorScreen({super.key, required this.file});

  final File file;

  @override
  State<MediaEditorScreen> createState() => _MediaEditorScreenState();
}

class _MediaEditorScreenState extends State<MediaEditorScreen> {
  late final VideoPlayerController _controller;
  RangeValues _range = const RangeValues(0, 1);
  String _mode = 'trim';
  double _left = 0;
  double _right = 0;
  double _top = 0;
  double _bottom = 0;
  List<MediaChapter> _chapters = const [];
  bool _ready = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadChapters();
    _controller = VideoPlayerController.file(widget.file);
    _controller.initialize().then((_) {
      if (!mounted) return;
      final seconds = _controller.value.duration.inMilliseconds / 1000;
      setState(() {
        _ready = true;
        _range = RangeValues(0, seconds <= 0 ? 1 : seconds);
      });
    }).catchError((Object error) {
      if (mounted) setState(() => _error = error.toString());
    });
  }

  Future<void> _loadChapters() async {
    try {
      final sidecar = File('${widget.file.path}.linky.json');
      if (!await sidecar.exists()) return;
      final decoded = jsonDecode(await sidecar.readAsString());
      if (decoded is! Map) return;
      final raw = decoded['chapters'];
      if (raw is! List) return;
      final chapters = raw
          .whereType<Map>()
          .map((item) => MediaChapter.fromJson(
                Map<String, dynamic>.from(item),
              ))
          .toList(growable: false);
      if (mounted && chapters.isNotEmpty) {
        setState(() => _chapters = chapters);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _time(double seconds) {
    final duration = Duration(milliseconds: (seconds * 1000).round());
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final secs = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return duration.inHours > 0
        ? '${duration.inHours}:$minutes:$secs'
        : '$minutes:$secs';
  }

  Future<void> _save() async {
    final start = Duration(milliseconds: (_range.start * 1000).round());
    final end = Duration(milliseconds: (_range.end * 1000).round());
    final invalid = MediaEditorService.validateTrim(
      start: start,
      end: end,
      duration: _controller.value.duration,
    );
    if (invalid != null) {
      setState(() => _error = invalid);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final stem = widget.file.uri.pathSegments.last.replaceFirst(
      RegExp(r'\.[^.]+$'),
      '',
    );
    final output = File(
      '${widget.file.parent.path}${Platform.pathSeparator}'
      '$stem-${_mode == 'crop' ? 'crop' : 'clip'}.mp4',
    );
    try {
      final result = _mode == 'crop'
          ? await MediaEditorService.instance.crop(
              input: widget.file,
              output: output,
              left: _left,
              right: _right,
              top: _top,
              bottom: _bottom,
            )
          : await MediaEditorService.instance.trim(
              input: widget.file,
              output: output,
              start: start,
              end: end,
            );
      if (!mounted) return;
      Navigator.of(context).pop(result);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _joinChapters() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final stem = widget.file.uri.pathSegments.last.replaceFirst(
      RegExp(r'\.[^.]+$'),
      '',
    );
    final output = File(
      '${widget.file.parent.path}${Platform.pathSeparator}$stem-joined.mp4',
    );
    try {
      final file = await MediaEditorService.instance.multiCut(
        input: widget.file,
        output: output,
        chapters: _chapters,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Joined clips saved: ${file.path}')),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _split() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final stem = widget.file.uri.pathSegments.last.replaceFirst(
      RegExp(r'\.[^.]+$'),
      '',
    );
    try {
      final files = await MediaEditorService.instance.splitByChapters(
        input: widget.file,
        outputDirectory: widget.file.parent,
        baseName: stem,
        chapters: _chapters,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Saved ${files.length} chapter file(s).')),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _cropSlider(
    String label,
    double value,
    ValueChanged<double> onChanged,
  ) =>
      Row(
        children: [
          SizedBox(width: 54, child: Text(label, style: AppText.body(11))),
          Expanded(
            child: Slider(
              value: value,
              min: 0,
              max: 0.45,
              onChanged:
                  _busy ? null : (next) => setState(() => onChanged(next)),
            ),
          ),
          SizedBox(
            width: 38,
            child: Text(
              '${(value * 100).round()}%',
              textAlign: TextAlign.right,
              style: AppText.body(11, color: context.palette.mutedForeground),
            ),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Scaffold(
      body: SafeArea(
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
                    child: Text(
                      'Media editor',
                      style: AppText.display(24, color: palette.foreground),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: !_ready
                    ? const CircularProgressIndicator()
                    : AspectRatio(
                        aspectRatio: _controller.value.aspectRatio,
                        child: VideoPlayer(_controller),
                      ),
              ),
            ),
            if (_ready)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
                child: Column(
                  children: [
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'trim', label: Text('Trim')),
                        ButtonSegment(value: 'crop', label: Text('Crop')),
                      ],
                      selected: {_mode},
                      onSelectionChanged: _busy
                          ? null
                          : (value) => setState(() => _mode = value.first),
                    ),
                    const SizedBox(height: 8),
                    if (_mode == 'trim') ...[
                      RangeSlider(
                        values: _range,
                        min: 0,
                        max: _controller.value.duration.inMilliseconds / 1000,
                        labels: RangeLabels(
                          _time(_range.start),
                          _time(_range.end),
                        ),
                        onChanged: _busy
                            ? null
                            : (values) {
                                setState(() => _range = values);
                                _controller.seekTo(
                                  Duration(
                                    milliseconds: (values.start * 1000).round(),
                                  ),
                                );
                              },
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(_time(_range.start), style: AppText.body(12)),
                          Text(
                            '${_time(_range.end - _range.start)} selected',
                            style: AppText.body(
                              12,
                              color: palette.mutedForeground,
                            ),
                          ),
                          Text(_time(_range.end), style: AppText.body(12)),
                        ],
                      ),
                    ] else ...[
                      _cropSlider('Left', _left, (v) => _left = v),
                      _cropSlider('Right', _right, (v) => _right = v),
                      _cropSlider('Top', _top, (v) => _top = v),
                      _cropSlider('Bottom', _bottom, (v) => _bottom = v),
                    ],
                    if (_chapters.isNotEmpty)
                      Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 4,
                        children: [
                          TextButton.icon(
                            onPressed: _busy ? null : _split,
                            icon: const Icon(
                              Icons.call_split_rounded,
                              size: 16,
                            ),
                            label: Text('Split ${_chapters.length} chapters'),
                          ),
                          TextButton.icon(
                            onPressed: _busy ? null : _joinChapters,
                            icon: const Icon(Icons.merge_rounded, size: 16),
                            label: const Text('Join chapters'),
                          ),
                        ],
                      ),
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _error!,
                        style: AppText.body(11, color: palette.destructive),
                      ),
                    ],
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _busy ? null : _save,
                        icon: _busy
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const HugeIcon(
                                icon: HugeIcons.strokeRoundedScissor01,
                                size: 18,
                              ),
                        label: Text(_busy ? 'Trimming…' : 'Save clip'),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
