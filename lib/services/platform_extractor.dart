import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../models/media_item.dart';
import '../models/playlist_entry.dart';
import 'detection_log_service.dart';

/// Calls the yt-dlp engine packaged inside Comet's Android application.
class PlatformExtractor {
  static const _channel = MethodChannel('linky/extractor');
  static final _progressListeners = <String, void Function(double)>{};
  static bool _progressHandlerInstalled = false;

  static void _ensureProgressHandler() {
    if (_progressHandlerInstalled) return;
    _progressHandlerInstalled = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'extractorProgress') return null;
      final args = call.arguments;
      if (args is Map) {
        final taskId = args['taskId']?.toString() ?? '';
        final listener = _progressListeners[taskId];
        if (listener != null) {
          final progress = (args['progress'] as num?)?.toDouble() ?? 0;
          listener(progress.clamp(0.0, 1.0).toDouble());
        }
      }
      return null;
    });
  }

  Future<String> cookieTextFor(String pageUrl,
      {InAppWebViewController? webViewController}) async {
    try {
      final host = Uri.parse(pageUrl).host.toLowerCase();
      final cookies = await CookieManager.instance().getCookies(
        url: WebUri(pageUrl),
        webViewController: webViewController,
      );
      final lines = <String>['# Netscape HTTP Cookie File'];
      for (final cookie in cookies.take(300)) {
        var domain = (cookie.domain ?? host).toLowerCase();
        final includeSubdomains = domain.startsWith('.');
        final bareDomain = domain.replaceFirst(RegExp(r'^\.'), '');
        if (bareDomain.isEmpty ||
            !(host == bareDomain || host.endsWith('.$bareDomain'))) {
          continue;
        }
        if (!RegExp(r'^\.?[a-z0-9.-]+$').hasMatch(domain)) continue;
        final name = cookie.name.replaceAll(RegExp(r'[\t\r\n]'), '');
        final value =
            cookie.value.toString().replaceAll(RegExp(r'[\t\r\n]'), '');
        final path = (cookie.path?.isNotEmpty == true ? cookie.path! : '/')
            .replaceAll(RegExp(r'[\t\r\n]'), '');
        if (name.isEmpty || name.contains(';')) continue;
        final expires = cookie.expiresDate == null
            ? '0'
            : (cookie.expiresDate! ~/ 1000).toString();
        final cookieDomain =
            cookie.isHttpOnly == true ? '#HttpOnly_$domain' : domain;
        lines.add([
          cookieDomain,
          includeSubdomains ? 'TRUE' : 'FALSE',
          path,
          cookie.isSecure == true ? 'TRUE' : 'FALSE',
          expires,
          name,
          value,
        ].join('\t'));
      }
      final result = lines.join('\n');
      return result.length <= 512 * 1024 ? result : '';
    } catch (_) {
      return '';
    }
  }

  Future<List<MediaItem>> extract(
    String pageUrl, {
    String cookieText = '',
  }) async {
    final raw = await _channel.invokeMethod<String>(
      'extractWithYtDlp',
      {'url': pageUrl, 'cookieText': cookieText},
    ).timeout(const Duration(seconds: 90));
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    if (decoded['engine_rolled_back'] == true) {
      DetectionLogService.instance.log(
        'engine',
        'rolled back',
        pageUrl,
        detail: 'The downloaded engine failed repeatedly and was reverted.',
      );
    }
    final media = decoded['media'];
    if (media is! List) return const [];
    return media
        .whereType<Map>()
        .map((item) => MediaItem.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  Future<void> tagAudio(String path, Map<String, dynamic> metadata) async {
    await _channel.invokeMethod<void>('tagAudio', {
      'path': path,
      'metadata': jsonEncode(metadata),
    }).timeout(const Duration(seconds: 60));
  }

  Future<void> tagChapters(
    String path,
    List<Map<String, dynamic>> chapters,
  ) async {
    await _channel.invokeMethod<void>('tagChapters', {
      'path': path,
      'chapters': jsonEncode(chapters),
    }).timeout(const Duration(seconds: 60));
  }

  Future<void> setYoutubeAuth({
    String poToken = '',
    String visitorData = '',
  }) async {
    await _channel.invokeMethod<void>('setYoutubeAuth', {
      'poToken': poToken,
      'visitorData': visitorData,
    }).timeout(const Duration(seconds: 20));
  }

  Future<bool> isOnWifi() async {
    try {
      return await _channel.invokeMethod<bool>('isOnWifi') ?? false;
    } catch (_) {
      return true;
    }
  }

  Future<PlaylistResult> extractPlaylist(
    String pageUrl, {
    String cookieText = '',
  }) async {
    final raw = await _channel.invokeMethod<String>(
      'extractPlaylist',
      {'url': pageUrl, 'cookieText': cookieText},
    ).timeout(const Duration(minutes: 3));
    if (raw == null || raw.isEmpty) {
      return const PlaylistResult(title: 'Playlist', entries: []);
    }
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      return const PlaylistResult(title: 'Playlist', entries: []);
    }
    final entries = (decoded['entries'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => PlaylistEntry.fromJson(
              Map<String, dynamic>.from(item),
            ))
        .where((entry) => entry.url.isNotEmpty)
        .toList(growable: false);
    return PlaylistResult(
      title: decoded['title'] as String? ?? 'Playlist',
      entries: entries,
    );
  }

  Future<Map<String, dynamic>> engineInfo() async {
    final raw = await _channel
        .invokeMethod<String>('engineInfo')
        .timeout(const Duration(seconds: 20));
    return _decodeEngineResult(raw);
  }

  Future<Map<String, dynamic>> latestEngineVersion({
    String channel = 'stable',
  }) async {
    final raw = await _channel.invokeMethod<String>(
      'latestEngineVersion',
      {'channel': channel},
    ).timeout(const Duration(seconds: 30));
    return _decodeEngineResult(raw);
  }

  Future<Map<String, dynamic>> updateEngine({String channel = 'stable'}) async {
    final raw = await _channel.invokeMethod<String>(
      'updateEngine',
      {'channel': channel},
    ).timeout(const Duration(minutes: 3));
    return _decodeEngineResult(raw);
  }

  Future<Map<String, dynamic>> rollbackEngine() async {
    final raw = await _channel
        .invokeMethod<String>('rollbackEngine')
        .timeout(const Duration(seconds: 30));
    return _decodeEngineResult(raw);
  }

  Map<String, dynamic> _decodeEngineResult(String? raw) {
    if (raw == null || raw.isEmpty) {
      throw const FormatException('The extractor engine returned no data.');
    }
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException(
          'The extractor engine returned invalid data.');
    }
    return Map<String, dynamic>.from(decoded);
  }

  Future<File> download({
    required String pageUrl,
    required String formatId,
    required Directory outputDirectory,
    String cookieText = '',
    String? audioFormatId,
    String? videoUrl,
    String? audioUrl,
    String? videoMimeType,
    String? audioMimeType,
    String? outputName,
    Map<String, String> headers = const {},
    String taskId = '',
    void Function(double progress)? onProgress,
  }) async {
    final trackProgress = taskId.isNotEmpty && onProgress != null;
    if (trackProgress) {
      _ensureProgressHandler();
      _progressListeners[taskId] = onProgress;
    }
    try {
      final path = await _channel.invokeMethod<String>(
        'downloadWithYtDlp',
        {
          'url': pageUrl,
          'formatId': formatId,
          'outputDirectory': outputDirectory.path,
          'cookieText': cookieText,
          'audioFormatId': audioFormatId ?? '',
          'videoUrl': videoUrl ?? '',
          'audioUrl': audioUrl ?? '',
          'headers': jsonEncode(headers),
          'outputName': outputName ?? '',
          'videoMimeType': videoMimeType ?? '',
          'audioMimeType': audioMimeType ?? '',
          'taskId': taskId,
        },
      ).timeout(const Duration(minutes: 10));
      if (path == null || path.isEmpty) {
        throw const FileSystemException(
            'yt-dlp did not return a saved file path.');
      }
      return File(path);
    } finally {
      if (trackProgress) _progressListeners.remove(taskId);
    }
  }
}
