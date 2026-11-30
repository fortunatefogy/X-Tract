import 'package:hugeicons/hugeicons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/biometric_auth.dart';
import '../../services/download_service.dart';
import '../../services/library_lock.dart';
import '../../services/settings_service.dart';
import '../../l10n/app_localizations.dart';
import '../../services/shell_navigation.dart';
import '../../theme/app_theme.dart';
import '../../widgets/motion.dart';
import '../downloads/downloads_screen.dart';
import '../home/home_screen.dart';
import '../library/library_screen.dart';
import '../settings/settings_screen.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  static const _libraryTab = 2;

  int _index = 0;
  bool _backgrounded = false;
  final Set<int> _loaded = {0};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ShellNavigation.instance.requestedTab.addListener(_handleRequestedTab);
    SettingsService.instance.addListener(_handleSettingsChanged);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ShellNavigation.instance.requestedTab.removeListener(_handleRequestedTab);
    SettingsService.instance.removeListener(_handleSettingsChanged);
    super.dispose();
  }

  void _handleSettingsChanged() {
    if (!mounted) return;
    final visible = _tabs.map((tab) => tab.index).toSet();
    if (visible.contains(_index)) return;
    setState(() => _index = 0);
    LibraryLockController.instance.setActive(false);
  }

  static const _allTabs = <_ShellTab>[
    _ShellTab(
      0,
      HugeIcons.strokeRoundedHome01,
      HugeIcons.strokeRoundedHome02,
      'Home',
    ),
    _ShellTab(
      1,
      HugeIcons.strokeRoundedDownload02,
      HugeIcons.strokeRoundedDownload01,
      'Downloads',
    ),
    _ShellTab(
      2,
      HugeIcons.strokeRoundedFolder01,
      HugeIcons.strokeRoundedFolder02,
      'Library',
    ),
    _ShellTab(
      3,
      HugeIcons.strokeRoundedSettings01,
      HugeIcons.strokeRoundedSettings02,
      'Settings',
    ),
  ];

  List<_ShellTab> get _tabs {
    final settings = SettingsService.instance;
    return [
      for (final tab in _allTabs)
        if (tab.index == 0 ||
            (tab.index == 1 && settings.showDownloadsTab) ||
            (tab.index == 2 && settings.showLibraryTab) ||
            (tab.index == 3 && settings.showSettingsTab))
          tab,
    ];
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The biometric prompt pauses the activity; ignore it so unlocking is not
    // immediately undone, and switching tabs never re-prompts.
    if (BiometricAuth.isAuthenticating || BiometricAuth.justAuthenticated) {
      if (state == AppLifecycleState.resumed) _backgrounded = false;
      return;
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _backgrounded = true;
      return;
    }
    if (state != AppLifecycleState.resumed || !_backgrounded) return;
    _backgrounded = false;
    // With the full app lock enabled the lock gate already covers resume, so
    // only add a Library lock on top when the app itself is unlocked.
    if (_index == _libraryTab &&
        SettingsService.instance.libraryLockEnabled &&
        !SettingsService.instance.appLockEnabled &&
        !LibraryLockController.instance.authenticating) {
      LibraryLockController.instance.requestLock();
    }
  }

  void _requestLibraryLock() {
    if (SettingsService.instance.libraryLockEnabled) {
      LibraryLockController.instance.requestLock();
    }
  }

  void _handleRequestedTab() {
    final requested = ShellNavigation.instance.requestedTab.value;
    if (requested == null || !mounted) return;
    ShellNavigation.instance.consume();
    _openTab(requested);
  }

  void _openTab(int index) {
    if (index == _index) return;
    HapticFeedback.selectionClick();
    setState(() {
      _index = index;
      _loaded.add(index);
    });
    LibraryLockController.instance.setActive(index == _libraryTab);
    if (index == _libraryTab) _requestLibraryLock();
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final body = AnimatedTabView(
      index: _index,
      children: [
        _loaded.contains(0)
            ? HomeScreen(onOpenTab: _openTab)
            : const SizedBox.shrink(),
        _loaded.contains(1) ? const DownloadsScreen() : const SizedBox.shrink(),
        _loaded.contains(2)
            ? LibraryScreen(isActive: _index == _libraryTab)
            : const SizedBox.shrink(),
        _loaded.contains(3) ? const SettingsScreen() : const SizedBox.shrink(),
      ],
    );
    if (wide) {
      return Scaffold(
        body: Row(
          children: [
            SafeArea(
              right: false,
              child: _CometSideBar(
                index: _index,
                tabs: _tabs,
                onTap: _openTab,
              ),
            ),
            Expanded(child: body),
          ],
        ),
      );
    }
    return Scaffold(
      body: body,
      bottomNavigationBar: _CometBottomBar(
        index: _index,
        tabs: _tabs,
        onTap: _openTab,
      ),
    );
  }
}

