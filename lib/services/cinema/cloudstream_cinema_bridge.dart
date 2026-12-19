import 'package:flutter/services.dart';

import 'cinema_catalog_connectors.dart';

/// Native CloudStream extension runtime bridge for Cinema only.
/// Live-TV and sports playback do not use this channel.
class CloudStreamCinemaBridge {
  CloudStreamCinemaBridge._();

  static const MethodChannel _channel = MethodChannel('aramtv/cloudstream');

  static Future<List<CinemaStreamSource>> resolve({
    required String providerId,
    required String title,
    required String pageUrl,
    String? episodeTitle,
    int? seasonNumber,
    int? episodeNumber,
  }) async {
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'resolve',
        <String, dynamic>{
          'providerId': providerId,
          'title': title,
          'pageUrl': pageUrl,
          'episodeTitle': episodeTitle ?? '',
          'seasonNumber': seasonNumber,
          'episodeNumber': episodeNumber,
        },
      );

      final rawStreams = result?['streams'];
      if (rawStreams is! List) return const <CinemaStreamSource>[];

      final sources = <CinemaStreamSource>[];
      for (final raw in rawStreams) {
        if (raw is! Map) continue;
        final url = (raw['url'] ?? '').toString().trim();
        final uri = Uri.tryParse(url);
        if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
          continue;
        }

        final rawHeaders = raw['headers'];
        final headers = <String, String>{};
        if (rawHeaders is Map) {
          for (final entry in rawHeaders.entries) {
            final key = entry.key.toString().trim();
            final value = entry.value.toString().trim();
            if (key.isNotEmpty && value.isNotEmpty) headers[key] = value;
          }
        }

        final rawFormat = (raw['format'] ?? '').toString().toLowerCase();
        final format = rawFormat == 'hls' || rawFormat.contains('m3u8')
            ? CinemaStreamFormat.hls
            : rawFormat == 'dash' || rawFormat.contains('mpd')
                ? CinemaStreamFormat.dash
                : CinemaStreamFormat.progressive;

        final rawQuality = raw['quality'];
        final quality = rawQuality is num ? rawQuality.toInt() : null;
        final name = (raw['name'] ?? raw['source'] ?? 'CloudStream')
            .toString()
            .trim();

        sources.add(CinemaStreamSource(
          name: name.isEmpty ? 'CloudStream' : name,
          url: url,
          format: format,
          headers: headers,
          quality: quality,
          verified: false,
          verificationNote: 'استُخرج الرابط من الإضافة؛ تُختبر قابلية تشغيله عند فتح المشغّل.',
        ));
      }
      return sources;
    } on MissingPluginException {
      // Old APK or a build without the native runtime: let the existing resolver run.
      return const <CinemaStreamSource>[];
    } on PlatformException {
      // Native plugin failures are reported to Android log; preserve the existing fallback.
      return const <CinemaStreamSource>[];
    } catch (_) {
      return const <CinemaStreamSource>[];
    }
  }
}
