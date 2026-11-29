import 'dart:io';

class SubtitleCue {
  const SubtitleCue({
    required this.start,
    required this.end,
    required this.text,
  });

  final Duration start;
  final Duration end;
  final String text;
}

class SubtitleTrack {
  const SubtitleTrack({
    required this.label,
    required this.file,
    required this.cues,
  });

  final String label;
  final File file;
  final List<SubtitleCue> cues;
}

class SubtitleService {
  const SubtitleService._();

  static List<SubtitleCue> parse(String raw) {
    final normalized = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final blocks = normalized.split(RegExp(r'\n{2,}'));
    final cues = <SubtitleCue>[];
    for (final block in blocks) {
      final lines = block
          .split('\n')
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .toList(growable: false);
      if (lines.isEmpty) continue;
      final timeIndex = lines.indexWhere((line) => line.contains('-->'));
      if (timeIndex < 0 || timeIndex + 1 >= lines.length) continue;
      final times = lines[timeIndex].split('-->');
      if (times.length != 2) continue;
      final start = _time(times[0]);
      final end = _time(times[1].trim().split(RegExp(r'\s+')).first);
      if (start == null || end == null || end <= start) continue;
      final text = lines
          .skip(timeIndex + 1)
          .join('\n')
          .replaceAll(RegExp(r'<[^>]+>'), '')
          .trim();
      if (text.isEmpty) continue;
      cues.add(SubtitleCue(start: start, end: end, text: text));
    }
    cues.sort((a, b) => a.start.compareTo(b.start));
    return cues;
  }

  static Future<List<SubtitleTrack>> tracksForVideo(File video) async {
    final directory = video.parent;
    final stem = _stem(video.uri.pathSegments.last);
    final tracks = <SubtitleTrack>[];
    try {
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        final lower = name.toLowerCase();
        if (!lower.endsWith('.vtt') && !lower.endsWith('.srt')) continue;
        if (!name.startsWith(stem)) continue;
        final cues = parse(await entity.readAsString());
        if (cues.isEmpty) continue;
        final suffix = _stem(name).substring(stem.length).trim();
        final label = suffix.replaceAll(RegExp(r'^[-_.\s]+'), '').isEmpty
            ? 'Subtitles'
            : suffix.replaceAll(RegExp(r'^[-_.\s]+'), '');
        tracks.add(SubtitleTrack(label: label, file: entity, cues: cues));
      }
    } catch (_) {}
    tracks.sort((a, b) => a.label.compareTo(b.label));
    return tracks;
  }

  static Future<List<SubtitleCue>> forVideo(File video) async {
    final tracks = await tracksForVideo(video);
    return tracks.isEmpty ? const [] : tracks.first.cues;
  }

  static String _stem(String name) {
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }

  static String toSrt(List<SubtitleCue> cues) {
    final buffer = StringBuffer();
    for (var i = 0; i < cues.length; i++) {
      final cue = cues[i];
      buffer
        ..writeln(i + 1)
        ..writeln('${_clock(cue.start, ',')} --> ${_clock(cue.end, ',')}')
        ..writeln(cue.text)
        ..writeln();
    }
    return buffer.toString();
  }

  static String toVtt(List<SubtitleCue> cues) {
    final buffer = StringBuffer('WEBVTT\n\n');
    for (final cue in cues) {
      buffer
        ..writeln('${_clock(cue.start, '.')} --> ${_clock(cue.end, '.')}')
        ..writeln(cue.text)
        ..writeln();
    }
    return buffer.toString();
  }

  static String toAss(List<SubtitleCue> cues) {
    final buffer = StringBuffer()
      ..writeln('[Script Info]')
      ..writeln('ScriptType: v4.00+')
      ..writeln('PlayResX: 1280')
      ..writeln('PlayResY: 720')
      ..writeln()
      ..writeln('[V4+ Styles]')
      ..writeln(
        'Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, '
        'OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, '
        'ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, '
        'Alignment, MarginL, MarginR, MarginV, Encoding',
      )
      ..writeln(
        'Style: Default,Arial,42,&H00FFFFFF,&H000000FF,&H00000000,'
        '&H80000000,0,0,0,0,100,100,0,0,1,2,1,2,20,20,24,1',
      )
      ..writeln()
      ..writeln('[Events]')
      ..writeln(
        'Format: Layer, Start, End, Style, Name, MarginL, MarginR, '
        'MarginV, Effect, Text',
      );
    for (final cue in cues) {
      buffer.writeln(
        'Dialogue: 0,${_clock(cue.start, '.', centiseconds: true)},'
        '${_clock(cue.end, '.', centiseconds: true)},Default,,0,0,0,,'
        '${cue.text.replaceAll('\n', r'\N')}',
      );
    }
    return buffer.toString();
  }

  static String _clock(
    Duration value,
    String separator, {
    bool centiseconds = false,
  }) {
    final hours = value.inHours.toString().padLeft(2, '0');
    final minutes = value.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    final fraction = centiseconds
        ? (value.inMilliseconds.remainder(1000) ~/ 10)
            .toString()
            .padLeft(2, '0')
        : value.inMilliseconds.remainder(1000).toString().padLeft(3, '0');
    return '$hours:$minutes:$seconds$separator$fraction';
  }

  static Duration? _time(String value) {
    final match = RegExp(r'(?:(\d+):)?(\d{1,2}):(\d{2})[.,](\d{1,3})')
        .firstMatch(value.trim());
    if (match == null) return null;
    final hours = int.tryParse(match.group(1) ?? '') ?? 0;
    final minutes = int.tryParse(match.group(2) ?? '') ?? 0;
    final seconds = int.tryParse(match.group(3) ?? '') ?? 0;
    final millis = int.tryParse(
          (match.group(4) ?? '0').padRight(3, '0').substring(0, 3),
        ) ??
        0;
    return Duration(
      hours: hours,
      minutes: minutes,
      seconds: seconds,
      milliseconds: millis,
    );
  }
}
