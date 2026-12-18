import 'package:hive_flutter/hive_flutter.dart';

/// Stores an explicit per-channel HLS hint without changing the Hive Channel
/// schema. A null result means the player should use its existing auto-detection.
class LiveStreamPlaybackHints {
  static const String _settingsKey = 'aram_live_stream_playback_hints_v1';

  static bool? forceHlsForChannel(String channelId) {
    try {
      final root = Hive.box<dynamic>('app_settings').get(_settingsKey);
      if (root is! Map) return null;
      final value = root[channelId];
      return value is bool ? value : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveForceHlsForChannel(
    String channelId, {
    required bool forceHls,
  }) async {
    final box = Hive.box<dynamic>('app_settings');
    final current = <String, dynamic>{};
    final root = box.get(_settingsKey);
    if (root is Map) {
      for (final entry in root.entries) {
        if (entry.key is String && entry.value is bool) {
          current[entry.key as String] = entry.value as bool;
        }
      }
    }
    current.remove(channelId);
    current[channelId] = forceHls;

    // A bounded map avoids unbounded growth as providers rotate stream URLs.
    while (current.length > 256) {
      current.remove(current.keys.first);
    }
    await box.put(_settingsKey, current);
  }
}
