import 'package:hugeicons/hugeicons.dart';
import 'package:flutter/material.dart';

import '../../services/failed_scan_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_ui.dart';
import '../browser/media_browser_screen.dart';

class FailedScansScreen extends StatelessWidget {
  const FailedScansScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final service = FailedScanService.instance;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: service,
          builder: (context, _) {
            final entries = service.entries;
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
                        'Failed links',
                        style: AppText.display(26, color: palette.foreground),
                      ),
                    ),
                    if (entries.isNotEmpty)
                      RoundIconButton(
                        icon: HugeIcons.strokeRoundedDelete02,
                        tooltip: 'Clear',
                        color: palette.destructive,
                        onPressed: service.clear,
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                if (entries.isEmpty)
                  const EmptyState(
                    icon: HugeIcons.strokeRoundedCheckmarkCircle02,
                    title: 'Nothing failed',
                    message: 'Links that fail to scan will be listed here.',
                  )
                else
                  for (final entry in entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.url,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.body(13, weight: FontWeight.w700),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${entry.attempts} attempt(s) · ${entry.error}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.body(
                                11,
                                color: palette.mutedForeground,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                FilledButton.tonalIcon(
                                  onPressed: () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => MediaBrowserScreen(
                                        initialUrl: entry.url,
                                      ),
                                    ),
                                  ),
                                  icon: const HugeIcon(
                                    icon: HugeIcons.strokeRoundedRefresh,
                                    size: 16,
                                  ),
                                  label: const Text('Retry'),
                                ),
                                const Spacer(),
                                TextButton(
                                  onPressed: () => service.remove(entry.url),
                                  child: const Text('Remove'),
                                ),
                              ],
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
}
