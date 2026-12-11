import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'iptv_channel_importer.dart';
import 'iptv_playlist_service.dart';

/// Fetches every configured remote playlist on first launch, then refreshes
/// each source at most once a day. Network failures never block app startup.
class IptvAutoImportService {
  IptvAutoImportService._();

  static bool _startedThisProcess = false;
  static const String _primarySuccessKey = 'iptv_sports_last_success_ms_v2';
  static const String _primaryAttemptKey = 'iptv_sports_last_attempt_ms_v2';
  static const int _oneDayMs = 24 * 60 * 60 * 1000;
  static const int _oneHourMs = 60 * 60 * 1000;

  static Future<bool> refreshIfDue({void Function()? onImportCompleted}) async {
    if (_startedThisProcess) return false;
    _startedThisProcess = true;

    var importedAny = false;
    try {
      final settings = Hive.box<dynamic>('app_settings');
      // Keep downloads and Hive writes sequential: all sources share one group.
      for (final source in IptvPlaylistService.sources) {
        final imported = await _refreshSourceIfDue(source, settings);
        if (!imported) continue;
        importedAny = true;
        try {
          onImportCompleted?.call();
        } catch (error) {
          debugPrint('ARAM_TV_IPTV_IMPORT_REFRESH_CALLBACK_FAILED: $error');
        }
      }
    } catch (error, stackTrace) {
      debugPrint('ARAM_TV_IPTV_AUTO_IMPORT_FAILED: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
    return importedAny;
  }

  static Future<bool> _refreshSourceIfDue(
    IptvPlaylistSource source,
    dynamic settings,
  ) async {
    final isPrimary = source.id == IptvPlaylistService.sources.first.id;
    final successKey = isPrimary
        ? _primarySuccessKey
        : 'iptv_${source.id}_last_success_ms_v1';
    final attemptKey = isPrimary
        ? _primaryAttemptKey
        : 'iptv_${source.id}_last_attempt_ms_v1';
    final lastRefresh = settings.get(successKey);
    final lastAttempt = settings.get(attemptKey);
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (lastRefresh is int && nowMs - lastRefresh < _oneDayMs) return false;
    if (lastAttempt is int && nowMs - lastAttempt < _oneHourMs) return false;

    await settings.put(attemptKey, nowMs);
    try {
      final content = await IptvPlaylistService().download(source);
      final entries = IptvPlaylistService.parsePlaylist(
        content,
        sportsOnly: source.sportsOnly,
      );
      if (entries.isEmpty) {
        throw FormatException('No usable channels in source: ${source.id}');
      }
      final summary = await IptvChannelLibraryImporter().saveEntries(entries);
      await settings.put(successKey, DateTime.now().millisecondsSinceEpoch);
      debugPrint(
        'ARAM_TV_IPTV_AUTO_IMPORT_SUCCESS: source=${source.id}, '
        'parsed=${entries.length}, added=${summary.added}, updated=${summary.updated}',
      );
      return true;
    } catch (error, stackTrace) {
      // Continue with the next source; retry this source after a later launch.
      debugPrint('ARAM_TV_IPTV_AUTO_IMPORT_SOURCE_FAILED (${source.id}): $error');
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }
}
