// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Linky';

  @override
  String get tabHome => 'Home';

  @override
  String get tabDownloads => 'Downloads';

  @override
  String get tabLibrary => 'Library';

  @override
  String get tabSettings => 'Settings';

  @override
  String get checkForUpdates => 'Check for updates';

  @override
  String get checkForUpdatesSubtitle =>
      'Compare with the latest GitHub release';

  @override
  String upToDate(String version) {
    return 'Linky is up to date ($version).';
  }

  @override
  String updateAvailableTitle(String version) {
    return 'Linky $version is available';
  }

  @override
  String get later => 'Later';

  @override
  String get copyLink => 'Copy link';

  @override
  String get releaseLinkCopied => 'Release link copied to the clipboard.';

  @override
  String get updateCheckFailed => 'Could not check for updates right now.';
}
