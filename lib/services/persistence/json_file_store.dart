import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

typedef JsonStorePathResolver = Future<File> Function();

/// Versioned JSON persistence with atomic writes, optional debouncing, and
/// corrupted-file quarantine.
///
/// Writes go to `<file>.tmp` and are renamed over the destination so a crash
/// mid-write cannot leave a half-written settings file. Services remain
/// responsible for their own schema/version fields.
class JsonFileStore {
  JsonFileStore(
    this._resolvePath, {
    this.debounce = Duration.zero,
    this.onError,
  });

  final JsonStorePathResolver _resolvePath;
  final Duration debounce;
  final void Function(Object error, StackTrace stack)? onError;

  Timer? _debounceTimer;
  Object? _queuedValue;
  bool _hasQueuedValue = false;
  Future<void> _tail = Future<void>.value();

  /// Reads any JSON value. A corrupt file is renamed to `<file>.corrupt` and
  /// `null` is returned so the caller can start from defaults.
  Future<Object?> read() async {
    final File file;
    try {
      file = await _resolvePath();
    } catch (error, stack) {
      _report(error, stack);
      return null;
    }
    if (!await file.exists()) return null;
    try {
      return jsonDecode(await file.readAsString());
    } on FormatException catch (error, stack) {
      await _quarantine(file);
      _report(error, stack);
      return null;
    } catch (error, stack) {
      _report(error, stack);
      return null;
    }
  }

  Future<Map<String, dynamic>?> readMap() async {
    final value = await read();
    if (value is Map) return Map<String, dynamic>.from(value);
    return null;
  }

  Future<List<dynamic>?> readList() async {
    final value = await read();
    if (value is List) return value;
    if (value is Map && value['entries'] is List) {
      return value['entries'] as List<dynamic>;
    }
    return null;
  }

  /// Queues an immediate write. Concurrent calls are serialized so the last
  /// value always wins and temporary files never collide.
  Future<void> write(Object value) {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _queuedValue = null;
    _hasQueuedValue = false;
    _tail = _tail.then((_) => _writeNow(value));
    return _tail;
  }

  /// Coalesces writes inside [debounce]. Call [flush] before app exit if the
  /// final value must be on disk.
  void scheduleWrite(Object value) {
    _queuedValue = value;
    _hasQueuedValue = true;
    _debounceTimer?.cancel();
    if (debounce <= Duration.zero) {
      unawaited(flush());
      return;
    }
    _debounceTimer = Timer(debounce, () {
      _debounceTimer = null;
      unawaited(flush());
    });
  }

  Future<void> flush() async {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    if (!_hasQueuedValue) return _tail;
    final value = _queuedValue;
    _queuedValue = null;
    _hasQueuedValue = false;
    return write(value as Object);
  }

  Future<void> _writeNow(Object value) async {
    try {
      final file = await _resolvePath();
      await file.parent.create(recursive: true);
      final temporary = File('${file.path}.tmp');
      final handle = await temporary.open(mode: FileMode.write);
      try {
        await handle.writeString(jsonEncode(value));
        await handle.flush();
      } finally {
        await handle.close();
      }
      try {
        await temporary.rename(file.path);
      } on FileSystemException {
        // Windows cannot rename over an existing file; Android/Linux can.
        if (await file.exists()) await file.delete();
        await temporary.rename(file.path);
      }
    } catch (error, stack) {
      _report(error, stack);
    }
  }

  Future<void> _quarantine(File file) async {
    try {
      final corrupt = File('${file.path}.corrupt');
      if (await corrupt.exists()) await corrupt.delete();
      await file.rename(corrupt.path);
    } catch (error, stack) {
      _report(error, stack);
    }
  }

  void _report(Object error, StackTrace stack) {
    final handler = onError;
    if (handler != null) {
      handler(error, stack);
      return;
    }
    debugPrint('JsonFileStore: $error');
  }
}
