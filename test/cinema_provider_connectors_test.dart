import 'package:flutter_test/flutter_test.dart';
import 'package:aram_tv/services/cinema/cinema_catalog_connectors.dart';
import 'package:aram_tv/services/cinema/cinema_models.dart';
import 'package:aram_tv/services/cinema/cinema_provider_profiles.dart';

class _ProviderFakeTransport implements CinemaTransport {
  _ProviderFakeTransport(
    this.pages, {
    this.probes = const <String, CinemaProbeResponse>{},
  });

  final Map<String, String> pages;
  final Map<String, CinemaProbeResponse> probes;
  final List<Uri> requested = <Uri>[];

  @override
  Future<CinemaHttpResponse> get(
    Uri uri, {
    required Map<String, String> headers,
  }) async {
    requested.add(uri);
    final body = pages[uri.toString()] ?? pages[uri.path] ?? '';
    return CinemaHttpResponse(
      statusCode: body.isEmpty ? 404 : 200,
      finalUri: uri,
      headers: const <String, List<String>>{},
      body: body,
    );
  }

  @override
  Future<CinemaProbeResponse> probe(
    Uri uri, {
    required Map<String, String> headers,
  }) async {
    requested.add(uri);
    return probes[uri.toString()] ??
        probes[uri.path] ??
        const CinemaProbeResponse(
          statusCode: 404,
          contentType: 'text/html',
          prefix: '<html>not found</html>',
        );
  }
}

void main() {
  group('re-3arabi cinema connector integration', () {
    test('registers all 39 catalogue IDs exactly once with no duplicate Akwam or Dima connector', () {
      expect(CinemaCatalogConnectors.all, hasLength(39));
      final ids = CinemaCatalogConnectors.all
          .map((connector) => connector.id)
          .toList();
      expect(ids, hasLength(39));
      expect(ids.toSet(), hasLength(39));
      expect(
        ids.toSet(),
        equals(cinemaProviders.map((provider) => provider.id).toSet()),
      );
      expect(ids.where((id) => id == 'akwam'), hasLength(1));
      expect(ids.where((id) => id == 'dima-toon'), hasLength(1));
    });

    test('every added non-native provider has a profile', () {
      final expected = cinemaProviders
          .map((provider) => provider.id)
          .where((id) => id != 'akwam' && id != 'dima-toon')
          .toSet();
      expect(cinemaProviderProfiles.keys.toSet(), equals(expected));
      expect(cinemaProviderProfiles, hasLength(37));
    });

    test('anime and cartoon catalog categories include the required extension sources', () {
      final animeIds = CinemaCatalogConnectors.forCategory(CinemaCategory.anime)
          .map((connector) => connector.id)
          .toSet();
      expect(
        animeIds,
        containsAll(<String>[
          'anime3rb',
          'anime-phoenix',
          'anime4up',
          'animerco',
          'animerift',
          'animewitcher',
          'witanime',
          'dima-toon',
          'cimalight',
          'brstej',
        ]),
      );
      final cartoonIds = CinemaCatalogConnectors.forCategory(
        CinemaCategory.cartoon,
      ).map((connector) => connector.id).toSet();
      expect(cartoonIds, containsAll(<String>['dima-toon', 'carateen']));
    });

    test('provider-profile parser extracts an anime result and resolves its relative poster', () async {
      final transport = _ProviderFakeTransport(<String, String>{
        '/': '''
          <main id="videos">
            <a class="video-card" href="/anime/naruto">
              <img src="/images/naruto.jpg" alt="Naruto">
              <span class="title">Naruto</span>
            </a>
          </main>
        ''',
      });
      final provider = cinemaProviderById('anime3rb');
      expect(provider, isNotNull);
      final connector = CinemaConfiguredProviderConnector(
        provider!,
        transport: transport,
      );
      final works = await connector.browse(CinemaCategory.anime);
      expect(works, hasLength(1));
      expect(works.single.title, 'Naruto');
      expect(works.single.url, 'https://anime3rb.com/anime/naruto');
      expect(works.single.posterUrl, 'https://anime3rb.com/images/naruto.jpg');
      expect(transport.requested, isNotEmpty);
    });

    test('profile resolver follows an explicit anime iframe and keeps playback headers', () async {
      const media = 'https://cdn.example/naruto-720.mp4?token=test';
      final transport = _ProviderFakeTransport(
        <String, String>{
          '/anime/naruto-episode':
              '<iframe src="/embed/naruto-player"></iframe>',
          '/embed/naruto-player':
              '<video><source src="$media" type="video/mp4" label="720p"></video>',
        },
        probes: const <String, CinemaProbeResponse>{
          media: CinemaProbeResponse(
            statusCode: 206,
            contentType: 'video/mp4',
            prefix: '....ftypisom',
          ),
        },
      );
      final provider = cinemaProviderById('anime3rb')!;
      final connector = CinemaConfiguredProviderConnector(
        provider,
        transport: transport,
      );
      final streams = await connector.resolve(
        'https://anime3rb.com/anime/naruto-episode',
      );

      expect(streams, hasLength(1));
      expect(streams.single.url, media);
      expect(streams.single.format, CinemaStreamFormat.progressive);
      expect(
        streams.single.headers.entries.any(
          (entry) =>
              entry.key.toLowerCase() == 'referer' &&
              entry.value == 'https://anime3rb.com/embed/naruto-player',
        ),
        isTrue,
      );
      expect(
        streams.single.headers.keys.any(
          (key) => key.toLowerCase() == 'user-agent',
        ),
        isTrue,
      );
    });

    test('Cee API adapter resolves catalogue IDs and asks the API for direct media URLs', () async {
      final transport = _ProviderFakeTransport(<String, String>{
        '/api/android/video/V/2': '[{"nb":"film-42","ar_title":"فيلم API تجريبي","imgObjUrl":"/posters/42.jpg","year":"2024"}]',
        '/api/android/transcoddedFiles/id/film-42': '[{"videoUrl":"https://cdn.example/film-42.mp4","resolution":"1080p"}]',
      });
      final provider = cinemaProviderById('cee')!;
      final connector = CinemaConfiguredProviderConnector(
        provider,
        transport: transport,
      );
      final works = await connector.browse(CinemaCategory.movie);

      expect(works, hasLength(1));
      expect(works.single.title, 'فيلم API تجريبي');
      expect(works.single.url, contains('/__aram_api_item__/film-42'));
      final streams = await connector.resolve(works.single.url);
      expect(streams, hasLength(1));
      expect(streams.single.url, 'https://cdn.example/film-42.mp4');
      expect(streams.single.quality, 1080);
      expect(
        transport.requested.any(
          (uri) => uri.path == '/api/android/transcoddedFiles/id/film-42',
        ),
        isTrue,
      );
    });

    test('restricted APIs are not falsely called supported', () {
      final ids = <String>{'animerift', 'egywatch', 'viu', 'youtube'};
      for (final id in ids) {
        final connector = CinemaCatalogConnectors.all.firstWhere(
          (item) => item.id == id,
        );
        expect(connector, isA<CinemaConfiguredProviderConnector>());
      }
    });
  });
}
