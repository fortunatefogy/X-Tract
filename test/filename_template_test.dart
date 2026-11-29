import 'package:flutter_test/flutter_test.dart';
import 'package:linky/models/download_options.dart';
import 'package:linky/models/media_item.dart';
import 'package:linky/services/filename_template.dart';

void main() {
  const item = MediaItem(
    url: 'https://cdn.example.com/files/clip.mp4',
    type: 'video',
    title: 'A: great/video',
    uploader: 'Creator',
    height: 1080,
    mimeType: 'video/mp4',
  );

  test('renders tokens and sanitises invalid filename characters', () {
    final name = FilenameTemplate.render(
      '{uploader} - {title} [{quality}] {site} {date}',
      item,
      now: DateTime(2026, 11, 28),
    );
    expect(name, 'Creator - A great video [1080p] cdn.example.com 2026-11-28');
  });

  test('falls back to the title when the template is empty', () {
    expect(FilenameTemplate.render('', item), 'A great video');
  });

  test('unknown tokens are removed without leaving braces', () {
    expect(
      FilenameTemplate.render('{title} {unknown}', item),
      'A great video',
    );
  });

  test('option and preset json round-trips', () {
    const options = DownloadOptions(
      mode: 'video',
      maxHeight: 720,
      wifiOnly: true,
      priority: 2,
      folder: 'Videos',
      filenameTemplate: '{title}',
    );
    final restored = DownloadOptions.fromJson(options.toJson());
    expect(restored.mode, 'video');
    expect(restored.maxHeight, 720);
    expect(restored.wifiOnly, isTrue);
    expect(restored.priority, 2);
    expect(restored.folder, 'Videos');

    const preset = DownloadPreset(
      id: 'test',
      name: 'Test',
      options: options,
    );
    final fromJson = DownloadPreset.fromJson(preset.toJson());
    expect(fromJson.id, 'test');
    expect(fromJson.options.filenameTemplate, '{title}');
  });
}
