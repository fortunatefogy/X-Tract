import 'package:flutter/material.dart';

import '../../models/download_options.dart';
import '../../models/media_item.dart';
import '../../services/filename_template.dart';
import '../../services/preset_service.dart';
import '../../theme/app_theme.dart';

Future<DownloadOptions?> showDownloadOptionsSheet(
  BuildContext context, {
  required DownloadOptions initial,
  MediaItem? previewItem,
}) =>
    showModalBottomSheet<DownloadOptions>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DownloadOptionsSheet(
        initial: initial,
        previewItem: previewItem,
      ),
    );

class DownloadOptionsSheet extends StatefulWidget {
  const DownloadOptionsSheet({
    super.key,
    required this.initial,
    this.previewItem,
  });

  final DownloadOptions initial;
  final MediaItem? previewItem;

  @override
  State<DownloadOptionsSheet> createState() => _DownloadOptionsSheetState();
}

class _DownloadOptionsSheetState extends State<DownloadOptionsSheet> {
  late bool _audioOnly;
  late bool _separateAudio;
  late bool _wifiOnly;
  late int? _maxHeight;
  late int _priority;
  late String _container;
  late String _audioFormat;
  DateTime? _scheduledAt;
  late final TextEditingController _folder;
  late final TextEditingController _template;

  @override
  void initState() {
    super.initState();
    _audioOnly = widget.initial.audioOnly;
    _separateAudio = widget.initial.separateAudio;
    _wifiOnly = widget.initial.wifiOnly;
    _maxHeight = widget.initial.maxHeight;
    _priority = widget.initial.priority;
    _container = widget.initial.container;
    _audioFormat = widget.initial.audioFormat;
    _scheduledAt = widget.initial.scheduledAt;
    _folder = TextEditingController(text: widget.initial.folder ?? '');
    _template = TextEditingController(text: widget.initial.filenameTemplate);
    _template.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _folder.dispose();
    _template.dispose();
    super.dispose();
  }

  DownloadOptions _build() => DownloadOptions(
        mode: _audioOnly ? 'audio' : 'video',
        maxHeight: _audioOnly ? null : _maxHeight,
        audioOnly: _audioOnly,
        separateAudio: _separateAudio,
        wifiOnly: _wifiOnly,
        priority: _priority,
        scheduledAt: _scheduledAt,
        folder: _folder.text.trim().isEmpty ? null : _folder.text.trim(),
        filenameTemplate: _template.text.trim(),
        container: _audioOnly ? 'original' : _container,
        audioFormat: _audioFormat,
      );

  Future<void> _pickSchedule() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _scheduledAt ?? now,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_scheduledAt ?? now),
    );
    if (time == null) return;
    setState(() {
      _scheduledAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final preview = widget.previewItem == null || _template.text.trim().isEmpty
        ? null
        : FilenameTemplate.render(_template.text, widget.previewItem!);
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
        decoration: BoxDecoration(
          color: palette.card,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: palette.border),
        ),
        child: SingleChildScrollView(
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
              Text('Download options',
                  style: AppText.display(22, color: palette.foreground)),
              const SizedBox(height: 4),
              Text(
                'Applies to this batch. The last used options are remembered.',
                style: AppText.body(12, color: palette.mutedForeground),
              ),
              const SizedBox(height: 16),
              _Row(
                label: 'Audio only',
                child: Switch(
                  value: _audioOnly,
                  onChanged: (value) => setState(() => _audioOnly = value),
                ),
              ),
              if (!_audioOnly)
                _Row(
                  label: 'Also save audio file',
                  child: Switch(
                    value: _separateAudio,
                    onChanged: (value) =>
                        setState(() => _separateAudio = value),
                  ),
                ),
              if (_audioOnly || _separateAudio)
                _Row(
                  label: 'Audio format',
                  child: DropdownButton<String>(
                    value: _audioFormat,
                    underline: const SizedBox.shrink(),
                    dropdownColor: palette.card,
                    items: const [
                      DropdownMenuItem(
                        value: 'm4a',
                        child: Text('M4A (AAC)'),
                      ),
                      DropdownMenuItem(
                        value: 'opus',
                        child: Text('Opus (WebM)'),
                      ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _audioFormat = value);
                      }
                    },
                  ),
                ),
              if (!_audioOnly)
                _Row(
                  label: 'Max quality',
                  child: DropdownButton<int?>(
                    value: _maxHeight,
                    underline: const SizedBox.shrink(),
                    dropdownColor: palette.card,
                    items: const [
                      DropdownMenuItem(value: null, child: Text('Best')),
                      DropdownMenuItem(value: 2160, child: Text('2160p')),
                      DropdownMenuItem(value: 1440, child: Text('1440p')),
                      DropdownMenuItem(value: 1080, child: Text('1080p')),
                      DropdownMenuItem(value: 720, child: Text('720p')),
                      DropdownMenuItem(value: 480, child: Text('480p')),
                      DropdownMenuItem(value: 360, child: Text('360p')),
                    ],
                    onChanged: (value) => setState(() => _maxHeight = value),
                  ),
                ),
              _Row(
                label: 'Container',
                child: DropdownButton<String>(
                  value: _container,
                  underline: const SizedBox.shrink(),
                  dropdownColor: palette.card,
                  items: const [
                    DropdownMenuItem(value: 'original', child: Text('Original')),
                    DropdownMenuItem(value: 'mp4', child: Text('MP4')),
                    DropdownMenuItem(value: 'webm', child: Text('WebM')),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _container = value);
                  },
                ),
              ),
              _Row(
                label: 'Wi-Fi only',
                child: Switch(
                  value: _wifiOnly,
                  onChanged: (value) => setState(() => _wifiOnly = value),
                ),
              ),
              _Row(
                label: 'Priority',
                child: DropdownButton<int>(
                  value: _priority,
                  underline: const SizedBox.shrink(),
                  dropdownColor: palette.card,
                  items: const [
                    DropdownMenuItem(value: 0, child: Text('High')),
                    DropdownMenuItem(value: 5, child: Text('Normal')),
                    DropdownMenuItem(value: 8, child: Text('Low')),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _priority = value);
                  },
                ),
              ),
              _Row(
                label: 'Scheduled',
                child: TextButton(
                  onPressed: _pickSchedule,
                  child: Text(
                    _scheduledAt == null
                        ? 'Now'
                        : '${_scheduledAt!.month}/${_scheduledAt!.day} '
                            '${_scheduledAt!.hour.toString().padLeft(2, '0')}:'
                            '${_scheduledAt!.minute.toString().padLeft(2, '0')}',
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _folder,
                decoration: const InputDecoration(
                  labelText: 'Folder (optional)',
                  hintText: 'e.g. Videos/Tutorials',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _template,
                decoration: const InputDecoration(
                  labelText: 'Filename template',
                  hintText: '{uploader} - {title} [{quality}]',
                  border: OutlineInputBorder(),
                ),
              ),
              if (preview != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Preview: $preview',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.body(11, color: palette.mutedForeground),
                ),
              ],
              const SizedBox(height: 18),
              Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  const Spacer(),
                  FilledButton.icon(
                    onPressed: () async {
                      final options = _build();
                      await PresetService.instance.setLastOptions(options);
                      if (!context.mounted) return;
                      Navigator.of(context).pop(options);
                    },
                    icon: const Icon(Icons.download_rounded),
                    label: const Text('Use options'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(label, style: AppText.body(14)),
            ),
            child,
          ],
        ),
      );
}
