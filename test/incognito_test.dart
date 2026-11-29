import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:linky/services/browser_session_service.dart';
import 'package:linky/services/detection_log_service.dart';
import 'package:linky/services/history_service.dart';
import 'package:linky/services/playback_position_service.dart';
import 'package:linky/services/settings_service.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'test_support/fake_path_provider.dart';

void main() {
  test('incognito stops history, logs, sessions and playback positions',
      () async {
    final temp = await Directory.systemTemp.createTemp('linky_incognito_test');
    PathProviderPlatform.instance = FakePathProviderPlatform(temp);
    addTearDown(() async {
      await SettingsService.instance.setIncognito(false);
      try {
        await temp.delete(recursive: true);
      } catch (_) {}
    });

    await SettingsService.instance.init();
    await SettingsService.instance.setIncognito(true);
    await HistoryService.instance.init();

    await HistoryService.instance.addVisit(
      url: 'https://example.com/private',
      title: 'Private',
    );
    expect(HistoryService.instance.isEmpty, isTrue);

    DetectionLogService.instance.log(
      'test',
      'event',
      'https://example.com/private',
    );
    expect(DetectionLogService.instance.isEmpty, isTrue);

    BrowserSessionService.instance.saveTabs(
      tabs: const [
        BrowserSessionTab(url: 'https://example.com/private', title: 'Private'),
      ],
      activeIndex: 0,
    );
    await BrowserSessionService.instance.flush();
    expect(
      await File('${temp.path}/linky_browser_session.json').exists(),
      isFalse,
    );

    await PlaybackPositionService.instance.init();
    await PlaybackPositionService.instance.save(
      '${temp.path}/private.mp4',
      const Duration(seconds: 30),
    );
    expect(await File('${temp.path}/linky_playback.json').exists(), isFalse);
  });
}
