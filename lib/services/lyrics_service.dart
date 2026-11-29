import 'dart:convert';
import 'dart:io';

class LyricsResult {
  const LyricsResult({
    required this.trackName,
    required this.artistName,
    this.synced,
    this.plain,
  });

  final String? trackName;
  final String? artistName;
  final String? synced;
  final String? plain;

  bool get hasLyrics =>
      (synced?.trim().isNotEmpty ?? false) ||
      (plain?.trim().isNotEmpty ?? false);

  String get lrc {
    final syncedText = synced?.trim() ?? '';
    if (syncedText.isNotEmpty) return syncedText;
    final plainText = plain?.trim() ?? '';
    if (plainText.isEmpty) return '';
    return [
      '[ti:${trackName ?? ''}]',
      '[ar:${artistName ?? ''}]',
      '',
      ...plainText.split('\n'),
    ].join('\n');
  }
}

class LyricsService {
  LyricsService._();

  static final LyricsService instance = LyricsService._();

  Future<LyricsResult?> lookup({
    required String title,
    String? artist,
    String? album,
    int? durationSeconds,
  }) async {
    final cleanTitle = _clean(title);
    if (cleanTitle.isEmpty) return null;
    final cleanArtist = artist == null ? '' : _clean(artist);
    try {
      final result = await _request({
        'track_name': cleanTitle,
        if (cleanArtist.isNotEmpty) 'artist_name': cleanArtist,
        if (album != null && album.trim().isNotEmpty) 'album_name': album,
        if (durationSeconds != null && durationSeconds > 0)
          'duration': '$durationSeconds',
      });
      if (result != null && result.hasLyrics) return result;
    } catch (_) {}
    try {
      final query =
          [cleanTitle, cleanArtist].where((part) => part.isNotEmpty).join(' ');
      final results = await _search(query);
      for (final result in results) {
        if (result.hasLyrics) return result;
      }
    } catch (_) {}
    return null;
  }

  Future<LyricsResult?> _request(Map<String, String> query) async {
    final uri = Uri.https('lrclib.net', '/api/get', query);
    final response = await _get(uri);
    if (response == null) return null;
    final decoded = jsonDecode(response);
    if (decoded is! Map) return null;
    return LyricsResult(
      trackName: decoded['trackName']?.toString(),
      artistName: decoded['artistName']?.toString(),
      synced: decoded['syncedLyrics']?.toString(),
      plain: decoded['plainLyrics']?.toString(),
    );
  }

  Future<List<LyricsResult>> _search(String query) async {
    final uri = Uri.https('lrclib.net', '/api/search', {'q': query});
    final response = await _get(uri);
    if (response == null) return const [];
    final decoded = jsonDecode(response);
    if (decoded is! List) return const [];
    return decoded.whereType<Map>().map((item) {
      return LyricsResult(
        trackName: item['trackName']?.toString(),
        artistName: item['artistName']?.toString(),
        synced: item['syncedLyrics']?.toString(),
        plain: item['plainLyrics']?.toString(),
      );
    }).toList(growable: false);
  }

  Future<String?> _get(Uri uri) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.userAgentHeader, 'Linky/0.1 (Android)');
      final response = await request.close().timeout(
            const Duration(seconds: 20),
          );
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        return null;
      }
      return await response.transform(utf8.decoder).join();
    } finally {
      client.close(force: true);
    }
  }

  String _clean(String value) => value
      .replaceFirst(RegExp(r'\.[a-zA-Z0-9]{2,5}$'), '')
      .replaceAll(RegExp(r'\[[^\]]*\]'), ' ')
      .replaceAll(
          RegExp(r'\([^)]*(official|video|audio|lyrics|hd|4k)[^)]*\)',
              caseSensitive: false),
          ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}
