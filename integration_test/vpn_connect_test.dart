import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:linky/services/vpn_service.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('VPN connects, routes traffic, reports stats, disconnects',
      (tester) async {
    await VpnService.instance.init();
    final before = await _publicIp();
    debugPrint('VPN test: public IP before = $before');

    await VpnService.instance.loadServers(force: true);
    expect(VpnService.instance.servers, isNotEmpty,
        reason: 'No usable VPN Gate servers were returned');
    final server = VpnService.instance.servers.first;
    debugPrint(
      'VPN test: best ${server.countryLong} ${server.ip} '
      'ping=${server.pingMs}ms speed=${server.speedLabel}',
    );

    // Use automatic selection so the app can fall back to the next-best relay
    // if a volunteer node rejects the handshake.
    await VpnService.instance.setAutoSelect(true);
    unawaited(VpnService.instance.enable());

    final connected = await _waitFor(
      tester,
      () => VpnService.instance.isConnected,
      const Duration(seconds: 75),
    );
    expect(
      connected,
      isTrue,
      reason: 'state=${VpnService.instance.state} '
          'message=${VpnService.instance.message} '
          'error=${VpnService.instance.error}',
    );

    debugPrint('VPN test: connected; letting the relay settle');
    final connectedServer = VpnService.instance.selectedServer;
    debugPrint(
      'VPN test: connected via ${connectedServer?.countryLong} '
      '${connectedServer?.ip}',
    );
    await Future<void>.delayed(const Duration(seconds: 4));
    await tester.pump();

    final after = await _publicIp();
    debugPrint('VPN test: public IP after = $after');
    expect(after, isNotNull, reason: 'Could not query the public IP');
    expect(after, isNot(equals(before)),
        reason: 'Public IP did not change, so traffic is not routed');

    debugPrint(
      'VPN test: total=${VpnService.instance.totalBytes} '
      'down=${VpnService.instance.downloadMbps.toStringAsFixed(2)}Mbps '
      'up=${VpnService.instance.uploadMbps.toStringAsFixed(2)}Mbps',
    );
    expect(VpnService.instance.totalBytes, greaterThan(0),
        reason: 'No byte counters were reported');

    await VpnService.instance.disable();
    final idle = await _waitFor(
      tester,
      () => !VpnService.instance.isOn,
      const Duration(seconds: 20),
    );
    expect(idle, isTrue, reason: 'VPN did not return to idle');
    debugPrint('VPN test: disconnected cleanly');
  });
}

Future<String?> _publicIp() async {
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 12);
  try {
    const endpoints = [
      'https://api.ipify.org',
      'https://icanhazip.com',
      'https://ifconfig.me/ip',
    ];
    for (final endpoint in endpoints) {
      try {
        final request = await client
            .getUrl(Uri.parse(endpoint))
            .timeout(const Duration(seconds: 12));
        final response = await request.close().timeout(
              const Duration(seconds: 12),
            );
        if (response.statusCode != 200) continue;
        final body = await response
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 12));
        final ip = body.trim();
        if (ip.isNotEmpty && ip.length < 64 && !ip.contains(' ')) return ip;
      } catch (_) {}
    }
  } finally {
    client.close(force: true);
  }
  return null;
}

Future<bool> _waitFor(
  WidgetTester tester,
  bool Function() predicate,
  Duration timeout,
) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (predicate()) return true;
    await tester.pump(const Duration(milliseconds: 250));
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  return predicate();
}
