import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'proxy_service.dart';
import 'secure_dns_service.dart';

import '../models/media_item.dart';

class MediaProbe {
  const MediaProbe(this.kind, this.mimeType);

  final String kind;
  final String? mimeType;

  bool get found => kind.isNotEmpty;
}

class MediaExtractor {
  static const _maxPageBytes = 2 * 1024 * 1024;
  static const _maxProbeCache = 512;

  static bool skipHtmlFallback(String url) {
    final uri = Uri.tryParse(url);
    final host = uri?.host.toLowerCase() ?? '';
    if (host == 'facebook.com' ||
        host.endsWith('.facebook.com') ||
        host == 'fb.watch') {
      return true;
    }
    if (host == 'reddit.com' ||
        host.endsWith('.reddit.com') ||
        host == 'redd.it' ||
        host.endsWith('.redd.it')) {
      return true;
    }
    return false;
  }
  static const _timeout = Duration(seconds: 20);

  static final _probeSkip =
      RegExp(r'\.(js|css|m4s|ts)$|^blob:', caseSensitive: false);
  static final _tagPattern = RegExp(
    r'<(img|video|audio|source|track|meta|link|a|iframe|embed|object|enclosure)\b[^>]*>',
    caseSensitive: false,
  );
  static final _attrPattern = RegExp(
    r'''([\w:-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))''',
    caseSensitive: false,
  );
  static final _linkRelPattern = RegExp(
    r'image_src|icon|apple-touch-icon|preload',
    caseSensitive: false,
  );
  static final _iconLinkPattern = RegExp(
    r'image_src|icon|apple-touch-icon',
    caseSensitive: false,
  );
  static final _stylePattern = RegExp(
    r'''style\s*=\s*(?:"([^"]*)"|'([^']*)')''',
    caseSensitive: false,
  );
  static final _cssUrlPattern = RegExp(
    r'''url\(["']?([^"')]+)["']?\)''',
    caseSensitive: false,
  );
  static final _jsonLdPattern = RegExp(
    r'''<script[^>]+type\s*=\s*["']application/ld\+json["'][^>]*>(.*?)</script>''',
    caseSensitive: false,
    dotAll: true,
  );
  static final _styleTagPattern = RegExp(
    r'<style\b[^>]*>(.*?)</style>',
    caseSensitive: false,
    dotAll: true,
  );
  static final _scriptBodyPattern = RegExp(
    r'<script\b(?![^>]*\bsrc\s*=)[^>]*>(.*?)</script>',
    caseSensitive: false,
    dotAll: true,
  );
  static final _inlineAbsoluteMediaPattern = RegExp(
    r'''(?:https?:)?//[^\s"'<>()\\]{3,2048}?\.(?:m3u8|m3u|mpd|mp4|m4v|webm|mov|mkv|3gp|ts|m4s|ism|isml|flv|mp3|m4a|aac|ogg|oga|opus|flac|wav|vtt|srt)(?:\?[^\s"'<>()\\]*)?''',
    caseSensitive: false,
  );
  static final _inlineRelativeMediaPattern = RegExp(
    r'''["'`](/[^"'`\\\s]{1,500}\.(?:m3u8|m3u|mpd|mp4|m4v|webm|mov|mkv|3gp|ts|m4s|ism|isml|flv|mp3|m4a|aac|ogg|oga|opus|flac|wav|vtt|srt)(?:\?[^"'`\\\s]*)?)["'`]''',
    caseSensitive: false,
  );
  static final _playerConfigPattern = RegExp(
    r'''(?:file|src|source|url|hls|dash|videoUrl|video_url|playbackUrl|contentUrl)\s*[:=]\s*["']((?:https?:)?//[^"']{4,2048})["']''',
    caseSensitive: false,
  );
  static final _playerStreamHint = RegExp(
    r'(m3u8|m3u|mpd|manifest|playlist|hls|dash|stream|master)',
    caseSensitive: false,
  );
  static final _htmlTitlePattern = RegExp(
    r'<title[^>]*>(.*?)</title>',
    caseSensitive: false,
    dotAll: true,
  );
  static final _junkImageHint = RegExp(
    r'(?:^|[/_.-])(?:logo|icon|avatar|sprite|emoji|badge|button|pixel|spacer|placeholder|spinner|loading|tracking|analytics|favicon)(?:[/_.-]|$)|/rsrc\.php|[?&](?:w|h)=\d{1,2}(?:&|$)',
    caseSensitive: false,
  );
  static final _wwwPrefix = RegExp(r'^www\.');
  static final _youtubePath = RegExp(r'^/watch\?|^/embed/|^/v/');
  static final _vimeoPath = RegExp(r'^/\d+|^/video/');
  static final _dailymotionPath = RegExp(r'^/video/|^/embed/');
  static final _twitchPath = RegExp(r'^/videos/|^/clip/');
  static final _tiktokPath = RegExp(r'^/@[\w.-]+/video/');
  static final _socialVideoPath =
      RegExp(r'/watch/|/videos/|/reel/|/tv/|/status/');
  static final _spotifyPath = RegExp(r'/track/|/episode/|/album/');
  static final _googleDocsPath =
      RegExp(r'^/document/|^/spreadsheets/|^/presentation/|^/viewer');
  static final _googleDrivePath = RegExp(r'^/file/|^/viewer');
  static final _dropboxPath = RegExp(r'^/s/');
  static final _scribdPath = RegExp(r'^/document/|^/doc/');
  static final _boxPath = RegExp(r'^/s/|^/file/');
  static final _sharepointPath = RegExp(r'^/_layouts/|^/Documents/');
  static final _imageExtPattern = RegExp(
    r'\.(jpe?g|png|gif|webp|avif|bmp|svg|tiff?|ico|jfif|jxl|heic|heif|apng|jp2|j2k|jpf|jpx|jpm|mj2|pcx|tga|wbmp|xbm|dib|emf|wmf|ras|icns|cur|fpx|bpg|qoi|hdr|exr|pbm|pgm|ppm|pam|dng|psd)$',
  );
  static final _videoExtPattern = RegExp(
    r'\.(mp4|webm|mov|m4v|m3u8|mpd|3gp|3g2|ts|m4s|ism|isml|flv|mkv|avi|ogv|ogm|asf|wmv|mpg|mpeg|m2v|m2ts|mts|vob|mxf|f4v|f4p|rm|rmvb|dv|nut|mjpeg|3gpp|3gp2|wtv|dvr-ms|gxf|lxf|pva|roq|smk|bik|viv|yuv|y4m|h264|h265|hevc|vc1|mpegts)$',
  );
  static final _audioExtPattern = RegExp(
    r'\.(mp3|m4a|aac|ogg|oga|opus|wav|flac|weba|amr|ac3|eac3|caf|aiff?|wma|mka|m4b|m4p|mid|midi|f4a|f4b|aifc|au|snd|ra|ram|rmi|mpc|ape|tak|tta|wv|spx|voc|8svx|pls|asx)$',
  );
  static final _documentExtPattern = RegExp(
    r'\.(pdf|docx?|xlsx?|pptx?|txt|rtf|odt|ods|odp|csv|epub|mobi)$',
  );
  static final _subtitleExtPattern = RegExp(r'\.(vtt|srt|ttml|ass|ssa)$');
  static final _playlistPath = RegExp(
    r'\.(m3u8|m3u|mpd|pls|asx)$',
    caseSensitive: false,
  );
  static final _hlsPath = RegExp(r'\.(m3u8|m3u)$', caseSensitive: false);
  static final _dashPath = RegExp(r'\.mpd$', caseSensitive: false);
  static const Set<String> _socialVideoHosts = {
    'facebook.com',
    'instagram.com',
    'twitter.com',
    'x.com',
  };
  static const Set<String> _audioHosts = {
    'spotify.com',
    'open.spotify.com',
    'soundcloud.com',
    'mixcloud.com',
    'audiomack.com',
    'podcasts.apple.com',
    'anchor.fm',
  };
  static const Set<String> _documentHosts = {
    'docs.google.com',
    'drive.google.com',
    'dropbox.com',
    'scribd.com',
    'slideshare.net',
    'issuu.com',
    'box.com',
  };

