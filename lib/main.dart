import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:workmanager/workmanager.dart';

import 'app.dart';
import 'services/adblock_service.dart';
import 'services/background_audio_handler.dart';
import 'services/bookmarks_service.dart';
import 'services/browser_session_service.dart';
import 'services/download_archive_service.dart';
import 'services/download_service.dart';
import 'services/engine_update_service.dart';
import 'services/failed_scan_service.dart';
import 'services/history_service.dart';
import 'services/observer_background.dart';
import 'services/observer_service.dart';
import 'services/preset_service.dart';
import 'services/platform_extractor.dart';
import 'services/playback_position_service.dart';
import 'services/proxy_service.dart';
import 'services/settings_service.dart';
import 'services/site_rules_service.dart';
import 'services/storage_service.dart';
import 'services/suggestions_service.dart';
import 'services/vpn_service.dart';

void main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final startMode = args.isNotEmpty ? args.first : 'main';
  final sharedText =
      args.length > 1 && args[1].trim().isNotEmpty ? args[1] : null;

  PaintingBinding.instance.imageCache
    ..maximumSize = 200
    ..maximumSizeBytes = 256 << 20;

  if (startMode == 'share') {
    await SettingsService.instance.init();
    await StorageService.instance.init();
    runApp(
      CometApp(
        startInShareMode: true,
        initialShareText: sharedText,
      ),
    );
    // The share popup runs in its own engine (separate from the main activity).
    // Skip the download-manager init here so two isolates never track the same
    // background tasks; DownloadService initialises lazily if a download starts.
    return;
  }

  await SettingsService.instance.init();
  await StorageService.instance.init();
  try {
    await Workmanager().initialize(observerCallbackDispatcher);
  } catch (_) {}
  try {
    await AudioService.init(
      builder: BackgroundAudioHandler.new,
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.example.linky.audio',
        androidNotificationChannelName: 'Audio playback',
        androidNotificationOngoing: true,
      ),
    );
  } catch (_) {}
  runApp(const CometApp());
  // Start the remaining services only after the first frame is painted so the
  // home screen appears immediately instead of waiting for disk/engine work.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(_initRemaining());
  });
}

Future<void> _initRemaining() async {
  await Future.wait<void>([
    HistoryService.instance.init().catchError((_) {}),
    BookmarksService.instance.init().catchError((_) {}),
    PresetService.instance.init().catchError((_) {}),
    SiteRulesService.instance.init().catchError((_) {}),
    FailedScanService.instance.init().catchError((_) {}),
    BrowserSessionService.instance.load().catchError((_) {}),
    SuggestionsService.instance.init().catchError((_) {}),
    AdBlockService.instance.init().catchError((_) {}),
    ProxyService.instance.applyWebView().catchError((_) {}),
    PlaybackPositionService.instance.init().catchError((_) {}),
    DownloadArchiveService.instance.init().catchError((_) {}),
    DownloadService.instance.init().catchError((_) {}),
    ObserverService.instance.init().catchError((_) {}),
    VpnService.instance.init().catchError((_) {}),
  ]);
  // Warm the VPN server directory in the background so the toggle and browser
  // button act immediately without a fetch delay.
  unawaited(VpnService.instance.loadServers(silent: true).catchError((_) {}));
  try {
    await PlatformExtractor().setYoutubeAuth(
      poToken: SettingsService.instance.youtubePoToken,
      visitorData: SettingsService.instance.youtubeVisitorData,
    );
  } catch (_) {}
  unawaited(EngineUpdateService.instance.maybeAutoCheck());
  unawaited(ObserverService.instance.checkAll(onlyDue: true));
  unawaited(scheduleObserverChecks().catchError((_) {}));
}
