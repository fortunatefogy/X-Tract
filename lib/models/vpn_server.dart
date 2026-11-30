import 'dart:math' as math;

/// A single VPN Gate relay row together with its computed quality ranking.
///
/// Ported from OpenGateVPN's VpnServerDisplay scoring model so automatic
/// selection prefers nodes that are actually healthy rather than the feed's
/// self-reported score alone.
class VpnServer {
  VpnServer._({
    required this.hostName,
    required this.ip,
    required this.score,
    required this.pingMs,
    required this.speedBps,
    required this.countryLong,
    required this.countryShort,
    required this.sessions,
    required this.uptimeMs,
    required this.totalUsers,
    required this.totalTrafficBytes,
    required this.logType,
    required this.operatorName,
    required this.message,
    required this.configBase64,
    required this.rank,
    required this.quality,
  });

  factory VpnServer.create({
    required String hostName,
    required String ip,
    required int score,
    required int pingMs,
    required int speedBps,
    required String countryLong,
    required String countryShort,
    required int sessions,
    required int uptimeMs,
    required int totalUsers,
    required int totalTrafficBytes,
    required String logType,
    required String operatorName,
    required String message,
    required String configBase64,
  }) {
    final (quality, rank) = _computeScores(
      pingMs: pingMs,
      speedBps: speedBps,
      sessions: sessions,
      uptimeMs: uptimeMs,
      totalUsers: totalUsers,
      totalTrafficBytes: totalTrafficBytes,
    );
    return VpnServer._(
      hostName: hostName,
      ip: ip,
      score: score,
      pingMs: pingMs,
      speedBps: speedBps,
      countryLong: countryLong,
      countryShort: countryShort,
      sessions: sessions,
      uptimeMs: uptimeMs,
      totalUsers: totalUsers,
      totalTrafficBytes: totalTrafficBytes,
      logType: logType,
      operatorName: operatorName,
      message: message,
      configBase64: configBase64,
      rank: rank,
      quality: quality,
    );
  }

  final String hostName;
  final String ip;
  final int score;
  final int pingMs;
  final int speedBps;
  final String countryLong;
  final String countryShort;
  final int sessions;
  final int uptimeMs;
  final int totalUsers;
  final int totalTrafficBytes;
  final String logType;
  final String operatorName;
  final String message;
  final String configBase64;

  /// Composite 0..97 quality used for automatic selection and sorting.
  final double rank;

  /// 0..1 normalised quality, handy for display.
  final double quality;

  String get label => countryLong.isEmpty ? ip : countryLong;

  String get speedLabel => formatSpeed(speedBps);

  String get uptimeLabel => formatUptime(uptimeMs);

  static String formatSpeed(int bytesPerSecond) {
    final mbps = bytesPerSecond / 1000000.0;
    if (mbps >= 1000) return '${(mbps / 1000).toStringAsFixed(1)} Gbps';
    if (mbps >= 1) return '${mbps.toStringAsFixed(1)} Mbps';
    return '${(mbps * 1000).toStringAsFixed(0)} Kbps';
  }

  static String formatUptime(int milliseconds) {
    final hours = milliseconds / 3600000.0;
    if (hours >= 24) return '${(hours / 24).toStringAsFixed(1)} d';
    if (hours >= 1) return '${hours.toStringAsFixed(0)} h';
    return '${(milliseconds / 60000.0).toStringAsFixed(0)} min';
  }
}

const double _pingMaxPoints = 30.0;
const double _speedMaxPoints = 30.0;
const double _sessionsMaxPoints = 20.0;

double _sat(double value, double halfPoint) => value / (value + halfPoint);

double _pingPoints(int ping) {
  if (ping < 15) return (ping * 0.5).clamp(0.0, 8.0).toDouble();
  final bounded = ping.clamp(15, 450);
  final plausibility = (450 - bounded) / 435.0;
  return (_pingMaxPoints * math.pow(plausibility, 0.7)).toDouble();
}

double _speedPoints(int speedBps, int totalTrafficBytes) {
  final mbps = speedBps / 1000000.0;
  var points = _speedMaxPoints * _sat(mbps, 60.0);
  if (mbps > 400 && totalTrafficBytes <= 0) points *= 0.6;
  return points;
}

double _sessionPoints(int sessions) {
  if (sessions <= 0) return 0;
  final healthy = _sessionsMaxPoints * _sat(sessions.toDouble(), 20.0);
  final overload = _sat((sessions - 60).clamp(0, 1 << 30).toDouble(), 80.0) * 0.5;
  return healthy * (1.0 - overload);
}

double _trackRecordPoints(
  int uptimeMs,
  int totalUsers,
  int totalTrafficBytes,
) {
  final uptimeHours = uptimeMs / 3600000.0;
  final uptimePoints = 10.0 * _sat(uptimeHours, 24.0);
  final trafficGb = totalTrafficBytes / 1073741824.0;
  var servedPoints = 10.0 * _sat(trafficGb, 100.0);
  if (totalUsers > 0 && totalTrafficBytes <= 0) servedPoints *= 0.3;
  return uptimePoints + servedPoints;
}

/// Returns `(quality 0..1, rank 0..97)`.
(double, double) _computeScores({
  required int pingMs,
  required int speedBps,
  required int sessions,
  required int uptimeMs,
  required int totalUsers,
  required int totalTrafficBytes,
}) {
  var points = _pingPoints(pingMs) +
      _speedPoints(speedBps, totalTrafficBytes) +
      _sessionPoints(sessions) +
      _trackRecordPoints(uptimeMs, totalUsers, totalTrafficBytes);

  if (sessions <= 0) points *= 0.45;
  if (pingMs > 0 && pingMs < 15) points *= 0.8;
  if (uptimeMs > 0 && uptimeMs < 3600000) points *= 0.85;
  if (speedBps > 800000000) points *= 0.9;

  final clamped = points.clamp(2.0, 97.0);
  return (clamped / 100.0, clamped);
}
