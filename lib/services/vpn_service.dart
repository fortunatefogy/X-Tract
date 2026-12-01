import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../models/vpn_server.dart';
import 'persistence/json_file_store.dart';
import 'vpn_gate_service.dart';

enum VpnState {
  idle,
  loading,
  ready,
  preparing,
  connecting,
  reconnecting,
  connected,
  disconnecting,
  error,
}

/// Owns the VPN lifecycle: server directory, selection, permission, tunnel
/// state and live counters. Native work is delegated to `linky/vpn`.
class VpnService extends ChangeNotifier {
  VpnService._() {
    _store = JsonFileStore(_storeFile);
  }

  static final VpnService instance = VpnService._();

  static const MethodChannel _channel = MethodChannel('linky/vpn');
  static const Duration _connectTimeout = Duration(seconds: 18);

  late final JsonFileStore _store;

  List<VpnServer> _servers = const [];
  VpnServer? _selected;
  bool _autoSelect = true;
  String? _lastServerIp;
  VpnState _state = VpnState.idle;
  String _message = 'Off';
  String? _error;
  Future<void>? _initFuture;
  bool _loading = false;
  Future<void>? _loadFuture;
  bool _manualStop = false;
  bool _everConnected = false;
  bool _sawProgress = false;
  bool _wantOn = false;
  bool _fallingBack = false;
  int _fallbackCount = 0;
  static const int _maxFallbacks = 3;
  int _op = 0;
  Timer? _watchdog;

  DateTime? _connectedSince;
  int _inBytes = 0;
  int _outBytes = 0;
  double _downBps = 0;
  double _upBps = 0;

  List<VpnServer> get servers => List.unmodifiable(_servers);
  VpnServer? get selectedServer => _selected;
  bool get autoSelect => _autoSelect;
  VpnState get state => _state;
  String get message => _message;
  String? get error => _error;
  DateTime? get connectedSince => _connectedSince;
  int get inBytes => _inBytes;
  int get outBytes => _outBytes;

  double get downloadMbps => _downBps * 8 / 1000000;
  double get uploadMbps => _upBps * 8 / 1000000;
  int get totalBytes => _inBytes + _outBytes;

  bool get isLoadingServers => _loading;
  bool get isBusy =>
      _state == VpnState.loading ||
      _state == VpnState.preparing ||
      _state == VpnState.connecting ||
      _state == VpnState.reconnecting ||
      _state == VpnState.disconnecting;

  /// True while the toggle should read as "on" (including transitions and the
  /// initial server fetch the user triggered by enabling the VPN).
  bool get isOn =>
      _wantOn ||
      _state == VpnState.preparing ||
      _state == VpnState.connecting ||
      _state == VpnState.reconnecting ||
      _state == VpnState.connected ||
      _state == VpnState.disconnecting;

  bool get isConnected => _state == VpnState.connected;

  String get statusLabel {
    switch (_state) {
      case VpnState.idle:
        return 'Off';
      case VpnState.loading:
        return 'Fetching servers…';
      case VpnState.ready:
        return _selected == null
            ? 'Ready'
            : 'Disconnected · ${_selected!.label}';
      case VpnState.preparing:
        return 'Requesting VPN permission…';
      case VpnState.connecting:
        return 'Connecting to ${_selected?.label ?? 'server'}…';
      case VpnState.reconnecting:
        return 'Reconnecting…';
      case VpnState.connected:
        return 'Connected · ${_selected?.label ?? 'VPN'}';
      case VpnState.disconnecting:
        return 'Disconnecting…';
      case VpnState.error:
        return _error ?? 'Connection failed';
    }
  }

  List<String> get countries {
    final names = <String>{
      for (final server in _servers)
        if (server.countryLong.isNotEmpty) server.countryLong,
    }.toList()
      ..sort();
    return names;
  }

  Future<void> init() => _initFuture ??= _initialize();

