import 'package:flutter_test/flutter_test.dart';
import 'package:linky/models/observer_source.dart';

void main() {
  test('observer source round-trips through JSON', () {
    final source = ObserverSource(
      id: '1',
      url: 'https://example.com/playlist',
      title: 'Example',
      presetId: 'best',
      interval: 'weekly',
      lastCheck: DateTime.utc(2026, 11, 1),
      seenKeys: const ['a', 'b'],
      baselined: true,
      lastError: 'temporary',
    );
    final restored = ObserverSource.fromJson(source.toJson());
    expect(restored.id, '1');
    expect(restored.url, source.url);
    expect(restored.title, 'Example');
    expect(restored.presetId, 'best');
    expect(restored.interval, 'weekly');
    expect(restored.lastCheck, DateTime.utc(2026, 11, 1));
    expect(restored.seenKeys, ['a', 'b']);
    expect(restored.baselined, isTrue);
    expect(restored.lastError, 'temporary');
  });

  test('manual sources are never due', () {
    final source = ObserverSource(
      id: '1',
      url: 'https://example.com',
      title: 'Manual',
      interval: 'manual',
      lastCheck: DateTime.now().subtract(const Duration(days: 30)),
    );
    expect(source.isDue, isFalse);
  });

  test('daily and weekly sources become due after their period', () {
    final daily = ObserverSource(
      id: '1',
      url: 'https://example.com',
      title: 'Daily',
      interval: 'daily',
      lastCheck: DateTime.now().subtract(const Duration(hours: 25)),
    );
    final weekly = ObserverSource(
      id: '2',
      url: 'https://example.com',
      title: 'Weekly',
      interval: 'weekly',
      lastCheck: DateTime.now().subtract(const Duration(days: 6)),
    );
    expect(daily.isDue, isTrue);
    expect(weekly.isDue, isFalse);
  });
}
