import '../models/media_item.dart';

class FilenameTemplate {
  const FilenameTemplate._();

  static const tokens = <String>[
    'title',
    'uploader',
    'site',
    'date',
    'time',
    'quality',
    'type',
    'ext',
    'height',
    'width',
    'format_id',
  ];

  static String render(
    String template,
    MediaItem item, {
    DateTime? now,
  }) {
    final date = now ?? DateTime.now();
    final uri = Uri.tryParse(item.url);
    final extension = _extension(item);
    final values = <String, String>{
      'title': item.title?.trim().isNotEmpty == true
          ? item.title!.trim()
          : (item.alt?.trim().isNotEmpty == true
              ? item.alt!.trim()
              : (uri?.pathSegments.isNotEmpty == true
                  ? uri!.pathSegments.last
                  : (uri?.host ?? 'media'))),
      'uploader': item.uploader?.trim() ?? '',
      'site': uri?.host.replaceFirst(RegExp(r'^www\.'), '') ?? '',
      'date': '${date.year.toString().padLeft(4, '0')}-'
          '${date.month.toString().padLeft(2, '0')}-'
          '${date.day.toString().padLeft(2, '0')}',
      'time': '${date.hour.toString().padLeft(2, '0')}-'
          '${date.minute.toString().padLeft(2, '0')}',
      'quality': item.qualityLabel?.trim().isNotEmpty == true
          ? item.qualityLabel!.trim()
          : (item.height != null ? '${item.height}p' : 'original'),
      'type': item.type,
      'ext': extension,
      'height': item.height?.toString() ?? '',
      'width': item.width?.toString() ?? '',
      'format_id': item.formatId ?? '',
    };

    final fallback = _sanitize(values['title'] ?? 'media');
    if (template.trim().isEmpty) return fallback;
    final rendered = template.replaceAllMapped(
      RegExp(r'\{([a-z_]+)\}'),
      (match) => values[match.group(1) ?? ''] ?? '',
    );
    final collapsed = rendered.replaceAll(RegExp(r'\s+'), ' ').trim();
    final cleaned = _sanitize(collapsed);
    return cleaned.isEmpty ? fallback : cleaned;
  }

  static String _sanitize(String value) {
    var name = value
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    while (name.startsWith('.')) {
      name = name.substring(1).trim();
    }
    if (name.length > 150) name = name.substring(0, 150).trim();
    return name;
  }

  static String _extension(MediaItem item) {
    final path = Uri.tryParse(item.url)?.path.toLowerCase() ?? '';
    final dot = path.lastIndexOf('.');
    if (dot >= 0 && dot < path.length - 1) {
      final extension = path.substring(dot + 1);
      if (extension.length <= 5) return extension;
    }
    return switch (item.type) {
      'video' => 'mp4',
      'audio' => 'm4a',
      'image' => 'jpg',
      'document' => 'pdf',
      'subtitle' => 'vtt',
      _ => '',
    };
  }
}
