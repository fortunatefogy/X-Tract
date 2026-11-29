import 'package:flutter_test/flutter_test.dart';
import 'package:linky/services/media_extractor.dart';

void main() {
  final extractor = MediaExtractor();
  final page = Uri.parse('https://example.com/watch/123');

  List<String> urlsFor(List<dynamic> items, String type) => items
      .where((item) => item.type == type)
      .map<String>((item) => item.url as String)
      .toList();

  group('HTML metadata', () {
    test('applies og title, site name and image dimensions', () {
      final items = extractor.parseHtmlForTesting(
        '''
        <html><head>
          <meta property="og:title" content="A show">
          <meta property="og:site_name" content="Example TV">
          <meta property="og:image" content="https://example.com/cover.jpg">
          <meta property="og:image:width" content="1280">
          <meta property="og:image:height" content="720">
          <meta property="og:video:duration" content="95">
          <meta property="og:video:type" content="video/mp4">
        </head><body></body></html>
        ''',
        page,
        page.toString(),
      );
      expect(items, hasLength(1));
      final image = items.single;
      expect(image.type, 'image');
      expect(image.title, 'A show');
      expect(image.uploader, 'Example TV');
      expect(image.width, 1280);
      expect(image.height, 720);
    });
  });

  group('srcset', () {
    test('selects the largest descriptor instead of the first', () {
      final items = extractor.parseHtmlForTesting(
        '<img src="https://example.com/small.jpg" '
        'srcset="https://example.com/320.jpg 320w, '
        'https://example.com/1280.jpg 1280w, '
        'https://example.com/640.jpg 640w">',
        page,
        page.toString(),
      );
      final urls = urlsFor(items, 'image');
      expect(urls, contains('https://example.com/1280.jpg'));
      expect(urls, contains('https://example.com/small.jpg'));
      expect(urls, isNot(contains('https://example.com/320.jpg')));
    });

    test('ignores icons and tiny decorative images', () {
      final items = extractor.parseHtmlForTesting(
        '<img src="https://example.com/assets/logo.png">'
        '<img src="https://example.com/photo.jpg">',
        page,
        page.toString(),
      );
      final urls = urlsFor(items, 'image');
      expect(urls, contains('https://example.com/photo.jpg'));
      expect(urls, isNot(contains('https://example.com/assets/logo.png')));
    });
  });

  group('players and embeds', () {
    test('finds relative HLS playlists in inline scripts', () {
      final items = extractor.parseHtmlForTesting(
        '<script>player.loadSource("/streams/master.m3u8?token=1");</script>',
        page,
        page.toString(),
      );
      final video = items.singleWhere((item) => item.type == 'video');
      expect(video.url, 'https://example.com/streams/master.m3u8?token=1');
      expect(video.mimeType, 'application/vnd.apple.mpegurl');
      expect(video.isDownloadable, isTrue);
    });

    test('finds media URLs in player configuration objects', () {
      final items = extractor.parseHtmlForTesting(
        '<script>var config = {file:"https://cdn.example.com/hls/index.m3u8"};</script>',
        page,
        page.toString(),
      );
      expect(
        urlsFor(items, 'video'),
        contains('https://cdn.example.com/hls/index.m3u8'),
      );
    });

    test('keeps platform iframes as non-downloadable embeds', () {
      final items = extractor.parseHtmlForTesting(
        '<iframe src="https://www.youtube.com/embed/abc123"></iframe>',
        page,
        page.toString(),
      );
      final embed = items.singleWhere((item) => item.type == 'video');
      expect(embed.url, 'https://www.youtube.com/embed/abc123');
      expect(embed.isDownloadable, isFalse);
      expect(embed.foundIn, 'iframe embed');
    });

    test('finds CSS background images but skips sprites', () {
      final items = extractor.parseHtmlForTesting(
        '<style>.hero{background:url(/images/hero.jpg)}'
        '.sprite{background:url(/images/icon-sprite.png)}</style>',
        page,
        page.toString(),
      );
      final urls = urlsFor(items, 'image');
      expect(urls, contains('https://example.com/images/hero.jpg'));
      expect(urls, isNot(contains('https://example.com/images/icon-sprite.png')));
    });
  });

  group('extensionless manifests', () {
    test('detects a signed HLS manifest from its query parameter', () {
      final items = extractor.parseHtmlForTesting(
        '<a href="/play?id=1&format=m3u8">Watch</a>',
        page,
        page.toString(),
      );
      final video = items.singleWhere((item) => item.type == 'video');
      expect(
        video.url,
        'https://example.com/play?id=1&format=m3u8',
      );
      expect(video.mimeType, 'application/vnd.apple.mpegurl');
      expect(video.isDownloadable, isTrue);
    });
  });

  group('feeds', () {
    test('reads RSS enclosure media with its size', () {
      final items = extractor.parseHtmlForTesting(
        '<enclosure url="https://example.com/episode.mp3" '
        'type="audio/mpeg" length="12345">',
        page,
        page.toString(),
      );
      final audio = items.singleWhere((item) => item.type == 'audio');
      expect(audio.url, 'https://example.com/episode.mp3');
      expect(audio.size, 12345);
      expect(audio.foundIn, 'rss enclosure');
    });
  });

  group('byte sniffing', () {
    test('recognizes HLS, DASH, images and video without a content type', () {
      expect(
        extractor.sniffForTesting('#EXTM3U\n#EXT-X-VERSION:3'.codeUnits)
            .mimeType,
        'application/vnd.apple.mpegurl',
      );
      expect(
        extractor
            .sniffForTesting('<?xml version="1.0"?><MPD></MPD>'.codeUnits)
            .mimeType,
        'application/dash+xml',
      );
      expect(
        extractor
            .sniffForTesting(const [0xFF, 0xD8, 0xFF, 0xE0, 0x00])
            .mimeType,
        'image/jpeg',
      );
      expect(
        extractor
            .sniffForTesting(const [
              0x00,
              0x00,
              0x00,
              0x18,
              0x66,
              0x74,
              0x79,
              0x70,
              0x6D,
              0x70,
              0x34,
              0x32,
            ])
            .mimeType,
        'video/mp4',
      );
      expect(
        extractor
            .sniffForTesting(const [0x1A, 0x45, 0xDF, 0xA3, 0x01])
            .mimeType,
        'video/webm',
      );
    });
  });

  group('JSON-LD', () {
    test('classifies contentUrl by @type instead of by key name', () {
      final items = extractor.parseHtmlForTesting(
        '''
        <script type="application/ld+json">
        {
          "@type": "ImageObject",
          "contentUrl": "https://example.com/photo.jpg",
          "thumbnailUrl": "https://example.com/thumb.jpg"
        }
        </script>
        ''',
        page,
        page.toString(),
      );
      final urls = urlsFor(items, 'image');
      expect(urls, contains('https://example.com/photo.jpg'));
      expect(urls, contains('https://example.com/thumb.jpg'));
      expect(urlsFor(items, 'video'), isEmpty);
    });

    test('extracts VideoObject content and thumbnails', () {
      final items = extractor.parseHtmlForTesting(
        '''
        <script type="application/ld+json">
        {
          "@type": "VideoObject",
          "contentUrl": "https://cdn.example.com/movie.mp4",
          "thumbnailUrl": "https://cdn.example.com/poster.jpg"
        }
        </script>
        ''',
        page,
        page.toString(),
      );
      expect(
        urlsFor(items, 'video'),
        contains('https://cdn.example.com/movie.mp4'),
      );
      expect(
        urlsFor(items, 'image'),
        contains('https://cdn.example.com/poster.jpg'),
      );
    });
  });
}
