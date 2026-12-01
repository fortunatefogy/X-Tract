import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/vpn_server.dart';
import '../../services/vpn_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_ui.dart';

/// VPN controls rendered inside the existing Settings screen. Follows the
/// same group/card/row rhythm as the other settings sections.
class VpnSettingsSection extends StatefulWidget {
  const VpnSettingsSection({super.key});

  @override
  State<VpnSettingsSection> createState() => _VpnSettingsSectionState();
}

class _VpnSettingsSectionState extends State<VpnSettingsSection> {
  @override
  void initState() {
    super.initState();
    // Fetch lazily: only when the user enables the VPN or opens the picker.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      VpnService.instance.init();
    });
  }

  @override
  Widget build(BuildContext context) {
    final service = VpnService.instance;
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final palette = context.palette;
        final rows = <Widget>[
          _header(context, service),
          if (service.state == VpnState.error) _errorRow(context, service),
          _divider(palette),
          _autoRow(context, service),
          _divider(palette),
          _serverRow(context, service),
          if (service.isConnected) _divider(palette),
          if (service.isConnected) _stats(context, service),
          if (service.isOn) _divider(palette),
          if (service.isOn) _disconnect(context, service),
        ];
        return Padding(
          padding: const EdgeInsets.only(bottom: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('VPN'),
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(children: rows),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _divider(AppPalette palette) =>
      Divider(height: 1, color: palette.border, indent: 16);

  Widget _header(BuildContext context, VpnService service) {
    final palette = context.palette;
    final accent = _statusColor(service, palette);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: service.isBusy
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: accent,
                    ),
                  )
                : Icon(Icons.shield_outlined, size: 18, color: accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'VPN',
                  style: AppText.body(14, weight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  service.statusLabel,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.body(
                    12,
                    color: service.state == VpnState.error
                        ? palette.destructive
                        : palette.mutedForeground,
                  ),
                ),
              ],
            ),
          ),
          Switch(
            value: service.isOn,
            onChanged: (_) {
              HapticFeedback.lightImpact();
              service.toggle();
            },
          ),
        ],
      ),
    );
  }

  Widget _errorRow(BuildContext context, VpnService service) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              service.error ?? 'Connection failed.',
              style: AppText.body(12, color: palette.destructive),
            ),
          ),
          TextButton(
            onPressed: service.isBusy ? null : service.retry,
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  Widget _autoRow(BuildContext context, VpnService service) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Automatic server',
                  style: AppText.body(14, weight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  'Best relay by latency, speed and uptime',
                  style: AppText.body(12, color: palette.mutedForeground),
                ),
              ],
            ),
          ),
          Switch(
            value: service.autoSelect,
            onChanged: service.isBusy
                ? null
                : (value) {
                    HapticFeedback.selectionClick();
                    service.setAutoSelect(value);
                  },
          ),
        ],
      ),
    );
  }

  Widget _serverRow(BuildContext context, VpnService service) {
    final palette = context.palette;
    final server = service.selectedServer;
    return InkWell(
      onTap: () => _pickServer(context, service),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Server',
                    style: AppText.body(14, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    server == null
                        ? service.isLoadingServers
                            ? 'Loading servers…'
                            : 'Choose a server'
                        : '${server.label} · ${server.ip} · ${server.pingMs} ms · ${server.speedLabel}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.body(12, color: palette.mutedForeground),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              Icons.chevron_right,
              size: 20,
              color: palette.mutedForeground,
            ),
          ],
        ),
      ),
    );
  }

  Widget _stats(BuildContext context, VpnService service) {
    final palette = context.palette;
    final server = service.selectedServer;
    final since = service.connectedSince;
    final duration = since == null
        ? ''
        : _formatDuration(DateTime.now().difference(since));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (server != null)
            Text(
              '${server.label} · ${server.ip}'
              '${server.operatorName.isEmpty ? '' : ' · ${server.operatorName}'}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppText.body(12, color: palette.mutedForeground),
            ),
          if (duration.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              'Connected for $duration',
              style: AppText.body(12, color: palette.mutedForeground),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              _stat('Download', '${service.downloadMbps.toStringAsFixed(1)} Mbps'),
              _stat('Upload', '${service.uploadMbps.toStringAsFixed(1)} Mbps'),
              _stat('Total', _formatBytes(service.totalBytes)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stat(String label, String value) {
    final palette = context.palette;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppText.body(11, color: palette.mutedForeground)),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.body(13, weight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  Widget _disconnect(BuildContext context, VpnService service) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      child: SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed: service.disable,
          icon: Icon(Icons.power_settings_new, size: 18, color: palette.destructive),
          label: const Text('Disconnect'),
        ),
      ),
    );
  }

  Future<void> _pickServer(BuildContext context, VpnService service) async {
    if (service.servers.isEmpty) {
      await service.loadServers(force: true);
      if (!context.mounted) return;
    }
    if (service.servers.isEmpty) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(service.error ?? 'Could not load VPN servers.'),
        ),
      );
      return;
    }
    final selected = await showModalBottomSheet<VpnServer>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _VpnServerSheet(
        servers: service.servers,
        selected: service.selectedServer,
      ),
    );
    if (selected != null) {
      HapticFeedback.selectionClick();
      await service.selectServer(selected);
    }
  }

  Color _statusColor(VpnService service, AppPalette palette) {
    switch (service.state) {
      case VpnState.connected:
      case VpnState.connecting:
      case VpnState.reconnecting:
        return palette.accent;
      case VpnState.error:
        return palette.destructive;
      case VpnState.idle:
      case VpnState.loading:
      case VpnState.ready:
      case VpnState.preparing:
      case VpnState.disconnecting:
        return palette.mutedForeground;
    }
  }

  static String _formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);
    if (hours > 0) return '${hours}h ${minutes}m';
    if (minutes > 0) return '${minutes}m ${seconds}s';
    return '${seconds}s';
  }

  static String _formatBytes(int bytes) {
    const kb = 1024;
    const mb = kb * 1024;
    const gb = mb * 1024;
    if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(2)} GB';
    if (bytes >= mb) return '${(bytes / mb).toStringAsFixed(1)} MB';
    if (bytes >= kb) return '${(bytes / kb).toStringAsFixed(0)} KB';
    return '$bytes B';
  }
}

