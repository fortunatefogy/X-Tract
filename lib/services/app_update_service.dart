import 'dart:convert';
import 'dart:io';

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.url,
    this.notes = '',
  });

  final String currentVersion;
  final String latestVersion;
  final String url;
  final String notes;

  bool get available => AppUpdateService.isNewer(latestVersion, currentVersion);
}

class AppUpdateService {
  AppUpdateService._();

  static final AppUpdateService instance = AppUpdateService._();

  static const repository = 'fortunatefogy/X-Tract';
  static const currentVersion = '0.1.0';

  Future<AppUpdateInfo?> check() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.getUrl(
        Uri.parse('https://api.github.com/repos/$repository/releases/latest'),
      );
      request.headers.set('Accept', 'application/vnd.github+json');
      request.headers.set('User-Agent', 'Linky/$currentVersion');
      final response = await request.close();
      if (response.statusCode != 200) return null;
      final body = await response.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! Map) return null;
      final tag = decoded['tag_name']?.toString() ?? '';
      final url = decoded['html_url']?.toString() ?? '';
      if (tag.isEmpty || url.isEmpty) return null;
      return AppUpdateInfo(
        currentVersion: currentVersion,
        latestVersion: tag,
        url: url,
        notes: decoded['body']?.toString() ?? '',
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static bool isNewer(String candidate, String current) {
    List<int> parts(String value) => value
        .replaceFirst(RegExp(r'^v', caseSensitive: false), '')
        .split(RegExp(r'[.+-]'))
        .map((part) => int.tryParse(part) ?? 0)
        .toList(growable: false);
    final left = parts(candidate);
    final right = parts(current);
    final length = left.length > right.length ? left.length : right.length;
    for (var i = 0; i < length; i++) {
      final a = i < left.length ? left[i] : 0;
      final b = i < right.length ? right[i] : 0;
      if (a != b) return a > b;
    }
    return false;
  }
}
