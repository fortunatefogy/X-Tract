import 'dart:io';

import 'package:flutter/services.dart';

import '../models/media_chapter.dart';

class MediaEditorService {
  MediaEditorService._();

  static final MediaEditorService instance = MediaEditorService._();

  static const _channel = MethodChannel('linky/media_editor');

  static String? validateTrim({
    required Duration start,
    required Duration end,
    Duration? duration,
  }) {
    if (start.isNegative) return 'The clip cannot start before zero.';
    if (end <= start) return 'The clip end must be after the start.';
    if (end - start < const Duration(seconds: 1)) {
      return 'Choose a clip of at least one second.';
    }
    if (duration != null && duration > Duration.zero && end > duration) {
      return 'The clip end must be inside the video.';
    }
    return null;
  }

  Future<File> trim({
    required File input,
    required File output,
    required Duration start,
    required Duration end,
  }) async {
    final error = validateTrim(start: start, end: end);
    if (error != null) throw FormatException(error);
    final path = await _channel.invokeMethod<String>('trim', {
      'input': input.path,
      'output': output.path,
      'startMs': start.inMilliseconds,
      'endMs': end.inMilliseconds,
    }).timeout(const Duration(minutes: 12));
    if (path == null || path.isEmpty) {
      throw const FileSystemException('The editor returned no file.');
    }
    return File(path);
  }

  Future<File> crop({
    required File input,
    required File output,
    required double left,
    required double right,
    required double top,
    required double bottom,
  }) async {
    final path = await _channel.invokeMethod<String>('crop', {
      'input': input.path,
      'output': output.path,
      'left': left,
      'right': right,
      'top': top,
      'bottom': bottom,
    }).timeout(const Duration(minutes: 12));
    if (path == null || path.isEmpty) {
      throw const FileSystemException('The editor returned no file.');
    }
    return File(path);
  }

  Future<File> multiCut({
    required File input,
    required File output,
    required List<MediaChapter> chapters,
  }) async {
    final segments = _segments(chapters);
    final path = await _channel.invokeMethod<String>('multiCut', {
      'input': input.path,
      'output': output.path,
      'segments': segments,
    }).timeout(const Duration(minutes: 30));
    if (path == null || path.isEmpty) {
      throw const FileSystemException('The editor returned no file.');
    }
    return File(path);
  }

  List<Map<String, Object?>> _segments(List<MediaChapter> chapters) {
    final duration = chapters.last.endSeconds ?? chapters.last.startSeconds;
    final segments = <Map<String, Object?>>[];
    for (var i = 0; i < chapters.length; i++) {
      final chapter = chapters[i];
      final end = chapter.endSeconds ??
          (i + 1 < chapters.length ? chapters[i + 1].startSeconds : duration);
      if (end <= chapter.startSeconds) continue;
      segments.add({
        'title': chapter.title,
        'startMs': chapter.startSeconds * 1000,
        'endMs': end * 1000,
      });
    }
    return segments;
  }

  Future<List<File>> splitByChapters({
    required File input,
    required Directory outputDirectory,
    required String baseName,
    required List<MediaChapter> chapters,
  }) async {
    final segments = <Map<String, Object?>>[];
    final duration = chapters.last.endSeconds ?? chapters.last.startSeconds;
    for (var i = 0; i < chapters.length; i++) {
      final chapter = chapters[i];
      final end = chapter.endSeconds ??
          (i + 1 < chapters.length ? chapters[i + 1].startSeconds : duration);
      if (end <= chapter.startSeconds) continue;
      segments.add({
        'title': chapter.title,
        'startMs': chapter.startSeconds * 1000,
        'endMs': end * 1000,
      });
    }
    if (segments.isEmpty) {
      throw const FormatException('The chapters have no valid ranges.');
    }
    final paths = await _channel.invokeMethod<List<dynamic>>('split', {
      'input': input.path,
      'outputDirectory': outputDirectory.path,
      'baseName': baseName,
      'segments': segments,
    }).timeout(const Duration(minutes: 30));
    if (paths == null) {
      throw const FileSystemException('The editor returned no files.');
    }
    return [
      for (final path in paths.whereType<String>().where((p) => p.isNotEmpty))
        File(path),
    ];
  }
}
