import 'package:flutter_test/flutter_test.dart';
import 'package:linky/services/downloader_utils.dart';

void main() {
  test('reorders the queue within bounds', () {
    const ids = ['a', 'b', 'c'];

    expect(reorderQueue(ids, 'c', -1), ['a', 'c', 'b']);
    expect(reorderQueue(ids, 'a', 1), ['b', 'a', 'c']);
    expect(reorderQueue(ids, 'a', -1), ['a', 'b', 'c']);
    expect(reorderQueue(ids, 'c', 5), ['a', 'b', 'c']);
    expect(reorderQueue(ids, 'missing', 1), ['a', 'b', 'c']);
    expect(reorderQueue(const [], 'a', 1), isEmpty);
  });
}
