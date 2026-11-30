import 'dart:async';

import 'package:hugeicons/hugeicons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_selector/file_selector.dart';

import '../../services/adblock_service.dart';
import '../../services/app_update_service.dart';
import '../../services/backup_service.dart';
import '../../services/device_media_channel.dart';
import '../../services/download_archive_service.dart';
import '../../services/download_service.dart';
import '../../services/export_service.dart';
import '../../services/preset_service.dart';
import '../../services/platform_extractor.dart';
import '../../services/proxy_service.dart';
import '../../services/secure_dns_service.dart';
import '../../services/settings_service.dart';
import '../../services/storage_service.dart';
import '../../services/suggestions_service.dart';
import '../../services/youtube_token_service.dart';
import '../../l10n/app_localizations.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_ui.dart';
import '../detection_logs/detection_logs_screen.dart';
import 'cookies_screen.dart';
import 'engine_screen.dart';
import 'failed_scans_screen.dart';
import 'observers_screen.dart';
import 'site_rules_screen.dart';
import 'vpn_settings_section.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _settings = SettingsService.instance;

  @override
  void initState() {
    super.initState();
    _settings.addListener(_refresh);
    AdBlockService.instance.addListener(_refresh);
    PresetService.instance.addListener(_refresh);
  }

  @override
  void dispose() {
    _settings.removeListener(_refresh);
    AdBlockService.instance.removeListener(_refresh);
    PresetService.instance.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _addProxy() async {
    final controller = TextEditingController();
    final value = await _promptText(
      title: 'Add proxy',
      hint: 'http://host:port or socks5://host:port',
      controller: controller,
      confirm: 'Add',
    );
    if (value == null || value.isEmpty) return;
    final chain = [..._settings.proxyChain, ProxyService.normalise(value)];
    await _settings.setProxyChain(chain);
    await ProxyService.instance.applyWebView();
    if (mounted) setState(() {});
  }

  Future<void> _removeProxy(String value) async {
    final chain = [..._settings.proxyChain]..remove(value);
    await _settings.setProxyChain(chain);
    await ProxyService.instance.applyWebView();
    if (mounted) setState(() {});
  }

  Future<void> _moveProxy(int index, int delta) async {
    final chain = [..._settings.proxyChain];
    final target = index + delta;
    if (target < 0 || target >= chain.length) return;
    final value = chain.removeAt(index);
    chain.insert(target, value);
    await _settings.setProxyChain(chain);
    await ProxyService.instance.applyWebView();
    if (mounted) setState(() {});
  }

  Future<void> _editSecureDnsCustom() async {
    final value = await _promptText(
      title: 'Custom DNS endpoint',
      hint: 'https://dns.example.com/dns-query or tls://1.1.1.1',
      controller: TextEditingController(text: _settings.secureDnsCustom),
    );
    if (value == null) return;
    await _settings.setSecureDnsCustom(value);
  }

  void _openCookies() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const CookiesScreen()),
    );
  }

  void _openObservers() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const ObserversScreen()),
    );
  }

  Future<void> _editYoutubePoToken() async {
    final value = await _promptText(
      title: 'YouTube PO token',
      hint: 'web+https+...',
      helper: 'Stored only on this device and excluded from backups.',
      controller: TextEditingController(text: _settings.youtubePoToken),
    );
    if (value == null) return;
    await _settings.setYoutubePoToken(value);
    await _syncYoutubeAuth();
  }

  Future<void> _editYoutubeVisitorData() async {
    final value = await _promptText(
      title: 'YouTube visitor data',
      hint: 'Visitor data string',
      helper: 'Stored only on this device and excluded from backups.',
      controller: TextEditingController(text: _settings.youtubeVisitorData),
    );
    if (value == null) return;
    await _settings.setYoutubeVisitorData(value);
    await _syncYoutubeAuth();
  }

  Future<void> _syncYoutubeAuth() async {
    try {
      await PlatformExtractor().setYoutubeAuth(
        poToken: _settings.youtubePoToken,
        visitorData: _settings.youtubeVisitorData,
      );
    } catch (_) {}
  }

  Future<void> _generateYoutubeAuth() async {
    _toast('Generating YouTube session…');
    final result = await YoutubeTokenService.instance.generate();
    if (!mounted) return;
    if (result == null) {
      _toast('Could not generate a YouTube session. Try again later.');
      return;
    }
    await _settings.setYoutubeVisitorData(result.visitorData);
    final token = result.poToken;
    if (token != null && token.isNotEmpty) {
      await _settings.setYoutubePoToken(token);
    }
    await _syncYoutubeAuth();
    if (!mounted) return;
    _toast(
      token == null || token.isEmpty
          ? 'Visitor data refreshed. PO token generation is unavailable.'
          : 'YouTube PO token and visitor data refreshed.',
    );
  }

  Future<void> _editWebDavUrl() async {
    final value = await _promptText(
      title: 'WebDAV server URL',
      hint: 'https://example.com/remote.php/dav/files/user/',
      controller: TextEditingController(text: _settings.webDavUrl),
      helper: 'Nexus/Nextcloud: use the WebDAV URL for your files.',
    );
    if (value != null) await _settings.setWebDavUrl(value);
  }

  Future<void> _editWebDavUsername() async {
    final value = await _promptText(
      title: 'WebDAV username',
      hint: 'username',
      controller: TextEditingController(text: _settings.webDavUsername),
    );
    if (value != null) await _settings.setWebDavUsername(value);
  }

  Future<void> _editWebDavPassword() async {
    final value = await _promptText(
      title: 'WebDAV password',
      hint: 'App password',
      controller: TextEditingController(text: _settings.webDavPassword),
      helper: 'Stored only on this device and excluded from backups.',
      obscure: true,
    );
    if (value != null) await _settings.setWebDavPassword(value);
  }

  Future<void> _editWebDavFolder() async {
    final value = await _promptText(
      title: 'Remote folder',
      hint: 'Linky',
      controller: TextEditingController(text: _settings.webDavFolder),
      helper: 'Created inside the server URL. Subfolders are allowed.',
    );
    if (value != null) await _settings.setWebDavFolder(value);
  }

  Future<void> _editCustomHome() async {
    final value = await _promptText(
      title: 'Custom home page',
      hint: 'https://example.com/',
      controller: TextEditingController(text: _settings.customHomeUrl),
    );
    if (value == null) return;
    await _settings.setCustomHomeUrl(value);
  }

  Future<void> _editCustomSearch() async {
    final value = await _promptText(
      title: 'Custom search URL',
      hint: 'https://example.com/search?q={query}',
      helper: 'Use {query} where the search text goes.',
      controller: TextEditingController(text: _settings.customSearchUrl),
    );
    if (value == null) return;
    await _settings.setCustomSearchUrl(value);
  }

  Future<void> _editSupportedSitesUrl() async {
    final value = await _promptText(
      title: 'Remote supported sites list',
      hint: 'https://example.com/linky-sites.json',
      helper: 'JSON array of hosts or an object with a "sites" key.',
      controller: TextEditingController(text: _settings.supportedSitesUrl),
    );
    if (value != null) await _settings.setSupportedSitesUrl(value);
  }

  Future<void> _openDownloadsFolder() async {
    final opened = await StorageService.instance.openFolder();
    if (!mounted) return;
    _toast(opened
        ? 'Opening the downloads folder.'
        : 'No file manager could open the downloads folder.');
  }

  Future<void> _clearArchive() async {
    final confirmed = await _confirmAction(
      title: 'Clear download archive?',
      message:
          'Links and file hashes will be forgotten, so previously downloaded media can be queued again.',
      confirm: 'Clear',
    );
    if (confirmed != true) return;
    await DownloadArchiveService.instance.clear();
    if (!mounted) return;
    _toast('Download archive cleared.');
  }

  Future<void> _pickPreset() async {
    final selected = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Active download preset'),
        children: [
          for (final preset in PresetService.instance.presets)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(preset.id),
              child: Row(
                children: [
                  Expanded(child: Text(preset.name)),
                  if (PresetService.instance.activeId == preset.id)
                    const Icon(Icons.check_rounded),
                ],
              ),
            ),
        ],
      ),
    );
    if (selected != null) await PresetService.instance.setActive(selected);
  }

  void _openEngine() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const EngineScreen()),
    );
  }

  Future<void> _exportBackup() async {
    try {
      final data = await BackupService.instance.buildBackup();
      final now = DateTime.now();
      final stamp = '${now.year}'
          '${now.month.toString().padLeft(2, '0')}'
          '${now.day.toString().padLeft(2, '0')}';
      final saved = await ExportService.instance.saveText(
        name: 'linky-backup-$stamp.json',
        text: data,
      );
      if (!mounted) return;
      _toast(
        saved == null
            ? 'Could not save the backup.'
            : 'Backup saved to $saved.',
      );
    } catch (error) {
      if (!mounted) return;
      _toast('Could not export the backup: $error');
    }
  }

  Future<void> _importBackup() async {
    final confirmed = await _confirmAction(
      title: 'Restore a backup?',
      message: 'Settings, history, bookmarks, folders, queued downloads, '
          'presets, site rules, observers and the download archive '
          'will be merged into this install.',
      confirm: 'Restore',
    );
    if (confirmed != true) return;
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(label: 'JSON backup', extensions: ['json']),
        ],
      );
      if (file == null) return;
      final raw = await file.readAsString();
      final result = await BackupService.instance.restoreBackup(raw);
      if (!mounted) return;
      _toast(
        'Restored ${result.total} item(s): '
        '${result.history} history, ${result.bookmarks} bookmarks, '
        '${result.folders} folders, ${result.queued} queued, '
        '${result.presets} presets, ${result.siteRules} site rules, '
        '${result.observers} observers, ${result.archive} archived.',
      );
    } catch (error) {
      if (!mounted) return;
      _toast('Could not restore the backup: $error');
    }
  }

  Future<void> _checkForUpdates() async {
    final l10n = AppLocalizations.of(context);
    final info = await AppUpdateService.instance.check();
    if (!mounted) return;
    if (info == null) {
      _toast(l10n.updateCheckFailed);
      return;
    }
    if (!info.available) {
      _toast(l10n.upToDate(info.currentVersion));
      return;
    }
    final open = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.updateAvailableTitle(info.latestVersion)),
        content: Text(
          info.notes.trim().isEmpty
              ? 'A newer release is available on GitHub.'
              : info.notes.trim(),
          maxLines: 10,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.later),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(info.canInstall ? 'Install update' : l10n.copyLink),
          ),
        ],
      ),
    );
    if (open != true) return;
    if (info.canInstall) {
      await _installUpdate(info);
    } else {
      await Clipboard.setData(ClipboardData(text: info.url));
      if (!mounted) return;
      _toast(l10n.releaseLinkCopied);
    }
  }

  Future<void> _installUpdate(AppUpdateInfo info) async {
    final progress = ValueNotifier<double>(0);
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Downloading update'),
          content: ValueListenableBuilder<double>(
            valueListenable: progress,
            builder: (context, value, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinearProgressIndicator(
                  value: value <= 0 ? null : value,
                ),
                const SizedBox(height: 10),
                Text('${(value * 100).round()}%'),
              ],
            ),
          ),
        ),
      ),
    );
    try {
      final file = await AppUpdateService.instance.downloadApk(
        info,
        onProgress: (value) => progress.value = value,
      );
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      await DeviceMediaChannel().installApk(file.path);
    } catch (error) {
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      _toast('Could not install the update: $error');
    } finally {
      progress.dispose();
    }
  }

  Future<void> _clearTemporaryFiles() async {
    try {
      final bytes = await StorageService.instance.temporaryBytes();
      if (bytes == 0) {
        _toast('No temporary files to clear.');
        return;
      }
      final mb = (bytes / (1024 * 1024)).toStringAsFixed(1);
      final confirmed = await _confirmAction(
        title: 'Clear temporary files?',
        message: 'About $mb MB of caches, partial downloads and leftover '
            'work files will be deleted. Saved media is untouched.',
        confirm: 'Clear $mb MB',
      );
      if (confirmed != true) return;
      final freed = await StorageService.instance.clearTemporaryFiles();
      if (!mounted) return;
      _toast(
        'Freed ${(freed / (1024 * 1024)).toStringAsFixed(1)} MB.',
      );
    } catch (error) {
      if (!mounted) return;
      _toast('Could not clear temporary files: $error');
    }
  }

  Future<void> _moveDownloads() async {
    final confirmed = await _confirmAction(
      title: 'Move existing downloads?',
      message: 'Files saved before the location change will be moved to the '
          'current downloads folder.',
      confirm: 'Move files',
    );
    if (confirmed != true) return;
    try {
      final moved = await StorageService.instance.moveExistingDownloads();
      final target = await StorageService.instance.downloadDirectory();
      await DownloadService.instance.relocateDownloads(target.path);
      if (!mounted) return;
      _toast(moved == 0 ? 'No files needed moving.' : 'Moved $moved file(s).');
    } catch (error) {
      _toast('Could not move downloads: $error');
    }
  }

  Future<void> _editSuggestionListUrl() async {
    final value = await _promptText(
      title: 'Remote suggestions list',
      hint: 'https://example.com/linky-pages.json',
      helper: 'JSON array of URLs or objects with title and url.',
      controller: TextEditingController(text: _settings.suggestionListUrl),
    );
    if (value != null) await _settings.setSuggestionListUrl(value);
  }

  Future<void> _addAdBlockListUrl() async {
    final value = await _promptText(
      title: 'Add ad-block list URL',
      hint: 'https://example.com/ads.txt',
      helper: 'Hosts, domain lists, or JSON arrays are supported.',
      controller: TextEditingController(),
      confirm: 'Add',
    );
    if (value != null && value.isNotEmpty) {
      await AdBlockService.instance.addListUrl(value);
      if (mounted) setState(() {});
    }
  }

  Future<void> _refreshAdBlock() async {
    try {
      final result = await AdBlockService.instance.refresh();
      if (!mounted) return;
      setState(() {});
      final failed = result.failed > 0 ? ' (${result.failed} failed)' : '';
      _toast(
        'Loaded ${result.networkRules} network and '
        '${result.cosmeticRules} cosmetic rules from '
        '${result.lists} list(s)$failed.',
      );
    } catch (error) {
      _toast('Could not update ad-block rules: $error');
    }
  }

  Future<void> _restoreAdBlockLists() async {
    await AdBlockService.instance.restoreRecommendedLists();
    if (mounted) setState(() {});
  }

  String _adBlockListStatus(String url) {
    final service = AdBlockService.instance;
    if (!service.isListCached(url)) return 'Not downloaded';
    final updated = service.lastUpdatedFor(url);
    if (updated == null) return 'Cached';
    return 'Last updated ${_formatAdBlockDate(updated)}';
  }

  String _formatAdBlockDate(DateTime value) {
    final local = value.toLocal();
    final minute = local.minute.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')} $hour:$minute';
  }

  Future<void> _refreshSuggestions() async {
    try {
      final count = await SuggestionsService.instance.refreshRemote();
      if (!mounted) return;
      _toast('Loaded $count suggestion(s).');
    } catch (error) {
      _toast('Could not load suggestions: $error');
    }
  }

  Future<void> _refreshSupportedSites() async {
    try {
      final count = await _settings.refreshSupportedSites();
      if (!mounted) return;
      _toast('Loaded $count supported site(s).');
    } catch (error) {
      _toast('Could not load the list: $error');
    }
  }

  Future<bool?> _confirmAction({
    required String title,
    required String message,
    required String confirm,
  }) =>
      showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(confirm),
            ),
          ],
        ),
      );

  Future<String?> _promptText({
    required String title,
    required String hint,
    required TextEditingController controller,
    String? helper,
    String confirm = 'Save',
    bool obscure = false,
  }) async {
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          keyboardType:
              obscure ? TextInputType.visiblePassword : TextInputType.url,
          obscureText: obscure,
          autofocus: true,
          decoration: InputDecoration(
            hintText: hint,
            helperText: helper,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: Text(confirm),
          ),
        ],
      ),
    );
    return value;
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  String _sizeLabel(int bytes) {
    if (bytes <= 0) return 'Off';
    if (bytes < 1024 * 1024) return '${bytes ~/ 1024} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          key: const PageStorageKey('settings-scroll'),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
          children: [
            Text(l10n.settingsTitle,
                style: AppText.display(30, color: palette.foreground)),
            const SizedBox(height: 2),
            Text(l10n.settingsSubtitle,
                style: AppText.body(13, color: palette.mutedForeground)),
            const SizedBox(height: 22),
            _Group(
              title: l10n.settingsAppearance,
              children: [
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l10n.settingsTheme,
                          style: AppText.body(14, weight: FontWeight.w700)),
                      const SizedBox(height: 10),
                      PillSegment<ThemeMode>(
                        value: _settings.themeMode,
                        onChanged: (mode) => _settings.setThemeMode(mode),
                        options: [
                          PillOption(ThemeMode.light, l10n.settingsLight),
                          PillOption(ThemeMode.dark, l10n.settingsDark),
                          PillOption(ThemeMode.system, l10n.settingsSystem),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(l10n.settingsAccent,
                          style: AppText.body(14, weight: FontWeight.w700)),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 18,
                        runSpacing: 14,
                        children: [
                          for (final accent in AppAccent.all)
                            _AccentSwatch(
                              accent: accent,
                              selected: _settings.accentColor == accent.id,
                              onTap: () => _settings.setAccentColor(accent.id),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                _SwitchRow(
                  title: 'Match system accent',
                  subtitle:
                      'Use the closest accent to Android’s system color (12+)',
                  value: _settings.matchSystemAccent,
                  onChanged: _settings.setMatchSystemAccent,
                ),
              ],
            ),
            _Group(
              title: l10n.settingsNavigation,
              children: [
                _SwitchRow(
                  title: l10n.navShowDownloads,
                  subtitle: l10n.navHideShort,
                  value: _settings.showDownloadsTab,
                  onChanged: _settings.setShowDownloadsTab,
                ),
                _SwitchRow(
                  title: l10n.navShowLibrary,
                  subtitle: l10n.navHideShort,
                  value: _settings.showLibraryTab,
                  onChanged: _settings.setShowLibraryTab,
                ),
                _SwitchRow(
                  title: l10n.navShowSettings,
                  subtitle: l10n.navHomeAlways,
                  value: _settings.showSettingsTab,
                  onChanged: _settings.setShowSettingsTab,
                ),
              ],
            ),
            _Group(
              title: AppLocalizations.of(context).language,
              children: [
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppLocalizations.of(context).language,
                              style: AppText.body(14,
                                  weight: FontWeight.w700),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              AppLocalizations.of(context).languageSubtitle,
                              style: AppText.body(12,
                                  color: palette.mutedForeground),
                            ),
                          ],
                        ),
                      ),
                      DropdownButton<String>(
                        value: _settings.language,
                        underline: const SizedBox.shrink(),
                        dropdownColor: palette.card,
                        items: [
                          DropdownMenuItem(
                            value: 'system',
                            child: Text(
                              AppLocalizations.of(context).languageSystem,
                            ),
                          ),
                          DropdownMenuItem(
                            value: 'en',
                            child: Text(
                              AppLocalizations.of(context).languageEnglish,
                            ),
                          ),
                          DropdownMenuItem(
                            value: 'es',
                            child: Text(
                              AppLocalizations.of(context).languageSpanish,
                            ),
                          ),
                        ],
                        onChanged: (value) {
                          if (value != null) _settings.setLanguage(value);
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
            _Group(
              title: l10n.settingsSecurity,
              children: [
                _SwitchRow(
                  title: l10n.securityFingerprint,
                  subtitle:
                      'Ask for your fingerprint or screen lock when opening Comet and after leaving it',
                  value: _settings.appLockEnabled,
                  onChanged: _settings.setAppLockEnabled,
                ),
                _SwitchRow(
                  title: l10n.securityLibrary,
                  subtitle:
                      'Ask for your fingerprint or screen lock before opening the Library',
                  value: _settings.libraryLockEnabled,
                  onChanged: _settings.setLibraryLockEnabled,
                ),
              ],
            ),
            _Group(
              title: l10n.settingsBrowser,
              children: [
                _DropdownRow<String>(
                  title: l10n.browserSearchEngine,
                  subtitle: 'Used for plain-text queries',
                  value: _settings.searchEngine,
                  items: SettingsService.searchEnginePresets
                      .map((engine) => DropdownMenuItem<String>(
                            value: engine,
                            child: Text(
                                SettingsService.searchEngineLabel[engine] ??
                                    engine),
                          ))
                      .toList(growable: false),
                  onChanged: (value) {
                    if (value != null) _settings.setSearchEngine(value);
                  },
                ),
                if (_settings.searchEngine == 'custom') ...[
                  _TapRow(
                    title: 'Custom home page',
                    subtitle: _settings.customHomeUrl.isEmpty
                        ? 'Tap to set the start page address'
                        : _settings.customHomeUrl,
                    onTap: _editCustomHome,
                  ),
                  _TapRow(
                    title: 'Custom search URL',
                    subtitle: _settings.customSearchUrl.isEmpty
                        ? 'Tap to set a URL template with {query}'
                        : _settings.customSearchUrl,
                    onTap: _editCustomSearch,
                  ),
                ],
                _SwitchRow(
                  title: l10n.browserOnlyPlaying,
                  subtitle:
                      'Hide other video items detected while a video plays',
                  value: _settings.onlyPlayingVideo,
                  onChanged: _settings.setOnlyPlayingVideo,
                ),
                _SwitchRow(
                  title: l10n.browserFilterJunk,
                  subtitle: 'Hide icons, thumbnails and small images',
                  value: _settings.filterJunkMedia,
                  onChanged: _settings.setFilterJunkMedia,
                ),
                _SwitchRow(
                  title: l10n.browserRedirects,
                  subtitle: 'Prompt when a page navigates to another site',
                  value: _settings.redirectPromptEnabled,
                  onChanged: _settings.setRedirectPromptEnabled,
                ),
                _SwitchRow(
                  title: l10n.browserPopups,
                  subtitle: 'Stop streaming sites from opening extra windows',
                  value: _settings.blockPopups,
                  onChanged: _settings.setBlockPopups,
                ),
                _SwitchRow(
                  title: l10n.browserCopiedLinks,
                  subtitle: 'Show a Download banner when a link is copied',
                  value: _settings.clipboardPrompt,
                  onChanged: _settings.setClipboardPrompt,
                ),
                _SwitchRow(
                  title: l10n.browserDesktopMode,
                  subtitle: 'Request full websites with a desktop viewport',
                  value: _settings.desktopMode,
                  onChanged: _settings.setDesktopMode,
                ),
              ],
            ),
            _Group(
              title: l10n.settingsDownloads,
              children: [
                _TapRow(
                  title: l10n.downloadsActivePreset,
                  subtitle: PresetService.instance.active.name,
                  onTap: _pickPreset,
                ),
                _TapRow(
                  title: l10n.downloadsSiteRules,
                  subtitle: 'Per-site media filters and folders',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const SiteRulesScreen(),
                    ),
                  ),
                ),
                _DropdownRow<String>(
                  title: l10n.downloadsSaveLocation,
                  subtitle: 'Where completed files are saved',
                  value: _settings.downloadLocation,
                  items: [
                    const DropdownMenuItem(
                        value: 'app', child: Text('App storage')),
                    const DropdownMenuItem(
                        value: 'external', child: Text('Device storage')),
                    if (StorageService.instance.hasSdCard)
                      const DropdownMenuItem(
                          value: 'sd', child: Text('SD card')),
                  ],
                  onChanged: (value) {
                    if (value != null) _settings.setDownloadLocation(value);
                  },
                ),
                _DropdownRow<int>(
                  title: l10n.downloadsParallel,
                  subtitle: 'Files transferring at once',
                  value: _settings.maxSimultaneousDownloads,
                  items: <int>[
                    ...SettingsService.simultaneousDownloadPresets,
                    if (!SettingsService.simultaneousDownloadPresets
                        .contains(_settings.maxSimultaneousDownloads))
                      _settings.maxSimultaneousDownloads,
                  ]
                      .map((count) => DropdownMenuItem<int>(
                            value: count,
                            child: Text('$count'),
                          ))
                      .toList(growable: false),
                  onChanged: (value) {
                    if (value != null) {
                      _settings.setMaxSimultaneousDownloads(value);
                    }
                  },
                ),
                _DropdownRow<int>(
                  title: l10n.downloadsConnections,
                  subtitle: 'Chunks used per download',
                  value: _settings.downloadThreadCount,
                  items: <int>[
                    ...SettingsService.downloadThreadPresets,
                    if (!SettingsService.downloadThreadPresets
                        .contains(_settings.downloadThreadCount))
                      _settings.downloadThreadCount,
                  ]
                      .map((count) => DropdownMenuItem<int>(
                            value: count,
                            child: Text('$count'),
                          ))
                      .toList(growable: false),
                  onChanged: (value) {
                    if (value != null) _settings.setDownloadThreadCount(value);
                  },
                ),
                _DropdownRow<String>(
                  title: l10n.downloadsAutoFolders,
                  subtitle: 'Organise new files by site and/or type',
                  value: _settings.autoFolderMode,
                  items: const [
                    DropdownMenuItem(value: 'off', child: Text('Off')),
                    DropdownMenuItem(value: 'site', child: Text('Site')),
                    DropdownMenuItem(value: 'type', child: Text('Type')),
                    DropdownMenuItem(
                      value: 'site-type',
                      child: Text('Site / type'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) _settings.setAutoFolderMode(value);
                  },
                ),
                _DropdownRow<String>(
                  title: l10n.downloadsFormatSorting,
                  subtitle: 'Default order for quality options',
                  value: _settings.formatSort,
                  items: const [
                    DropdownMenuItem(value: 'quality', child: Text('Quality')),
                    DropdownMenuItem(value: 'size', child: Text('Size')),
                    DropdownMenuItem(value: 'title', child: Text('Title')),
                  ],
                  onChanged: (value) {
                    if (value != null) _settings.setFormatSort(value);
                  },
                ),
                _SwitchRow(
                  title: l10n.downloadsPublicCopy,
                  subtitle: 'Also place a copy in the system Downloads folder',
                  value: _settings.copyToPublicDownloads,
                  onChanged: _settings.setCopyToPublicDownloads,
                ),
                _TapRow(
                  title: l10n.downloadsOpenFolder,
                  subtitle: 'Browse saved files with a file manager',
                  onTap: _openDownloadsFolder,
                ),
                _TapRow(
                  title: l10n.downloadsClearTemp,
                  subtitle: 'Remove caches, partial downloads and leftovers',
                  onTap: _clearTemporaryFiles,
                ),
                _TapRow(
                  title: l10n.downloadsMoveExisting,
                  subtitle: 'Move saved files to the current location',
                  onTap: _moveDownloads,
                ),
              ],
            ),
            _Group(
              title: l10n.engineExtractor,
              children: [
                _TapRow(
                  title: l10n.engineStatus,
                  subtitle: 'yt-dlp, EJS and QuickJS versions',
                  onTap: _openEngine,
                ),
                _DropdownRow<String>(
                  title: l10n.engineUpdateChannel,
                  subtitle: 'Stable is safer; nightly gets fixes sooner',
                  value: _settings.engineChannel,
                  items: const [
                    DropdownMenuItem(value: 'stable', child: Text('Stable')),
                    DropdownMenuItem(value: 'nightly', child: Text('Nightly')),
                  ],
                  onChanged: (value) {
                    if (value != null) _settings.setEngineChannel(value);
                  },
                ),
                _DropdownRow<String>(
                  title: l10n.engineAutoCheck,
                  subtitle: 'Check for a newer engine in the background',
                  value: _settings.engineAutoCheck,
                  items: const [
                    DropdownMenuItem(value: 'off', child: Text('Off')),
                    DropdownMenuItem(value: 'daily', child: Text('Daily')),
                    DropdownMenuItem(value: 'weekly', child: Text('Weekly')),
                  ],
                  onChanged: (value) {
                    if (value != null) _settings.setEngineAutoCheck(value);
                  },
                ),
                _TapRow(
                  title: 'Generate YouTube session',
                  subtitle: 'Fetch visitor data and try to mint a PO token',
                  onTap: _generateYoutubeAuth,
                ),
                _TapRow(
                  title: 'YouTube PO token',
                  subtitle: _settings.youtubePoToken.isEmpty
                      ? 'Not set'
                      : 'Configured',
                  onTap: _editYoutubePoToken,
                ),
                _TapRow(
                  title: 'YouTube visitor data',
                  subtitle: _settings.youtubeVisitorData.isEmpty
                      ? 'Not set'
                      : 'Configured',
                  onTap: _editYoutubeVisitorData,
                ),
              ],
            ),
            _Group(
              title: l10n.settingsAutomation,
              children: [
                _TapRow(
                  title: l10n.automationObservers,
                  subtitle: 'Auto-download new playlist and channel items',
                  onTap: _openObservers,
                ),
              ],
            ),
            _Group(
              title: l10n.automationCloud,
              children: [
                _SwitchRow(
                  title: l10n.automationUpload,
                  subtitle:
                      'Send finished files to a WebDAV or Nextcloud server',
                  value: _settings.webDavEnabled,
                  onChanged: _settings.setWebDavEnabled,
                ),
                _TapRow(
                  title: 'Server URL',
                  subtitle: _settings.webDavUrl.isEmpty
                      ? 'Not set'
                      : _settings.webDavUrl,
                  onTap: _editWebDavUrl,
                ),
                _TapRow(
                  title: 'Username',
                  subtitle: _settings.webDavUsername.isEmpty
                      ? 'Not set'
                      : _settings.webDavUsername,
                  onTap: _editWebDavUsername,
                ),
                _TapRow(
                  title: 'Password',
                  subtitle:
                      _settings.webDavPassword.isEmpty ? 'Not set' : '••••••••',
                  onTap: _editWebDavPassword,
                ),
                _TapRow(
                  title: 'Remote folder',
                  subtitle: _settings.webDavFolder,
                  onTap: _editWebDavFolder,
                ),
              ],
            ),
            _Group(
              title: l10n.settingsPostProcessing,
              children: [
                _SwitchRow(
                  title: l10n.postRemux,
                  subtitle: 'Copy tracks into MP4 without re-encoding',
                  value: _settings.remuxDownloads,
                  onChanged: _settings.setRemuxDownloads,
                ),
                _SwitchRow(
                  title: l10n.postFastStart,
                  subtitle: 'Move the MP4 index to the start',
                  value: _settings.fastStartDownloads,
                  onChanged: _settings.setFastStartDownloads,
                ),
                _SwitchRow(
                  title: l10n.postSponsorBlock,
                  subtitle: 'Skip sponsor, intro and outro segments',
                  value: _settings.sponsorBlockEnabled,
                  onChanged: _settings.setSponsorBlockEnabled,
                ),
                _SwitchRow(
                  title: l10n.postEmbedTags,
                  subtitle:
                      'Write title, uploader and artwork into audio files',
                  value: _settings.embedMediaTags,
                  onChanged: _settings.setEmbedMediaTags,
                ),
                _SwitchRow(
                  title: l10n.postRepair,
                  subtitle: 'Try to remux FLV, TS and similar files',
                  value: _settings.repairStreams,
                  onChanged: _settings.setRepairStreams,
                ),
                _SwitchRow(
                  title: l10n.postAudioOnly,
                  subtitle: 'Extract the audio track from videos',
                  value: _settings.audioOnlyDownloads,
                  onChanged: _settings.setAudioOnlyDownloads,
                ),
              ],
            ),
            _Group(
              title: l10n.settingsDetection,
              children: [
                _SwitchRow(
                  title: l10n.detectVideos,
                  subtitle: 'Include video and streaming media',
                  value: _settings.detectVideos,
                  onChanged: _settings.setDetectVideos,
                ),
                _SwitchRow(
                  title: l10n.detectImages,
                  subtitle: 'Include image files and thumbnails',
                  value: _settings.detectImages,
                  onChanged: _settings.setDetectImages,
                ),
                _SwitchRow(
                  title: l10n.detectAudio,
                  subtitle: 'Include music and audio-only files',
                  value: _settings.detectAudio,
                  onChanged: _settings.setDetectAudio,
                ),
                _SwitchRow(
                  title: l10n.detectDocuments,
                  subtitle: 'Include PDFs, office files and text',
                  value: _settings.detectDocuments,
                  onChanged: _settings.setDetectDocuments,
                ),
                _DropdownRow<int>(
                  title: l10n.detectIgnoreSmall,
                  subtitle:
                      'Skip media smaller than ${_sizeLabel(_settings.minMediaSizeBytes)}',
                  value: _settings.minMediaSizeBytes,
                  items: <int>[
                    ...SettingsService.minMediaSizePresets,
                    if (!SettingsService.minMediaSizePresets
                        .contains(_settings.minMediaSizeBytes))
                      _settings.minMediaSizeBytes,
                  ]
                      .map((bytes) => DropdownMenuItem<int>(
                            value: bytes,
                            child: Text(_sizeLabel(bytes)),
                          ))
                      .toList(growable: false),
                  onChanged: (value) {
                    if (value != null) _settings.setMinMediaSizeBytes(value);
                  },
                ),
                _DropdownRow<int>(
                  title: l10n.detectGalleryMin,
                  subtitle: 'Skip gallery images below this short edge',
                  value: _settings.galleryMinShortSide,
                  items: const [0, 480, 720, 1080, 1440]
                      .map((pixels) => DropdownMenuItem<int>(
                            value: pixels,
                            child: Text(
                              pixels == 0 ? 'Off' : '${pixels}px',
                            ),
                          ))
                      .toList(growable: false),
                  onChanged: (value) {
                    if (value != null) {
                      _settings.setGalleryMinShortSide(value);
                    }
                  },
                ),
                _DropdownRow<int>(
                  title: l10n.detectGalleryCap,
                  subtitle: 'Limit how many images one scan can return',
                  value: _settings.galleryMaxItems,
                  items: const [0, 25, 50, 100, 200]
                      .map((count) => DropdownMenuItem<int>(
                            value: count,
                            child: Text(
                              count == 0 ? 'Unlimited' : '$count images',
                            ),
                          ))
                      .toList(growable: false),
                  onChanged: (value) {
                    if (value != null) _settings.setGalleryMaxItems(value);
                  },
                ),
              ],
            ),
            _Group(
              title: l10n.settingsSupportedSites,
              children: [
                _SwitchRow(
                  title: l10n.sitesOnlySupported,
                  subtitle: 'Skip extraction for pages outside the list',
                  value: _settings.onlySupportedSites,
                  onChanged: _settings.setOnlySupportedSites,
                ),
                _TapRow(
                  title: l10n.sitesRemoteList,
                  subtitle: _settings.supportedSitesUrl.isEmpty
                      ? 'None · ${SettingsService.defaultSupportedHosts.length} built-in sites'
                      : _settings.supportedSitesUrl,
                  onTap: _editSupportedSitesUrl,
                ),
                _TapRow(
                  title: l10n.sitesUpdateList,
                  subtitle:
                      '${_settings.remoteSupportedHosts.length} host(s) loaded',
                  enabled: _settings.supportedSitesUrl.isNotEmpty,
                  onTap: _settings.supportedSitesUrl.isEmpty
                      ? null
                      : _refreshSupportedSites,
                ),
              ],
            ),
            _Group(
              title: l10n.settingsSuggestions,
              children: [
                _TapRow(
                  title: l10n.suggestionsRemote,
                  subtitle: _settings.suggestionListUrl.isEmpty
                      ? 'None · using history and bookmarks'
                      : _settings.suggestionListUrl,
                  onTap: _editSuggestionListUrl,
                ),
                _TapRow(
                  title: l10n.suggestionsUpdate,
                  subtitle: 'Load page suggestions from the remote list',
                  enabled: _settings.suggestionListUrl.isNotEmpty,
                  onTap: _settings.suggestionListUrl.isEmpty
                      ? null
                      : _refreshSuggestions,
                ),
              ],
            ),
            _Group(
              title: l10n.settingsAdBlock,
              children: [
                _SwitchRow(
                  title: 'Enable ad blocker',
                  subtitle: AdBlockService.instance.isRefreshing
                      ? 'Updating filters…'
                      : '${AdBlockService.instance.networkRuleCount} network · '
                          '${AdBlockService.instance.cosmeticRuleCount} cosmetic rules',
                  value: _settings.adBlockEnabled,
                  onChanged: (value) async {
                    await _settings.setAdBlockEnabled(value);
                    if (value) {
                      await AdBlockService.instance.ensureLoaded();
                    }
                  },
                ),
                _SwitchRow(
                  title: 'OISD Privacy',
                  subtitle: 'Built-in list · available offline',
                  value: _settings.adBlockBuiltInEnabled,
                  onChanged: AdBlockService.instance.setBuiltInEnabled,
                ),
                for (final listUrl in _settings.adBlockListUrls)
                  _AdBlockListRow(
                    title: AdBlockService.instance.listLabel(listUrl),
                    subtitle: listUrl,
                    status: _adBlockListStatus(listUrl),
                    value: _settings.isAdBlockListEnabled(listUrl),
                    onChanged: (value) =>
                        AdBlockService.instance.setListEnabled(listUrl, value),
                    onDelete: () async {
                      final confirmed = await _confirmAction(
                        title: 'Remove rule list?',
                        message: 'This list will no longer block ads in the '
                            'Comet browser.',
                        confirm: 'Remove',
                      );
                      if (confirmed != true) return;
                      await AdBlockService.instance.removeListUrl(listUrl);
                      if (mounted) setState(() {});
                    },
                  ),
                _TapRow(
                  title: 'Add rule list URL',
                  subtitle: 'Bring your own host blocklist',
                  onTap: _addAdBlockListUrl,
                ),
                _TapRow(
                  title: 'Update ad-block lists',
                  subtitle: AdBlockService.instance.lastUpdated == null
                      ? 'Download and cache the selected lists'
                      : 'Last updated ${_formatAdBlockDate(AdBlockService.instance.lastUpdated!)} · '
                          '${AdBlockService.instance.cachedListCount} cached',
                  enabled: _settings.adBlockListUrls.isNotEmpty &&
                      !AdBlockService.instance.isRefreshing,
                  onTap: _settings.adBlockListUrls.isEmpty
                      ? null
                      : _refreshAdBlock,
                ),
                _TapRow(
                  title: 'Restore recommended lists',
                  subtitle:
                      'uBlock Origin, EasyList, EasyPrivacy and anti-malware filters',
                  onTap: _restoreAdBlockLists,
                ),
              ],
            ),
            _Group(
              title: l10n.settingsProxyDns,
              children: [
                _SwitchRow(
                  title: 'Use proxy',
                  subtitle: 'Applies to the browser and HTTP downloads',
                  value: _settings.proxyEnabled,
                  onChanged: (value) async {
                    await _settings.setProxyEnabled(value);
                    await ProxyService.instance.applyWebView();
                  },
                ),
                for (var index = 0;
                    index < _settings.proxyChain.length;
                    index++)
                  _ProxyRow(
                    value: _settings.proxyChain[index],
                    isPrimary: index == 0,
                    index: index,
                    count: _settings.proxyChain.length,
                    onUp: () => _moveProxy(index, -1),
                    onDown: () => _moveProxy(index, 1),
                    onRemove: () => _removeProxy(_settings.proxyChain[index]),
                  ),
                _TapRow(
                  title: 'Add proxy',
                  subtitle: 'HTTP or SOCKS5 with optional auth',
                  onTap: _addProxy,
                ),
                _DropdownRow<String>(
                  title: 'Secure DNS',
                  subtitle: 'Download resolution only',
                  value: _settings.secureDnsMode,
                  items: [
                    for (final entry in SecureDnsService.presetLabels.entries)
                      DropdownMenuItem(
                        value: entry.key,
                        child: Text(entry.value),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) _settings.setSecureDnsMode(value);
                  },
                ),
                if (_settings.secureDnsMode == 'custom')
                  _TapRow(
                    title: 'Custom resolver URL',
                    subtitle: _settings.secureDnsCustom.isEmpty
                        ? 'Not set'
                        : _settings.secureDnsCustom,
                    onTap: _editSecureDnsCustom,
                  ),
              ],
            ),
            const VpnSettingsSection(),
            _Group(
              title: l10n.settingsBackup,
              children: [
                _TapRow(
                  title: l10n.backupExport,
                  subtitle: 'Save settings, history, bookmarks, presets, '
                      'rules, observers and queue',
                  onTap: _exportBackup,
                ),
                _TapRow(
                  title: l10n.backupRestore,
                  subtitle: 'Merge a Linky backup from a file',
                  onTap: _importBackup,
                ),
              ],
            ),
            _Group(
              title: l10n.settingsPrivacy,
              children: [
                _SwitchRow(
                  title: l10n.privacyIncognito,
                  subtitle:
                      'Stop saving history, browser sessions, detection logs and playback positions',
                  value: _settings.incognito,
                  onChanged: _settings.setIncognito,
                ),
                _TapRow(
                  title: l10n.privacyClearArchive,
                  subtitle:
                      'Allow previously downloaded media to be queued again',
                  onTap: _clearArchive,
                ),
                _TapRow(
                  title: l10n.privacyCookies,
                  subtitle: 'View, export or clear site sign-ins',
                  onTap: _openCookies,
                ),
                _TapRow(
                  title: l10n.privacyFailedLinks,
                  subtitle: 'Retry pages that could not be scanned',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const FailedScansScreen(),
                    ),
                  ),
                ),
                _TapRow(
                  title: l10n.privacyDetectionLogs,
                  subtitle: 'Review extraction and detection activity',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const DetectionLogsScreen(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            _Group(
              title: l10n.settingsUpdates,
              children: [
                _TapRow(
                  title: l10n.updatesCheck,
                  subtitle: 'Compare with the latest GitHub release',
                  onTap: _checkForUpdates,
                ),
              ],
            ),
            const SizedBox(height: 20),
            Text(
              'Comet 0.1.0',
              textAlign: TextAlign.center,
              style: AppText.body(12, color: palette.mutedForeground),
            ),
          ],
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        rows.add(Divider(height: 1, color: palette.border, indent: 16));
      }
      rows.add(children[i]);
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionLabel(title),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(children: rows),
          ),
        ],
      ),
    );
  }
}

