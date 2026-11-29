import 'dart:async';
import 'dart:convert';
import 'dart:io';

class SponsorSegment {
  const SponsorSegment({
    required this.start,
    required this.end,
    required this.category,
  });

  final Duration start;
  final Duration end;
  final String category;
}

class SponsorBlockService {
  SponsorBlockService._();

  static final SponsorBlockService instance = SponsorBlockService._();

  final Map<String, List<SponsorSegment>> _cache = {};

  static String? videoIdFor(String? url) {
    final uri = Uri.tryParse(url ?? '');
    if (uri == null) return null;
    final host = uri.host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '');
    if (host == 'youtu.be') {
      final id = uri.pathSegments.isEmpty ? '' : uri.pathSegments.first;
      return id.isEmpty ? null : id;
    }
    if (host != 'youtube.com' && !host.endsWith('.youtube.com')) return null;
    if (uri.queryParameters['v'] case final id? when id.isNotEmpty) return id;
    final segments = uri.pathSegments;
    if (segments.length >= 2 &&
        (segments.first == 'shorts' ||
            segments.first == 'embed' ||
            segments.first == 'live')) {
      return segments[1];
    }
    return null;
  }

  Future<List<SponsorSegment>> segments(String videoId) async {
    final cached = _cache[videoId];
    if (cached != null) return cached;
    final uri = Uri.https(
      'sponsor.ajay.app',
      '/api/skipSegments',
      {'videoID': videoId},
    );
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final request = await client.getUrl(uri).timeout(
            const Duration(seconds: 8),
          );
      final response = await request.close().timeout(
            const Duration(seconds: 8),
          );
      if (response.statusCode == 404) {
        _cache[videoId] = const [];
        return const [];
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return const [];
      }
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 8));
      final decoded = jsonDecode(body);
      if (decoded is! List) return const [];
      final result = <SponsorSegment>[];
      for (final item in decoded.whereType<Map>()) {
        final segment = item['segment'];
        if (segment is! List || segment.length < 2) continue;
        final start = (segment[0] as num?)?.toDouble();
        final end = (segment[1] as num?)?.toDouble();
        if (start == null || end == null || end <= start) continue;
        result.add(
          SponsorSegment(
            start: Duration(milliseconds: (start * 1000).round()),
            end: Duration(milliseconds: (end * 1000).round()),
            category: (item['category'] ?? '').toString(),
          ),
        );
      }
      result.sort((a, b) => a.start.compareTo(b.start));
      _cache[videoId] = result;
      return result;
    } catch (_) {
      return const [];
    } finally {
      client.close(force: true);
    }
  }
}
