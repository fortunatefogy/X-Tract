import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_es.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
      : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('es')
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Linky'**
  String get appTitle;

  /// No description provided for @tabHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get tabHome;

  /// No description provided for @tabDownloads.
  ///
  /// In en, this message translates to:
  /// **'Downloads'**
  String get tabDownloads;

  /// No description provided for @tabLibrary.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get tabLibrary;

  /// No description provided for @tabSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get tabSettings;

  /// No description provided for @checkForUpdates.
  ///
  /// In en, this message translates to:
  /// **'Check for updates'**
  String get checkForUpdates;

  /// No description provided for @checkForUpdatesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Compare with the latest GitHub release'**
  String get checkForUpdatesSubtitle;

  /// No description provided for @upToDate.
  ///
  /// In en, this message translates to:
  /// **'Linky is up to date ({version}).'**
  String upToDate(String version);

  /// No description provided for @updateAvailableTitle.
  ///
  /// In en, this message translates to:
  /// **'Linky {version} is available'**
  String updateAvailableTitle(String version);

  /// No description provided for @later.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get later;

  /// No description provided for @copyLink.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get copyLink;

  /// No description provided for @releaseLinkCopied.
  ///
  /// In en, this message translates to:
  /// **'Release link copied to the clipboard.'**
  String get releaseLinkCopied;

  /// No description provided for @updateCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not check for updates right now.'**
  String get updateCheckFailed;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @languageSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Choose the app language'**
  String get languageSubtitle;

  /// No description provided for @languageSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get languageSystem;

  /// No description provided for @languageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageEnglish;

  /// No description provided for @languageSpanish.
  ///
  /// In en, this message translates to:
  /// **'Español'**
  String get languageSpanish;

  /// No description provided for @homeWelcome.
  ///
  /// In en, this message translates to:
  /// **'welcome back'**
  String get homeWelcome;

  /// No description provided for @homeFindMedia.
  ///
  /// In en, this message translates to:
  /// **'Find any media'**
  String get homeFindMedia;

  /// No description provided for @homePlaylist.
  ///
  /// In en, this message translates to:
  /// **'Playlist'**
  String get homePlaylist;

  /// No description provided for @homeBookmarks.
  ///
  /// In en, this message translates to:
  /// **'Bookmarks'**
  String get homeBookmarks;

  /// No description provided for @homeIncognito.
  ///
  /// In en, this message translates to:
  /// **'Incognito'**
  String get homeIncognito;

  /// No description provided for @heroLabel.
  ///
  /// In en, this message translates to:
  /// **'SMART LINK SCAN'**
  String get heroLabel;

  /// No description provided for @heroTitle.
  ///
  /// In en, this message translates to:
  /// **'Paste. Detect. Download.'**
  String get heroTitle;

  /// No description provided for @heroHint.
  ///
  /// In en, this message translates to:
  /// **'Paste a webpage or media link'**
  String get heroHint;

  /// No description provided for @heroPaste.
  ///
  /// In en, this message translates to:
  /// **'Paste'**
  String get heroPaste;

  /// No description provided for @heroFindMedia.
  ///
  /// In en, this message translates to:
  /// **'Find media'**
  String get heroFindMedia;

  /// No description provided for @heroLooking.
  ///
  /// In en, this message translates to:
  /// **'Looking for media.'**
  String get heroLooking;

  /// No description provided for @downloadsTitle.
  ///
  /// In en, this message translates to:
  /// **'Downloads'**
  String get downloadsTitle;

  /// No description provided for @downloadsSearch.
  ///
  /// In en, this message translates to:
  /// **'Search downloads'**
  String get downloadsSearch;

  /// No description provided for @downloadsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No active downloads'**
  String get downloadsEmptyTitle;

  /// No description provided for @downloadsEmptyMessage.
  ///
  /// In en, this message translates to:
  /// **'Queue media from Home. Finished files are saved in your Library.'**
  String get downloadsEmptyMessage;

  /// No description provided for @downloadsPauseAll.
  ///
  /// In en, this message translates to:
  /// **'Pause all'**
  String get downloadsPauseAll;

  /// No description provided for @downloadsResumeAll.
  ///
  /// In en, this message translates to:
  /// **'Resume all'**
  String get downloadsResumeAll;

  /// No description provided for @downloadsRetryAll.
  ///
  /// In en, this message translates to:
  /// **'Retry all failed'**
  String get downloadsRetryAll;

  /// No description provided for @downloadsClearFinished.
  ///
  /// In en, this message translates to:
  /// **'Clear finished'**
  String get downloadsClearFinished;

  /// No description provided for @libraryTitle.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get libraryTitle;

  /// No description provided for @librarySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Your saved media, available offline.'**
  String get librarySubtitle;

  /// No description provided for @librarySearch.
  ///
  /// In en, this message translates to:
  /// **'Search your files'**
  String get librarySearch;

  /// No description provided for @libraryGroup.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get libraryGroup;

  /// No description provided for @libraryGroupNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get libraryGroupNone;

  /// No description provided for @libraryGroupType.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get libraryGroupType;

  /// No description provided for @libraryGroupSite.
  ///
  /// In en, this message translates to:
  /// **'Site'**
  String get libraryGroupSite;

  /// No description provided for @libraryGroupPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Playlist'**
  String get libraryGroupPlaylist;

  /// No description provided for @libraryFolders.
  ///
  /// In en, this message translates to:
  /// **'Folders'**
  String get libraryFolders;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @settingsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Tune how Linky finds and saves media.'**
  String get settingsSubtitle;

  /// No description provided for @settingsAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsAppearance;

  /// No description provided for @settingsNavigation.
  ///
  /// In en, this message translates to:
  /// **'Navigation'**
  String get settingsNavigation;

  /// No description provided for @settingsSecurity.
  ///
  /// In en, this message translates to:
  /// **'Security'**
  String get settingsSecurity;

  /// No description provided for @settingsBrowser.
  ///
  /// In en, this message translates to:
  /// **'Browser'**
  String get settingsBrowser;

  /// No description provided for @settingsDownloads.
  ///
  /// In en, this message translates to:
  /// **'Downloads'**
  String get settingsDownloads;

  /// No description provided for @settingsAutomation.
  ///
  /// In en, this message translates to:
  /// **'Automation'**
  String get settingsAutomation;

  /// No description provided for @settingsPostProcessing.
  ///
  /// In en, this message translates to:
  /// **'Post-processing'**
  String get settingsPostProcessing;

  /// No description provided for @settingsDetection.
  ///
  /// In en, this message translates to:
  /// **'Detection'**
  String get settingsDetection;

  /// No description provided for @settingsSupportedSites.
  ///
  /// In en, this message translates to:
  /// **'Supported sites'**
  String get settingsSupportedSites;

  /// No description provided for @settingsSuggestions.
  ///
  /// In en, this message translates to:
  /// **'Suggestions'**
  String get settingsSuggestions;

  /// No description provided for @settingsAdBlock.
  ///
  /// In en, this message translates to:
  /// **'Ad blocker'**
  String get settingsAdBlock;

  /// No description provided for @settingsProxyDns.
  ///
  /// In en, this message translates to:
  /// **'Proxy & DNS'**
  String get settingsProxyDns;

  /// No description provided for @settingsBackup.
  ///
  /// In en, this message translates to:
  /// **'Backup'**
  String get settingsBackup;

  /// No description provided for @settingsPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy'**
  String get settingsPrivacy;

  /// No description provided for @settingsUpdates.
  ///
  /// In en, this message translates to:
  /// **'Updates'**
  String get settingsUpdates;

  /// No description provided for @settingsTheme.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get settingsTheme;

  /// No description provided for @settingsLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get settingsLight;

  /// No description provided for @settingsDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get settingsDark;

  /// No description provided for @settingsSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get settingsSystem;

  /// No description provided for @settingsAccent.
  ///
  /// In en, this message translates to:
  /// **'Accent color'**
  String get settingsAccent;

  /// No description provided for @navShowDownloads.
  ///
  /// In en, this message translates to:
  /// **'Show Downloads tab'**
  String get navShowDownloads;

  /// No description provided for @navShowLibrary.
  ///
  /// In en, this message translates to:
  /// **'Show Library tab'**
  String get navShowLibrary;

  /// No description provided for @navShowSettings.
  ///
  /// In en, this message translates to:
  /// **'Show Settings tab'**
  String get navShowSettings;

  /// No description provided for @navHideShort.
  ///
  /// In en, this message translates to:
  /// **'Hide it to keep the bar shorter'**
  String get navHideShort;

  /// No description provided for @navHomeAlways.
  ///
  /// In en, this message translates to:
  /// **'Home always stays visible'**
  String get navHomeAlways;

  /// No description provided for @securityFingerprint.
  ///
  /// In en, this message translates to:
  /// **'Fingerprint lock'**
  String get securityFingerprint;

  /// No description provided for @securityLibrary.
  ///
  /// In en, this message translates to:
  /// **'Library lock'**
  String get securityLibrary;

  /// No description provided for @browserSearchEngine.
  ///
  /// In en, this message translates to:
  /// **'Search engine'**
  String get browserSearchEngine;

  /// No description provided for @browserOnlyPlaying.
  ///
  /// In en, this message translates to:
  /// **'Only show the playing video'**
  String get browserOnlyPlaying;

  /// No description provided for @browserFilterJunk.
  ///
  /// In en, this message translates to:
  /// **'Filter junk media'**
  String get browserFilterJunk;

  /// No description provided for @browserRedirects.
  ///
  /// In en, this message translates to:
  /// **'Ask before cross-site redirects'**
  String get browserRedirects;

  /// No description provided for @browserPopups.
  ///
  /// In en, this message translates to:
  /// **'Block pop-ups and redirect ads'**
  String get browserPopups;

  /// No description provided for @browserCopiedLinks.
  ///
  /// In en, this message translates to:
  /// **'Offer copied links'**
  String get browserCopiedLinks;

  /// No description provided for @browserDesktopMode.
  ///
  /// In en, this message translates to:
  /// **'Desktop mode for new tabs'**
  String get browserDesktopMode;

  /// No description provided for @downloadsActivePreset.
  ///
  /// In en, this message translates to:
  /// **'Active preset'**
  String get downloadsActivePreset;

  /// No description provided for @downloadsSiteRules.
  ///
  /// In en, this message translates to:
  /// **'Site rules'**
  String get downloadsSiteRules;

  /// No description provided for @downloadsSaveLocation.
  ///
  /// In en, this message translates to:
  /// **'Save location'**
  String get downloadsSaveLocation;

  /// No description provided for @downloadsParallel.
  ///
  /// In en, this message translates to:
  /// **'Parallel downloads'**
  String get downloadsParallel;

  /// No description provided for @downloadsConnections.
  ///
  /// In en, this message translates to:
  /// **'Parallel connections'**
  String get downloadsConnections;

  /// No description provided for @downloadsAutoFolders.
  ///
  /// In en, this message translates to:
  /// **'Auto folders'**
  String get downloadsAutoFolders;

  /// No description provided for @downloadsFormatSorting.
  ///
  /// In en, this message translates to:
  /// **'Format sorting'**
  String get downloadsFormatSorting;

  /// No description provided for @downloadsPublicCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy to public Downloads'**
  String get downloadsPublicCopy;

  /// No description provided for @downloadsOpenFolder.
  ///
  /// In en, this message translates to:
  /// **'Open downloads folder'**
  String get downloadsOpenFolder;

  /// No description provided for @downloadsClearTemp.
  ///
  /// In en, this message translates to:
  /// **'Clear temporary files'**
  String get downloadsClearTemp;

  /// No description provided for @downloadsMoveExisting.
  ///
  /// In en, this message translates to:
  /// **'Move existing downloads'**
  String get downloadsMoveExisting;

  /// No description provided for @engineExtractor.
  ///
  /// In en, this message translates to:
  /// **'Extractor engine'**
  String get engineExtractor;

  /// No description provided for @engineStatus.
  ///
  /// In en, this message translates to:
  /// **'Engine status'**
  String get engineStatus;

  /// No description provided for @engineUpdateChannel.
  ///
  /// In en, this message translates to:
  /// **'Update channel'**
  String get engineUpdateChannel;

  /// No description provided for @engineAutoCheck.
  ///
  /// In en, this message translates to:
  /// **'Auto-check for updates'**
  String get engineAutoCheck;

  /// No description provided for @automationObservers.
  ///
  /// In en, this message translates to:
  /// **'Observers'**
  String get automationObservers;

  /// No description provided for @automationCloud.
  ///
  /// In en, this message translates to:
  /// **'Cloud upload'**
  String get automationCloud;

  /// No description provided for @automationUpload.
  ///
  /// In en, this message translates to:
  /// **'Upload completed downloads'**
  String get automationUpload;

  /// No description provided for @postRemux.
  ///
  /// In en, this message translates to:
  /// **'Remux videos to MP4'**
  String get postRemux;

  /// No description provided for @postFastStart.
  ///
  /// In en, this message translates to:
  /// **'Fast-start MP4 files'**
  String get postFastStart;

  /// No description provided for @postSponsorBlock.
  ///
  /// In en, this message translates to:
  /// **'SponsorBlock skip in player'**
  String get postSponsorBlock;

  /// No description provided for @postEmbedTags.
  ///
  /// In en, this message translates to:
  /// **'Embed audio tags and cover art'**
  String get postEmbedTags;

  /// No description provided for @postRepair.
  ///
  /// In en, this message translates to:
  /// **'Repair FLV and stream containers'**
  String get postRepair;

  /// No description provided for @postAudioOnly.
  ///
  /// In en, this message translates to:
  /// **'Save audio only (M4A)'**
  String get postAudioOnly;

  /// No description provided for @detectVideos.
  ///
  /// In en, this message translates to:
  /// **'Detect videos'**
  String get detectVideos;

  /// No description provided for @detectImages.
  ///
  /// In en, this message translates to:
  /// **'Detect images'**
  String get detectImages;

  /// No description provided for @detectAudio.
  ///
  /// In en, this message translates to:
  /// **'Detect audio'**
  String get detectAudio;

  /// No description provided for @detectDocuments.
  ///
  /// In en, this message translates to:
  /// **'Detect documents'**
  String get detectDocuments;

  /// No description provided for @detectIgnoreSmall.
  ///
  /// In en, this message translates to:
  /// **'Ignore small media'**
  String get detectIgnoreSmall;

  /// No description provided for @detectGalleryMin.
  ///
  /// In en, this message translates to:
  /// **'Gallery minimum resolution'**
  String get detectGalleryMin;

  /// No description provided for @detectGalleryCap.
  ///
  /// In en, this message translates to:
  /// **'Gallery image cap'**
  String get detectGalleryCap;

  /// No description provided for @sitesOnlySupported.
  ///
  /// In en, this message translates to:
  /// **'Only use the supported sites list'**
  String get sitesOnlySupported;

  /// No description provided for @sitesRemoteList.
  ///
  /// In en, this message translates to:
  /// **'Remote list URL'**
  String get sitesRemoteList;

  /// No description provided for @sitesUpdateList.
  ///
  /// In en, this message translates to:
  /// **'Update remote list'**
  String get sitesUpdateList;

  /// No description provided for @suggestionsRemote.
  ///
  /// In en, this message translates to:
  /// **'Remote suggestions URL'**
  String get suggestionsRemote;

  /// No description provided for @suggestionsUpdate.
  ///
  /// In en, this message translates to:
  /// **'Update suggestions'**
  String get suggestionsUpdate;

  /// No description provided for @backupExport.
  ///
  /// In en, this message translates to:
  /// **'Export backup'**
  String get backupExport;

  /// No description provided for @backupRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore backup'**
  String get backupRestore;

  /// No description provided for @privacyIncognito.
  ///
  /// In en, this message translates to:
  /// **'Incognito mode'**
  String get privacyIncognito;

  /// No description provided for @privacyClearArchive.
  ///
  /// In en, this message translates to:
  /// **'Clear download archive'**
  String get privacyClearArchive;

  /// No description provided for @privacyCookies.
  ///
  /// In en, this message translates to:
  /// **'Cookies'**
  String get privacyCookies;

  /// No description provided for @privacyFailedLinks.
  ///
  /// In en, this message translates to:
  /// **'Failed links'**
  String get privacyFailedLinks;

  /// No description provided for @privacyDetectionLogs.
  ///
  /// In en, this message translates to:
  /// **'Detection logs'**
  String get privacyDetectionLogs;

  /// No description provided for @updatesCheck.
  ///
  /// In en, this message translates to:
  /// **'Check for updates'**
  String get updatesCheck;

  /// No description provided for @downloadsQueueTools.
  ///
  /// In en, this message translates to:
  /// **'Queue tools'**
  String get downloadsQueueTools;

  /// No description provided for @downloadsMove.
  ///
  /// In en, this message translates to:
  /// **'Move downloads'**
  String get downloadsMove;

  /// No description provided for @downloadsExportQueue.
  ///
  /// In en, this message translates to:
  /// **'Export queue'**
  String get downloadsExportQueue;

  /// No description provided for @downloadsCopyHistory.
  ///
  /// In en, this message translates to:
  /// **'Copy download history'**
  String get downloadsCopyHistory;

  /// No description provided for @downloadsImportQueue.
  ///
  /// In en, this message translates to:
  /// **'Import queue'**
  String get downloadsImportQueue;

  /// No description provided for @downloadsImportHistory.
  ///
  /// In en, this message translates to:
  /// **'Import download history'**
  String get downloadsImportHistory;

  /// No description provided for @downloadsClearTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear finished downloads?'**
  String get downloadsClearTitle;

  /// No description provided for @downloadsClearMessage.
  ///
  /// In en, this message translates to:
  /// **'Completed and failed entries will be removed from this list. Saved files are not deleted.'**
  String get downloadsClearMessage;

  /// No description provided for @downloadsClearConfirm.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get downloadsClearConfirm;

  /// No description provided for @commonCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get commonCancel;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'es'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'es':
      return AppLocalizationsEs();
  }

  throw FlutterError(
      'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
      'an issue with the localizations generation tool. Please file an issue '
      'on GitHub with a reproducible sample app and the gen-l10n configuration '
      'that was used.');
}
