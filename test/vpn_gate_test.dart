import 'package:flutter_test/flutter_test.dart';
import 'package:linky/services/vpn_gate_service.dart';

final String _config = List<String>.filled(180, 'A').join();

String _row({
  String host = 'vpn1.example',
  String ip = '1.2.3.4',
  int score = 1000,
  int ping = 30,
  int speed = 50000000,
  String countryLong = 'Japan',
  String countryShort = 'JP',
  int sessions = 10,
  int uptime = 86400000,
  int users = 500,
  int traffic = 1073741824,
  String message = 'hello',
  String? config,
}) =>
    '$host,$ip,$score,$ping,$speed,$countryLong,$countryShort,$sessions,'
    '$uptime,$users,$traffic,2way,operator,$message,${config ?? _config}';

void main() {
  group('VpnGateService.parse', () {
    test('skips headers and malformed rows but keeps valid profiles', () {
      final csv = [
        '*,#HostName,IP_Addr,Score,Ping,Speed,CountryLong,CountryShort,'
            'NumVpnSessions,Uptime,TotalUsers,TotalTraffic,LogType,Operator,'
            'Message,OpenVPN_ConfigData_Base64',
        '# a comment',
        '',
        _row(),
        // Speed <= 0 is unusable.
        _row(ip: '2.2.2.2', speed: 0),
        // Ping out of range.
        _row(ip: '3.3.3.3', ping: 900),
        // Config too short to be real.
        _row(ip: '4.4.4.4', config: 'short'),
        // Too few columns.
        'a,b,c',
      ].join('\n');

      final servers = VpnGateService.parse(csv);
      expect(servers, hasLength(1));
      expect(servers.single.ip, '1.2.3.4');
      expect(servers.single.configBase64, _config);
      expect(servers.single.countryLong, 'Japan');
    });

    test('keeps message commas and does not treat them as columns', () {
      final csv = _row(message: 'one,two,three');
      final servers = VpnGateService.parse(csv);
      expect(servers, hasLength(1));
      expect(servers.single.message, 'one,two,three');
    });

    test('deduplicates by IP keeping the highest score', () {
      final csv = [_row(score: 100), _row(score: 900)].join('\n');
      final servers = VpnGateService.parse(csv);
      expect(servers, hasLength(1));
      expect(servers.single.score, 900);
    });

    test('sorts healthy relays ahead of poor ones', () {
      final csv = [
        _row(
          host: 'bad.example',
          ip: '9.9.9.9',
          score: 10,
          ping: 450,
          speed: 1000000,
          sessions: 1,
          uptime: 1000,
          traffic: 0,
        ),
        _row(
          host: 'good.example',
          ip: '8.8.8.8',
          score: 10,
          ping: 20,
          speed: 80000000,
          sessions: 20,
          uptime: 604800000,
          traffic: 10737418240,
        ),
      ].join('\n');
      final servers = VpnGateService.parse(csv);
      expect(servers, hasLength(2));
      expect(servers.first.ip, '8.8.8.8');
      expect(servers.first.rank, greaterThan(servers.last.rank));
    });

    test('formats speed and uptime for display', () {
      final csv = [_row(speed: 50000000, uptime: 7200000)].join('\n');
      final server = VpnGateService.parse(csv).single;
      expect(server.speedLabel, '50.0 Mbps');
      expect(server.uptimeLabel, '2 h');
    });
  });
}
