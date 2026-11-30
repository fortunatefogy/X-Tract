import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:linky/services/youtube_token_service.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('generates YouTube visitor data and PO token', (tester) async {
    final result = await YoutubeTokenService.instance.generate();
    debugPrint(
      'visitor=${result?.visitorData ?? ''} token=${result?.poToken ?? ''} error=${result?.error ?? ''}',
    );
    expect(result, isNotNull);
    expect(result!.visitorData, isNotEmpty);
  });
}