  Future<void> _initialize() async {
    _channel.setMethodCallHandler(_onNative);
    try {
      final decoded = await _store.readMap();
      if (decoded != null) {
        _autoSelect = decoded['autoSelect'] as bool? ?? true;
        _lastServerIp = decoded['lastServerIp'] as String?;
      }
    } catch (_) {}
    try {
      final snapshot = await _channel.invokeMapMethod<String, dynamic>('status');
      if (snapshot != null && snapshot['active'] == true) {
        _everConnected = true;
        _connectedSince = DateTime.now();
        _state = VpnState.connected;
        _message = 'Connected';
        notifyListeners();
      }
    } on MissingPluginException {
      // Non-Android host; the UI will surface this on connect.
    } catch (_) {}
  }

  Future<void> loadServers({bool force = false, bool silent = false}) async {
    if (_loading) return _loadFuture ?? Future<void>.value();
    if (_servers.isNotEmpty && !force) return;
    _loading = true;
    final completer = Completer<void>();
    _loadFuture = completer.future;
    final wasOn = isOn;
    if (!wasOn && !silent) {
      _setState(VpnState.loading, 'Fetching VPN Gate servers…');
    } else {
      notifyListeners();
    }
    try {
      final fetched = await VpnGateService.instance.fetch();
      _servers = fetched;
      _error = null;
      if (wasOn) {
        // Never swap the profile a live tunnel is using mid-session.
        _selected = _matchPersisted(fetched) ?? _selected;
      } else if (_autoSelect) {
        _selected = fetched.first;
      } else if (_selected != null) {
        _selected = _matchPersisted(fetched) ?? _selected;
      } else {
        // Restore the server the user picked on a previous run.
        _selected = _matchPersisted(fetched) ?? fetched.first;
      }
      if (!wasOn && !silent) {
        _setState(VpnState.ready, statusLabel);
      }
    } on VpnGateException catch (error) {
      _error = error.message;
      if (!wasOn && !silent) _setState(VpnState.error, error.message);
    } catch (error) {
      _error = 'Could not load VPN servers.';
      if (!wasOn && !silent) _setState(VpnState.error, _error!);
      debugPrint('VpnService: $error');
    } finally {
      _loading = false;
      _loadFuture = null;
      notifyListeners();
      completer.complete();
    }
  }

  VpnServer? _matchPersisted(List<VpnServer> list) {
    final ip = _lastServerIp;
    if (ip == null || ip.isEmpty) return null;
    for (final server in list) {
      if (server.ip == ip) return server;
    }
    return null;
  }

  Future<void> setAutoSelect(bool value) async {
    if (_autoSelect == value) return;
    _autoSelect = value;
    if (value && !isOn && _servers.isNotEmpty) {
      _selected = _servers.first;
    }
    notifyListeners();
    await _persist();
  }

  Future<void> selectServer(VpnServer server) async {
    final wasOn = isOn;
    _fallbackCount = 0;
    _selected = server;
    _lastServerIp = server.ip;
    _autoSelect = false;
    await _persist();
    notifyListeners();
    if (wasOn) {
      await _switchTo(server);
    } else if (_state == VpnState.error) {
      _error = null;
      _setState(VpnState.ready, statusLabel);
    }
  }

  Future<void> toggle() async {
    if (isOn || _state == VpnState.disconnecting) {
      await disable();
    } else {
      await enable();
    }
  }

  Future<void> enable() async {
    if (isOn) return;
    _error = null;
    _wantOn = true;
    _fallbackCount = 0;
    notifyListeners();
    if (_servers.isEmpty) {
      await loadServers();
      if (!_wantOn) return;
      if (_servers.isEmpty) {
        _wantOn = false;
        notifyListeners();
        return;
      }
    }
    final server = _selected ?? _servers.first;
    _selected = server;
    await _connect(server);
  }

  Future<void> disable() async {
    _op++;
    _wantOn = false;
    _fallingBack = false;
    _fallbackCount = 0;
    _cancelWatchdog();
    _manualStop = true;
    _setState(VpnState.disconnecting, 'Disconnecting…');
    try {
      await _channel.invokeMethod<bool>('disconnect');
    } catch (_) {}
    _resetStats();
    _connectedSince = null;
    _everConnected = false;
    _setState(VpnState.idle, 'Off');
  }

