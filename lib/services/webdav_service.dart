import 'dart:convert';
import 'dart:io';

import 'settings_service.dart';

class WebDavService {
  WebDavService._();

  static final WebDavService instance = WebDavService._();

  Future<void> upload(File file) async {
    final settings = SettingsService.instance;
    if (!settings.webDavEnabled) return;
    final base = Uri.tryParse(settings.webDavUrl.trim());
    if (base == null || base.host.isEmpty || !file.existsSync()) return;
    final auth =
        'Basic ${base64Encode(utf8.encode('${settings.webDavUsername}:${settings.webDavPassword}'))}';
    final folderParts = [
      for (final segment in settings.webDavFolder.split('/'))
        if (segment.trim().isNotEmpty) segment.trim(),
    ];
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      var folderUri = base;
      for (final part in folderParts) {
        folderUri = folderUri.replace(
          pathSegments: [
            ...folderUri.pathSegments.where((segment) => segment.isNotEmpty),
            part,
          ],
        );
        try {
          final create = await client.openUrl('MKCOL', folderUri);
          create.headers.set(HttpHeaders.authorizationHeader, auth);
          final created = await create.close();
          await created.drain<void>();
        } catch (_) {}
      }
      final segments = <String>[
        ...folderUri.pathSegments.where((segment) => segment.isNotEmpty),
        file.uri.pathSegments.last,
      ];
      final target = folderUri.replace(pathSegments: segments);
      final request = await client.putUrl(target);
      request.headers.set(HttpHeaders.authorizationHeader, auth);
      request.headers.contentType = ContentType.binary;
      request.contentLength = await file.length();
      await request.addStream(file.openRead());
      final response = await request.close().timeout(
            const Duration(seconds: 60),
          );
      await response.drain<void>();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'WebDAV upload failed with status ${response.statusCode}.',
          uri: target,
        );
      }
    } finally {
      client.close(force: true);
    }
  }
}
