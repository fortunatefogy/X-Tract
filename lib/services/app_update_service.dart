import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.url,
    this.notes = '',
    this.assetUrl,
    this.assetName,
    this.digest,
  });

  final String currentVersion;
  final String latestVersion;
  final String url;
  final String notes;
  final String? assetUrl;
  final String? assetName;
  final String? digest;

  bool get available => AppUpdateService.isNewer(latestVersion, currentVersion);
  bool get canInstall => assetUrl != null && assetUrl!.isNotEmpty;
}

class AppUpdateService {
  AppUpdateService._();

  static final AppUpdateService instance = AppUpdateService._();

  static const repository = 'fortunatefogy/X-Tract';
  static const currentVersion = '0.1.16';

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
      String? assetUrl;
      String? assetName;
      String? digest;
      final assets = decoded['assets'];
      if (assets is List) {
        for (final asset in assets.whereType<Map>()) {
          final name = asset['name']?.toString() ?? '';
          final download = asset['browser_download_url']?.toString() ?? '';
          if (!name.toLowerCase().endsWith('.apk')) continue;
          if (download.isEmpty) continue;
          final lower = name.toLowerCase();
          if (lower.contains('debug')) continue;
          assetUrl = download;
          assetName = name;
          digest = asset['digest']?.toString();
          if (lower.contains('release') || lower.contains('universal')) break;
        }
      }
      return AppUpdateInfo(
        currentVersion: currentVersion,
        latestVersion: tag,
        url: url,
        notes: decoded['body']?.toString() ?? '',
        assetUrl: assetUrl,
        assetName: assetName,
        digest: digest,
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<File> downloadApk(
    AppUpdateInfo info, {
    void Function(double progress)? onProgress,
  }) async {
    final url = info.assetUrl;
    if (url == null || url.isEmpty) {
      throw const FileSystemException('This release has no APK asset.');
    }
    final directory = await getApplicationCacheDirectory();
    final file = File(
      '${directory.path}${Platform.pathSeparator}linky-update.apk',
    );
    if (await file.exists()) await file.delete();
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 30);
    try {
      final request = await client.getUrl(Uri.parse(url));
      request.headers.set('User-Agent', 'Linky/$currentVersion');
      final response = await request.close();
      if (response.statusCode != 200) {
        throw HttpException(
          'The update download failed (${response.statusCode}).',
        );
      }
      final total = response.contentLength;
      final sink = file.openWrite();
      var received = 0;
      try {
        await for (final chunk in response) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) {
            onProgress?.call((received / total).clamp(0.0, 1.0));
          }
        }
      } finally {
        await sink.close();
      }
      if (!await file.exists() || await file.length() < 1024) {
        throw const FileSystemException('The downloaded update is incomplete.');
      }
      final expected = info.digest;
      if (expected != null && expected.startsWith('sha256:')) {
        final actual = sha256.bind(file.openRead());
        final hash = (await actual.first).toString();
        if (hash != expected.substring('sha256:'.length)) {
          await file.delete();
          throw const FileSystemException(
            'The update failed its SHA-256 check.',
          );
        }
      }
      onProgress?.call(1);
      return file;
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
