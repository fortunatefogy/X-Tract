import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';

import 'download_archive_service.dart';
import 'download_service.dart';
import 'observer_service.dart';
import 'preset_service.dart';
import 'settings_service.dart';
import 'site_rules_service.dart';

const observerBackgroundTask = 'linkyObserverChecks';

@pragma('vm:entry-point')
void observerCallbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    if (task != observerBackgroundTask) return true;
    try {
      WidgetsFlutterBinding.ensureInitialized();
      await SettingsService.instance.init();
      await PresetService.instance.init();
      await SiteRulesService.instance.init();
      await DownloadArchiveService.instance.init();
      await ObserverService.instance.init();
      await DownloadService.instance.init();
      await ObserverService.instance.checkAll(onlyDue: true);
      return true;
    } catch (_) {
      return false;
    }
  });
}

Future<void> scheduleObserverChecks() async {
  await Workmanager().registerPeriodicTask(
    'linky-observer-checks',
    observerBackgroundTask,
    frequency: const Duration(hours: 6),
    constraints: Constraints(networkType: NetworkType.connected),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
  );
}
