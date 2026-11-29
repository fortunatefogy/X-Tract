class MediaChapter {
  const MediaChapter({
    required this.title,
    required this.startSeconds,
    this.endSeconds,
  });

  final String title;
  final int startSeconds;
  final int? endSeconds;

  Map<String, dynamic> toJson() => {
        'title': title,
        'start': startSeconds,
        'end': endSeconds,
      };

  factory MediaChapter.fromJson(Map<String, dynamic> json) => MediaChapter(
        title: json['title'] as String? ?? 'Chapter',
        startSeconds: (json['start'] as num?)?.round() ?? 0,
        endSeconds: (json['end'] as num?)?.round(),
      );
}
