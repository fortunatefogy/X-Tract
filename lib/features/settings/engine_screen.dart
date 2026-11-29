import 'package:hugeicons/hugeicons.dart';
import 'package:flutter/material.dart';

import '../../services/platform_extractor.dart';
import '../../services/settings_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_ui.dart';

class EngineScreen extends StatefulWidget {
  const EngineScreen({super.key});

  @override
  State<EngineScreen> createState() => _EngineScreenState();
}

class _EngineScreenState extends State<EngineScreen> {
  final _extractor = PlatformExtractor();
  Map<String, dynamic>? _info;
  String? _error;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final info = await _extractor.engineInfo();
      if (!mounted) return;
      setState(() {
        _info = info;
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

  Future<void> _update() async {
    final channel = SettingsService.instance.engineChannel;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Update extractor engine?'),
        content: Text(
          'Linky will download the latest $channel yt-dlp and EJS packages, '
          'check them against PyPI, and use them after a restart.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Update'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await _extractor.updateEngine(channel: channel);
      if (!mounted) return;
      await _refresh();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Update downloaded'),
          content: Text(
            'yt-dlp ${result['yt_dlp'] ?? ''} and EJS '
            '${result['yt_dlp_ejs'] ?? ''} are ready.\n\n'
            'Restart Linky to start using them.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rollback() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _extractor.rollbackEngine();
      if (!mounted) return;
      await _refresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Engine rolled back. Restart to apply.')),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _value(String key) {
    final value = _info?[key];
    if (value == null || value.toString().isEmpty) return 'Unknown';
    return value.toString();
  }

  bool get _hasDownloadedEngine =>
      _value('active') == 'downloaded' || _value('pending_restart') == 'true';

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final settings = SettingsService.instance;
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
                    'Extractor engine',
                    style: AppText.display(26, color: palette.foreground),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'yt-dlp, EJS and QuickJS power media detection. Keep them fresh '
              'when sites change.',
              style: AppText.body(13, color: palette.mutedForeground),
            ),
            const SizedBox(height: 20),
            SectionLabel('Status'),
            AppCard(
              child: Column(
                children: [
                  _InfoRow(label: 'yt-dlp', value: _value('yt_dlp')),
                  _InfoRow(label: 'yt-dlp-ejs', value: _value('yt_dlp_ejs')),
                  _InfoRow(label: 'QuickJS', value: _value('qjs')),
                  _InfoRow(label: 'Engine', value: _value('active')),
                  _InfoRow(label: 'Channel', value: _value('channel')),
                  if (_info?['updated_at'] != null)
                    _InfoRow(label: 'Updated', value: _value('updated_at')),
                  if (_value('pending_restart') == 'true')
                    _InfoRow(label: 'Restart', value: 'Required to apply'),
                ],
              ),
            ),
            const SizedBox(height: 18),
            SectionLabel('Downloads'),
            AppCard(
              child: Column(
                children: [
                  _DropdownRow<String>(
                    label: 'Update channel',
                    value: settings.engineChannel,
                    items: const ['stable', 'nightly'],
                    onChanged: settings.setEngineChannel,
                  ),
                  _DropdownRow<String>(
                    label: 'Auto-check',
                    value: settings.engineAutoCheck,
                    items: const ['off', 'daily', 'weekly'],
                    onChanged: settings.setEngineAutoCheck,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            if (_error != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: palette.destructive.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: palette.destructive.withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  _error!,
                  style: AppText.body(12, color: palette.destructive),
                ),
              ),
              const SizedBox(height: 14),
            ],
            FilledButton.icon(
              onPressed: _busy || _loading ? null : _update,
              icon: _busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const HugeIcon(icon: HugeIcons.strokeRoundedDownload01),
              label: Text(_busy ? 'Working…' : 'Check and update engine'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _busy || !_hasDownloadedEngine ? null : _rollback,
              icon: const HugeIcon(
                  icon: HugeIcons.strokeRoundedArrowTurnBackward),
              label: const Text('Roll back engine'),
            ),
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: _busy || _loading ? null : _refresh,
              icon: const HugeIcon(icon: HugeIcons.strokeRoundedRefresh),
              label: const Text('Refresh status'),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: AppText.body(13, color: palette.mutedForeground),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: AppText.body(12, weight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _DropdownRow<T> extends StatelessWidget {
  const _DropdownRow({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String label;
  final T value;
  final List<T> items;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: Row(
        children: [
          Expanded(child: Text(label, style: AppText.body(14))),
          DropdownButton<T>(
            value: value,
            underline: const SizedBox.shrink(),
            dropdownColor: palette.card,
            items: [
              for (final item in items)
                DropdownMenuItem<T>(
                  value: item,
                  child: Text(
                    item.toString()[0].toUpperCase() +
                        item.toString().substring(1),
                    style: AppText.body(13),
                  ),
                ),
            ],
            onChanged: (next) {
              if (next != null) onChanged(next);
            },
          ),
        ],
      ),
    );
  }
}
