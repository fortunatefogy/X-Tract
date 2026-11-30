import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linky/features/downloads/download_options_sheet.dart';
import 'package:linky/models/download_options.dart';

void main() {
  testWidgets('download options sheet exposes container and audio format', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: DownloadOptionsSheet(initial: DownloadOptions.ask),
        ),
      ),
    );

    expect(find.text('Download options'), findsOneWidget);
    expect(find.text('Container'), findsOneWidget);
    expect(find.text('Audio format'), findsNothing);

    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();

    expect(find.text('Audio format'), findsOneWidget);
    expect(find.text('M4A (AAC)'), findsOneWidget);

    await tester.tap(find.text('Original'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('MP4').last);
    await tester.pumpAndSettle();

    expect(find.text('MP4'), findsOneWidget);
  });
}
