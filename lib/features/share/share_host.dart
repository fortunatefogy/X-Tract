import 'package:flutter/material.dart';

import '../../services/shell_navigation.dart';
import '../../services/shared_link_channel.dart';
import '../../services/platform_extractor.dart';
import '../browser/media_browser_screen.dart';
import '../settings/engine_screen.dart';
import '../shell/app_shell.dart';
import 'share_popup_screen.dart';

class ShareHost extends StatefulWidget {
  const ShareHost({
    super.key,
    this.startInShareMode = false,
    this.initialText,
  });

  final bool startInShareMode;
  final String? initialText;

  @override
  State<ShareHost> createState() => _ShareHostState();
}

class _ShareHostState extends State<ShareHost> {
  late final SharedLinkChannel _channel;
  late bool _shareMode = widget.startInShareMode;
  late String? _text = widget.initialText;
  bool _hidden = false;

  @override
  void initState() {
    super.initState();
    _channel = SharedLinkChannel(listen: true);
    _channel.onSharedText = _handleSharedText;
    _channel.onLaunchModeChanged = _handleLaunchModeChanged;
    _channel.onOpenDownloads = _handleOpenDownloads;
    _channel.onAppHidden = _handleAppHidden;
    _channel.onOpenBrowser = _handleOpenBrowser;
    if (_shareMode) _notifyReady();
  }

  @override
  void dispose() {
    super.dispose();
  }

  void _notifyReady() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _shareMode) SharedLinkChannel.shareReady();
    });
  }

  void _handleSharedText(String text) {
    if (!mounted) return;
    final uri = Uri.tryParse(text);
    if (uri != null && uri.scheme == 'linky') {
      if (_handleDeepLink(uri)) return;
    }
    setState(() {
      _shareMode = true;
      _hidden = false;
      _text = text;
    });
    _notifyReady();
  }

  bool _handleDeepLink(Uri uri) {
    if (uri.host == 'settings' && uri.pathSegments.contains('engine')) {
      setState(() {
        _shareMode = false;
        _hidden = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const EngineScreen()),
        );
      });
      return true;
    }
    if (uri.host == 'engine') {
      setState(() {
        _shareMode = false;
        _hidden = false;
      });
      _runEngineCommand(uri.pathSegments.contains('rollback'));
      return true;
    }
    return false;
  }

  Future<void> _runEngineCommand(bool rollback) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          rollback
              ? 'Rolling back the extractor engine...'
              : 'Updating extractor engine...',
        ),
        duration: const Duration(minutes: 5),
      ),
    );
    final extractor = PlatformExtractor();
    try {
      if (rollback) {
        await extractor.rollbackEngine();
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Engine rolled back. Restart Linky to apply.'),
          ),
        );
      } else {
        final result = await extractor.updateEngine();
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'Engine downloaded: yt-dlp ${result['yt_dlp'] ?? ''}, '
              'EJS ${result['yt_dlp_ejs'] ?? ''}. Restart to apply.',
            ),
          ),
        );
      }
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('Engine command failed: $error')),
      );
    }
  }

  void _handleLaunchModeChanged(bool shareMode) {
    if (!mounted) return;
    if (shareMode && _shareMode) {
      if (_hidden) setState(() => _hidden = false);
      return;
    }
    setState(() {
      _shareMode = shareMode;
      _hidden = false;
    });
    if (shareMode) _notifyReady();
  }

  void _handleAppHidden(bool hidden) {
    if (!mounted || _hidden == hidden) return;
    setState(() => _hidden = hidden);
  }

  void _handleOpenDownloads(bool _) {
    if (_shareMode) setState(() => _shareMode = false);
    setState(() => _hidden = false);
    ShellNavigation.instance.openTab(1);
  }

  void _handleOpenBrowser(String url) {
    if (!mounted) return;
    setState(() {
      _shareMode = false;
      _hidden = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => MediaBrowserScreen(initialUrl: url),
        ),
      );
    });
  }

  Future<void> _openBrowserFromSheet(String url) async {
    try {
      await SharedLinkChannel.openInBrowser(url);
    } catch (_) {
      _handleOpenBrowser(url);
    }
  }

  Future<void> _closePopup() async {
    if (!widget.startInShareMode) {
      if (mounted) setState(() => _shareMode = false);
      await SharedLinkChannel.minimizePopup();
      return;
    }
    await SharedLinkChannel.closePopup();
  }

  Future<void> _minimizeAfterDownload(int _) async {
    if (!widget.startInShareMode) {
      if (mounted) setState(() => _shareMode = false);
      await SharedLinkChannel.minimizePopup();
      return;
    }
    await SharedLinkChannel.minimizePopup();
  }

  @override
  Widget build(BuildContext context) {
    if (_hidden && !_shareMode) {
      return const Scaffold(
        backgroundColor: Colors.transparent,
        body: SizedBox.expand(),
      );
    }
    if (!_shareMode) return const AppShell();
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SharePopupScreen(
        initialText: _text,
        onClose: _closePopup,
        onDownloadQueued: _minimizeAfterDownload,
        onOpenBrowser: _openBrowserFromSheet,
      ),
    );
  }
}