class _CometBottomBar extends StatefulWidget {
  const _CometBottomBar({
    required this.index,
    required this.tabs,
    required this.onTap,
  });

  final int index;
  final List<_ShellTab> tabs;
  final ValueChanged<int> onTap;

  @override
  State<_CometBottomBar> createState() => __CometBottomBarState();
}

class __CometBottomBarState extends State<_CometBottomBar> {
  int _activeDownloads = -1;

  @override
  void initState() {
    super.initState();
    DownloadService.instance.addListener(_onDownloadsChanged);
  }

  @override
  void dispose() {
    DownloadService.instance.removeListener(_onDownloadsChanged);
    super.dispose();
  }

  void _onDownloadsChanged() {
    final count = DownloadService.instance.activeCount;
    if (!mounted || count == _activeDownloads) return;
    _activeDownloads = count;
    setState(() {});
  }


  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final activeDownloads = DownloadService.instance.activeCount;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: SafeArea(
        top: false,
        child: Container(
          height: 64,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: palette.card,
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(color: palette.border),
            boxShadow: AppShadow.floating,
          ),
          child: Row(
            children: [
              for (final tab in widget.tabs)
                Expanded(
                  child: _NavItem(
                    icon: tab.icon,
                    activeIcon: tab.activeIcon,
                    label: _tabLabel(AppLocalizations.of(context), tab),
                    selected: widget.index == tab.index,
                    badge: tab.index == 1 ? activeDownloads : 0,
                    onTap: () => widget.onTap(tab.index),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CometSideBar extends StatefulWidget {
  const _CometSideBar({
    required this.index,
    required this.tabs,
    required this.onTap,
  });

  final int index;
  final List<_ShellTab> tabs;
  final ValueChanged<int> onTap;

  @override
  State<_CometSideBar> createState() => __CometSideBarState();
}

class __CometSideBarState extends State<_CometSideBar> {
  int _activeDownloads = -1;

  @override
  void initState() {
    super.initState();
    DownloadService.instance.addListener(_onDownloadsChanged);
  }

  @override
  void dispose() {
    DownloadService.instance.removeListener(_onDownloadsChanged);
    super.dispose();
  }

  void _onDownloadsChanged() {
    final count = DownloadService.instance.activeCount;
    if (!mounted || count == _activeDownloads) return;
    _activeDownloads = count;
    setState(() {});
  }


  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final activeDownloads = DownloadService.instance.activeCount;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
      child: Container(
        width: 84,
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: palette.card,
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: palette.border),
          boxShadow: AppShadow.floating,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final tab in widget.tabs)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: _NavItem(
                  icon: tab.icon,
                  activeIcon: tab.activeIcon,
                  label: _tabLabel(AppLocalizations.of(context), tab),
                  selected: widget.index == tab.index,
                  badge: tab.index == 1 ? activeDownloads : 0,
                  onTap: () => widget.onTap(tab.index),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.selected,
    required this.badge,
    required this.onTap,
  });

  final List<List<dynamic>> icon;
  final List<List<dynamic>> activeIcon;
  final String label;
  final bool selected;
  final int badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = selected ? AppColors.primary : palette.mutedForeground;
    return Semantics(
      button: true,
      selected: selected,
      label: badge > 0
          ? '$label, $badge active download${badge == 1 ? '' : 's'}'
          : label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.inner),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOut,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(
                      color: selected ? palette.accent : Colors.transparent,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: HugeIcon(
                      icon: selected ? activeIcon : icon,
                      size: 19,
                      color: color,
                    ),
                  ),
                  if (badge > 0)
                    Positioned(
                      top: -4,
                      right: 2,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        constraints: const BoxConstraints(minWidth: 16),
                        height: 16,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: palette.card, width: 1.5),
                        ),
                        child: Text(
                          '$badge',
                          style: AppText.body(11,
                              weight: FontWeight.w800, color: Colors.white),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: AppText.body(
                  10,
                  weight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShellTab {
  const _ShellTab(this.index, this.icon, this.activeIcon, this.label);

  final int index;
  final List<List<dynamic>> icon;
  final List<List<dynamic>> activeIcon;
  final String label;
}

String _tabLabel(AppLocalizations l10n, _ShellTab tab) => switch (tab.index) {
      0 => l10n.tabHome,
      1 => l10n.tabDownloads,
      2 => l10n.tabLibrary,
      3 => l10n.tabSettings,
      _ => tab.label,
    };
