import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';

class SystemAccentService {
  SystemAccentService._();

  static final SystemAccentService instance = SystemAccentService._();

  static const _channel = MethodChannel('linky/device');

  Future<String?> accentId() async {
    try {
      final value = await _channel.invokeMethod<int>('getSystemAccent');
      if (value == null || value == 0) return null;
      final system = HSLColor.fromColor(Color(value));
      String? bestId;
      var bestDistance = double.infinity;
      for (final accent in AppAccent.all) {
        final candidate = HSLColor.fromColor(accent.primary);
        final raw = (candidate.hue - system.hue).abs();
        final distance = math.min(raw, 360 - raw);
        if (distance < bestDistance) {
          bestDistance = distance;
          bestId = accent.id;
        }
      }
      return bestId;
    } catch (_) {
      return null;
    }
  }
}
