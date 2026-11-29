import 'package:hugeicons/hugeicons.dart';
import 'package:flutter/material.dart';

import '../../services/site_rules_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_ui.dart';

class SiteRulesScreen extends StatelessWidget {
  const SiteRulesScreen({super.key});

  Future<void> _edit(BuildContext context, SiteRule? rule) async {
    final result = await showDialog<SiteRule>(
      context: context,
      builder: (_) => _RuleEditorDialog(initial: rule),
    );
    if (result != null) await SiteRulesService.instance.saveRule(result);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: SiteRulesService.instance,
          builder: (context, _) {
            final rules = SiteRulesService.instance.rules;
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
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
                        'Site rules',
                        style: AppText.display(26, color: palette.foreground),
                      ),
                    ),
                    RoundIconButton(
                      icon: HugeIcons.strokeRoundedAdd01,
                      tooltip: 'Add rule',
                      filled: true,
                      onPressed: () => _edit(context, null),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Per-site filters and folders. The most specific host wins.',
                  style: AppText.body(12, color: palette.mutedForeground),
                ),
                const SizedBox(height: 16),
                if (rules.isEmpty)
                  const EmptyState(
                    icon: HugeIcons.strokeRoundedGlobe,
                    title: 'No site rules',
                    message:
                        'Add a host to limit media types, size, or save folder.',
                  )
                else
                  for (final rule in rules)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: AppCard(
                        onTap: () => _edit(context, rule),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    rule.host,
                                    style: AppText.body(
                                      14,
                                      weight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    _summary(rule),
                                    style: AppText.body(
                                      11,
                                      color: palette.mutedForeground,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Delete',
                              onPressed: () => SiteRulesService.instance
                                  .removeRule(rule.host),
                              icon: HugeIcon(
                                icon: HugeIcons.strokeRoundedDelete02,
                                size: 18,
                                color: palette.destructive,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
              ],
            );
          },
        ),
      ),
    );
  }

  String _summary(SiteRule rule) {
    if (rule.skip) return 'Skip this site';
    final types = <String>[
      if (rule.detectVideos) 'video',
      if (rule.detectImages) 'image',
      if (rule.detectAudio) 'audio',
      if (rule.detectDocuments) 'document',
    ];
    final size = rule.minSizeBytes > 0
        ? ' · min ${(rule.minSizeBytes / 1024).round()} KB'
        : '';
    final folder =
        rule.folder == null || rule.folder!.isEmpty ? '' : ' · ${rule.folder}';
    return '${types.isEmpty ? 'no types' : types.join(', ')}$size$folder';
  }
}

class _RuleEditorDialog extends StatefulWidget {
  const _RuleEditorDialog({this.initial});

  final SiteRule? initial;

  @override
  State<_RuleEditorDialog> createState() => _RuleEditorDialogState();
}

class _RuleEditorDialogState extends State<_RuleEditorDialog> {
  late final TextEditingController _host;
  late final TextEditingController _folder;
  late bool _videos;
  late bool _images;
  late bool _audio;
  late bool _documents;
  late bool _skip;
  late int _minSize;

  @override
  void initState() {
    super.initState();
    final rule = widget.initial;
    _host = TextEditingController(text: rule?.host ?? '');
    _folder = TextEditingController(text: rule?.folder ?? '');
    _videos = rule?.detectVideos ?? true;
    _images = rule?.detectImages ?? true;
    _audio = rule?.detectAudio ?? true;
    _documents = rule?.detectDocuments ?? true;
    _skip = rule?.skip ?? false;
    _minSize = rule?.minSizeBytes ?? 0;
  }

  @override
  void dispose() {
    _host.dispose();
    _folder.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.initial == null ? 'Add site rule' : 'Edit site rule'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _host,
              decoration: const InputDecoration(
                labelText: 'Host',
                hintText: 'example.com',
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('Skip this site'),
              value: _skip,
              onChanged: (value) => setState(() => _skip = value),
            ),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('Videos'),
              value: _videos,
              onChanged: (value) => setState(() => _videos = value),
            ),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('Images'),
              value: _images,
              onChanged: (value) => setState(() => _images = value),
            ),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('Audio'),
              value: _audio,
              onChanged: (value) => setState(() => _audio = value),
            ),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('Documents'),
              value: _documents,
              onChanged: (value) => setState(() => _documents = value),
            ),
            const SizedBox(height: 6),
            DropdownButtonFormField<int>(
              value: _minSize,
              decoration: const InputDecoration(labelText: 'Minimum size'),
              items: const [
                DropdownMenuItem(value: 0, child: Text('Off')),
                DropdownMenuItem(value: 10 * 1024, child: Text('10 KB')),
                DropdownMenuItem(value: 50 * 1024, child: Text('50 KB')),
                DropdownMenuItem(value: 100 * 1024, child: Text('100 KB')),
                DropdownMenuItem(value: 500 * 1024, child: Text('500 KB')),
                DropdownMenuItem(value: 1024 * 1024, child: Text('1 MB')),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _minSize = value);
              },
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _folder,
              decoration: const InputDecoration(
                labelText: 'Save folder (optional)',
                hintText: 'e.g. Videos/Instagram',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final host = normalizeHost(_host.text);
            if (host.isEmpty) return;
            Navigator.of(context).pop(
              SiteRule(
                host: host,
                detectVideos: _videos,
                detectImages: _images,
                detectAudio: _audio,
                detectDocuments: _documents,
                minSizeBytes: _minSize,
                folder:
                    _folder.text.trim().isEmpty ? null : _folder.text.trim(),
                skip: _skip,
              ),
            );
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