class _VpnServerSheet extends StatefulWidget {
  const _VpnServerSheet({required this.servers, this.selected});

  final List<VpnServer> servers;
  final VpnServer? selected;

  @override
  State<_VpnServerSheet> createState() => _VpnServerSheetState();
}

class _VpnServerSheetState extends State<_VpnServerSheet> {
  final TextEditingController _query = TextEditingController();
  String _filter = '';

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  List<VpnServer> get _filtered {
    final query = _filter.trim().toLowerCase();
    if (query.isEmpty) return widget.servers;
    return widget.servers
        .where((server) =>
            server.countryLong.toLowerCase().contains(query) ||
            server.countryShort.toLowerCase().contains(query) ||
            server.hostName.toLowerCase().contains(query) ||
            server.ip.contains(query))
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final servers = _filtered;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Container(
        height: MediaQuery.sizeOf(context).height * 0.85,
        decoration: BoxDecoration(
          color: palette.card,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppRadius.card),
          ),
          border: Border.all(color: palette.border),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.border,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Choose a server',
                        style: AppText.display(22, color: palette.foreground),
                      ),
                    ),
                    Text(
                      '${servers.length}',
                      style: AppText.body(12, color: palette.mutedForeground),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                child: TextField(
                  controller: _query,
                  onChanged: (value) => setState(() => _filter = value),
                  decoration: InputDecoration(
                    hintText: 'Search country, host or IP',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    filled: true,
                    fillColor: palette.input,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadius.inner),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: servers.isEmpty
                    ? Center(
                        child: Text(
                          'No matching servers',
                          style:
                              AppText.body(13, color: palette.mutedForeground),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(10, 0, 10, 16),
                        itemCount: servers.length,
                        separatorBuilder: (_, __) => Divider(
                          height: 1,
                          color: palette.border,
                          indent: 10,
                          endIndent: 10,
                        ),
                        itemBuilder: (context, index) {
                          final server = servers[index];
                          final isSelected =
                              widget.selected?.ip == server.ip;
                          return ListTile(
                            onTap: () => Navigator.of(context).pop(server),
                            title: Text(
                              '${server.countryLong.isEmpty ? 'Unknown' : server.countryLong} · ${server.ip}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.body(14,
                                  weight: FontWeight.w600),
                            ),
                            subtitle: Text(
                              '${server.pingMs} ms · ${server.speedLabel} · '
                              '${server.sessions} sessions · up ${server.uptimeLabel}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.body(11,
                                  color: palette.mutedForeground),
                            ),
                            trailing: isSelected
                                ? Icon(Icons.check,
                                    size: 20, color: palette.accent)
                                : null,
                            leading: Container(
                              width: 34,
                              height: 34,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: palette.muted,
                                shape: BoxShape.circle,
                              ),
                              child: Text(
                                server.countryShort.isEmpty
                                    ? '?'
                                    : server.countryShort.toUpperCase(),
                                style: AppText.label(10,
                                    color: palette.mutedForeground),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
