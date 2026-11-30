import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linky/features/settings/vpn_settings_section.dart';

void main() {
  testWidgets('VPN Settings section renders controls', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(children: const [VpnSettingsSection()]),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('VPN'), findsWidgets);
    expect(find.text('Automatic server'), findsOneWidget);
    expect(find.text('Server'), findsOneWidget);
    expect(find.text('Choose a server'), findsOneWidget);
    expect(find.byType(Switch), findsNWidgets(2));

    final autoSwitch = find.byType(Switch).at(1);
    expect(tester.widget<Switch>(autoSwitch).value, isTrue);
    await tester.tap(autoSwitch);
    await tester.pump();
    expect(tester.widget<Switch>(autoSwitch).value, isFalse);
  });
}
