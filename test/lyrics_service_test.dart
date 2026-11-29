import 'package:flutter_test/flutter_test.dart';
import 'package:linky/services/lyrics_service.dart';

void main() {
  test('prefers synced lyrics for LRC output', () {
    const result = LyricsResult(
      trackName: 'Song',
      artistName: 'Artist',
      synced: '[00:01.00]Hello',
      plain: 'Hello',
    );
    expect(result.hasLyrics, isTrue);
    expect(result.lrc, '[00:01.00]Hello');
  });

  test('wraps plain lyrics with metadata', () {
    const result = LyricsResult(
      trackName: 'Song',
      artistName: 'Artist',
      plain: 'First line\nSecond line',
    );
    final lrc = result.lrc;
    expect(lrc, contains('[ti:Song]'));
    expect(lrc, contains('[ar:Artist]'));
    expect(lrc, contains('First line'));
    expect(lrc, contains('Second line'));
  });

  test('empty lyrics are not treated as available', () {
    const result = LyricsResult(trackName: 'Song', artistName: 'Artist');
    expect(result.hasLyrics, isFalse);
    expect(result.lrc, isEmpty);
  });
}