class _TapRow extends StatelessWidget {
  const _TapRow({
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.enabled = true,
  });

  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return InkWell(
      onTap: enabled ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.body(
                      14,
                      weight: FontWeight.w600,
                      color: enabled
                          ? palette.foreground
                          : palette.mutedForeground,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.body(12, color: palette.mutedForeground),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            HugeIcon(
                icon: HugeIcons.strokeRoundedArrowRight01,
                size: 20,
                color: palette.mutedForeground),
          ],
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppText.body(14, weight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(subtitle,
                    style: AppText.body(12, color: palette.mutedForeground)),
              ],
            ),
          ),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _AdBlockListRow extends StatelessWidget {
  const _AdBlockListRow({
    required this.title,
    required this.subtitle,
    required this.status,
    required this.value,
    required this.onChanged,
    required this.onDelete,
  });

  final String title;
  final String subtitle;
  final String status;
  final bool value;
  final ValueChanged<bool> onChanged;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.body(14, weight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.body(11, color: palette.mutedForeground),
                ),
                const SizedBox(height: 2),
                Text(
                  status,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.body(
                    11,
                    weight: FontWeight.w600,
                    color: value
                        ? palette.accentForeground
                        : palette.mutedForeground,
                  ),
                ),
              ],
            ),
          ),
          Switch(value: value, onChanged: onChanged),
          IconButton(
            tooltip: 'Remove list',
            onPressed: onDelete,
            icon: HugeIcon(
              icon: HugeIcons.strokeRoundedCancel01,
              size: 18,
              color: palette.mutedForeground,
            ),
          ),
        ],
      ),
    );
  }
}

