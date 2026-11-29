import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';

import 'persistence/json_file_store.dart';

class CookieHostSummary {
  const CookieHostSummary({
    required this.host,
    required this.count,
    required this.expired,
  });

  final String host;
  final int count;
  final int expired;
}

class StoredCookie {
  const StoredCookie({
    required this.name,
    required this.value,
    required this.domain,
    required this.path,
    this.expiresDate,
    this.isSecure = false,
    this.isHttpOnly = false,
  });

  final String name;
  final String value;
  final String domain;
  final String path;
  final int? expiresDate;
  final bool isSecure;
  final bool isHttpOnly;

  String get host => domain.replaceFirst(RegExp(r'^\.'), '');

  bool get expired {
    final expires = expiresDate;
    return expires != null &&
        expires > 0 &&
        DateTime.fromMillisecondsSinceEpoch(expires).isBefore(DateTime.now());
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'value': value,
        'domain': domain,
        'path': path,
        'expiresDate': expiresDate,
        'isSecure': isSecure,
        'isHttpOnly': isHttpOnly,
      };

  factory StoredCookie.fromJson(Map<String, dynamic> json) => StoredCookie(
        name: json['name'] as String? ?? '',
        value: json['value']?.toString() ?? '',
        domain: json['domain'] as String? ?? '',
        path: json['path'] as String? ?? '/',
        expiresDate: (json['expiresDate'] as num?)?.toInt(),
        isSecure: json['isSecure'] as bool? ?? false,
        isHttpOnly: json['isHttpOnly'] as bool? ?? false,
      );

  factory StoredCookie.fromCookie(Cookie cookie) => StoredCookie(
        name: cookie.name,
        value: cookie.value?.toString() ?? '',
        domain: cookie.domain ?? '',
        path: cookie.path ?? '/',
        expiresDate: cookie.expiresDate,
        isSecure: cookie.isSecure ?? false,
        isHttpOnly: cookie.isHttpOnly ?? false,
      );

  String get key => '$domain|$path|$name';

  Cookie toCookie() => Cookie(
        name: name,
        value: value,
        domain: domain,
        path: path,
        expiresDate: expiresDate,
        isSecure: isSecure,
        isHttpOnly: isHttpOnly,
      );
}

class CookieManagerService {
  CookieManagerService._() {
    _store = JsonFileStore(_storeFile);
  }

  static final CookieManagerService instance = CookieManagerService._();

  late final JsonFileStore _store;

  final Map<String, StoredCookie> _disabled = {};
  bool _loaded = false;

  Future<void> _loadDisabled() async {
    if (_loaded) return;
    _loaded = true;
    final decoded = await _store.readMap();
    for (final item in (decoded?['cookies'] as List? ?? const [])
        .whereType<Map>()) {
      final cookie = StoredCookie.fromJson(Map<String, dynamic>.from(item));
      if (cookie.name.isNotEmpty && cookie.domain.isNotEmpty) {
        _disabled[cookie.key] = cookie;
      }
    }
  }

  Future<void> _saveDisabled() => _store.write({
        'version': 1,
        'cookies': [for (final cookie in _disabled.values) cookie.toJson()],
      });

  Future<List<Cookie>> cookiesForHost(String host) async {
    final cookies = await CookieManager.instance().getAllCookies();
    final normalized = host.replaceFirst(RegExp(r'^\.'), '');
    return cookies
        .where((cookie) =>
            (cookie.domain ?? '').replaceFirst(RegExp(r'^\.'), '') ==
            normalized)
        .toList();
  }

  Future<List<StoredCookie>> disabledCookies([String? host]) async {
    await _loadDisabled();
    final normalized = host?.replaceFirst(RegExp(r'^\.'), '');
    return _disabled.values
        .where((cookie) => normalized == null || cookie.host == normalized)
        .toList(growable: false)
      ..sort((a, b) => a.name.compareTo(b.name));
  }

  Future<void> disableCookie(Cookie cookie) async {
    await _loadDisabled();
    final stored = StoredCookie.fromCookie(cookie);
    if (stored.name.isEmpty || stored.domain.isEmpty) return;
    try {
      await CookieManager.instance().deleteCookie(
        url: WebUri('https://${stored.host}${stored.path}'),
        name: stored.name,
        domain: stored.domain,
        path: stored.path,
      );
    } catch (_) {}
    _disabled[stored.key] = stored;
    await _saveDisabled();
  }

  Future<void> enableCookie(StoredCookie cookie) async {
    await _loadDisabled();
    try {
      await CookieManager.instance().setCookie(
        url: WebUri('https://${cookie.host}${cookie.path}'),
        name: cookie.name,
        value: cookie.value,
        domain: cookie.domain,
        path: cookie.path,
        expiresDate: cookie.expiresDate,
        isSecure: cookie.isSecure,
        isHttpOnly: cookie.isHttpOnly,
      );
    } catch (_) {
      return;
    }
    _disabled.remove(cookie.key);
    await _saveDisabled();
  }

  Future<File> _storeFile() async {
    final support = await getApplicationSupportDirectory();
    return File('${support.path}/linky_disabled_cookies.json');
  }

  Future<List<CookieHostSummary>> summaries() async {
    final cookies = await CookieManager.instance().getAllCookies();
    final counts = <String, (int, int)>{};
    for (final cookie in cookies) {
      final host = (cookie.domain ?? '').replaceFirst(RegExp(r'^\.'), '');
      if (host.isEmpty) continue;
      final current = counts[host] ?? (0, 0);
      final expires = cookie.expiresDate;
      final isExpired = expires != null &&
          expires > 0 &&
          DateTime.fromMillisecondsSinceEpoch(expires).isBefore(DateTime.now());
      counts[host] = (current.$1 + 1, current.$2 + (isExpired ? 1 : 0));
    }
    final result = [
      for (final entry in counts.entries)
        CookieHostSummary(
          host: entry.key,
          count: entry.value.$1,
          expired: entry.value.$2,
        ),
    ]..sort((a, b) => a.host.compareTo(b.host));
    return result;
  }

