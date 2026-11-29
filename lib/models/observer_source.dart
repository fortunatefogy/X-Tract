class ObserverSource {
  const ObserverSource({
    required this.id,
    required this.url,
    required this.title,
    this.presetId,
    this.interval = 'daily',
    this.lastCheck,
    this.seenKeys = const [],
    this.baselined = false,
    this.lastError,
  });

  final String id;
  final String url;
  final String title;
  final String? presetId;

  /// `manual`, `daily` or `weekly`.
  final String interval;
  final DateTime? lastCheck;
  final List<String> seenKeys;
  final bool baselined;
  final String? lastError;

  ObserverSource copyWith({
    String? url,
    String? title,
    Object? presetId = _unset,
    String? interval,
    Object? lastCheck = _unset,
    List<String>? seenKeys,
    bool? baselined,
    Object? lastError = _unset,
  }) =>
      ObserverSource(
        id: id,
        url: url ?? this.url,
        title: title ?? this.title,
        presetId:
            identical(presetId, _unset) ? this.presetId : presetId as String?,
        interval: interval ?? this.interval,
        lastCheck: identical(lastCheck, _unset)
            ? this.lastCheck
            : lastCheck as DateTime?,
        seenKeys: seenKeys ?? this.seenKeys,
        baselined: baselined ?? this.baselined,
        lastError: identical(lastError, _unset)
            ? this.lastError
            : lastError as String?,
      );

  bool get isDue {
    if (interval == 'manual') return false;
    final last = lastCheck;
    if (last == null) return true;
    final period = interval == 'weekly'
        ? const Duration(days: 7)
        : const Duration(days: 1);
    return DateTime.now().difference(last) >= period;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'url': url,
        'title': title,
        'presetId': presetId,
        'interval': interval,
        'lastCheck': lastCheck?.toIso8601String(),
        'seenKeys': seenKeys,
        'baselined': baselined,
        'lastError': lastError,
      };

  factory ObserverSource.fromJson(Map<String, dynamic> json) => ObserverSource(
        id: json['id'] as String? ?? '',
        url: json['url'] as String? ?? '',
        title: json['title'] as String? ?? 'Source',
        presetId: json['presetId'] as String?,
        interval: json['interval'] as String? ?? 'daily',
        lastCheck: DateTime.tryParse(json['lastCheck'] as String? ?? ''),
        seenKeys: (json['seenKeys'] as List? ?? const [])
            .whereType<String>()
            .toList(growable: false),
        baselined: json['baselined'] as bool? ?? false,
        lastError: json['lastError'] as String?,
      );
}

const _unset = Object();