class _DropdownRow<T> extends StatelessWidget {
  const _DropdownRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppText.body(14, weight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.body(12, color: palette.mutedForeground)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 170),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<T>(
                value: value,
                isDense: true,
                borderRadius: BorderRadius.circular(AppRadius.inner),
                icon: HugeIcon(
                    icon: HugeIcons.strokeRoundedArrowDown01,
                    size: 18,
                    color: palette.mutedForeground),
                style: AppText.body(13, color: palette.foreground),
                items: items,
                onChanged: onChanged,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProxyRow extends StatelessWidget {
  const _ProxyRow({
    required this.value,
    required this.isPrimary,
    required this.index,
    required this.count,
    required this.onUp,
    required this.onDown,
    required this.onRemove,
  });

  final String value;
  final bool isPrimary;
  final int index;
  final int count;
  final VoidCallback onUp;
  final VoidCallback onDown;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.body(13, weight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(isPrimary ? 'Primary · tried first' : 'Fallback $index',
                    style: AppText.body(11, color: palette.mutedForeground)),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Move up',
            visualDensity: VisualDensity.compact,
            onPressed: index == 0 ? null : onUp,
            icon: const HugeIcon(
                icon: HugeIcons.strokeRoundedArrowUp01, size: 20),
          ),
          IconButton(
            tooltip: 'Move down',
            visualDensity: VisualDensity.compact,
            onPressed: index == count - 1 ? null : onDown,
            icon: const HugeIcon(
                icon: HugeIcons.strokeRoundedArrowDown01, size: 20),
          ),
          IconButton(
            tooltip: 'Remove',
            visualDensity: VisualDensity.compact,
            onPressed: onRemove,
            icon: HugeIcon(
                icon: HugeIcons.strokeRoundedCancel01,
                size: 18,
                color: palette.destructive),
          ),
        ],
      ),
    );
  }
}

class _AccentSwatch extends StatelessWidget {
  const _AccentSwatch({
    required this.accent,
    required this.selected,
    required this.onTap,
  });

  final AppAccent accent;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [accent.heroStart, accent.primaryDeep],
              ),
              border: Border.all(
                color: selected ? palette.foreground : palette.border,
                width: selected ? 2.4 : 1,
              ),
            ),
            child: selected
                ? const HugeIcon(
                    icon: HugeIcons.strokeRoundedTick02,
                    size: 18,
                    color: AppColors.white)
                : null,
          ),
          const SizedBox(height: 6),
          Text(
            accent.name,
            style: AppText.body(
              11,
              weight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? palette.foreground : palette.mutedForeground,
            ),
          ),
        ],
      ),
    );
  }
}

