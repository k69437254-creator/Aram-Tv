import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'cinema_catalog_connectors.dart';

class CloudStreamCinemaException implements Exception {
  const CloudStreamCinemaException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Native CloudStream extension runtime bridge for Cinema only.
/// Live-TV and sports playback do not use this channel.
class CloudStreamCinemaBridge {
  CloudStreamCinemaBridge._();

  static const MethodChannel _channel = MethodChannel('aramtv/cloudstream');

  /// Fetch metadata and episode data from the original CloudStream provider plugin.
  /// Returns null when that provider isn't present or its metadata request fails.
  static Future<CinemaDetails?> loadDetails({required CinemaWork work}) async {
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'details',
        <String, dynamic>{
          'providerId': work.providerId,
          'title': work.title,
          'pageUrl': work.url,
        },
      );
      if (result == null) return null;

      final seasons = <CinemaSeason>[];
      final rawSeasons = result['seasons'];
      if (rawSeasons is List) {
        for (final rawSeason in rawSeasons) {
          if (rawSeason is! Map) continue;
          final seasonNumber = rawSeason['number'] is num
              ? (rawSeason['number'] as num).toInt()
              : 1;
          final episodes = <CinemaEpisode>[];
          final rawEpisodes = rawSeason['episodes'];
          if (rawEpisodes is List) {
            for (final rawEpisode in rawEpisodes) {
              if (rawEpisode is! Map) continue;
              final url = (rawEpisode['url'] ?? work.url).toString().trim();
              final uri = Uri.tryParse(url);
              final data = (rawEpisode['cloudStreamData'] ?? '')
                  .toString()
                  .trim();
              if (uri == null ||
                  (uri.scheme != 'http' && uri.scheme != 'https') ||
                  data.isEmpty) {
                continue;
              }
              final rawNumber = rawEpisode['number'];
              episodes.add(
                CinemaEpisode(
                  title: (rawEpisode['title'] ?? 'الحلقة').toString(),
                  url: url,
                  season: rawEpisode['season'] is num
                      ? (rawEpisode['season'] as num).toInt()
                      : seasonNumber,
                  number: rawNumber is num ? rawNumber.toInt() : null,
                  posterUrl:
                      (rawEpisode['posterUrl'] ?? '').toString().trim().isEmpty
                      ? null
                      : rawEpisode['posterUrl'].toString(),
                  cloudStreamData: data,
                ),
              );
            }
          }
          if (episodes.isNotEmpty) {
            seasons.add(
              CinemaSeason(
                number: seasonNumber,
                title: (rawSeason['title'] ?? 'الموسم $seasonNumber')
                    .toString(),
                episodes: episodes,
              ),
            );
          }
        }
      }

      final rawGenres = result['genres'];
      final rawYear = result['year'];
      final background = (result['backgroundUrl'] ?? '').toString().trim();
      final movieData = (result['cloudStreamData'] ?? '').toString().trim();
      final title = (result['title'] ?? work.title).toString().trim();
      return CinemaDetails(
        work: work,
        title: title.isEmpty ? work.title : title,
        description: (result['description'] ?? work.description).toString(),
        backgroundUrl: background.isEmpty ? null : background,
        year: rawYear is num ? rawYear.toInt() : null,
        genres: rawGenres is List
            ? rawGenres.map((value) => value.toString()).toList(growable: false)
            : work.genres,
        seasons: seasons,
        cloudStreamData: movieData.isEmpty ? null : movieData,
      );
    } on MissingPluginException catch (error) {
      debugPrint('CloudStream details bridge missing: $error');
      return null;
    } on PlatformException catch (error) {
      debugPrint('CloudStream details failed: ${error.code}: ${error.message}');
      return null;
    } catch (error, stackTrace) {
      debugPrint('CloudStream details parser failed: $error\n$stackTrace');
      return null;
    }
  }

  static Future<List<CinemaStreamSource>> resolve({
    required String providerId,
    required String title,
    required String pageUrl,
    String? episodeTitle,
    int? seasonNumber,
    int? episodeNumber,
    String? episodeData,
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
          'episodeData': episodeData ?? '',
        },
      );

      final rawStreams = result?['streams'];
      if (rawStreams is! List) {
        throw CloudStreamCinemaException(
          'لم يُرجع CloudStream قائمة streams للمصدر $providerId. استجابة الإضافة غير مكتملة.',
        );
      }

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

        sources.add(
          CinemaStreamSource(
            name: name.isEmpty ? 'CloudStream' : name,
            url: url,
            format: format,
            headers: headers,
            quality: quality,
            verified: false,
            verificationNote: 'استُخرج الرابط من الإضافة؛ تُختبر قابلية تشغيله عند فتح المشغّل.',
          ),
        );
      }
      if (sources.isEmpty) {
        final plugin = (result?['pluginId'] ?? providerId).toString();
        final api = (result?['api'] ?? 'غير معروف').toString();
        throw CloudStreamCinemaException(
          'أعادت إضافة CloudStream ($plugin / $api) صفر روابط HTTP(S) صالحة للمصدر $providerId.',
        );
      }
      return sources;
    } on CloudStreamCinemaException {
      rethrow;
    } on MissingPluginException catch (error) {
      debugPrint('CloudStream playback bridge missing: $error');
      throw const CloudStreamCinemaException(
        'جسر CloudStream غير متاح في هذا البناء؛ لم يتم استدعاء إضافة المصدر.',
      );
    } on PlatformException catch (error) {
      debugPrint(
        'CloudStream playback failed: ${error.code}: ${error.message}',
      );
      final details = error.details == null ? '' : ' تفاصيل: ${error.details}';
      throw CloudStreamCinemaException(
        'فشل CloudStream [${error.code}]: ${error.message ?? 'دون رسالة'}$details',
      );
    } catch (error, stackTrace) {
      debugPrint('CloudStream playback parser failed: $error\n$stackTrace');
      throw CloudStreamCinemaException('تعذّر تحليل استجابة CloudStream: $error');
    }
  }
}
