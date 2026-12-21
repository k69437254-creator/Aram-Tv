import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'cinema_catalog_connectors.dart';
import 'cinema_models.dart';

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

  static Future<List<CinemaWork>> browse({
    required String providerId,
    required CinemaCategory category,
    int page = 1,
  }) async => _loadWorks('browse', <String, dynamic>{
    'providerId': providerId, 'category': category.name, 'page': page,
  });

  static Future<List<CinemaWork>> search({
    required String providerId,
    required CinemaCategory category,
    required String query,
    int page = 1,
  }) async => _loadWorks('search', <String, dynamic>{
    'providerId': providerId, 'category': category.name,
    'query': query, 'page': page,
  });

  static Future<List<CinemaWork>> _loadWorks(
    String method,
    Map<String, dynamic> arguments,
  ) async {
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(method, arguments);
      final rawItems = result?['items'];
      if (rawItems is! List) return const <CinemaWork>[];
      return rawItems.whereType<Map>().map((raw) {
        final map = raw.map((key, value) => MapEntry(key.toString(), value));
        return CinemaWork.tryFromMap(map);
      }).whereType<CinemaWork>().toList(growable: false);
    } on PlatformException catch (error) {
      throw CloudStreamCinemaException(
        'CloudStream ${arguments['providerId']} [$method] failed: ${error.message ?? error.code}',
      );
    } on MissingPluginException {
      throw const CloudStreamCinemaException('جسر CloudStream غير متاح في هذا البناء.');
    }
  }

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

/// Native .cs3 catalog connector for the isolated «جديدي» section.
/// It uses CloudStream MainAPI and Aram's native player; never WebView.
class CloudStreamCinemaCatalogConnector implements CinemaCatalogConnector {
  CloudStreamCinemaCatalogConnector(this.id);

  static final List<CloudStreamCinemaCatalogConnector> all =
      cinemaExperimentalProviderIds
          .map(CloudStreamCinemaCatalogConnector.new)
          .toList(growable: false);

  @override
  final String id;

  @override
  String get name => cinemaProviderById(id)?.name ?? id;

  @override
  bool supports(CinemaCategory category) =>
      cinemaProviderById(id)?.categories.contains(category) ?? false;

  @override
  Future<List<CinemaWork>> browse(CinemaCategory category, {int page = 1}) =>
      CloudStreamCinemaBridge.browse(providerId: id, category: category, page: page);

  @override
  Future<List<CinemaWork>> catalog(CinemaCategory category, {int page = 1}) =>
      browse(category, page: page);

  @override
  Future<List<CinemaWork>> search(String query, CinemaCategory category, {int page = 1}) =>
      CloudStreamCinemaBridge.search(providerId: id, category: category, query: query, page: page);

  @override
  Future<CinemaDetails> details(CinemaWork work) async =>
      await CloudStreamCinemaBridge.loadDetails(work: work) ??
      (throw CloudStreamCinemaException('لم تُرجع إضافة $name تفاصيل صالحة لهذا العمل.'));

  @override
  Future<List<CinemaSeason>> seasons(CinemaWork work) async =>
      (await details(work)).seasons;

  @override
  Future<List<CinemaEpisode>> episodes(CinemaWork work, {int? seasonNumber}) async =>
      (await details(work)).seasons
          .where((season) => seasonNumber == null || season.number == seasonNumber)
          .expand((season) => season.episodes)
          .toList(growable: false);

  @override
  Future<List<CinemaStreamSource>> resolve(String mediaPageUrl) async =>
      throw CloudStreamCinemaException(
        'تشغيل «جديدي» يتطلب بيانات الحلقة الأصلية التي يمررها CinemaDetailsScreen؛ لا نعيد تحميل صفحة المسلسل لتجنب تشغيل حلقة مختلفة.',
      );
}
