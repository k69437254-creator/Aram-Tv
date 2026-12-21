import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:aram_tv/services/cinema/cinema_catalog_connectors.dart';
import 'package:aram_tv/services/cinema/cinema_models.dart';
import 'package:aram_tv/services/cinema/cinema_provider_profiles.dart';

class _ProviderFakeTransport implements CinemaTransport, CinemaPostTransport {
  _ProviderFakeTransport(
    this.pages, {
    this.probes = const <String, CinemaProbeResponse>{},
    this.postResponses = const <String, String>{},
  });

  final Map<String, String> pages;
  final Map<String, CinemaProbeResponse> probes;
  final Map<String, String> postResponses;
  final List<Uri> requested = <Uri>[];
  final List<Uri> postedUris = <Uri>[];
  final List<String> postBodies = <String>[];
  final List<Map<String, String>> postHeaders = <Map<String, String>>[];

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
  Future<CinemaHttpResponse> post(
    Uri uri, {
    required Map<String, String> headers,
    required String body,
  }) async {
    requested.add(uri);
    postedUris.add(uri);
    postBodies.add(body);
    postHeaders.add(Map<String, String>.from(headers));
    final responseBody =
        postResponses[uri.toString()] ?? postResponses[uri.path] ?? '';
    return CinemaHttpResponse(
      statusCode: responseBody.isEmpty ? 404 : 200,
      finalUri: uri,
      headers: const <String, List<String>>{},
      body: responseBody,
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
    test('registers all 52 catalogue IDs exactly once with no duplicate Akwam or Dima connector', () {
      expect(CinemaCatalogConnectors.all, hasLength(52));
      final ids = CinemaCatalogConnectors.all
          .map((connector) => connector.id)
          .toList();
      expect(ids, hasLength(52));
      expect(ids.toSet(), hasLength(52));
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
          .where((id) => id != 'akwam' && id != 'dima-toon' && !isExperimentalCinemaProvider(id))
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

    test(
      'Anime3rb details read the native video-list episode structure',
      () async {
        final transport = _ProviderFakeTransport(<String, String>{
          '/anime/naruto': '''<html><h1>Naruto</h1><div class="video-list"><a href="/watch/naruto-1"><div class="video-data"><span>الحلقة 1</span><span>بداية ناروتو</span></div><img src="/images/ep1.jpg" alt="الحلقة 1"></a></div></html>''',
        });
        final connector = CinemaConfiguredProviderConnector(
          cinemaProviderById('anime3rb')!,
          transport: transport,
        );
        const work = CinemaWork(
          title: 'Naruto',
          url: 'https://anime3rb.com/anime/naruto',
          category: CinemaCategory.anime,
          providerId: 'anime3rb',
        );
        final details = await connector.details(work);
        expect(details.title, 'Naruto');
        expect(
          details.seasons.expand((season) => season.episodes),
          hasLength(1),
        );
        expect(
          details.seasons.single.episodes.single.url,
          'https://anime3rb.com/watch/naruto-1',
        );
        expect(details.seasons.single.episodes.single.title, 'بداية ناروتو');
        expect(details.seasons.single.episodes.single.number, 1);
      },
    );

    test('Anime3rb title page recovers the latest episode route when JS omits the list', () async {
      final transport = _ProviderFakeTransport(<String, String>{
        '/titles/one-piece': '<html><h1>One Piece</h1><p>الحلقات -</p></html>',
        '/': '<a class="latest-episode" href="/episode/one-piece/1180">One Piece الحلقة 1180</a>',
      });
      final connector = CinemaConfiguredProviderConnector(
        cinemaProviderById('anime3rb')!,
        transport: transport,
      );
      const work = CinemaWork(
        title: 'One Piece',
        url: 'https://anime3rb.com/titles/one-piece',
        category: CinemaCategory.anime,
        providerId: 'anime3rb',
      );
      final details = await connector.details(work);
      final episodes = details.seasons
          .expand((season) => season.episodes)
          .toList();
      expect(episodes, isNotEmpty);
      expect(episodes.first.url, 'https://anime3rb.com/episode/one-piece/1180');
      expect(episodes.first.number, 1180);
    });

    test('Anime3rb extracts video_sources from the upstream player and skips premium mirrors', () async {
      final transport = _ProviderFakeTransport(<String, String>{
        '/naruto/episode-1': '<script>var player = "https:\\/\\/video.vid3rb.com\\/player\\/episode-1?key=abc";</script>',
        '/player/episode-1': 'var video_sources = [{"src":"https:\\/\\/cdn.example\\/naruto-1080.mp4?token=abc","label":"1080p","premium":false},{"src":"https://cdn.example/paid.mp4","label":"720p","premium":true}];',
      });
      final connector = CinemaConfiguredProviderConnector(
        cinemaProviderById('anime3rb')!,
        transport: transport,
      );
      final streams = await connector.resolve(
        'https://anime3rb.com/naruto/episode-1',
      );
      expect(streams, hasLength(1));
      expect(
        streams.single.url,
        'https://cdn.example/naruto-1080.mp4?token=abc',
      );
      expect(streams.single.quality, 1080);
      expect(streams.single.verified, isFalse);
      expect(
        streams.single.headers.entries.any(
          (entry) =>
              entry.key.toLowerCase() == 'referer' &&
              entry.value == 'https://video.vid3rb.com/',
        ),
        isTrue,
      );
      expect(
        transport.requested.any((uri) => uri.host == 'video.vid3rb.com'),
        isTrue,
      );
    });

    test('Anime3rb search uses its Livewire POST contract', () async {
      final transport = _ProviderFakeTransport(
        <String, String>{
          '/': '<script data-csrf="csrf-test" data-update-uri="/livewire/update"></script><form wire:id="abc" wire:snapshot="{&quot;data&quot;:{}}"></form>',
        },
        postResponses: <String, String>{
          '/livewire/update': jsonEncode(<String, dynamic>{
            'components': <dynamic>[
              <String, dynamic>{
                'effects': <String, dynamic>{
                  'html': '<a class="simple-title-card" href="/anime/bleach"><h4>Bleach</h4><img src="/posters/bleach.jpg"></a>',
                },
              },
            ],
          }),
        },
      );
      final connector = CinemaConfiguredProviderConnector(
        cinemaProviderById('anime3rb')!,
        transport: transport,
      );
      final results = await connector.search('Bleach', CinemaCategory.anime);
      expect(results, hasLength(1));
      expect(results.single.url, 'https://anime3rb.com/anime/bleach');
      expect(transport.postedUris.single.path, '/livewire/update');
      expect(transport.postHeaders.single['X-Livewire'], '1');
      expect(transport.postBodies.single, contains('csrf-test'));
    });

    test(
      'Anime4Up expands the complete episode list from its first episode page',
      () async {
        final transport = _ProviderFakeTransport(<String, String>{
          '/anime/one-piece': '<h1 class="anime-details-title">One Piece</h1><div class="anime-external-links"><a class="anime-first-ep" href="/episode/one-piece-1">مشاهدة الحلقة الأولى</a></div>',
          '/episode/one-piece-1': '<ul class="all-episodes-list"><li><a href="/episode/one-piece-1">الحلقة 1</a></li><li><a href="/episode/one-piece-2">الحلقة 2</a></li></ul>',
        });
        final connector = CinemaConfiguredProviderConnector(
          cinemaProviderById('anime4up')!,
          transport: transport,
        );
        const work = CinemaWork(
          title: 'One Piece',
          url: 'https://w1.anime4up.rest/anime/one-piece',
          category: CinemaCategory.anime,
          providerId: 'anime4up',
        );
        final details = await connector.details(work);
        final episodes = details.seasons
            .expand((season) => season.episodes)
            .toList();
        expect(episodes, hasLength(2));
        expect(
          episodes.map((episode) => episode.url),
          contains('https://w1.anime4up.rest/episode/one-piece-2'),
        );
        expect(
          transport.requested.map((uri) => uri.path),
          contains('/episode/one-piece-1'),
        );
      },
    );

    test(
      'Anime4up resolves data-watch IDs through the a4sl_media POST endpoint',
      () async {
        const media = 'https://cdn.example/naruto-720.mp4';
        final transport = _ProviderFakeTransport(
          <String, String>{
            '/episode/naruto-1': '<div id="ep-comments" data-ep="123"></div><ul id="episode-servers"><li data-watch="server-1">Server 1</li></ul>',
            '/embed/video':
                '<video><source src="$media" type="video/mp4"></video>',
          },
          probes: const <String, CinemaProbeResponse>{
            media: CinemaProbeResponse(
              statusCode: 206,
              contentType: 'video/mp4',
              prefix: '....ftypisom',
            ),
          },
          postResponses: const <String, String>{
            '/episode/naruto-1/':
                '{"play":"https://hoster.example/embed/video"}',
          },
        );
        final connector = CinemaConfiguredProviderConnector(
          cinemaProviderById('anime4up')!,
          transport: transport,
        );
        final streams = await connector.resolve(
          'https://w1.anime4up.rest/episode/naruto-1',
        );
        expect(streams, hasLength(1));
        expect(streams.single.url, media);
        expect(transport.postedUris.single.queryParameters['a4sl_media'], '1');
        expect(transport.postBodies.single, 'ep=123&kind=watch&id=server-1');
      },
    );

    test(
      'Anime4up resolves VNX streamUrl with player Origin and Referer headers',
      () async {
        const media = 'https://cdn.example/vnx/master?id=one-piece';
        const playerPage = 'https://video.example/embed/one-piece-1';
        final transport = _ProviderFakeTransport(
          <String, String>{
            '/episode/one-piece-1': '<iframe src="$playerPage"></iframe>',
            playerPage: '<script>let streamUrl = "$media";</script>',
            media: '#EXTM3U\n#EXT-X-VERSION:3\n#EXTINF:6.0,\nsegment.ts\n#EXT-X-ENDLIST',
          },
          probes: const <String, CinemaProbeResponse>{
            media: CinemaProbeResponse(
              statusCode: 200,
              contentType: 'application/vnd.apple.mpegurl',
              prefix: '#EXTM3U\n#EXT-X-VERSION:3',
            ),
          },
        );
        final connector = CinemaConfiguredProviderConnector(
          cinemaProviderById('anime4up')!,
          transport: transport,
        );
        final streams = await connector.resolve(
          'https://w1.anime4up.rest/episode/one-piece-1',
        );
        expect(streams, hasLength(1));
        expect(streams.single.url, media);
        expect(streams.single.format, CinemaStreamFormat.hls);
        expect(
          streams.single.headers.entries.any(
            (entry) => entry.key.toLowerCase() == 'referer' && entry.value == playerPage,
          ),
          isTrue,
        );
        expect(streams.single.headers['Origin'], 'https://video.example');
      },
    );

    test(
      'Anime4up extracts extensionless HLS URLs exposed as streamUrl',
      () async {
        const media = 'https://cdn.example/live/master?id=one-piece';
        final transport = _ProviderFakeTransport(
          <String, String>{
            '/episode/one-piece-1':
                '<script>let streamUrl = "$media";</script>',
            media: '#EXTM3U\n#EXT-X-VERSION:3\n#EXTINF:6.0,\nsegment-1.ts\n#EXT-X-ENDLIST',
          },
          probes: const <String, CinemaProbeResponse>{
            media: CinemaProbeResponse(
              statusCode: 200,
              contentType: 'application/vnd.apple.mpegurl',
              prefix: '#EXTM3U\n#EXT-X-VERSION:3',
            ),
          },
        );
        final connector = CinemaConfiguredProviderConnector(
          cinemaProviderById('anime4up')!,
          transport: transport,
        );
        final streams = await connector.resolve(
          'https://w1.anime4up.rest/episode/one-piece-1',
        );
        expect(streams, hasLength(1));
        expect(streams.single.url, media);
        expect(streams.single.format, CinemaStreamFormat.hls);
      },
    );

    test('Dima Toon resolves extensionless HLS exposed by its video source', () async {
      const media = 'https://cdn.example/live/master?id=dima-episode';
      final episodeUrl = 'https://www.dima-toon.com/cartoon-episode/test';
      final transport = _ProviderFakeTransport(
        <String, String>{
          '/cartoon-episode/test':
              '<video class=\"easy-video-player\"><source src=\"$media\" type=\"application/vnd.apple.mpegurl\"></video>',
          media:
              '#EXTM3U\n#EXT-X-VERSION:3\n#EXTINF:6.0,\nsegment.ts\n#EXT-X-ENDLIST',
        },
        probes: const <String, CinemaProbeResponse>{
          media: CinemaProbeResponse(
            statusCode: 200,
            contentType: 'application/vnd.apple.mpegurl',
            prefix: '#EXTM3U\n#EXT-X-VERSION:3',
          ),
        },
      );
      final connector = CinemaDimaToonConnector(transport: transport);
      final streams = await connector.resolve(episodeUrl);
      expect(streams, hasLength(1));
      expect(streams.single.url, media);
      expect(streams.single.format, CinemaStreamFormat.hls);
      expect(
        streams.single.headers.entries.any(
          (entry) => entry.key.toLowerCase() == 'referer' && entry.value == episodeUrl,
        ),
        isTrue,
      );
    });

    test('base64 server payloads resolve to embedded video URLs', () async {
      const media = 'https://cdn.example/encoded-server-720.mp4';
      final payload = base64Encode(
        utf8.encode(
          jsonEncode(<String, String>{
            'name': 'Server 1',
            'type': 'iframe',
            'link': 'https://player.example/embed/naruto',
          }),
        ),
      );
      final transport = _ProviderFakeTransport(
        <String, String>{
          '/naruto': '<a class="server-link" data-server="$payload">Server</a>',
          '/embed/naruto':
              '<video><source src="$media" type="video/mp4"></video>',
        },
        probes: const <String, CinemaProbeResponse>{
          media: CinemaProbeResponse(
            statusCode: 206,
            contentType: 'video/mp4',
            prefix: '....ftypisom',
          ),
        },
      );
      final connector = CinemaConfiguredProviderConnector(
        cinemaProviderById('anime-phoenix')!,
        transport: transport,
      );
      final streams = await connector.resolve(
        'https://anime-phoenix.com/naruto',
      );
      expect(streams, hasLength(1));
      expect(streams.single.url, media);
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