  final Map<String, (MediaProbe, DateTime)> _probeCache = {};

  /// Port of SuperX `VideoUtils.getContentTypeByUrl`: classify the resource
  /// from its response content type. Uses a HEAD request first (and only a
  /// tiny ranged GET when the type is ambiguous) so detection does not
  /// download or consume the media URL before the user taps Download.
  Future<MediaProbe> probeUrl(
    String url, {
    Map<String, String> headers = const {},
  }) async {
    if (_probeSkip.hasMatch(url)) return const MediaProbe('', null);
    final uri = Uri.tryParse(url);
    if (uri == null || !{'http', 'https'}.contains(uri.scheme.toLowerCase())) {
      return const MediaProbe('', null);
    }
    final cached = _probeCache[url];
    if (cached != null &&
        DateTime.now().difference(cached.$2) < const Duration(minutes: 5)) {
      return cached.$1;
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..userAgent = 'Comet Android';
    ProxyService.applyToClient(client);
    await SecureDnsService.instance.configure(client);
    try {
      var result = await _probeWithHead(client, uri, headers);
      result ??= await _probeWithGet(client, uri, headers);
      _probeCache[url] = (result, DateTime.now());
      if (_probeCache.length > _maxProbeCache) {
        final cutoff = DateTime.now().subtract(const Duration(minutes: 5));
        _probeCache.removeWhere((_, entry) => entry.$2.isBefore(cutoff));
        if (_probeCache.length > _maxProbeCache) {
          _probeCache.remove(_probeCache.keys.first);
        }
      }
      return result;
    } catch (_) {
      return const MediaProbe('', null);
    } finally {
      client.close(force: true);
    }
  }

  Future<MediaProbe?> _probeWithHead(
    HttpClient client,
    Uri uri,
    Map<String, String> headers,
  ) async {
    try {
      final request = await client.headUrl(uri).timeout(_timeout);
      request.followRedirects = true;
      _applyHeaders(request, headers);
      final response = await request.close().timeout(_timeout);
      final status = response.statusCode;
      final contentType =
          response.headers.contentType?.mimeType.toLowerCase() ?? '';
      _cancelResponse(response);
      if (status < 200 || status >= 300) return null;
      if (contentType.contains('application/octet-stream')) return null;
      return _classify(contentType, const []);
    } catch (_) {
      return null;
    }
  }

  Future<MediaProbe> _probeWithGet(
    HttpClient client,
    Uri uri,
    Map<String, String> headers,
  ) async {
    try {
      final request = await client.getUrl(uri).timeout(_timeout);
      request.followRedirects = true;
      _applyHeaders(request, headers);
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-511');
      final response = await request.close().timeout(_timeout);
      final contentType =
          response.headers.contentType?.mimeType.toLowerCase() ?? '';
      final classified = _classify(contentType, const []);
      if (classified.kind.isNotEmpty) {
        _cancelResponse(response);
        return classified;
      }
      final prefix = await _readPrefix(response, 512);
      return _classify(contentType, prefix);
    } catch (_) {
      return const MediaProbe('', null);
    }
  }

  void _applyHeaders(HttpClientRequest request, Map<String, String> headers) {
    for (final entry in headers.entries) {
      final name = entry.key.toLowerCase();
      if (name == 'host' || name == 'content-length' || name == 'range') {
        continue;
      }
      try {
        request.headers.set(entry.key, entry.value);
      } catch (_) {}
    }
  }

  MediaProbe _classify(String contentType, List<int> prefix) {
    if (contentType.contains('mpegurl')) {
      return const MediaProbe('video', 'application/vnd.apple.mpegurl');
    }
    if (contentType.contains('dash')) {
      return const MediaProbe('video', 'application/dash+xml');
    }
    if (contentType.contains('video')) return MediaProbe('video', contentType);
    if (contentType.contains('audio')) return MediaProbe('audio', contentType);
    if (contentType.startsWith('image/')) return MediaProbe('image', contentType);
    if (contentType.contains('pdf')) {
      return const MediaProbe('document', 'application/pdf');
    }
    return _sniffBytes(prefix);
  }

  /// Recognize media served without a useful content type (CDNs, signed
  /// links, `application/octet-stream`) from its first bytes.
  MediaProbe _sniffBytes(List<int> bytes) {
    if (bytes.isEmpty) return const MediaProbe('', null);
    final text = String.fromCharCodes(bytes.take(2048)).trimLeft();
    if (text.startsWith('#EXTM3U') || text.startsWith('\uFEFF#EXTM3U')) {
      return const MediaProbe('video', 'application/vnd.apple.mpegurl');
    }
    if (text.startsWith('<?xml') && text.contains('<MPD')) {
      return const MediaProbe('video', 'application/dash+xml');
    }
    if (text.contains('<MPD')) {
      return const MediaProbe('video', 'application/dash+xml');
    }
    if (text.startsWith('%PDF')) {
      return const MediaProbe('document', 'application/pdf');
    }
    bool starts(List<int> signature) {
      if (bytes.length < signature.length) return false;
      for (var i = 0; i < signature.length; i++) {
        if (bytes[i] != signature[i]) return false;
      }
      return true;
    }

    if (starts(const [0xFF, 0xD8, 0xFF])) {
      return const MediaProbe('image', 'image/jpeg');
    }
    if (starts(const [0x89, 0x50, 0x4E, 0x47])) {
      return const MediaProbe('image', 'image/png');
    }
    if (starts(const [0x47, 0x49, 0x46, 0x38])) {
      return const MediaProbe('image', 'image/gif');
    }
    if (starts(const [0x42, 0x4D])) {
      return const MediaProbe('image', 'image/bmp');
    }
    if (starts(const [0x1A, 0x45, 0xDF, 0xA3])) {
      return const MediaProbe('video', 'video/webm');
    }
    if (starts(const [0x4F, 0x67, 0x67, 0x53])) {
      return const MediaProbe('audio', 'audio/ogg');
    }
    if (starts(const [0x66, 0x4C, 0x61, 0x43])) {
      return const MediaProbe('audio', 'audio/flac');
    }
    if (starts(const [0x49, 0x44, 0x33]) ||
        starts(const [0xFF, 0xFB]) ||
        starts(const [0xFF, 0xF3])) {
      return const MediaProbe('audio', 'audio/mpeg');
    }
    if (starts(const [0x52, 0x49, 0x46, 0x46]) && bytes.length >= 12) {
      final form = String.fromCharCodes(bytes.skip(8).take(4));
      if (form == 'WEBP') return const MediaProbe('image', 'image/webp');
      if (form == 'WAVE') return const MediaProbe('audio', 'audio/wav');
      if (form == 'AVI ') return const MediaProbe('video', 'video/x-msvideo');
    }
    if (bytes.length >= 12 &&
        String.fromCharCodes(bytes.skip(4).take(4)) == 'ftyp') {
      final brand = String.fromCharCodes(bytes.skip(8).take(4)).toLowerCase();
      if (brand.startsWith('avif') || brand.startsWith('avis')) {
        return const MediaProbe('image', 'image/avif');
      }
      if (brand.startsWith('heic') ||
          brand.startsWith('heix') ||
          brand.startsWith('mif1') ||
          brand.startsWith('msf1')) {
        return const MediaProbe('image', 'image/heic');
      }
      if (brand.startsWith('mp4') ||
          brand.startsWith('iso') ||
          brand.startsWith('m4v') ||
          brand.startsWith('dash')) {
        return const MediaProbe('video', 'video/mp4');
      }
      return const MediaProbe('video', 'video/mp4');
    }
    return const MediaProbe('', null);
  }

  void _cancelResponse(HttpClientResponse response) {
    try {
      response.listen(null, cancelOnError: true).cancel();
    } catch (_) {}
  }

  Future<List<int>> _readPrefix(
    HttpClientResponse response,
    int maximum,
  ) async {
    final buffer = <int>[];
    final completer = Completer<void>();
    late StreamSubscription<List<int>> subscription;
    subscription = response.listen(
      (chunk) {
        buffer.addAll(chunk);
        if (buffer.length >= maximum && !completer.isCompleted) {
          completer.complete();
        }
      },
      onDone: () {
        if (!completer.isCompleted) completer.complete();
      },
      onError: (_) {
        if (!completer.isCompleted) completer.complete();
      },
      cancelOnError: true,
    );
    await completer.future;
    try {
      await subscription.cancel();
    } catch (_) {}
    return buffer.take(maximum).toList(growable: false);
  }

  Future<List<MediaItem>> extract(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null ||
        !uri.hasAuthority ||
        !{'http', 'https'}.contains(uri.scheme.toLowerCase())) {
      throw const FormatException('Enter a valid http or https link.');
    }

    final directType = _typeFromPath(uri);
    if (directType != null) {
      return [
        MediaItem(
          url: uri.toString(),
          type: directType,
          sourcePage: uri.toString(),
          mimeType: _mimeFromPath(uri),
          isDownloadable: _isHls(uri) || _isDash(uri) || !_isPlaylist(uri),
        ),
      ];
    }
    final embedded = _embeddedMediaUrl(uri);
    if (embedded != null) {
      final embeddedType = _typeFromPath(embedded);
      if (embeddedType != null) {
        return [
          MediaItem(
            url: embedded.toString(),
            type: embeddedType,
            sourcePage: uri.toString(),
            mimeType: _mimeFromPath(embedded),
            foundIn: 'embedded URL parameter',
          ),
        ];
      }
      final embeddedPlatformType = _platformType(embedded);
      if (embeddedPlatformType != null) {
        return [
          MediaItem(
            url: embedded.toString(),
            type: embeddedPlatformType,
            sourcePage: uri.toString(),
            mimeType: 'text/html',
            foundIn: 'embedded platform URL',
            isDownloadable: false,
          ),
        ];
      }
    }
    final platformType = _platformType(uri);
    if (platformType != null) {
      return [
        MediaItem(
          url: uri.toString(),
          type: platformType,
          title: '${platformType.toUpperCase()} page · ${uri.host}',
          sourcePage: uri.toString(),
          mimeType: 'text/html',
          foundIn: 'supported platform link',
          isDownloadable: false,
        ),
      ];
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..userAgent = 'Comet Android';
    ProxyService.applyToClient(client);
    await SecureDnsService.instance.configure(client);
    try {
      final headRequest = await client.headUrl(uri).timeout(_timeout);
      headRequest.followRedirects = true;
      final headResponse = await headRequest.close().timeout(_timeout);
      final headMime = headResponse.headers.contentType?.mimeType ?? '';
      final headType = _typeFromMime(headMime);
      final headUri = _redirectedUri(uri, headResponse.redirects);
      final headName = _filenameFromDisposition(
        headResponse.headers,
        fallback: _filenameFromUri(headUri),
      );
      await headResponse.drain<void>();
      if (headType != null &&
          headResponse.statusCode >= 200 &&
          headResponse.statusCode < 300) {
        return [
          MediaItem(
            url: headUri.toString(),
            type: headType,
            title: headName,
            sourcePage: rawUrl,
            mimeType: headMime,
            isDownloadable: _isHls(headUri) ||
                _isDash(headUri) ||
                headMime.contains('mpegurl') ||
                headMime.contains('dash+xml') ||
                !_isPlaylist(headUri),
          ),
        ];
      }

      final (response, finalUri) = await _get(client, uri);
      final contentType = response.headers.contentType?.mimeType ?? '';
      final responseType = _typeFromMime(contentType);
      final responseName = _filenameFromDisposition(
        response.headers,
        fallback: _filenameFromUri(finalUri),
      );
      if (responseType != null) {
        return [
          MediaItem(
            url: finalUri.toString(),
            type: responseType,
            title: responseName,
            sourcePage: rawUrl,
            mimeType: contentType,
            isDownloadable: _isHls(finalUri) ||
                _isDash(finalUri) ||
                contentType.contains('mpegurl') ||
                contentType.contains('dash+xml') ||
                !_isPlaylist(finalUri),
          ),
        ];
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException('The page returned HTTP ${response.statusCode}.');
      }
      if (!contentType.toLowerCase().contains('html')) {
        // CDNs frequently serve media as text/plain or octet-stream with no
        // extension. Sniff a small prefix so those links are not lost.
        final prefix = await _readPrefix(response, 1024);
        final sniffed = _sniffBytes(prefix);
        if (sniffed.found) {
          return [
            MediaItem(
              url: finalUri.toString(),
              type: sniffed.kind,
              title: responseName,
              sourcePage: rawUrl,
              mimeType: sniffed.mimeType ?? contentType,
              isDownloadable: _isHls(finalUri) ||
                  _isDash(finalUri) ||
                  (sniffed.mimeType ?? '').contains('mpegurl') ||
                  (sniffed.mimeType ?? '').contains('dash+xml'),
            ),
          ];
        }
        if (responseType == null && contentType.startsWith('text/plain')) {
          final text = String.fromCharCodes(prefix).trimLeft();
          if (!text.startsWith('#EXTM3U') && !text.contains('<MPD')) {
            return const [];
          }
        }
        return const [];
      }

      final bytes = <int>[];
      await for (final chunk in response.timeout(_timeout)) {
        final remaining = _maxPageBytes - bytes.length;
        if (remaining <= 0) break;
        bytes.addAll(chunk.take(remaining));
        if (chunk.length > remaining) break;
      }
      final html = utf8.decode(bytes, allowMalformed: true);
      return _parseHtml(html, finalUri, rawUrl);
    } finally {
      client.close(force: true);
    }
  }

  String? _platformType(Uri uri) {
    final host = uri.host.toLowerCase().replaceFirst(_wwwPrefix, '');
    final path = '${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}';
    if ((host == 'youtube.com' && _youtubePath.hasMatch(path)) ||
        host == 'youtu.be') {
      return 'video';
    }
    if ((host == 'vimeo.com' && _vimeoPath.hasMatch(path)) ||
        host == 'player.vimeo.com') {
      return 'video';
    }
    if (host == 'dailymotion.com' && _dailymotionPath.hasMatch(path)) {
      return 'video';
    }
    if ((host == 'twitch.tv' && _twitchPath.hasMatch(path)) ||
        host == 'clips.twitch.tv') {
      return 'video';
    }
    if (host == 'tiktok.com' && _tiktokPath.hasMatch(path)) return 'video';
    if (_socialVideoHosts.contains(host) && _socialVideoPath.hasMatch(path)) {
      return 'video';
    }
    if (_audioHosts.contains(host) &&
        (host != 'spotify.com' || _spotifyPath.hasMatch(path))) {
      return 'audio';
    }
    if ((host == 'bandcamp.com' || host.endsWith('.bandcamp.com')) &&
        host != 'bandcamp.com') {
      return 'audio';
    }
    if (host == 'docs.google.com' && !_googleDocsPath.hasMatch(path)) {
      return null;
    }
    if (host == 'drive.google.com' && !_googleDrivePath.hasMatch(path)) {
      return null;
    }
    if (host == 'dropbox.com' && !_dropboxPath.hasMatch(path)) return null;
    if (host == 'scribd.com' && !_scribdPath.hasMatch(path)) return null;
    if (host == 'box.com' && !_boxPath.hasMatch(path)) return null;
    if (host.endsWith('.sharepoint.com') &&
        !_sharepointPath.hasMatch(path)) {
      return null;
    }
    if (_documentHosts.contains(host) || host.endsWith('.sharepoint.com')) {
      return 'document';
    }
    return null;
  }

  Uri? _embeddedMediaUrl(Uri uri) {
    const parameterNames = {
      'url',
      'u',
      'imgurl',
      'media',
      'image',
      'video',
      'src',
      'file',
      'contenturl',
      'redirect',
      'target',
    };
    for (final entry in uri.queryParameters.entries) {
      if (!parameterNames.contains(entry.key.toLowerCase())) continue;
      var value = entry.value;
      for (var decodePass = 0; decodePass < 2; decodePass++) {
        final candidate = Uri.tryParse(value);
        if (candidate != null &&
            {'http', 'https'}.contains(candidate.scheme.toLowerCase()) &&
            (_typeFromPath(candidate) != null ||
                _platformType(candidate) != null)) {
          return candidate;
        }
        try {
          final decoded = Uri.decodeComponent(value);
          if (decoded == value) break;
          value = decoded;
        } catch (_) {
          break;
        }
      }
    }
    return null;
  }

  Future<(HttpClientResponse, Uri)> _get(HttpClient client, Uri uri) async {
    final request = await client.getUrl(uri).timeout(_timeout);
    request.followRedirects = true;
    final response = await request.close().timeout(_timeout);
    return (response, _redirectedUri(uri, response.redirects));
  }

  Uri _redirectedUri(Uri original, List<RedirectInfo> redirects) {
    var current = original;
    for (final redirect in redirects) {
      current = current.resolve(redirect.location.toString());
    }
    return current;
  }

  @visibleForTesting
  List<MediaItem> parseHtmlForTesting(
    String html,
    Uri pageUri,
    String sourcePage,
  ) =>
      _parseHtml(html, pageUri, sourcePage);

  @visibleForTesting
  MediaProbe sniffForTesting(List<int> bytes) => _sniffBytes(bytes);

  List<MediaItem> _parseHtml(String html, Uri pageUri, String sourcePage) {
    final items = <String, MediaItem>{};
    final meta = _collectMeta(html);
    final pageTitle = _firstNonEmpty([
      meta['og:title'],
      meta['twitter:title'],
      _htmlTitle(html),
    ]);
    final siteName = _firstNonEmpty([meta['og:site_name'], meta['application-name']]);
    final durationSeconds = int.tryParse(
      meta['og:video:duration'] ??
          meta['video:duration'] ??
          meta['twitter:player:duration'] ??
          '',
    );
    final mime = meta['og:video:type'];
    final ogImage = _firstNonEmpty([
      meta['og:image:secure_url'],
      meta['og:image:url'],
      meta['og:image'],
      meta['twitter:image:src'],
      meta['twitter:image'],
    ]);
    final ogImageWidth = int.tryParse(meta['og:image:width'] ?? '');
    final ogImageHeight = int.tryParse(meta['og:image:height'] ?? '');
    final ogVideoWidth = int.tryParse(
      meta['og:video:width'] ?? meta['twitter:player:width'] ?? '',
    );
    final ogVideoHeight = int.tryParse(
      meta['og:video:height'] ?? meta['twitter:player:height'] ?? '',
    );

    for (final tagMatch in _tagPattern.allMatches(html)) {
      final tag = tagMatch.group(1)!.toLowerCase();
      final attributes = <String, String>{};
      for (final match in _attrPattern.allMatches(tagMatch.group(0)!)) {
        final value = match.group(2) ?? match.group(3) ?? match.group(4) ?? '';
        attributes[match.group(1)!.toLowerCase()] =
            _decodeEntities(value.trim());
      }

      final candidates = <(String, String, String, bool)>[];
      void add(String? raw, String type,
          {String? foundIn, bool downloadable = true}) {
        if (raw == null) return;
        final value = raw.trim();
        if (value.isEmpty || value.startsWith('data:')) return;
        candidates.add((value, type, foundIn ?? tag, downloadable));
      }

      if (tag == 'meta') {
        final property = (attributes['property'] ??
                attributes['name'] ??
                attributes['itemprop'] ??
                '')
            .toLowerCase();
        final content = attributes['content'] ?? attributes['value'];
        switch (property) {
          case 'og:image':
          case 'og:image:url':
          case 'og:image:secure_url':
          case 'twitter:image':
          case 'twitter:image:src':
          case 'thumbnailurl':
          case 'thumbnail':
            add(content, 'image', foundIn: 'meta');
          case 'og:video':
          case 'og:video:url':
          case 'og:video:secure_url':
          case 'twitter:player:stream':
            add(content, 'video', foundIn: 'meta');
          case 'og:video:iframe':
          case 'twitter:player':
          case 'embedurl':
            add(content, 'video', foundIn: 'meta', downloadable: false);
          case 'og:audio':
          case 'og:audio:url':
          case 'og:audio:secure_url':
            add(content, 'audio', foundIn: 'meta');
          case 'contenturl':
            if (content != null) {
              final kind = _typeFromPath(Uri.tryParse(content) ?? Uri()) ??
                  'video';
              add(content, kind, foundIn: 'meta');
            }
        }
      } else if (tag == 'img') {
        for (final key in [
          'src',
          'data-src',
          'data-lazy-src',
          'data-original',
          'data-original-src',
          'data-actualsrc',
          'data-url',
          'data-echo',
          'data-image',
          'data-full',
          'data-large',
          'data-bg',
          'data-background',
          'data-background-image',
          'data-bg-src',
        ]) {
          add(attributes[key], 'image');
        }
        for (final key in [
          'srcset',
          'data-srcset',
          'data-lazy-srcset',
          'data-original-srcset',
        ]) {
          add(_largestSrcset(attributes[key]), 'image',
              foundIn: 'srcset');
        }
      } else if (tag == 'video') {
        for (final key in [
          'src',
          'data-src',
          'data-video-src',
          'data-hls',
          'data-mp4',
          'data-stream',
          'data-url',
          'data-video',
        ]) {
          add(attributes[key], 'video');
        }
        add(attributes['poster'], 'image', foundIn: 'poster');
      } else if (tag == 'source') {
        final sourceUrl = attributes['src'] ??
            attributes['data-src'] ??
            attributes['data-lazy-src'];
        if (sourceUrl != null) {
          final kind = _typeFromMime(attributes['type'] ?? '') ??
              _typeFromPath(Uri.tryParse(sourceUrl) ?? Uri());
          if (kind != null) add(sourceUrl, kind, foundIn: 'source');
        }
      } else if (tag == 'audio' || tag == 'track') {
        for (final key in ['src', 'data-src', 'data-url']) {
          add(attributes[key], tag == 'track' ? 'subtitle' : 'audio');
        }
      } else if (tag == 'a') {
        final href = attributes['href'];
        if (href != null) {
          final kind = _typeFromPath(Uri.tryParse(href) ?? Uri());
          if (kind != null) add(href, kind, foundIn: 'link');
        }
      } else if (tag == 'link' &&
          _linkRelPattern.hasMatch(attributes['rel'] ?? '')) {
        final href = attributes['href'];
        if (href != null) {
          final kind = _typeFromMime(attributes['type'] ?? '') ??
              _typeFromPath(Uri.tryParse(href) ?? Uri());
          final isIconLink =
              _iconLinkPattern.hasMatch(attributes['rel'] ?? '');
          final preloadAs = (attributes['as'] ?? '').toLowerCase();
          final hintedKind = kind ??
              (isIconLink
                  ? 'image'
                  : switch (preloadAs) {
                      'image' => 'image',
                      'video' => 'video',
                      'audio' => 'audio',
                      _ => null,
                    });
          if (hintedKind != null) {
            add(href, hintedKind, foundIn: 'link rel');
          }
        }
      } else if (tag == 'enclosure') {
        final enclosureUrl = attributes['url'];
        if (enclosureUrl != null) {
          final kind = _typeFromMime(attributes['type'] ?? '') ??
              _typeFromPath(Uri.tryParse(enclosureUrl) ?? Uri());
          if (kind != null) {
            add(enclosureUrl, kind, foundIn: 'rss enclosure');
          }
        }
      } else if (tag == 'iframe' || tag == 'embed' || tag == 'object') {
        final src = attributes['src'] ?? attributes['data'];
        if (src != null) {
          final resolved = pageUri.resolve(src);
          final platform = _platformType(resolved);
          final direct = _typeFromPath(resolved);
          if (platform != null || direct != null) {
            add(
              src,
              platform ?? direct ?? 'video',
              foundIn: 'iframe embed',
              downloadable: platform == null,
            );
          }
        }
      }

      for (final (rawCandidate, hintedType, foundIn, downloadable)
          in candidates) {
        final candidate = pageUri.resolve(rawCandidate);
        if (!{'http', 'https'}.contains(candidate.scheme.toLowerCase())) {
          continue;
        }
        final type = _typeFromPath(candidate) ?? hintedType;
        if (type == 'image' && _junkImageHint.hasMatch(candidate.toString())) {
          continue;
        }
        final poster =
            tag == 'video' && type == 'video' ? attributes['poster'] : null;
        final isManifest = _isHls(candidate) || _isDash(candidate);
        items.putIfAbsent(
            candidate.toString(),
            () => MediaItem(
                  url: candidate.toString(),
                  type: type,
                  sourcePage: sourcePage,
                  mimeType: _mimeFromPath(candidate) ??
                      (isManifest
                          ? (_isHls(candidate)
                              ? 'application/vnd.apple.mpegurl'
                              : 'application/dash+xml')
                          : null),
                  thumbnail: poster == null || poster.isEmpty
                      ? null
                      : pageUri.resolve(poster).toString(),
                  title: _firstNonEmpty([
                    attributes['title'],
                    type == 'image' ? attributes['alt'] : null,
                    pageTitle,
                  ]),
                  alt: attributes['alt'],
                  uploader: siteName,
                  size: tag == 'enclosure'
                      ? int.tryParse(attributes['length'] ?? '')
                      : null,
                  width: int.tryParse(attributes['width'] ?? ''),
                  height: int.tryParse(attributes['height'] ?? ''),
                  durationSeconds:
                      type == 'video' || type == 'audio' ? durationSeconds : null,
                  foundIn: foundIn,
                  isDownloadable:
                      downloadable && (isManifest || !_isPlaylist(candidate)),
                ));
      }
    }

    for (final styleMatch in _stylePattern.allMatches(html)) {
      final style = styleMatch.group(1) ?? styleMatch.group(2) ?? '';
      _addCssCandidates(items, pageUri, style, sourcePage);
    }
    for (final styleBlock in _styleTagPattern.allMatches(html)) {
      _addCssCandidates(
        items,
        pageUri,
        styleBlock.group(1) ?? '',
        sourcePage,
      );
    }

    var scriptBudget = 2 * 1024 * 1024;
    var scriptMatches = 0;
    for (final match in _scriptBodyPattern.allMatches(html)) {
      if (scriptBudget <= 0 || scriptMatches >= 400) break;
      final code = match.group(1) ?? '';
      if (code.isEmpty || code.length > 500000) continue;
      scriptBudget -= code.length;
      for (final hit in _inlineAbsoluteMediaPattern.allMatches(code)) {
        if (scriptMatches++ >= 400) break;
        _addHtmlCandidate(
            items, pageUri, hit.group(0)!, 'video', sourcePage, 'inline script');
      }
      for (final hit in _inlineRelativeMediaPattern.allMatches(code)) {
        if (scriptMatches++ >= 400) break;
        _addHtmlCandidate(items, pageUri, hit.group(1)!, 'video', sourcePage,
            'inline script');
      }
      if (!_playerStreamHint.hasMatch(code)) continue;
      for (final hit in _playerConfigPattern.allMatches(code)) {
        if (scriptMatches++ >= 400) break;
        final url = hit.group(1) ?? '';
        if (!_playerStreamHint.hasMatch(url)) continue;
        _addHtmlCandidate(
            items, pageUri, url, 'video', sourcePage, 'player config');
      }
    }

    for (final match in _jsonLdPattern.allMatches(html)) {
      try {
        _collectJsonLd(
          items,
          pageUri,
          sourcePage,
          jsonDecode(match.group(1) ?? ''),
        );
      } catch (_) {}
    }

    _applyPageMetadata(
      items,
      title: pageTitle,
      uploader: siteName,
      durationSeconds: durationSeconds,
      mime: mime,
      ogImage: ogImage,
      ogImageWidth: ogImageWidth,
      ogImageHeight: ogImageHeight,
      ogVideoWidth: ogVideoWidth,
      ogVideoHeight: ogVideoHeight,
    );
    return items.values.take(150).toList(growable: false);
  }

  Map<String, String> _collectMeta(String html) {
    final meta = <String, String>{};
    for (final tagMatch in _tagPattern.allMatches(html)) {
      if (tagMatch.group(1)!.toLowerCase() != 'meta') continue;
      final attributes = <String, String>{};
      for (final match in _attrPattern.allMatches(tagMatch.group(0)!)) {
        final value = match.group(2) ?? match.group(3) ?? match.group(4) ?? '';
        attributes[match.group(1)!.toLowerCase()] =
            _decodeEntities(value.trim());
      }
      final key = (attributes['property'] ??
              attributes['name'] ??
              attributes['itemprop'] ??
              '')
          .toLowerCase();
      final content = attributes['content'] ?? attributes['value'];
      if (key.isNotEmpty && content != null && content.trim().isNotEmpty) {
        meta.putIfAbsent(key, () => content.trim());
      }
    }
    return meta;
  }

  String? _htmlTitle(String html) {
    final match = _htmlTitlePattern.firstMatch(html);
    if (match == null) return null;
    final value = _decodeEntities(match.group(1) ?? '').replaceAll(
          RegExp(r'\s+'),
          ' ',
        );
    return value.trim().isEmpty ? null : value.trim();
  }

  String? _largestSrcset(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    String? best;
    var bestScore = -1.0;
    for (final part in value.split(',')) {
      final pieces = part.trim().split(RegExp(r'\s+'));
      if (pieces.isEmpty || pieces.first.isEmpty) continue;
      var score = 1.0;
      if (pieces.length > 1) {
        final descriptor = pieces[1].toLowerCase();
        if (descriptor.endsWith('w')) {
          score = double.tryParse(
                descriptor.substring(0, descriptor.length - 1),
              ) ??
              score;
        } else if (descriptor.endsWith('x')) {
          score = (double.tryParse(
                    descriptor.substring(0, descriptor.length - 1),
                  ) ??
                  1) *
              1000;
        }
      }
      if (score > bestScore) {
        bestScore = score;
        best = pieces.first;
      }
    }
    return best;
  }

  void _collectJsonLd(
    Map<String, MediaItem> items,
    Uri pageUri,
    String sourcePage,
    Object? value, {
    String? inheritedType,
  }) {
    if (value is List) {
      for (final entry in value) {
        _collectJsonLd(items, pageUri, sourcePage, entry,
            inheritedType: inheritedType);
      }
      return;
    }
    if (value is! Map) return;
    final rawType = value['@type'] ?? inheritedType;
    final typeList = rawType is List
        ? rawType.map((entry) => entry.toString().toLowerCase()).toList()
        : rawType is String
            ? <String>[rawType.toLowerCase()]
            : <String>[];
    final nodeType = typeList.join(' ');
    for (final entry in value.entries) {
      final name = entry.key.toString().toLowerCase();
      final child = entry.value;
      if (child is String) {
        final kind = switch (name) {
          'thumbnailurl' || 'thumbnail' || 'image' || 'logo' => 'image',
          'embedurl' => 'video',
          'video' || 'audio' => name,
          'contenturl' || 'url' => _typeFromPath(
                Uri.tryParse(child) ?? Uri(),
              ) ??
              (nodeType.contains('image')
                  ? 'image'
                  : nodeType.contains('audio')
                      ? 'audio'
                      : nodeType.contains('video')
                          ? 'video'
                          : null),
          _ => null,
        };
        if (kind != null) {
          _addHtmlCandidate(items, pageUri, child, kind, sourcePage,
              'json-ld${nodeType.isEmpty ? '' : ' ($nodeType)'}');
        }
      } else if (child is Map || child is List) {
        _collectJsonLd(items, pageUri, sourcePage, child,
            inheritedType: nodeType.isEmpty ? inheritedType : nodeType);
      }
    }
  }

  void _applyPageMetadata(
    Map<String, MediaItem> items, {
    String? title,
    String? uploader,
    int? durationSeconds,
    String? mime,
    String? ogImage,
    int? ogImageWidth,
    int? ogImageHeight,
    int? ogVideoWidth,
    int? ogVideoHeight,
  }) {
    if (items.isEmpty) return;
    final videoMime = (mime ?? '').toLowerCase().startsWith('video/') ? mime : null;
    for (final entry in items.entries.toList(growable: false)) {
      final item = entry.value;
      var updated = item;
      if ((updated.title == null || updated.title!.trim().isEmpty) &&
          title != null) {
        updated = _copyItem(updated, title: title);
      }
      if ((updated.uploader == null || updated.uploader!.trim().isEmpty) &&
          uploader != null) {
        updated = _copyItem(updated, uploader: uploader);
      }
      if (updated.durationSeconds == null &&
          durationSeconds != null &&
          (updated.type == 'video' || updated.type == 'audio')) {
        updated = _copyItem(updated, durationSeconds: durationSeconds);
      }
      if (updated.mimeType == null && videoMime != null &&
          updated.type == 'video') {
        updated = _copyItem(updated, mimeType: videoMime);
      }
      if (updated.type == 'video' &&
          (updated.width == null || updated.height == null) &&
          (ogVideoWidth != null || ogVideoHeight != null)) {
        updated = _copyItem(
          updated,
          width: updated.width ?? ogVideoWidth,
          height: updated.height ?? ogVideoHeight,
        );
      }
      if (ogImage != null &&
          updated.url == ogImage &&
          (updated.width == null || updated.height == null)) {
        updated = _copyItem(
          updated,
          width: updated.width ?? ogImageWidth,
          height: updated.height ?? ogImageHeight,
        );
      }
      if (!identical(updated, item)) items[entry.key] = updated;
    }
  }

  void _addCssCandidates(
    Map<String, MediaItem> items,
    Uri pageUri,
    String css,
    String sourcePage,
  ) {
    if (css.isEmpty) return;
    for (final background in _cssUrlPattern.allMatches(css)) {
      final raw = background.group(1)!;
      final resolved = pageUri.resolve(raw);
      if (_junkImageHint.hasMatch(resolved.toString())) continue;
      _addHtmlCandidate(
          items, pageUri, raw, 'image', sourcePage, 'css-background');
    }
  }

  MediaItem _copyItem(
    MediaItem item, {
    String? title,
    String? uploader,
    int? durationSeconds,
    String? mimeType,
    int? width,
    int? height,
  }) =>
      MediaItem(
        url: item.url,
        type: item.type,
        title: title ?? item.title,
        mimeType: mimeType ?? item.mimeType,
        thumbnail: item.thumbnail,
        sourcePage: item.sourcePage,
        size: item.size,
        alt: item.alt,
        width: width ?? item.width,
        height: height ?? item.height,
        foundIn: item.foundIn,
        requestHeaders: item.requestHeaders,
        isDownloadable: item.isDownloadable,
        isPlaying: item.isPlaying,
        durationSeconds: durationSeconds ?? item.durationSeconds,
        uploader: uploader ?? item.uploader,
        formatId: item.formatId,
        audioFormatId: item.audioFormatId,
        audioUrl: item.audioUrl,
        audioMimeType: item.audioMimeType,
        groupTitle: item.groupTitle,
        qualityLabel: item.qualityLabel,
        requiresExtractor: item.requiresExtractor,
      );

  String? _firstNonEmpty(List<String?> values) {
    for (final value in values) {
      if (value != null && value.trim().isNotEmpty) return value.trim();
    }
    return null;
  }

  void _addHtmlCandidate(Map<String, MediaItem> items, Uri pageUri, String raw,
      String hintedType, String sourcePage, String foundIn) {
    if (raw.isEmpty || raw.startsWith('data:')) return;
    final uri = pageUri.resolve(raw);
    if (!{'http', 'https'}.contains(uri.scheme.toLowerCase())) return;
    if (hintedType == 'image' && _junkImageHint.hasMatch(uri.toString())) return;
    final isManifest = _isHls(uri) || _isDash(uri);
    items.putIfAbsent(
        uri.toString(),
        () => MediaItem(
              url: uri.toString(),
              type: _typeFromPath(uri) ?? hintedType,
              sourcePage: sourcePage,
              mimeType: _mimeFromPath(uri) ??
                  (isManifest
                      ? (_isHls(uri)
                          ? 'application/vnd.apple.mpegurl'
                          : 'application/dash+xml')
                      : null),
              foundIn: foundIn,
              isDownloadable: isManifest || !_isPlaylist(uri),
            ));
  }

  String? _filenameFromDisposition(
    HttpHeaders headers, {
    String? fallback,
  }) {
    final raw = headers.value('content-disposition');
    if (raw == null || raw.isEmpty) return fallback;
    final extended = RegExp(r"filename\*\s*=\s*[^']*''([^;]+)",
            caseSensitive: false)
        .firstMatch(raw);
    if (extended != null) {
      try {
        final name = Uri.decodeComponent(extended.group(1)!.trim());
        if (name.isNotEmpty) return name;
      } catch (_) {}
    }
    final plain = RegExp(r'filename\s*=\s*"([^"]+)"|filename\s*=\s*([^;]+)',
            caseSensitive: false)
        .firstMatch(raw);
    final name = (plain?.group(1) ?? plain?.group(2))?.trim();
    if (name == null || name.isEmpty) return fallback;
    return name.replaceAll(RegExp(r'^["\x27]|["\x27]$'), '');
  }

  String? _filenameFromUri(Uri uri) {
    if (uri.pathSegments.isEmpty) return null;
    final last = uri.pathSegments.last;
    if (last.isEmpty || !last.contains('.')) return null;
    try {
      final decoded = Uri.decodeComponent(last);
      return decoded.isEmpty ? null : decoded;
    } catch (_) {
      return last;
    }
  }

  String _decodeEntities(String value) => value
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>');

  String _extensionOf(Uri uri) {
    final path = uri.path.toLowerCase();
    var extension =
        path.contains('.') ? path.substring(path.lastIndexOf('.') + 1) : '';
    if (extension.isEmpty || extension.length > 10) {
      for (final key in ['format', 'f', 'type', 'output', 'fm', 'ext']) {
        final value =
            uri.queryParameters[key]?.toLowerCase().replaceFirst('.', '');
        if (value != null && value.isNotEmpty && value.length <= 10) {
          extension = value;
          break;
        }
      }
    }
    return extension;
  }

  String? _typeFromPath(Uri uri) {
    final extension = _extensionOf(uri);
    final path = '.$extension';
    if (_imageExtPattern.hasMatch(path)) {
      return 'image';
    }
    if (_videoExtPattern.hasMatch(path)) {
      return 'video';
    }
    if (_audioExtPattern.hasMatch(path)) return 'audio';
    if (_documentExtPattern.hasMatch(path)) return 'document';
    if (_subtitleExtPattern.hasMatch(path)) return 'subtitle';
    return null;
  }

  bool _isPlaylist(Uri uri) => _playlistPath.hasMatch('.${_extensionOf(uri)}');

  bool _isHls(Uri uri) => _hlsPath.hasMatch('.${_extensionOf(uri)}');

  bool _isDash(Uri uri) => _dashPath.hasMatch('.${_extensionOf(uri)}');

  String? _typeFromMime(String mime) {
    final normalized = mime.toLowerCase();
    if (normalized.startsWith('image/')) return 'image';
    if (normalized.startsWith('audio/')) return 'audio';
    if (normalized.startsWith('video/') ||
        normalized.contains('mpegurl') ||
        normalized.contains('dash+xml')) {
      return 'video';
    }
    if (normalized.contains('pdf') ||
        normalized.contains('officedocument') ||
        normalized.contains('msword') ||
        normalized.contains('spreadsheet') ||
        normalized.contains('presentation') ||
        normalized.contains('epub')) {
      return 'document';
    }
    if (normalized.contains('vtt') || normalized.contains('subrip')) {
      return 'subtitle';
    }
    return null;
  }

  String? _mimeFromPath(Uri uri) => switch (_extensionOf(uri)) {
        'jpg' || 'jpeg' => 'image/jpeg',
        'png' => 'image/png',
        'gif' => 'image/gif',
        'webp' => 'image/webp',
        'svg' => 'image/svg+xml',
        'avif' => 'image/avif',
        'bmp' => 'image/bmp',
        'tif' || 'tiff' => 'image/tiff',
        'heic' || 'heif' => 'image/heic',
        'mp4' || 'm4v' => 'video/mp4',
        'webm' => 'video/webm',
        'mov' => 'video/quicktime',
        'mkv' => 'video/x-matroska',
        'ogv' => 'video/ogg',
        '3gp' => 'video/3gpp',
        'mp3' => 'audio/mpeg',
        'pls' => 'audio/x-scpls',
        'asx' => 'video/x-ms-asf',
        'm4a' => 'audio/mp4',
        'aac' => 'audio/aac',
        'ogg' || 'opus' || 'oga' => 'audio/ogg',
        'flac' => 'audio/flac',
        'wav' => 'audio/wav',
        'pdf' => 'application/pdf',
        'm3u8' || 'm3u' => 'application/vnd.apple.mpegurl',
        'mpd' => 'application/dash+xml',
        'vtt' => 'text/vtt',
        'srt' => 'application/x-subrip',
        _ => null,
      };
}
