import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

import '../../models/observer_source.dart';
import '../../services/observer_service.dart';
import '../../services/preset_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_ui.dart';

class ObserversScreen extends StatefulWidget {
  const ObserversScreen({super.key});

  @override
  State<ObserversScreen> createState() => _ObserversScreenState();
}

class _ObserversScreenState extends State<ObserversScreen> {
  final _service = ObserverService.instance;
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
      await _service.init();
      await PresetService.instance.init();
      if (!mounted) return;
      setState(() => _loading = false);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _add() async {
    final urlController = TextEditingController();
    var interval = 'daily';
    var presetId = PresetService.instance.activeId;
    final presets = PresetService.instance.presets;
    final value =
        await showDialog<({String url, String interval, String presetId})>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Watch a playlist'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: urlController,
                autofocus: true,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Playlist or channel URL',
                  hintText: 'https://www.youtube.com/playlist?list=...',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: interval,
                decoration:
                    const InputDecoration(labelText: 'Check for new items'),
                items: const [
                  DropdownMenuItem(value: 'manual', child: Text('Manually')),
                  DropdownMenuItem(value: 'daily', child: Text('Daily')),
                  DropdownMenuItem(value: 'weekly', child: Text('Weekly')),
                ],
                onChanged: (next) {
                  if (next != null) setDialogState(() => interval = next);
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: presetId,
                decoration: const InputDecoration(labelText: 'Download preset'),
                items: [
                  for (final preset in presets)
                    DropdownMenuItem(
                      value: preset.id,
                      child: Text(preset.name),
                    ),
                  if (presets.every((preset) => preset.id != presetId))
                    DropdownMenuItem(
                      value: presetId,
                      child: const Text('Current preset'),
                    ),
                ],
                onChanged: (next) {
                  if (next != null) setDialogState(() => presetId = next);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final url = urlController.text.trim();
                if (url.isEmpty) return;
                Navigator.of(context).pop(
                  (url: url, interval: interval, presetId: presetId),
                );
              },
              child: const Text('Start watching'),
            ),
          ],
        ),
      ),
    );
    urlController.dispose();
    if (value == null) return;
    setState(() => _busy = true);
    try {
      final result = await _service.add(
        url: value.url,
        interval: value.interval,
        presetId: value.presetId,
      );
      if (!mounted) return;
      _toast(
        'Watching. ${result.newItems} current item(s) marked as seen.',
      );
    } catch (error) {
      if (!mounted) return;
      _toast('Could not add this source: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _check(ObserverSource source) async {
    setState(() => _busy = true);
    try {
      final result = await _service.check(source.id);
      if (!mounted) return;
      _toast(
        result.baselined
            ? 'Baseline saved for ${source.title}.'
            : 'Queued ${result.queued} new item(s)'
                '${result.duplicates > 0 ? ', ${result.duplicates} already saved' : ''}'
                '${result.failed > 0 ? ', ${result.failed} failed' : ''}.',
      );
    } catch (error) {
      if (!mounted) return;
      _toast('Could not check this source: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _checkAll() async {
    setState(() => _busy = true);
    try {
      final results = await _service.checkAll();
      final queued = results.fold<int>(0, (sum, item) => sum + item.queued);
      final failed = results.fold<int>(0, (sum, item) => sum + item.failed);
      if (!mounted) return;
      _toast(
        'Checked ${results.length} source(s): queued $queued'
        '${failed > 0 ? ', $failed failed' : ''}.',
      );
    } catch (error) {
      if (!mounted) return;
      _toast('Could not check sources: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setInterval(ObserverSource source, String interval) async {
    await _service.setInterval(source.id, interval);
  }

  Future<void> _remove(ObserverSource source) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Stop watching?'),
        content: Text(
          '${source.title} will no longer be checked for new items.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Stop'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _service.remove(source.id);
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  String _ago(DateTime? time) {
    if (time == null) return 'Never checked';
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return 'Checked just now';
    if (diff.inHours < 1) return 'Checked ${diff.inMinutes}m ago';
    if (diff.inDays < 1) return 'Checked ${diff.inHours}h ago';
    return 'Checked ${diff.inDays}d ago';
  }

  String _intervalLabel(String interval) => switch (interval) {
        'manual' => 'Manual',
        'weekly' => 'Weekly',
        _ => 'Daily',
      };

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
                    'Observers',
                    style: AppText.display(26, color: palette.foreground),
                  ),
                ),
                RoundIconButton(
                  icon: HugeIcons.strokeRoundedAdd01,
                  tooltip: 'Watch a playlist',
                  onPressed: _busy ? null : _add,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Watch playlists and channels. New items are resolved and '
              'queued with the chosen preset; existing items are ignored.',
              style: AppText.body(13, color: palette.mutedForeground),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _busy || _service.sources.isEmpty ? null : _checkAll,
              icon: HugeIcon(
                icon: HugeIcons.strokeRoundedRefresh,
                size: 18,
                color: palette.foreground,
              ),
              label: const Text('Check all now'),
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
            else if (_service.sources.isEmpty)
              AppCard(
                child: Column(
                  children: [
                    HugeIcon(
                      icon: HugeIcons.strokeRoundedRss,
                      size: 30,
                      color: palette.mutedForeground,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'No observers yet',
                      style: AppText.body(14, color: palette.foreground),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Add a playlist or channel to download new uploads '
                      'automatically.',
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
              SectionLabel('${_service.sources.length} source(s)'),
              for (final source in _service.sources) ...[
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              source.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.body(
                                14,
                                color: palette.foreground,
                              ),
                            ),
                          ),
                          PopupMenuButton<String>(
                            tooltip: 'Options',
                            onSelected: (value) {
                              if (value == 'remove') {
                                _remove(source);
                              } else {
                                _setInterval(source, value);
                              }
                            },
                            itemBuilder: (context) => [
                              const PopupMenuItem(
                                value: 'manual',
                                child: Text('Check manually'),
                              ),
                              const PopupMenuItem(
                                value: 'daily',
                                child: Text('Check daily'),
                              ),
                              const PopupMenuItem(
                                value: 'weekly',
                                child: Text('Check weekly'),
                              ),
                              const PopupMenuDivider(),
                              const PopupMenuItem(
                                value: 'remove',
                                child: Text('Stop watching'),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${_intervalLabel(source.interval)} · '
                        '${_ago(source.lastCheck)} · '
                        '${source.seenKeys.length} seen',
                        style: AppText.body(
                          12,
                          color: palette.mutedForeground,
                        ),
                      ),
                      if (source.lastError != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          source.lastError!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.body(
                            11,
                            color: palette.destructive,
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: _busy ? null : () => _check(source),
                            icon: HugeIcon(
                              icon: HugeIcons.strokeRoundedRefresh,
                              size: 16,
                              color: palette.foreground,
                            ),
                            label: Text(
                              _service.isChecking(source.id)
                                  ? 'Checking…'
                                  : 'Check now',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

