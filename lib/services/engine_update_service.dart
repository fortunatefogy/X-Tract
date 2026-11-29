import 'detection_log_service.dart';
import 'platform_extractor.dart';
import 'settings_service.dart';

class EngineUpdateService {
  EngineUpdateService._();

  static final EngineUpdateService instance = EngineUpdateService._();

  bool _running = false;

  Future<void> maybeAutoCheck() async {
    if (_running) return;
    final settings = SettingsService.instance;
    final mode = settings.engineAutoCheck;
    if (mode == 'off') return;
    final interval =
        mode == 'daily' ? const Duration(days: 1) : const Duration(days: 7);
    final last = DateTime.tryParse(settings.engineLastCheck);
    if (last != null && DateTime.now().difference(last) < interval) return;

    _running = true;
    try {
      final extractor = PlatformExtractor();
      final info = await extractor.engineInfo();
      final latest = await extractor.latestEngineVersion(
        channel: settings.engineChannel,
      );
      final current = (info['yt_dlp'] ?? '').toString();
      final next = (latest['yt_dlp'] ?? '').toString();
      if (next.isNotEmpty && _isNewer(next, current)) {
        await extractor.updateEngine(channel: settings.engineChannel);
        DetectionLogService.instance.log(
          'engine',
          'auto-updated',
          '',
          detail: 'yt-dlp $current → $next. Restart to apply.',
        );
      }
      await settings.setEngineLastCheck(
        DateTime.now().toUtc().toIso8601String(),
      );
    } catch (error) {
      DetectionLogService.instance.log(
        'engine',
        'auto-check failed',
        '',
        detail: error.toString(),
      );
    } finally {
      _running = false;
    }
  }

  bool _isNewer(String latest, String current) {
    if (current.isEmpty) return true;
    List<int> parse(String value) => [
          for (final part in value.split('.')) int.tryParse(part) ?? 0,
        ];
    final a = parse(latest);
    final b = parse(current);
    for (var i = 0; i < (a.length > b.length ? a.length : b.length); i++) {
      final left = i < a.length ? a[i] : 0;
      final right = i < b.length ? b[i] : 0;
      if (left != right) return left > right;
    }
    return false;
  }
}
