import 'package:flutter_test/flutter_test.dart';
import 'package:linky/models/media_chapter.dart';
import 'package:linky/services/subtitle_service.dart';

void main() {
  test('parses WebVTT cues and strips markup', () {
    final cues = SubtitleService.parse('''
WEBVTT

00:00:01.000 --> 00:00:03.500
<v Speaker>Hello</v> world

00:01:05.250 --> 00:01:07.000
Second line
''');
    expect(cues, hasLength(2));
    expect(cues.first.start, const Duration(seconds: 1));
    expect(cues.first.end, const Duration(seconds: 3, milliseconds: 500));
    expect(cues.first.text, 'Hello world');
    expect(
      cues.last.start,
      const Duration(minutes: 1, seconds: 5, milliseconds: 250),
    );
  });

  test('parses SRT timestamps with commas', () {
    final cues = SubtitleService.parse('''
1
00:00:05,120 --> 00:00:06,400
Line one
''');
    expect(cues.single.start, const Duration(seconds: 5, milliseconds: 120));
    expect(cues.single.text, 'Line one');
  });

  test('converts cues to SRT, VTT and ASS', () {
    const cues = [
      SubtitleCue(
        start: Duration(seconds: 1, milliseconds: 250),
        end: Duration(seconds: 2, milliseconds: 500),
        text: 'Hello',
      ),
    ];
    expect(
        SubtitleService.toSrt(cues), contains('00:00:01,250 --> 00:00:02,500'));
    expect(SubtitleService.toVtt(cues), startsWith('WEBVTT'));
    expect(
        SubtitleService.toVtt(cues), contains('00:00:01.250 --> 00:00:02.500'));
    expect(SubtitleService.toAss(cues), contains('Dialogue: 0,00:00:01.25'));
    expect(SubtitleService.toAss(cues), contains('Hello'));
  });

  test('chapter json round-trips', () {
    const chapter =
        MediaChapter(title: 'Intro', startSeconds: 4, endSeconds: 9);
    final restored = MediaChapter.fromJson(chapter.toJson());
    expect(restored.title, 'Intro');
    expect(restored.startSeconds, 4);
    expect(restored.endSeconds, 9);
  });
}
