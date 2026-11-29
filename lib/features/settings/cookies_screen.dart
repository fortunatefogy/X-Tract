import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

import '../../services/cookie_manager_service.dart';
import '../../services/export_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_ui.dart';

class CookiesScreen extends StatefulWidget {
  const CookiesScreen({super.key});

  @override
  State<CookiesScreen> createState() => _CookiesScreenState();
}

class _CookiesScreenState extends State<CookiesScreen> {
  final _service = CookieManagerService.instance;
  List<CookieHostSummary> _hosts = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final hosts = await _service.summaries();
      if (!mounted) return;
      setState(() {
        _hosts = hosts;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _export() async {
    setState(() => _busy = true);
    try {
      final data = await _service.exportNetscape();
      if (!data.contains('\n')) {
        _toast('No cookies to export.');
        return;
      }
      final now = DateTime.now();
      final stamp = '${now.year}'
          '${now.month.toString().padLeft(2, '0')}'
          '${now.day.toString().padLeft(2, '0')}';
      final saved = await ExportService.instance.saveText(
        name: 'linky-cookies-$stamp.txt',
        text: data,
      );
      if (!mounted) return;
      _toast(
        saved == null ? 'Could not save cookies.' : 'Cookies saved to $saved.',
      );
    } catch (error) {
      if (!mounted) return;
      _toast('Could not export cookies: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'Netscape cookies',
            extensions: ['txt', 'cookies'],
          ),
        ],
      );
      if (file == null) return;
      final raw = await file.readAsString();
      setState(() => _busy = true);
      final imported = await _service.importNetscape(raw);
      if (!mounted) return;
      await _load();
      if (!mounted) return;
      _toast('Imported $imported cookie(s).');
    } catch (error) {
      if (!mounted) return;
      _toast('Could not import cookies: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clearHost(CookieHostSummary host) async {
    final confirmed = await _confirm(
      title: 'Clear ${host.host}?',
      message: 'You will be signed out of ${host.host} in the in-app browser.',
      confirm: 'Clear',
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      await _service.clearHost(host.host);
      if (!mounted) return;
      await _load();
      if (!mounted) return;
      _toast('Cleared ${host.host}.');
    } catch (error) {
      if (!mounted) return;
      _toast('Could not clear cookies: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clearAll() async {
    final confirmed = await _confirm(
      title: 'Clear all cookies?',
      message: 'You will be signed out of every site in the in-app browser.',
      confirm: 'Clear all',
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      await _service.clearAll();
      if (!mounted) return;
      await _load();
      if (!mounted) return;
      _toast('All cookies cleared.');
    } catch (error) {
      if (!mounted) return;
      _toast('Could not clear cookies: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool?> _confirm({
    required String title,
    required String message,
    required String confirm,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(confirm),
          ),
        ],
      ),
    );
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 100),
          children: [
            Row(
              children: [
                RoundIconButton(
                  icon: HugeIcons.strokeRoundedArrowLeft01,
                  tooltip: 'Back',
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Cookies',
                    style: AppText.display(26, color: palette.foreground),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Site sign-ins are used by the in-app browser, yt-dlp and '
              'gallery-dl. Export them as a Netscape cookie file or clear '
              'sites individually.',
              style: AppText.body(13, color: palette.mutedForeground),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _import,
                    icon: const Icon(Icons.file_download_outlined, size: 18),
                    label: const Text('Import'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy || _hosts.isEmpty ? null : _export,
                    icon: const Icon(Icons.file_upload_outlined, size: 18),
                    label: const Text('Export'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              AppCard(
                child: Text(
                  _error!,
                  style: AppText.body(13, color: palette.destructive),
                ),
              )
            else if (_hosts.isEmpty)
              AppCard(
                child: Column(
                  children: [
                    HugeIcon(
                      icon: HugeIcons.strokeRoundedCookie,
                      size: 30,
                      color: palette.mutedForeground,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'No cookies stored',
                      style: AppText.body(14, color: palette.foreground),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Sign in to a site in the browser, then come back here.',
                      textAlign: TextAlign.center,
                      style: AppText.body(
                        12,
                        color: palette.mutedForeground,
                      ),
                    ),
                  ],
                ),
              )
            else ...[
              SectionLabel('${_hosts.length} site(s)'),
              for (final host in _hosts) ...[
                AppCard(
                  padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              host.host,
                              style: AppText.body(
                                14,
                                color: palette.foreground,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              host.expired == 0
                                  ? '${host.count} cookie(s)'
                                  : '${host.count} cookie(s) · '
                                      '${host.expired} expired',
                              style: AppText.body(
                                12,
                                color: palette.mutedForeground,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: _busy ? null : () => _clearHost(host),
                        tooltip: 'Clear ${host.host}',
                        icon: HugeIcon(
                          icon: HugeIcons.strokeRoundedDelete02,
                          size: 18,
                          color: palette.destructive,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
              ],
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: _busy ? null : _clearAll,
                icon: HugeIcon(
                  icon: HugeIcons.strokeRoundedDelete02,
                  size: 18,
                  color: palette.destructive,
                ),
                label: Text(
                  'Clear all cookies',
                  style: AppText.body(13, color: palette.destructive),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
