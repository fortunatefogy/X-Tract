import 'dart:convert';
import 'dart:io';

import '../models/vpn_server.dart';

class VpnGateException implements Exception {
  const VpnGateException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Fetches and parses the free public VPN Gate relay directory.
class VpnGateService {
  VpnGateService._();

  static final VpnGateService instance = VpnGateService._();

  static const String endpoint = 'https://www.vpngate.net/api/iphone/';

  final HttpClient _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10);

  Future<List<VpnServer>> fetch({
    Duration timeout = const Duration(seconds: 25),
  }) async {
    try {
      final request = await _client
          .getUrl(Uri.parse(endpoint))
          .timeout(timeout);
      request.headers.set(
        HttpHeaders.userAgentHeader,
        'Linky/0.1 (personal use)',
      );
      final response = await request.close().timeout(timeout);
      if (response.statusCode != HttpStatus.ok) {
        throw VpnGateException(
          'VPN Gate returned HTTP ${response.statusCode}.',
        );
      }
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(timeout);
      final servers = parse(body);
      if (servers.isEmpty) {
        throw const VpnGateException(
          'VPN Gate returned no usable servers. Try again later.',
        );
      }
      return servers;
    } on VpnGateException {
      rethrow;
    } on Exception catch (error) {
      throw VpnGateException('Could not reach VPN Gate: $error');
    }
  }

  /// Parses the VPN Gate CSV, keeping the highest-scored row per IP.
  static List<VpnServer> parse(String csv) {
    final byIp = <String, VpnServer>{};
    final lines = const LineSplitter().convert(csv);
    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#') || line.startsWith('*')) {
        continue;
      }
      final tokens = line.split(',');
      if (tokens.length < 15) continue;
      final config = tokens.last.trim();
      // A real OpenVPN profile is always a long base64 blob.
      if (config.length < 150) continue;
      final ip = tokens[1].trim();
      if (ip.isEmpty) continue;
      final ping = int.tryParse(tokens[3].trim()) ?? -1;
      if (ping <= 0 || ping > 600) continue;
      final speed = int.tryParse(tokens[4].trim()) ?? 0;
      if (speed <= 0) continue;

      final server = VpnServer.create(
        hostName: tokens[0].trim(),
        ip: ip,
        score: int.tryParse(tokens[2].trim()) ?? 0,
        pingMs: ping,
        speedBps: speed,
        countryLong: tokens[5].trim(),
        countryShort: tokens[6].trim(),
        sessions: int.tryParse(tokens[7].trim()) ?? 0,
        uptimeMs: int.tryParse(tokens[8].trim()) ?? 0,
        totalUsers: int.tryParse(tokens[9].trim()) ?? 0,
        totalTrafficBytes: int.tryParse(tokens[10].trim()) ?? 0,
        logType: tokens[11].trim(),
        operatorName: tokens[12].trim(),
        message: tokens.sublist(13, tokens.length - 1).join(',').trim(),
        configBase64: config,
      );

      final existing = byIp[ip];
      if (existing == null || server.score > existing.score) {
        byIp[ip] = server;
      }
    }
    final servers = byIp.values.toList(growable: false);
    servers.sort((a, b) => b.rank.compareTo(a.rank));
    return servers;
  }
}