  Future<void> retry() async {
    if (_servers.isEmpty) {
      await loadServers(force: true);
    }
    if (_servers.isEmpty) return;
    _fallbackCount = 0;
    await _connect(_selected ?? _servers.first);
  }

  Future<void> _switchTo(VpnServer server) async {
    _op++;
    _cancelWatchdog();
    final op = _op;
    _setState(VpnState.connecting, 'Switching to ${server.label}…');
    try {
      await _channel.invokeMethod<bool>('disconnect');
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (op != _op) return;
    await _connect(server);
  }

  Future<void> _connect(VpnServer server) async {
    final op = ++_op;
    _manualStop = false;
    _sawProgress = false;
    _fallingBack = false;
    _wantOn = true;
    _error = null;
    _resetStats();
    _setState(VpnState.preparing, 'Requesting VPN permission…');
    bool granted;
    try {
      granted = await _channel.invokeMethod<bool>('preparePermission') ?? false;
    } on MissingPluginException {
      _fail('The VPN feature is only available on Android.');
      return;
    } catch (error) {
      _fail('Could not request VPN permission: $error');
      return;
    }
    if (op != _op) return;
    if (!granted) {
      _fail('VPN permission was denied. Enable it in system settings.');
      return;
    }
    _lastServerIp = server.ip;
    unawaited(_persist());
    _setState(VpnState.connecting, 'Connecting to ${server.label}…');
    _startWatchdog(op);
    bool started;
    try {
      started = await _channel.invokeMethod<bool>('connect', {
            'config': server.configBase64,
            'label': server.label,
          }) ??
          false;
    } on MissingPluginException {
      _fail('The VPN feature is only available on Android.');
      return;
    } catch (error) {
      _fail('Could not start the VPN engine: $error');
      return;
    }
    if (op != _op) return;
    if (!started) {
      if (_fallback()) return;
      _fail('Could not launch this server. Try another one.');
    }
  }

  /// Moves to the next-ranked relay when automatic selection is on. Returns
  /// false when no fallback is possible (manual choice or retry budget spent).
  bool _fallback() {
    if (!_autoSelect || _manualStop) return false;
    if (_fallbackCount >= _maxFallbacks || _servers.length < 2) return false;
    final current = _selected;
    var index = current == null
        ? -1
        : _servers.indexWhere((server) => server.ip == current.ip);
    if (index < 0) index = 0;
    final nextIndex = index + 1;
    if (nextIndex >= _servers.length) return false;
    final next = _servers[nextIndex];
    _fallbackCount++;
    _fallingBack = true;
    _selected = next;
    _lastServerIp = next.ip;
    unawaited(_persist());
    _error = null;
    _cancelWatchdog();
    _setState(VpnState.reconnecting, 'Trying ${next.label}…');
    final op = _op;
    unawaited(_channel.invokeMethod<bool>('disconnect').catchError((_) => false));
    unawaited(Future<void>.delayed(const Duration(milliseconds: 700), () {
      if (op != _op || !_wantOn) return;
      _connect(next);
    }));
    return true;
  }

  void _startWatchdog(int op) {
    _cancelWatchdog();
    _watchdog = Timer(_connectTimeout, () {
      if (op != _op) return;
      if (_state == VpnState.connecting || _state == VpnState.reconnecting) {
        unawaited(_channel.invokeMethod<bool>('disconnect').catchError((_) => false));
        if (_fallback()) return;
        _fail(
          _everConnected
              ? 'The tunnel dropped and could not recover.'
              : 'The relay did not answer in time. Try another server.',
        );
      }
    });
  }

  void _cancelWatchdog() {
    _watchdog?.cancel();
    _watchdog = null;
  }

  void _resetStats() {
    _inBytes = 0;
    _outBytes = 0;
    _downBps = 0;
    _upBps = 0;
  }

  void _setState(VpnState state, String message) {
    _state = state;
    _message = message;
    notifyListeners();
  }

  void _fail(String message) {
    _cancelWatchdog();
    _wantOn = false;
    _fallingBack = false;
    _error = message;
    _everConnected = false;
    _connectedSince = null;
    _resetStats();
    _setState(VpnState.error, message);
  }

  Future<void> _onNative(MethodCall call) async {
    switch (call.method) {
      case 'onVpnState':
        _handleState(call.arguments);
        break;
      case 'onVpnStats':
        _handleStats(call.arguments);
        break;
    }
  }

  void _handleState(Object? raw) {
    if (raw is! Map) return;
    final level = raw['level']?.toString();
    final state = raw['state']?.toString().toUpperCase();
    final message = raw['message']?.toString();

    // While a fallback is scheduled, the old session's exit/auth events are
    // expected noise and must not cascade into another fallback.
    if (_fallingBack && level != 'LEVEL_CONNECTED') return;

    if (level == 'LEVEL_CONNECTED' ||
        (level == null && state != null && state.contains('CONNECTED') && !state.contains('NOT'))) {
      _cancelWatchdog();
      _everConnected = true;
      _fallingBack = false;
      _fallbackCount = 0;
      _connectedSince ??= DateTime.now();
      _error = null;
      _setState(VpnState.connected, 'Connected');
      return;
    }

    if (level == 'LEVEL_AUTH_FAILED') {
      unawaited(_channel.invokeMethod<bool>('disconnect').catchError((_) => false));
      if (_fallback()) return;
      _fail('The relay rejected authentication. Try another server.');
      return;
    }

    if (level == 'LEVEL_NOTCONNECTED') {
      if (_manualStop || _state == VpnState.disconnecting) {
        _setState(VpnState.idle, 'Off');
        return;
      }
      if (_state == VpnState.connected || _everConnected) {
        _cancelWatchdog();
        _fail('The tunnel was closed by the relay.');
        return;
      }
      if (_state == VpnState.connecting || _state == VpnState.reconnecting) {
        // A teardown before any progress is usually a previous session's exit
        // (e.g. while switching servers). Progress followed by teardown is a
        // real failure, so surface it immediately.
        if (_sawProgress) {
          if (_fallback()) return;
          _fail('Could not establish the tunnel. Try another server.');
        }
        return;
      }
      _setState(VpnState.idle, 'Off');
      return;
    }

    final connectingLevel = level == 'LEVEL_START' ||
        level == 'LEVEL_CONNECTING_SERVER_REPLIED' ||
        level == 'LEVEL_CONNECTING_NO_SERVER_REPLY_YET' ||
        level == 'LEVEL_WAITING_FOR_USER_INPUT' ||
        level == 'LEVEL_NONETWORK' ||
        (level != null && level.startsWith('LEVEL_CONNECTING'));
    if (connectingLevel) {
      _sawProgress = true;
      if (_state == VpnState.connected || _everConnected) {
        _setState(VpnState.reconnecting, 'Reconnecting…');
      } else if (_state == VpnState.connecting) {
        _message = 'Connecting…';
        notifyListeners();
      }
      return;
    }

    if (message != null && message.isNotEmpty && _state == VpnState.connecting) {
      _message = 'Connecting…';
      notifyListeners();
    }
  }

  void _handleStats(Object? raw) {
    if (raw is! Map) return;
    _inBytes = (raw['inBytes'] as num?)?.toInt() ?? _inBytes;
    _outBytes = (raw['outBytes'] as num?)?.toInt() ?? _outBytes;
    _downBps = (raw['diffIn'] as num?)?.toDouble() ?? 0;
    _upBps = (raw['diffOut'] as num?)?.toDouble() ?? 0;
    notifyListeners();
  }

  Future<void> _persist() async {
    try {
      await _store.write({
        'version': 1,
        'autoSelect': _autoSelect,
        'lastServerIp': _lastServerIp,
      });
    } catch (_) {}
  }

  Future<File> _storeFile() async {
    final support = await getApplicationSupportDirectory();
    return File('${support.path}/linky_vpn.json');
  }
}
