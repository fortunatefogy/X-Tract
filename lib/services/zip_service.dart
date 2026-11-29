import 'dart:io';
import 'dart:typed_data';

class ZipService {
  ZipService._();

  static final ZipService instance = ZipService._();

  static final List<int> _crcTable = List<int>.generate(256, (index) {
    var value = index;
    for (var bit = 0; bit < 8; bit++) {
      value = (value & 1) == 1 ? 0xEDB88320 ^ (value >> 1) : value >> 1;
    }
    return value;
  });

  int _crc32(List<int> bytes) {
    var crc = 0xFFFFFFFF;
    for (final byte in bytes) {
      crc = _crcTable[(crc ^ byte) & 0xFF] ^ (crc >> 8);
    }
    return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }

  Future<File> create({
    required List<File> files,
    required String outputPath,
  }) async {
    final output = File(outputPath);
    await output.parent.create(recursive: true);
    final sink = output.openWrite();
    final usedNames = <String, int>{};
    final central = BytesBuilder(copy: false);
    var offset = 0;
    var count = 0;
    try {
      for (final file in files) {
        if (!await file.exists()) continue;
        final bytes = await file.readAsBytes();
        final name = _uniqueName(file, usedNames);
        final nameBytes = Uint8List.fromList(name.codeUnits);
        final crc = _crc32(bytes);
        final modified = await file.lastModified();
        final local = BytesBuilder(copy: false);
        _writeU32(local, 0x04034B50);
        _writeU16(local, 20);
        _writeU16(local, 0x0800);
        _writeU16(local, 0);
        _writeU16(local, _dosTime(modified));
        _writeU16(local, _dosDate(modified));
        _writeU32(local, crc);
        _writeU32(local, bytes.length);
        _writeU32(local, bytes.length);
        _writeU16(local, nameBytes.length);
        _writeU16(local, 0);
        local.add(nameBytes);
        final localBytes = local.toBytes();
        sink.add(localBytes);
        sink.add(bytes);

        _writeU32(central, 0x02014B50);
        _writeU16(central, 20);
        _writeU16(central, 20);
        _writeU16(central, 0x0800);
        _writeU16(central, 0);
        _writeU16(central, _dosTime(modified));
        _writeU16(central, _dosDate(modified));
        _writeU32(central, crc);
        _writeU32(central, bytes.length);
        _writeU32(central, bytes.length);
        _writeU16(central, nameBytes.length);
        _writeU16(central, 0);
        _writeU16(central, 0);
        _writeU16(central, 0);
        _writeU16(central, 0);
        _writeU32(central, 0);
        _writeU32(central, offset);
        central.add(nameBytes);

        offset += localBytes.length + bytes.length;
        count++;
      }
      final centralBytes = central.toBytes();
      sink.add(centralBytes);
      final end = BytesBuilder(copy: false);
      _writeU32(end, 0x06054B50);
      _writeU16(end, 0);
      _writeU16(end, 0);
      _writeU16(end, count);
      _writeU16(end, count);
      _writeU32(end, centralBytes.length);
      _writeU32(end, offset);
      _writeU16(end, 0);
      sink.add(end.toBytes());
      await sink.flush();
    } finally {
      await sink.close();
    }
    return output;
  }

  String _uniqueName(File file, Map<String, int> used) {
    final raw = file.uri.pathSegments.last;
    final safe = raw.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final lower = safe.toLowerCase();
    final existing = used[lower];
    if (existing == null) {
      used[lower] = 1;
      return safe;
    }
    used[lower] = existing + 1;
    final dot = safe.lastIndexOf('.');
    final stem = dot > 0 ? safe.substring(0, dot) : safe;
    final extension = dot > 0 ? safe.substring(dot) : '';
    return '$stem ($existing)$extension';
  }

  int _dosTime(DateTime value) =>
      (value.hour << 11) | (value.minute << 5) | (value.second ~/ 2);

  int _dosDate(DateTime value) =>
      ((value.year - 1980).clamp(0, 127) << 9) | (value.month << 5) | value.day;

  void _writeU16(BytesBuilder builder, int value) {
    builder.add([value & 0xFF, (value >> 8) & 0xFF]);
  }

  void _writeU32(BytesBuilder builder, int value) {
    builder.add([
      value & 0xFF,
      (value >> 8) & 0xFF,
      (value >> 16) & 0xFF,
      (value >> 24) & 0xFF,
    ]);
  }
}
