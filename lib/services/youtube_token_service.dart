import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

class YoutubeTokenResult {
  const YoutubeTokenResult({required this.visitorData, this.poToken, this.error});

  final String visitorData;
  final String? poToken;
  final String? error;
}

class YoutubeTokenService {
  YoutubeTokenService._();

  static final YoutubeTokenService instance = YoutubeTokenService._();

  Future<YoutubeTokenResult?> generate({
    Duration timeout = const Duration(seconds: 90),
  }) async {
    final visitorData = await fetchVisitorData();
    if (visitorData == null || visitorData.isEmpty) return null;
    final completer = Completer<YoutubeTokenResult?>();
    HeadlessInAppWebView? webView;
    Timer? timer;

    Future<void> finish(YoutubeTokenResult? result) async {
      if (completer.isCompleted) return;
      timer?.cancel();
      completer.complete(result);
      try {
        await webView?.dispose();
      } catch (_) {}
    }

    webView = HeadlessInAppWebView(
      initialData: InAppWebViewInitialData(
        data: '<!doctype html><html><body></body></html>',
        baseUrl: WebUri('https://www.youtube.com/'),
      ),
      initialSettings: InAppWebViewSettings(
        javaScriptEnabled: true,
        userAgent:
            'Mozilla/5.0 (Linux; Android 16) AppleWebKit/537.36 '
            '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
      ),
      onWebViewCreated: (controller) {
        controller.addJavaScriptHandler(
          handlerName: 'bgFetch',
          callback: (args) => _proxyFetch(args),
        );
      },
      onLoadStop: (controller, url) async {
        try {
          final bundle = await rootBundle.loadString('assets/js/bgutils.js');
          await controller.evaluateJavascript(source: bundle);
          final response = await controller.callAsyncJavaScript(
            functionBody: _script,
            arguments: {'visitorData': visitorData},
          );
          final parsed = _parse(response?.value, visitorData);
          await finish(parsed);
        } catch (error) {
          await finish(
            YoutubeTokenResult(
              visitorData: visitorData,
              error: '$error',
            ),
          );
        }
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

  Future<String?> fetchVisitorData() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final request = await client.getUrl(
        Uri.parse('https://www.youtube.com/'),
      );
      request.headers.set('User-Agent', _userAgent);
      request.headers.set('Accept-Language', 'en-US,en;q=0.9');
      request.headers.set('Cookie', 'CONSENT=YES+cb; SOCS=CAI');
      final response = await request.close();
      if (response.statusCode != 200) return null;
      final html = await response.transform(utf8.decoder).join();
      final match = RegExp(r'"VISITOR_DATA":"([^"]+)"').firstMatch(html);
      if (match != null) return match.group(1);
      final fallback = RegExp(r'visitorData\\?":\\?"([^"\\]+)').firstMatch(html);
      return fallback?.group(1);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> _proxyFetch(List<dynamic> args) async {
    final url = args.isNotEmpty ? args[0]?.toString() ?? '' : '';
    final options = args.length > 1 && args[1] is Map
        ? Map<String, dynamic>.from(args[1] as Map)
        : <String, dynamic>{};
    if (url.isEmpty) return {'ok': false, 'status': 0, 'body': ''};
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final method = options['method']?.toString() ?? 'GET';
      final request = await client.openUrl(method, Uri.parse(url));
      request.headers.set('User-Agent', _userAgent);
      final headers = options['headers'];
      if (headers is Map) {
        for (final entry in headers.entries) {
          request.headers.set(entry.key.toString(), entry.value.toString());
        }
      }
      final body = options['body']?.toString();
      if (body != null && body.isNotEmpty) request.write(body);
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      return {
        'ok': response.statusCode >= 200 && response.statusCode < 300,
        'status': response.statusCode,
        'body': text,
      };
    } catch (_) {
      return {'ok': false, 'status': 0, 'body': ''};
    } finally {
      client.close(force: true);
    }
  }

  YoutubeTokenResult? _parse(dynamic value, String visitorData) {
    dynamic decoded = value;
    if (decoded is String) {
      try {
        decoded = jsonDecode(decoded);
      } catch (_) {
        return YoutubeTokenResult(visitorData: visitorData, error: decoded);
      }
    }
    if (decoded is! Map) return null;
    final visitor = decoded['visitorData']?.toString().trim() ?? '';
    final token = decoded['poToken']?.toString().trim() ?? '';
    final error = decoded['error']?.toString() ?? '';
    return YoutubeTokenResult(
      visitorData: visitor.isEmpty ? visitorData : visitor,
      poToken: token.isEmpty ? null : token,
      error: error.isEmpty ? null : error,
    );
  }

  static const _userAgent =
      'Mozilla/5.0 (Linux; Android 16) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  static const _script = r'''
const result = { visitorData: visitorData || '', poToken: '', error: '' };
async function proxyFetch(url, options) {
  const init = options || {};
  const response = await window.flutter_inappwebview.callHandler(
    'bgFetch',
    String(url),
    {
      method: init.method || 'GET',
      headers: init.headers || {},
      body: init.body || '',
    },
  );
  if (!response || typeof response !== 'object') {
    return {
      ok: false,
      status: 0,
      json: async () => ({}),
      text: async () => '',
    };
  }
  const body = response.body || '';
  return {
    ok: response.ok === true,
    status: response.status || 0,
    json: async () => JSON.parse(body || '{}'),
    text: async () => body,
  };
}
try {
  if (!result.visitorData) {
    result.error = 'No visitor data.';
    return JSON.stringify(result);
  }
  const bundle = window.LinkyBG;
  if (!bundle) {
    result.error = 'Bundled BotGuard library did not load.';
    return JSON.stringify(result);
  }
  const bg = bundle.botguard;
  const webpo = bundle.webpo;
  const utils = bundle.utils;
  const requestKey = 'O43z0dpjhgX20SCx4KAo';
  const challenge = await bg.getChallenge({
    requestKey: requestKey,
    fetchFunction: proxyFetch,
    useYouTubeAPI: false,
  });
  const interpreter = challenge.interpreterJavascript
    .privateDoNotAccessOrElseSafeScriptWrappedValue;
  new Function(interpreter)();
  const client = await bg.BotGuardClient.create({
    program: challenge.program,
    globalName: challenge.globalName,
    globalObject: globalThis,
  });
  const output = [];
  const snapshot = await client.snapshot({ webPoSignalOutput: output });
  const response = await proxyFetch(utils.buildURL('GenerateIT', false), {
    method: 'POST',
    headers: utils.getHeaders(),
    body: JSON.stringify([requestKey, snapshot]),
  });
  if (!response.ok) {
    result.error = 'Integrity token request failed: ' + response.status;
    return JSON.stringify(result);
  }
  const payload = await response.json();
  const integrityToken = payload[0] || '';
  if (!integrityToken) {
    result.error = 'No integrity token.';
    return JSON.stringify(result);
  }
  const minter = await webpo.WebPoMinter.create(
    { integrityToken: integrityToken },
    output,
  );
  result.poToken = await minter.mintAsWebsafeString(result.visitorData);
} catch (error) {
  result.error = String(error && error.message ? error.message : error);
}
return JSON.stringify(result);
''';
}
