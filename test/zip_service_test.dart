import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:linky/services/zip_service.dart';

void main() {
  test('creates a store-only zip with all selected files', () async {
    final temp = await Directory.systemTemp.createTemp('linky_zip_test');
    addTearDown(() async {
      try {
        await temp.delete(recursive: true);
      } catch (_) {}
    });
    final first = File('${temp.path}/photo.jpg');
    await first.writeAsBytes(List<int>.generate(128, (index) => index));
    final duplicate = File('${temp.path}/nested/photo.jpg');
    await duplicate.parent.create(recursive: true);
    await duplicate.writeAsBytes([9, 8, 7]);
    final out = File('${temp.path}/gallery.zip');

    await ZipService.instance.create(
      files: [first, duplicate],
      outputPath: out.path,
    );

    final bytes = await out.readAsBytes();
    expect(bytes.length, greaterThan(22));
    expect(bytes.sublist(0, 4), [0x50, 0x4B, 0x03, 0x04]);
    final eocd = bytes.length - 22;
    expect(bytes.sublist(eocd, eocd + 4), [0x50, 0x4B, 0x05, 0x06]);
    final entries = bytes[eocd + 10] | (bytes[eocd + 11] << 8);
    expect(entries, 2);
    final text = String.fromCharCodes(bytes);
    expect(text.contains('photo.jpg'), isTrue);
    expect(text.contains('photo (1).jpg'), isTrue);
  });
}
