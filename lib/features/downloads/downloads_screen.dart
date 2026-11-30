import 'package:hugeicons/hugeicons.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_localizations.dart';
import '../../services/device_media_channel.dart';
import '../../services/download_service.dart';
import '../../services/shell_navigation.dart';
import '../../services/storage_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_ui.dart';

class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key});

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  final Map<String, DateTime> _speedSampledAt = {};
  final Map<String, double> _speedProgress = {};
  final Map<String, double> _speeds = {};
  String _query = '';

  @override
  void initState() {
    super.initState();
    DownloadService.instance.addListener(_onChanged);
  }

  @override
  void dispose() {
    DownloadService.instance.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    setState(_sampleSpeeds);
  }

  void _sampleSpeeds() {
    final now = DateTime.now();
    final running = <String>{};
    for (final record in DownloadService.instance.records
        .where((record) => record.state == DownloadState.running)) {
      running.add(record.taskId);
      final previousProgress = _speedProgress[record.taskId];
      final previousTime = _speedSampledAt[record.taskId];
      if (previousProgress != null &&
          previousTime != null &&
          record.expectedBytes > 0) {
        final seconds = now.difference(previousTime).inMilliseconds / 1000;
        final delta = record.progress - previousProgress;
        if (seconds > 0.2 && delta >= 0) {
          _speeds[record.taskId] = delta * record.expectedBytes / seconds;
        }
      }
      _speedProgress[record.taskId] = record.progress;
      _speedSampledAt[record.taskId] = now;
    }
    _speeds.removeWhere((id, _) => !running.contains(id));
    _speedProgress.removeWhere((id, _) => !running.contains(id));
    _speedSampledAt.removeWhere((id, _) => !running.contains(id));
  }

  Future<void> _openFolder() async {
    final opened = await StorageService.instance.openFolder();
    if (!mounted) return;
    _toast(opened
        ? 'Opening the downloads folder.'
        : 'No file manager could open the downloads folder.');
  }

  Future<void> _moveDownloads() async {
    if (DownloadService.instance.active.isNotEmpty) {
      _toast('Finish or cancel active downloads before moving files.');
      return;
    }
    try {
      final moved = await StorageService.instance.moveExistingDownloads();
      final target = await StorageService.instance.downloadDirectory();
      await DownloadService.instance.relocateDownloads(target.path);
      if (!mounted) return;
      setState(() {});
      _toast(moved == 0
          ? 'No files needed to be moved.'
          : 'Moved $moved file(s) to the current downloads location.');
    } catch (error) {
      _toast('Could not move downloads: $error');
    }
  }

  Future<void> _exportQueue() async {
    final raw = DownloadService.instance.exportQueuedTasks();
    final count = (jsonDecode(raw) as List).length;
    if (count == 0) {
      _toast('No queued downloads to export.');
      return;
    }
    await Clipboard.setData(ClipboardData(text: raw));
    if (!mounted) return;
    _toast('Copied $count queued task(s) to the clipboard.');
  }

  Future<void> _exportHistory() async {
    final raw = DownloadService.instance.exportHistory();
    final count = (jsonDecode(raw) as List).length;
    if (count == 0) {
      _toast('No completed downloads to export.');
      return;
    }
    await Clipboard.setData(ClipboardData(text: raw));
    if (!mounted) return;
    _toast('Copied $count completed download(s) to the clipboard.');
  }

  Future<void> _importQueue() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = data?.text?.trim();
    if (raw == null || raw.isEmpty) {
      _toast('The clipboard does not contain a task list.');
      return;
    }
    try {
      final imported = await DownloadService.instance.importQueuedTasks(raw);
      if (!mounted) return;
      _toast(imported == 0
          ? 'No new tasks were imported.'
          : 'Imported $imported queued task(s).');
    } catch (error) {
      _toast('Could not import the task list: $error');
    }
  }

  Future<void> _importHistory() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = data?.text?.trim();
    if (raw == null || raw.isEmpty) {
      _toast('The clipboard does not contain a download history.');
      return;
    }
    try {
      final imported = await DownloadService.instance.importHistory(raw);
      if (!mounted) return;
      _toast(imported == 0
          ? 'No new downloads were imported.'
          : 'Imported $imported download(s) into history.');
    } catch (error) {
      _toast('Could not import the history: $error');
    }
  }

  Future<bool> _confirm(String title, String message) async {
    final result = await showDialog<bool>(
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
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Future<void> _cancelWithConfirm(DownloadRecord record) async {
    final confirmed = await _confirm(
      'Cancel download?',
      '"${record.title}" will stop and be removed from the queue. '
          'Any partial file is discarded.',
    );
    if (confirmed && mounted) {
      DownloadService.instance.cancel(record);
    }
  }

  Future<void> _clearFinishedWithConfirm() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await _confirm(
      l10n.downloadsClearTitle,
      l10n.downloadsClearMessage,
    );
    if (confirmed && mounted) {
      DownloadService.instance.clearFinished();
    }
  }

  Future<void> _retry(DownloadRecord record) async {
    try {
      await DownloadService.instance.retry(record);
    } catch (error) {
      _toast('Could not retry the download: $error');
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  String _formatSpeed(double bytesPerSecond) =>
      '${_formatBytes(bytesPerSecond.round())}/s';

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = AppLocalizations.of(context);
    final downloads = DownloadService.instance;
    final query = _query.trim().toLowerCase();
    final all = downloads.records
        .where((record) =>
            query.isEmpty ||
            record.title.toLowerCase().contains(query) ||
            record.url.toLowerCase().contains(query))
        .toList(growable: false);
    final active =
        all.where((record) => record.state.isActive).toList(growable: false);
    final failures = all
        .where((record) =>
            record.state == DownloadState.failed ||
            record.state == DownloadState.canceled)
        .take(20)
        .toList(growable: false);
    final completed = all
        .where((record) => record.state == DownloadState.complete)
        .take(20)
        .toList(growable: false);

    final overall = active.isEmpty
        ? 0.0
        : active.map((record) => record.progress).reduce((a, b) => a + b) /
            active.length;
    final speed = _speeds.values
        .where((value) => value.isFinite && value > 0)
        .fold<double>(0, (sum, value) => sum + value);
    Duration? remaining;
    for (final record in active) {
      final rate = _speeds[record.taskId];
      if (rate == null || !rate.isFinite || rate <= 0) continue;
      if (record.expectedBytes <= 0) continue;
      final bytesLeft = (record.expectedBytes * (1 - record.progress)).round();
      final eta = Duration(seconds: (bytesLeft / rate).round());
      if (remaining == null || eta > remaining) remaining = eta;
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          key: const PageStorageKey('downloads-scroll'),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l10n.downloadsTitle,
                          style:
                              AppText.display(30, color: palette.foreground)),
                      const SizedBox(height: 2),
                      Text(
                          failures.isEmpty
                              ? '${active.length} active'
                              : '${active.length} active · ${failures.length} need attention',
                          style:
                              AppText.body(12, color: palette.mutedForeground)),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: l10n.downloadsQueueTools,
                  icon: HugeIcon(
                      icon: HugeIcons.strokeRoundedMoreHorizontal,
                      color: palette.foreground),
                  onSelected: (value) {
                    if (value == 'pauseAll') downloads.pauseAll();
                    if (value == 'resumeAll') downloads.resumeAll();
                    if (value == 'retryAll') downloads.retryAll();
                    if (value == 'clear') _clearFinishedWithConfirm();
                    if (value == 'export') _exportQueue();
                    if (value == 'exportHistory') _exportHistory();
                    if (value == 'import') _importQueue();
                    if (value == 'importHistory') _importHistory();
                    if (value == 'openFolder') _openFolder();
                    if (value == 'move') _moveDownloads();
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'pauseAll',
                      enabled: active.any((record) =>
                          record.state == DownloadState.running ||
                          record.state == DownloadState.queued ||
                          record.state == DownloadState.retrying),
                      child: Text(l10n.downloadsPauseAll),
                    ),
                    PopupMenuItem(
                      value: 'resumeAll',
                      enabled: active.any(
                          (record) => record.state == DownloadState.paused),
                      child: Text(l10n.downloadsResumeAll),
                    ),
                    PopupMenuItem(
                      value: 'retryAll',
                      enabled: failures.isNotEmpty,
                      child: Text(l10n.downloadsRetryAll),
                    ),
                    PopupMenuItem(
                      value: 'clear',
                      enabled: completed.isNotEmpty || failures.isNotEmpty,
                      child: Text(l10n.downloadsClearFinished),
                    ),
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'openFolder',
                      child: Text(l10n.downloadsOpenFolder),
                    ),
                    PopupMenuItem(
                      value: 'move',
                      child: Text(l10n.downloadsMove),
                    ),
                    PopupMenuItem(
                      value: 'export',
                      child: Text(l10n.downloadsExportQueue),
                    ),
                    PopupMenuItem(
                      value: 'exportHistory',
                      child: Text(l10n.downloadsCopyHistory),
                    ),
                    PopupMenuItem(
                      value: 'import',
                      child: Text(l10n.downloadsImportQueue),
                    ),
                    PopupMenuItem(
                      value: 'importHistory',
                      child: Text(l10n.downloadsImportHistory),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              onChanged: (value) => setState(() => _query = value),
              decoration: InputDecoration(
                hintText: l10n.downloadsSearch,
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                isDense: true,
                filled: true,
                fillColor: palette.input,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: StatTile(
                    label: 'Progress',
                    value: '${(overall * 100).clamp(0, 100).round()}%',
                    icon: HugeIcons.strokeRoundedTrendingUp,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: StatTile(
                    label: 'Speed',
                    value: speed > 0 ? _formatSpeed(speed) : '—',
                    icon: HugeIcons.strokeRoundedZap,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: StatTile(
                    label: 'Remaining',
                    value: remaining == null
                        ? '—'
                        : remaining.inMinutes > 0
                            ? '${remaining.inMinutes} min'
                            : '${remaining.inSeconds}s',
                    icon: HugeIcons.strokeRoundedTimer01,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            AppCard(
              padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
              child: Row(
                children: [
                  HugeIcon(
                      icon: HugeIcons.strokeRoundedFolder02,
                      size: 18,
                      color: AppColors.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Downloaded files are saved in your Library.',
                      style: AppText.body(12, color: palette.mutedForeground),
                    ),
                  ),
                  TextButton(
                    onPressed: () => ShellNavigation.instance.openTab(2),
                    child: const Text('Open'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _activeSection(active, failures, completed),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _activeSection(
    List<DownloadRecord> active,
    List<DownloadRecord> failures,
    List<DownloadRecord> completed,
  ) {
    if (active.isEmpty && failures.isEmpty && completed.isEmpty) {
      return [
        const SizedBox(height: 24),
        EmptyState(
          icon: HugeIcons.strokeRoundedDownload04,
          title: AppLocalizations.of(context).downloadsEmptyTitle,
          message: AppLocalizations.of(context).downloadsEmptyMessage,
        ),
      ];
    }
    final downloading = active
        .where((record) => record.state == DownloadState.running)
        .toList(growable: false);
    final pending = active
        .where((record) => record.state != DownloadState.running)
        .toList(growable: false);
    return [
      if (downloading.isNotEmpty) ...[
        SectionLabel('Downloading · ${downloading.length}'),
        for (final record in downloading) _transferCard(record),
        const SizedBox(height: 12),
      ],
      if (pending.isNotEmpty) ...[
        SectionLabel('Queued · ${pending.length}'),
        for (final record in pending) _transferCard(record),
        const SizedBox(height: 12),
      ],
      if (failures.isNotEmpty) ...[
        SectionLabel('Needs attention � ${failures.length}'),
        for (final record in failures) _transferCard(record),
        const SizedBox(height: 12),
      ],
      if (completed.isNotEmpty) ...[
        SectionLabel('Completed � ${completed.length}'),
        for (final record in completed) _transferCard(record),
      ],
    ];
  }

  Widget _transferCard(DownloadRecord record) {
    final palette = context.palette;
    final canPause = record.state == DownloadState.running;
    final canResume = record.state == DownloadState.paused;
    final canRetry = record.state == DownloadState.failed ||
        record.state == DownloadState.canceled;
    final canCancel = record.state.isActive;
    final failed = record.state == DownloadState.failed;
    final isPaused = record.state == DownloadState.paused ||
        record.state == DownloadState.queued ||
        record.state == DownloadState.retrying;
    final ringColor = failed
        ? palette.destructive
        : isPaused
            ? AppColors.amber
            : AppColors.primary;
    final percent = (record.progress * 100).clamp(0, 100).round();
    final sizeDetail = record.expectedBytes > 0
        ? '${_formatBytes((record.expectedBytes * record.progress).round())} of ${_formatBytes(record.expectedBytes)}'
        : 'Preparing…';
    final rate = _speeds[record.taskId];
    final speedLabel = rate != null && rate.isFinite && rate > 0
        ? ' � ${_formatSpeed(rate)}'
        : '';
    final queueIds = DownloadService.instance.pendingIds;
    final queueIndex = queueIds.indexOf(record.taskId);
    final canMoveUp = queueIndex > 0;
    final canMoveDown = queueIndex >= 0 && queueIndex < queueIds.length - 1;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        padding: const EdgeInsets.all(14),
        onTap: () => _showDetails(record),
        child: Column(
          children: [
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: palette.accent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: HugeIcon(
                    icon: record.type == 'audio'
                        ? HugeIcons.strokeRoundedMusicNote01
                        : record.type == 'image'
                            ? HugeIcons.strokeRoundedImage01
                            : HugeIcons.strokeRoundedPlayCircle02,
                    color: palette.accentForeground,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(record.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style:
                                    AppText.body(14, weight: FontWeight.w700)),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: palette.accent,
                              borderRadius:
                                  BorderRadius.circular(AppRadius.pill),
                            ),
                            child: Text(
                                record.isLive && record.state.isActive
                                    ? 'LIVE'
                                    : '$percent%',
                                style: AppText.body(11,
                                    weight: FontWeight.w700,
                                    color: palette.accentForeground)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _transferSubtitle(record, sizeDetail, speedLabel),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.body(12, color: palette.mutedForeground),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.pill),
              child: LinearProgressIndicator(
                value: record.progress > 0 ? record.progress : null,
                minHeight: 6,
                color: ringColor,
                backgroundColor: palette.muted,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: canPause
                      ? OutlinedButton.icon(
                          onPressed: () =>
                              DownloadService.instance.pause(record),
                          style: OutlinedButton.styleFrom(
                            backgroundColor: palette.secondary,
                            side: BorderSide.none,
                            minimumSize: const Size(0, 44),
                          ),
                          icon: HugeIcon(
                            icon: record.isLive
                                ? HugeIcons.strokeRoundedStopCircle
                                : HugeIcons.strokeRoundedPause,
                            size: 18,
                          ),
                          label: Text(record.isLive ? 'Stop & save' : 'Pause'),
                        )
                      : canResume || canRetry
                          ? FilledButton.icon(
                              onPressed: canResume
                                  ? () =>
                                      DownloadService.instance.resume(record)
                                  : () => _retry(record),
                              icon: HugeIcon(
                                icon: canResume
                                    ? HugeIcons.strokeRoundedPlay
                                    : HugeIcons.strokeRoundedRefresh,
                                size: 18,
                              ),
                              label: Text(canResume ? 'Resume' : 'Retry'),
                            )
                          : OutlinedButton.icon(
                              onPressed: null,
                              style: OutlinedButton.styleFrom(
                                backgroundColor: palette.secondary,
                                side: BorderSide.none,
                                minimumSize: const Size(0, 44),
                              ),
                              icon: const HugeIcon(
                                  icon: HugeIcons.strokeRoundedClock01,
                                  size: 18),
                              label: Text(_stateLabel(record.state)),
                            ),
                ),
                if (queueIndex >= 0) ...[
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: 'Move up',
                    onPressed: canMoveUp
                        ? () => DownloadService.instance
                            .moveQueued(record.taskId, -1)
                        : null,
                    icon: const Icon(Icons.keyboard_arrow_up_rounded),
                  ),
                  IconButton(
                    tooltip: 'Move down',
                    onPressed: canMoveDown
                        ? () => DownloadService.instance
                            .moveQueued(record.taskId, 1)
                        : null,
                    icon: const Icon(Icons.keyboard_arrow_down_rounded),
                  ),
                ],
                const SizedBox(width: 8),
                SizedBox(
                  width: 44,
                  height: 44,
                  child: OutlinedButton(
                    onPressed: canCancel
                        ? () => _cancelWithConfirm(record)
                        : () => DownloadService.instance.dismiss(record),
                    style: OutlinedButton.styleFrom(
                      padding: EdgeInsets.zero,
                      shape: const CircleBorder(),
                      side: BorderSide(color: palette.border),
                      foregroundColor: palette.destructive,
                      minimumSize: const Size(44, 44),
                    ),
                    child: const HugeIcon(
                        icon: HugeIcons.strokeRoundedCancel01, size: 18),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showDetails(DownloadRecord record) async {
    final palette = context.palette;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        decoration: BoxDecoration(
          color: palette.card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border.all(color: palette.border),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: palette.border,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                record.title,
                style: AppText.display(20, color: palette.foreground),
              ),
              const SizedBox(height: 8),
              _detailRow('State', _stateLabel(record.state)),
              _detailRow('Type', record.type.toUpperCase()),
              _detailRow('Source', record.sourcePage ?? record.url),
              _detailRow('Folder', record.folder ?? 'Library root'),
              _detailRow('File', record.filePath ?? 'Not saved yet'),
              if (record.priority != 5)
                _detailRow('Priority', '${record.priority}'),
              if (record.wifiOnly) _detailRow('Network', 'Wi-Fi only'),
              if (record.audioOnly) _detailRow('Output', 'Audio only'),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: record.url));
                      _toast('URL copied.');
                    },
                    icon: const Icon(Icons.link_rounded, size: 16),
                    label: const Text('Copy URL'),
                  ),
                  if (record.filePath != null)
                    OutlinedButton.icon(
                      onPressed: () async {
                        final file = File(record.filePath!);
                        if (!await file.exists()) {
                          _toast('The file is no longer on this device.');
                          return;
                        }
                        await DeviceMediaChannel().openWithFile(file.path);
                      },
                      icon: const Icon(Icons.open_in_new_rounded, size: 16),
                      label: const Text('Open'),
                    ),
                  if (record.filePath != null)
                    OutlinedButton.icon(
                      onPressed: () async {
                        final file = File(record.filePath!);
                        if (await file.exists()) {
                          await DeviceMediaChannel().shareFile(file.path);
                        }
                      },
                      icon: const Icon(Icons.share_rounded, size: 16),
                      label: const Text('Share'),
                    ),
                  if (record.filePath != null)
                    OutlinedButton.icon(
                      onPressed: () async {
                        final file = File(record.filePath!);
                        if (await file.exists()) await file.delete();
                        DownloadService.instance.dismiss(record);
                        if (context.mounted) Navigator.of(context).pop();
                      },
                      icon: Icon(Icons.delete_outline_rounded,
                          size: 16, color: palette.destructive),
                      label: Text(
                        'Delete file',
                        style: TextStyle(color: palette.destructive),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _detailRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 64,
              child: Text(
                label,
                style: AppText.body(11, color: context.palette.mutedForeground),
              ),
            ),
            Expanded(
              child: Text(
                value,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: AppText.body(11),
              ),
            ),
          ],
        ),
      );

  String _stateLabel(DownloadState state) => switch (state) {
        DownloadState.queued => 'Queued',
        DownloadState.running => 'Downloading',
        DownloadState.paused => 'Paused',
        DownloadState.retrying => 'Retrying',
        DownloadState.complete => 'Completed',
        DownloadState.failed => 'Failed',
        DownloadState.canceled => 'Canceled',
      };

  String _transferSubtitle(
    DownloadRecord record,
    String sizeDetail,
    String speedLabel,
  ) =>
      record.isLive && record.state.isActive
          ? 'Recording live stream… tap Stop & save to finish'
          : switch (record.state) {
              DownloadState.queued => '$sizeDetail · Waiting',
              DownloadState.running => '$sizeDetail$speedLabel',
              DownloadState.paused => '$sizeDetail · Paused',
              DownloadState.retrying => '$sizeDetail · Waiting to retry',
              DownloadState.complete => 'Completed',
              DownloadState.failed => record.error ?? 'Failed',
              DownloadState.canceled => 'Canceled',
            };
}
