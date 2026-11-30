import 'dart:async';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../models/media_item.dart';

class TiktokResolver {
  TiktokResolver._();

  static final TiktokResolver instance = TiktokResolver._();

  static bool isTiktok(String url) {
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    return host == 'tiktok.com' ||
        host.endsWith('.tiktok.com') ||
        host == 'vt.tiktok.com' ||
        host == 'vm.tiktok.com';
  }

  Future<MediaItem?> resolve(
    String pageUrl, {
    String cookieText = '',
    Duration timeout = const Duration(seconds: 25),
  }) async {
    if (!isTiktok(pageUrl)) return null;
    final completer = Completer<MediaItem?>();
    HeadlessInAppWebView? webView;
    Timer? timer;

    Future<void> finish(MediaItem? item) async {
      if (completer.isCompleted) return;
      timer?.cancel();
      completer.complete(item);
      try {
        await webView?.dispose();
      } catch (_) {}
    }

    webView = HeadlessInAppWebView(
      initialUrlRequest: URLRequest(url: WebUri(pageUrl)),
      initialSettings: InAppWebViewSettings(
        javaScriptEnabled: true,
        userAgent:
            'Mozilla/5.0 (Linux; Android 16) AppleWebKit/537.36 '
            '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
        mediaPlaybackRequiresUserGesture: false,
      ),
      onLoadStop: (controller, url) async {
        try {
          final result = await controller.evaluateJavascript(source: _script);
          final raw = result?.toString() ?? '';
          final resolved = _firstUrl(raw);
          if (resolved == null) {
            await finish(null);
            return;
          }
          final title = await _title(controller);
          await finish(
            MediaItem(
              url: resolved,
              type: 'video',
              title: title,
              mimeType: 'video/mp4',
              sourcePage: pageUrl,
              formatId: 'tiktok-nowatermark',
              requestHeaders: {
                'Referer': pageUrl,
                'User-Agent':
                    'Mozilla/5.0 (Linux; Android 16) AppleWebKit/537.36 '
                    '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
              },
            ),
          );
        } catch (_) {
          await finish(null);
        }
      },
      onReceivedError: (controller, request, error) {
        if (request.isForMainFrame == true) finish(null);
      },
    );

    timer = Timer(timeout, () => finish(null));
    try {
      await webView.run();
    } catch (_) {
      await finish(null);
    }
    return completer.future;
  }

  Future<String> _title(InAppWebViewController controller) async {
    try {
      final title = await controller.evaluateJavascript(
        source: 'document.title || ""',
      );
      final text = title?.toString().trim() ?? '';
      return text.isEmpty ? 'TikTok video' : text;
    } catch (_) {
      return 'TikTok video';
    }
  }

  String? _firstUrl(String raw) {
    var text = raw.trim();
    if (text.startsWith('"') && text.endsWith('"') && text.length > 1) {
      text = text.substring(1, text.length - 1);
    }
    text = text.replaceAll(r'\u002F', '/').replaceAll(r'\/', '/');
    final match = RegExp(r'https?://[^\s"\\]+').firstMatch(text);
    final url = match?.group(0);
    if (url == null || url.startsWith('blob:') || url.startsWith('data:')) {
      return null;
    }
    return url;
  }

  static const _script = r'''
(function () {
  function decode(value) {
    try {
      return decodeURIComponent(
        value.replace(/\\u002F/g, '/').replace(/\\\//g, '/')
      );
    } catch (_) {
      return value;
    }
  }
  var html = document.documentElement ? document.documentElement.innerHTML : '';
  var patterns = [
    /"playAddr":"([^"]+)"/,
    /"downloadAddr":"([^"]+)"/,
    /"play_addr":\{"url_list":\["([^"]+)"/,
    /"download_addr":\{"url_list":\["([^"]+)"/,
    /<video[^>]+src="([^"]+)"/
  ];
  for (var i = 0; i < patterns.length; i++) {
    var match = html.match(patterns[i]);
    if (match && match[1]) {
      var value = decode(match[1]);
      if (value.indexOf('http') === 0) return value;
    }
  }
  var video = document.querySelector('video');
  if (video && video.currentSrc && video.currentSrc.indexOf('http') === 0) {
    return video.currentSrc;
  }
  return '';
})();
''';
}
