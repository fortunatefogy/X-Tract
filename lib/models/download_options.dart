class DownloadOptions {
  const DownloadOptions({
    this.mode = 'ask',
    this.maxHeight,
    this.audioOnly = false,
    this.separateAudio = false,
    this.subtitles = false,
    this.wifiOnly = false,
    this.priority = 5,
    this.scheduledAt,
    this.folder,
    this.filenameTemplate = '',
    this.container = 'original',
    this.audioFormat = 'm4a',
  });

  /// `ask`, `video`, or `audio`.
  final String mode;
  final int? maxHeight;
  final bool audioOnly;
  final bool separateAudio;
  final bool subtitles;
  final bool wifiOnly;
  final int priority;
  final DateTime? scheduledAt;
  final String? folder;
  final String filenameTemplate;

  /// `original`, `mp4`, or `webm`.
  final String container;

  /// Preferred extracted audio container: `m4a` (AAC), `opus`, or `original`.
  final String audioFormat;

  DownloadOptions copyWith({
    String? mode,
    int? maxHeight,
    bool? audioOnly,
    bool? separateAudio,
    bool? subtitles,
    bool? wifiOnly,
    int? priority,
    Object? scheduledAt = _unset,
    Object? folder = _unset,
    String? filenameTemplate,
    String? container,
    String? audioFormat,
  }) =>
      DownloadOptions(
        mode: mode ?? this.mode,
        maxHeight: maxHeight ?? this.maxHeight,
        audioOnly: audioOnly ?? this.audioOnly,
        separateAudio: separateAudio ?? this.separateAudio,
        subtitles: subtitles ?? this.subtitles,
        wifiOnly: wifiOnly ?? this.wifiOnly,
        priority: priority ?? this.priority,
        scheduledAt: identical(scheduledAt, _unset)
            ? this.scheduledAt
            : scheduledAt as DateTime?,
        folder: identical(folder, _unset) ? this.folder : folder as String?,
        filenameTemplate: filenameTemplate ?? this.filenameTemplate,
        container: container ?? this.container,
        audioFormat: audioFormat ?? this.audioFormat,
      );

  Map<String, dynamic> toJson() => {
        'mode': mode,
        'maxHeight': maxHeight,
        'audioOnly': audioOnly,
        'separateAudio': separateAudio,
        'subtitles': subtitles,
        'wifiOnly': wifiOnly,
        'priority': priority,
        'scheduledAt': scheduledAt?.toIso8601String(),
        'folder': folder,
        'filenameTemplate': filenameTemplate,
        'container': container,
        'audioFormat': audioFormat,
      };

  factory DownloadOptions.fromJson(Map<String, dynamic> json) =>
      DownloadOptions(
        mode: json['mode'] as String? ?? 'ask',
        maxHeight: (json['maxHeight'] as num?)?.toInt(),
        audioOnly: json['audioOnly'] as bool? ?? false,
        separateAudio: json['separateAudio'] as bool? ?? false,
        subtitles: json['subtitles'] as bool? ?? false,
        wifiOnly: json['wifiOnly'] as bool? ?? false,
        priority: ((json['priority'] as num?)?.toInt() ?? 5).clamp(0, 10),
        scheduledAt: DateTime.tryParse(json['scheduledAt'] as String? ?? ''),
        folder: json['folder'] as String?,
        filenameTemplate: json['filenameTemplate'] as String? ?? '',
        container: _container(json['container'] as String?),
        audioFormat: _audioFormat(json['audioFormat'] as String?),
      );

  static String _container(String? value) =>
      switch (value) {
        'mp4' => 'mp4',
        'webm' => 'webm',
        _ => 'original',
      };

  static String _audioFormat(String? value) =>
      switch (value) {
        'opus' => 'opus',
        'original' => 'original',
        _ => 'm4a',
      };

  static const ask = DownloadOptions();
  static const bestVideo = DownloadOptions(mode: 'video');
  static const video1080 = DownloadOptions(mode: 'video', maxHeight: 1080);
  static const video720 = DownloadOptions(mode: 'video', maxHeight: 720);
  static const audioM4a = DownloadOptions(mode: 'audio', audioOnly: true);
}

const _unset = Object();

class DownloadPreset {
  const DownloadPreset({
    required this.id,
    required this.name,
    required this.options,
  });

  final String id;
  final String name;
  final DownloadOptions options;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'options': options.toJson(),
      };

  factory DownloadPreset.fromJson(Map<String, dynamic> json) => DownloadPreset(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? 'Preset',
        options: DownloadOptions.fromJson(
          json['options'] is Map
              ? Map<String, dynamic>.from(json['options'] as Map)
              : const {},
        ),
      );

  static const defaults = <DownloadPreset>[
    DownloadPreset(id: 'ask', name: 'Ask me', options: DownloadOptions.ask),
    DownloadPreset(
      id: 'best',
      name: 'Best video',
      options: DownloadOptions.bestVideo,
    ),
    DownloadPreset(
      id: '1080',
      name: '1080p',
      options: DownloadOptions.video1080,
    ),
    DownloadPreset(id: '720', name: '720p', options: DownloadOptions.video720),
    DownloadPreset(
      id: 'audio',
      name: 'Audio (M4A)',
      options: DownloadOptions.audioM4a,
    ),
  ];
}
