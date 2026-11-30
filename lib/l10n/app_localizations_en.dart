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

  @override
  String get language => 'Language';

  @override
  String get languageSubtitle => 'Choose the app language';

  @override
  String get languageSystem => 'System';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageSpanish => 'Español';

  @override
  String get homeWelcome => 'welcome back';

  @override
  String get homeFindMedia => 'Find any media';

  @override
  String get homePlaylist => 'Playlist';

  @override
  String get homeBookmarks => 'Bookmarks';

  @override
  String get homeIncognito => 'Incognito';

  @override
  String get heroLabel => 'SMART LINK SCAN';

  @override
  String get heroTitle => 'Paste. Detect. Download.';

  @override
  String get heroHint => 'Paste a webpage or media link';

  @override
  String get heroPaste => 'Paste';

  @override
  String get heroFindMedia => 'Find media';

  @override
  String get heroLooking => 'Looking for media.';

  @override
  String get downloadsTitle => 'Downloads';

  @override
  String get downloadsSearch => 'Search downloads';

  @override
  String get downloadsEmptyTitle => 'No active downloads';

  @override
  String get downloadsEmptyMessage =>
      'Queue media from Home. Finished files are saved in your Library.';

  @override
  String get downloadsPauseAll => 'Pause all';

  @override
  String get downloadsResumeAll => 'Resume all';

  @override
  String get downloadsRetryAll => 'Retry all failed';

  @override
  String get downloadsClearFinished => 'Clear finished';

  @override
  String get libraryTitle => 'Library';

  @override
  String get librarySubtitle => 'Your saved media, available offline.';

  @override
  String get librarySearch => 'Search your files';

  @override
  String get libraryGroup => 'Group';

  @override
  String get libraryGroupNone => 'None';

  @override
  String get libraryGroupType => 'Type';

  @override
  String get libraryGroupSite => 'Site';

  @override
  String get libraryGroupPlaylist => 'Playlist';

  @override
  String get libraryFolders => 'Folders';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsSubtitle => 'Tune how Linky finds and saves media.';

  @override
  String get settingsAppearance => 'Appearance';

  @override
  String get settingsNavigation => 'Navigation';

  @override
  String get settingsSecurity => 'Security';

  @override
  String get settingsBrowser => 'Browser';

  @override
  String get settingsDownloads => 'Downloads';

  @override
  String get settingsAutomation => 'Automation';

  @override
  String get settingsPostProcessing => 'Post-processing';

  @override
  String get settingsDetection => 'Detection';

  @override
  String get settingsSupportedSites => 'Supported sites';

  @override
  String get settingsSuggestions => 'Suggestions';

  @override
  String get settingsAdBlock => 'Ad blocker';

  @override
  String get settingsProxyDns => 'Proxy & DNS';

  @override
  String get settingsBackup => 'Backup';

  @override
  String get settingsPrivacy => 'Privacy';

  @override
  String get settingsUpdates => 'Updates';

  @override
  String get settingsTheme => 'Theme';

  @override
  String get settingsLight => 'Light';

  @override
  String get settingsDark => 'Dark';

  @override
  String get settingsSystem => 'System';

  @override
  String get settingsAccent => 'Accent color';

  @override
  String get navShowDownloads => 'Show Downloads tab';

  @override
  String get navShowLibrary => 'Show Library tab';

  @override
  String get navShowSettings => 'Show Settings tab';

  @override
  String get navHideShort => 'Hide it to keep the bar shorter';

  @override
  String get navHomeAlways => 'Home always stays visible';

  @override
  String get securityFingerprint => 'Fingerprint lock';

  @override
  String get securityLibrary => 'Library lock';

  @override
  String get browserSearchEngine => 'Search engine';

  @override
  String get browserOnlyPlaying => 'Only show the playing video';

  @override
  String get browserFilterJunk => 'Filter junk media';

  @override
  String get browserRedirects => 'Ask before cross-site redirects';

  @override
  String get browserPopups => 'Block pop-ups and redirect ads';

  @override
  String get browserCopiedLinks => 'Offer copied links';

  @override
  String get browserDesktopMode => 'Desktop mode for new tabs';

  @override
  String get downloadsActivePreset => 'Active preset';

  @override
  String get downloadsSiteRules => 'Site rules';

  @override
  String get downloadsSaveLocation => 'Save location';

  @override
  String get downloadsParallel => 'Parallel downloads';

  @override
  String get downloadsConnections => 'Parallel connections';

  @override
  String get downloadsAutoFolders => 'Auto folders';

  @override
  String get downloadsFormatSorting => 'Format sorting';

  @override
  String get downloadsPublicCopy => 'Copy to public Downloads';

  @override
  String get downloadsOpenFolder => 'Open downloads folder';

  @override
  String get downloadsClearTemp => 'Clear temporary files';

  @override
  String get downloadsMoveExisting => 'Move existing downloads';

  @override
  String get engineExtractor => 'Extractor engine';

  @override
  String get engineStatus => 'Engine status';

  @override
  String get engineUpdateChannel => 'Update channel';

  @override
  String get engineAutoCheck => 'Auto-check for updates';

  @override
  String get automationObservers => 'Observers';

  @override
  String get automationCloud => 'Cloud upload';

  @override
  String get automationUpload => 'Upload completed downloads';

  @override
  String get postRemux => 'Remux videos to MP4';

  @override
  String get postFastStart => 'Fast-start MP4 files';

  @override
  String get postSponsorBlock => 'SponsorBlock skip in player';

  @override
  String get postEmbedTags => 'Embed audio tags and cover art';

  @override
  String get postRepair => 'Repair FLV and stream containers';

  @override
  String get postAudioOnly => 'Save audio only (M4A)';

  @override
  String get detectVideos => 'Detect videos';

  @override
  String get detectImages => 'Detect images';

  @override
  String get detectAudio => 'Detect audio';

  @override
  String get detectDocuments => 'Detect documents';

  @override
  String get detectIgnoreSmall => 'Ignore small media';

  @override
  String get detectGalleryMin => 'Gallery minimum resolution';

  @override
  String get detectGalleryCap => 'Gallery image cap';

  @override
  String get sitesOnlySupported => 'Only use the supported sites list';

  @override
  String get sitesRemoteList => 'Remote list URL';

  @override
  String get sitesUpdateList => 'Update remote list';

  @override
  String get suggestionsRemote => 'Remote suggestions URL';

  @override
  String get suggestionsUpdate => 'Update suggestions';

  @override
  String get backupExport => 'Export backup';

  @override
  String get backupRestore => 'Restore backup';

  @override
  String get privacyIncognito => 'Incognito mode';

  @override
  String get privacyClearArchive => 'Clear download archive';

  @override
  String get privacyCookies => 'Cookies';

  @override
  String get privacyFailedLinks => 'Failed links';

  @override
  String get privacyDetectionLogs => 'Detection logs';

  @override
  String get updatesCheck => 'Check for updates';

  @override
  String get downloadsQueueTools => 'Queue tools';

  @override
  String get downloadsMove => 'Move downloads';

  @override
  String get downloadsExportQueue => 'Export queue';

  @override
  String get downloadsCopyHistory => 'Copy download history';

  @override
  String get downloadsImportQueue => 'Import queue';

  @override
  String get downloadsImportHistory => 'Import download history';

  @override
  String get downloadsClearTitle => 'Clear finished downloads?';

  @override
  String get downloadsClearMessage =>
      'Completed and failed entries will be removed from this list. Saved files are not deleted.';

  @override
  String get downloadsClearConfirm => 'Clear';

  @override
  String get commonCancel => 'Cancel';
}
