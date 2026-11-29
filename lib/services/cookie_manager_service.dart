import 'package:flutter_inappwebview/flutter_inappwebview.dart';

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

class CookieManagerService {
  CookieManagerService._();

  static final CookieManagerService instance = CookieManagerService._();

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

  Future<void> clearAll() => CookieManager.instance().deleteAllCookies();
}
