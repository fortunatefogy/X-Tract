import 'dart:io';

import 'device_resources.dart';
import 'downloader_utils.dart';
import 'mp4_faststart.dart';
import 'settings_service.dart';

class PostProcessResult {
  const PostProcessResult({required this.file, this.warning});

  final File file;
  final String? warning;
}

class PostProcessor {
  static const _repairExtensions = {
    'flv',
    'ts',
    'm2ts',
    'mts',
    'mkv',
    'avi',
    'mov',
    'wmv',
    '3gp',
    'webm',
    'm4v',
  };

  Future<PostProcessResult> process(
    File file, {
    required String type,
    bool audioOnly = false,
    bool separateAudio = false,
    String container = 'original',
    String audioFormat = 'm4a',
  }) async {
    if (type != 'video' && type != 'audio') {
      return PostProcessResult(file: file);
    }
    final settings = SettingsService.instance;
    var current = file;
    String? warning;

    if ((settings.audioOnlyDownloads || audioOnly) &&
        type == 'video' &&
        !_isAudioFile(current)) {
      final target = File(
        '${pathStem(current.path)}-audio.${_audioExtension(audioFormat)}',
      );
      var output = await DeviceResources.instance.extractAudio(
        current.path,
        target.path,
      );
      if ((output == null || !await File(output).exists()) &&
          audioFormat == 'opus') {
        final fallback = File('${pathStem(current.path)}-audio.m4a');
        output = await DeviceResources.instance.extractAudio(
          current.path,
          fallback.path,
        );
      }
      if (output != null && await File(output).exists()) {
        await deleteQuietly(current);
        current = File(output);
      } else {
        warning = 'Could not extract the audio track; kept the video file.';
      }
    } else {
      final repair = settings.repairStreams && _needsRepair(current);
      final desired = container == 'mp4' || container == 'webm'
          ? container
          : null;
      final lowerCurrent = current.path.toLowerCase();
      final needsContainer =
          desired != null && !lowerCurrent.endsWith('.$desired');
      final needsDefaultRemux = (settings.remuxDownloads || repair) &&
          !lowerCurrent.endsWith('.mp4');
      if (type == 'video' && (needsContainer || needsDefaultRemux)) {
        final extension = needsContainer ? desired : 'mp4';
        final target = File('${pathStem(current.path)}.$extension');
        final output = await DeviceResources.instance.remuxMedia(
          current.path,
          target.path,
        );
        if (output != null && await File(output).exists()) {
          await deleteQuietly(current);
          current = File(output);
        } else {
          warning = needsContainer
              ? 'Could not convert this file to ${extension.toUpperCase()}; '
                  'kept the original download.'
              : 'Could not remux this file; kept the original download.';
        }
      }
    }

    if (separateAudio &&
        !audioOnly &&
        type == 'video' &&
        !_isAudioFile(current)) {
      final target = File(
        '${pathStem(current.path)}-audio.${_audioExtension(audioFormat)}',
      );
      var output = await DeviceResources.instance.extractAudio(
        current.path,
        target.path,
      );
      if ((output == null || !await File(output).exists()) &&
          audioFormat == 'opus') {
        final fallback = File('${pathStem(current.path)}-audio.m4a');
        output = await DeviceResources.instance.extractAudio(
          current.path,
          fallback.path,
        );
      }
      if (output == null || !await File(output).exists()) {
        warning ??= 'Could not save a separate audio file.';
      }
    }

    final lower = current.path.toLowerCase();
    if (settings.fastStartDownloads &&
        (lower.endsWith('.mp4') || lower.endsWith('.m4a'))) {
      try {
        await Mp4FastStart.apply(current);
      } catch (_) {
        warning ??= 'Could not fast-start the MP4 file.';
      }
    }
    return PostProcessResult(file: current, warning: warning);
  }

  String _audioExtension(String audioFormat) =>
      audioFormat == 'opus' ? 'webm' : 'm4a';

  bool _isAudioFile(File file) {
    final name = file.path.toLowerCase();
    return RegExp(r'\.(mp3|m4a|aac|ogg|oga|opus|wav|flac|weba)$')
        .hasMatch(name);
  }

  bool _needsRepair(File file) {
    final name = file.path.toLowerCase();
    final dot = name.lastIndexOf('.');
    if (dot < 0) return true;
    return _repairExtensions.contains(name.substring(dot + 1));
  }
}
