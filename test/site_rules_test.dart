import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:linky/services/site_rules_service.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'test_support/fake_path_provider.dart';

void main() {
  test('rules match the most specific subdomain and filter media', () async {
    final temp = await Directory.systemTemp.createTemp('linky_site_rules');
    PathProviderPlatform.instance = FakePathProviderPlatform(temp);
    addTearDown(() async {
      try {
        await temp.delete(recursive: true);
      } catch (_) {}
    });

    final service = SiteRulesService.instance;
    await service.init();
    await service.saveRule(
      const SiteRule(
        host: 'example.com',
        detectImages: false,
        minSizeBytes: 1000,
      ),
    );
    await service.saveRule(
      const SiteRule(host: 'media.example.com', detectVideos: false),
    );

    final specific = service.ruleFor('https://media.example.com/post');
    expect(specific?.host, 'media.example.com');
    expect(specific?.allowsType('video'), isFalse);

    final parent = service.ruleFor('https://www.example.com/post');
    expect(parent?.host, 'example.com');
    expect(parent?.allowsType('image'), isFalse);
    expect(parent?.passesSize(500), isFalse);
    expect(parent?.passesSize(2000), isTrue);
  });
}
