import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:linky/services/persistence/json_file_store.dart';

void main() {
  late Directory directory;
  late File file;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('linky-store-test');
    file = File('${directory.path}/store.json');
  });

  tearDown(() async {
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  });

  test('writes and reads a map without leaving temporary files', () async {
    final store = JsonFileStore(() async => file);
    await store.write({'version': 2, 'theme': 'dark'});
    expect(await store.readMap(), {'version': 2, 'theme': 'dark'});
    expect(await File('${file.path}.tmp').exists(), isFalse);
  });

  test('reads both list files and versioned entry maps', () async {
    final store = JsonFileStore(() async => file);
    await file.writeAsString(jsonEncode([
      {'url': 'a'}
    ]));
    expect(await store.readList(), [
      {'url': 'a'},
    ]);
    await file.writeAsString(
      jsonEncode({
        'version': 1,
        'entries': [
          {'url': 'b'},
        ],
      }),
    );
    expect(await store.readList(), [
      {'url': 'b'},
    ]);
  });

  test('quarantines corrupt files and returns null', () async {
    final store = JsonFileStore(() async => file);
    await file.writeAsString('{not json');
    expect(await store.read(), isNull);
    expect(await File('${file.path}.corrupt').exists(), isTrue);
    expect(await file.exists(), isFalse);
  });

  test('debounces writes and flushes the latest value', () async {
    final store = JsonFileStore(
      () async => file,
      debounce: const Duration(milliseconds: 20),
    );
    store.scheduleWrite({'value': 1});
    store.scheduleWrite({'value': 2});
    store.scheduleWrite({'value': 3});
    await store.flush();
    expect(await store.readMap(), {'value': 3});
  });

  test('serializes concurrent writes so the last value wins', () async {
    final store = JsonFileStore(() async => file);
    await Future.wait([
      store.write({'value': 1}),
      store.write({'value': 2}),
      store.write({'value': 3}),
    ]);
    expect(await store.readMap(), {'value': 3});
  });
}
