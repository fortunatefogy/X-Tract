import 'package:flutter_test/flutter_test.dart';
import 'package:linky/models/playlist_entry.dart';
import 'package:linky/services/observer_service.dart';

void main() {
  test('diffs playlist entries by id or url', () {
    const entries = [
      PlaylistEntry(url: 'https://example.com/1', title: 'One', id: 'a'),
      PlaylistEntry(url: 'https://example.com/2', title: 'Two', id: 'b'),
      PlaylistEntry(url: 'https://example.com/3', title: 'Three'),
      PlaylistEntry(url: 'https://example.com/4', title: 'Four'),
    ];
    final fresh = ObserverService.unseen(
      entries,
      {'a', 'https://example.com/3'},
    );
    expect(fresh.map((entry) => entry.title), ['Two', 'Four']);
    expect(
      ObserverService.unseen(entries, {'a', 'b', 'https://example.com/3', 'https://example.com/4'}),
      isEmpty,
    );
  });
}