  Future<String> exportNetscape() async {
    final cookies = await CookieManager.instance().getAllCookies();
    final lines = <String>['# Netscape HTTP Cookie File'];
    for (final cookie in cookies) {
      final domain = (cookie.domain ?? '').trim();
      if (domain.isEmpty || cookie.name.isEmpty) continue;
      final includeSubdomains = domain.startsWith('.');
      final path = cookie.path?.isNotEmpty == true ? cookie.path! : '/';
      final expires = cookie.expiresDate == null || cookie.expiresDate! <= 0
          ? '0'
          : (cookie.expiresDate! ~/ 1000).toString();
      final prefix = cookie.isHttpOnly == true ? '#HttpOnly_' : '';
      lines.add([
        '$prefix$domain',
        includeSubdomains ? 'TRUE' : 'FALSE',
        path,
        cookie.isSecure == true ? 'TRUE' : 'FALSE',
        expires,
        cookie.name,
        cookie.value,
      ].join('\t'));
    }
    return lines.join('\n');
  }

  Future<String> exportEncrypted(String password) async {
    final data = await exportNetscape();
    final salt = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    final key = await _deriveKey(password, salt);
    final algorithm = AesGcm.with256bits();
    final nonce = algorithm.newNonce();
    final box = await algorithm.encrypt(
      utf8.encode(data),
      secretKey: key,
      nonce: nonce,
    );
    return jsonEncode({
      'app': 'linky',
      'kind': 'cookies',
      'version': 1,
      'cipher': 'aes-256-gcm',
      'kdf': 'pbkdf2-sha256-100000',
      'salt': base64Encode(salt),
      'nonce': base64Encode(nonce),
      'mac': base64Encode(box.mac.bytes),
      'data': base64Encode(box.cipherText),
    });
  }

  Future<int> importEncrypted(String raw, String password) async {
    final decoded = jsonDecode(raw);
    if (decoded is! Map ||
        decoded['app'] != 'linky' ||
        decoded['kind'] != 'cookies') {
      throw const FormatException('This is not a Linky cookie export.');
    }
    final salt = base64Decode(decoded['salt'] as String? ?? '');
    final nonce = base64Decode(decoded['nonce'] as String? ?? '');
    final mac = base64Decode(decoded['mac'] as String? ?? '');
    final cipherText = base64Decode(decoded['data'] as String? ?? '');
    if (salt.isEmpty || nonce.isEmpty || cipherText.isEmpty) {
      throw const FormatException('The encrypted cookie file is incomplete.');
    }
    final key = await _deriveKey(password, salt);
    final algorithm = AesGcm.with256bits();
    final clear = await algorithm.decrypt(
      SecretBox(cipherText, nonce: nonce, mac: Mac(mac)),
      secretKey: key,
    );
    return importNetscape(utf8.decode(clear));
  }

  Future<SecretKey> _deriveKey(String password, List<int> salt) =>
      Pbkdf2(
        macAlgorithm: Hmac.sha256(),
        iterations: 100000,
        bits: 256,
      ).deriveKeyFromPassword(password: password, nonce: salt);

  Future<int> importNetscape(String raw) async {
    var imported = 0;
    final manager = CookieManager.instance();
    for (final line in raw.split('\n')) {
      if (line.trim().isEmpty) continue;
      var value = line;
      if (value.startsWith('#HttpOnly_')) {
        value = value.substring('#HttpOnly_'.length);
      } else if (value.startsWith('#')) {
        continue;
      }
      final parts = value.split('\t');
      if (parts.length < 7) continue;
      final domain = parts[0].trim();
      if (domain.isEmpty) continue;
      final path = parts[2].trim().isEmpty ? '/' : parts[2].trim();
      final expires = int.tryParse(parts[4].trim());
      final name = parts[5];
      final cookieValue = parts[6];
      if (name.isEmpty) continue;
      final url = Uri(
        scheme: 'https',
        host: domain.replaceFirst(RegExp(r'^\.'), ''),
        path: path,
      );
      try {
        await manager.setCookie(
          url: WebUri(url.toString()),
          name: name,
          value: cookieValue,
          domain: domain,
          path: path,
          expiresDate: expires != null && expires > 0 ? expires * 1000 : null,
          isSecure: parts[3].trim().toUpperCase() == 'TRUE',
          isHttpOnly: line.startsWith('#HttpOnly_'),
        );
        imported++;
      } catch (_) {}
    }
    return imported;
  }

  Future<void> clearHost(String host) async {
    await _loadDisabled();
    final normalized = host.replaceFirst(RegExp(r'^\.'), '');
    final hadDisabled =
        _disabled.values.any((cookie) => cookie.host == normalized);
    if (hadDisabled) {
      _disabled.removeWhere((_, cookie) => cookie.host == normalized);
      await _saveDisabled();
    }
    final cookies = await CookieManager.instance().getAllCookies();
    final manager = CookieManager.instance();
    for (final cookie in cookies) {
      final domain = (cookie.domain ?? '').replaceFirst(RegExp(r'^\.'), '');
      if (domain != host) continue;
      try {
        await manager.deleteCookies(
          url: WebUri('https://$domain/'),
          domain: cookie.domain,
          path: cookie.path ?? '/',
        );
      } catch (_) {}
    }
  }

  Future<void> clearAll() async {
    await _loadDisabled();
    if (_disabled.isNotEmpty) {
      _disabled.clear();
      await _saveDisabled();
    }
    await CookieManager.instance().deleteAllCookies();
  }
}
