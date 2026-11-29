import 'package:flutter_test/flutter_test.dart';
import 'package:linky/services/app_update_service.dart';

void main() {
  test('compares release versions', () {
    expect(AppUpdateService.isNewer('v0.2.0', '0.1.0'), isTrue);
    expect(AppUpdateService.isNewer('0.1.0', '0.1.0'), isFalse);
    expect(AppUpdateService.isNewer('0.1.0', '0.2.0'), isFalse);
    expect(AppUpdateService.isNewer('v1.0.10', '1.0.9'), isTrue);
  });
}
