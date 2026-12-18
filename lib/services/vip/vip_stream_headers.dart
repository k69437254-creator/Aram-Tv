import 'package:hive_flutter/hive_flutter.dart';

/// Stores per-stream HTTP headers without changing the persisted Hive Channel
/// schema. Normal IPTV channels continue to use their existing User-Agent field.
class VipStreamHeaders {
  static const String _settingsKey = 'yacine_vip_stream_headers_v1';

  static Map<String, String> forChannel(
    String channelId, {
    String? fallbackUserAgent,
  }) {
    final result = <String, String>{};
    try {
      final root = Hive.box<dynamic>('app_settings').get(_settingsKey);
      if (root is Map) {
        final value = root[channelId];
        if (value is Map) {
          for (final entry in value.entries) {
            final key = entry.key.toString().trim();
            final headerValue = entry.value;
            if (key.isEmpty ||
                headerValue is! String ||
                headerValue.trim().isEmpty) {
              continue;
            }
            result[key] = headerValue;
          }
        }
      }
    } catch (_) {
      // Preserve ordinary playback if settings are unavailable.
    }

    final hasUserAgent = result.keys.any(
      (key) => key.toLowerCase() == 'user-agent',
    );
    if (!hasUserAgent &&
        fallbackUserAgent != null &&
        fallbackUserAgent.trim().isNotEmpty) {
      result['User-Agent'] = fallbackUserAgent.trim();
    }
    return result;
  }

  static Future<void> saveForChannel(
    String channelId,
    Map<String, String> headers,
  ) async {
    final box = Hive.box<dynamic>('app_settings');
    final current = <String, dynamic>{};
    final root = box.get(_settingsKey);
    if (root is Map) {
      for (final entry in root.entries) {
        if (entry.key is String && entry.value is Map) {
          current[entry.key as String] = Map<String, String>.from(
            (entry.value as Map).map(
              (key, value) => MapEntry(key.toString(), value.toString()),
            ),
          );
        }
      }
    }
    current[channelId] = Map<String, String>.from(headers);
    await box.put(_settingsKey, current);
  }
}
