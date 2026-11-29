class PlaylistEntry {
  const PlaylistEntry({
    required this.url,
    required this.title,
    this.id,
    this.thumbnail,
    this.durationSeconds,
    this.uploader,
  });

  final String url;
  final String title;
  final String? id;
  final String? thumbnail;
  final int? durationSeconds;
  final String? uploader;

  factory PlaylistEntry.fromJson(Map<String, dynamic> json) => PlaylistEntry(
        url: json['url'] as String? ?? '',
        title: json['title'] as String? ?? 'Untitled',
        id: json['id']?.toString(),
        thumbnail: json['thumbnail'] as String?,
        durationSeconds: (json['duration'] as num?)?.round(),
        uploader: json['uploader'] as String?,
      );
}

class PlaylistResult {
  const PlaylistResult({required this.title, required this.entries});

  final String title;
  final List<PlaylistEntry> entries;
}
