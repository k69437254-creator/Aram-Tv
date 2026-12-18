import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:aram_tv/services/cinema/cinema_catalog_connectors.dart';
import 'package:aram_tv/services/cinema/cinema_models.dart';

class _FakeTransport implements CinemaTransport {
  _FakeTransport({
    required this.pages,
    this.probes = const <String, CinemaProbeResponse>{},
  });

  final Map<String, String> pages;
  final Map<String, CinemaProbeResponse> probes;
  final List<Uri> requested = <Uri>[];
  final List<Map<String, String>> requestHeaders = <Map<String, String>>[];

  @override
  Future<CinemaHttpResponse> get(
    Uri uri, {
    required Map<String, String> headers,
  }) async {
    requested.add(uri);
    requestHeaders.add(headers);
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
    requestHeaders.add(headers);
    return probes[uri.toString()] ??
        const CinemaProbeResponse(
          statusCode: 404,
          contentType: 'text/html',
          prefix: '<html>not found</html>',
        );
  }
}

void main() {
  group('Cinema Akwam connector', () {
    test(
      'browse reads real card fields and resolves relative poster URLs',
      () async {
        final transport = _FakeTransport(
          pages: <String, String>{
            '/movies': '''
          <div class="col-lg-auto col-md-4 col-6">
            <h3 class="entry-title"><a href="/movie/example-film">Example Film</a></h3>
            <img data-src="/images/poster.jpg">
            <span class="year">2025</span>
          </div>
        ''',
          },
        );
        final connector = CinemaAkwamConnector(transport: transport);
        final results = await connector.browse(CinemaCategory.movie);

        expect(results, hasLength(1));
        expect(results.single.title, 'Example Film');
        expect(results.single.url, 'https://akwam.ss/movie/example-film');
        expect(results.single.posterUrl, 'https://akwam.ss/images/poster.jpg');
        expect(transport.requested, isNotEmpty);
      },
    );

    test('search sends the query to the Akwam search endpoint', () async {
      final transport = _FakeTransport(
        pages: <String, String>{
          '/search': '''
          <div class="col-lg-auto col-md-4 col-6">
            <h3 class="entry-title"><a href="/movie/search-hit">Search Hit</a></h3>
            <img src="/poster.webp">
          </div>
        ''',
        },
      );
      final connector = CinemaAkwamConnector(transport: transport);
      final results = await connector.search(
        'search hit',
        CinemaCategory.movie,
      );

      expect(results, hasLength(1));
      expect(results.single.title, 'Search Hit');
      expect(transport.requested.single.queryParameters['q'], 'search hit');
    });

    test(
      'details extracts episode records and sorts them numerically',
      () async {
        final transport = _FakeTransport(
          pages: <String, String>{
            '/series/example': '''
          <h1 class="entry-title">Example Series</h1>
          <meta name="description" content="A real description">
          <div id="series-episodes">
            <div class="col-lg-4"><a href="/episode/10"><h2>الحلقة 10</h2></a></div>
            <div class="col-lg-4"><a href="/episode/2"><h2>الحلقة 2</h2></a></div>
          </div>
        ''',
          },
        );
        final connector = CinemaAkwamConnector(transport: transport);
        final details = await connector.details(
          const CinemaWork(
            title: 'Example Series',
            url: 'https://akwam.ss/series/example',
            category: CinemaCategory.series,
            providerId: 'akwam',
          ),
        );

        expect(details.title, 'Example Series');
        expect(details.description, 'A real description');
        expect(details.seasons, hasLength(1));
        expect(
          details.seasons.single.episodes.map((item) => item.number),
          <int?>[2, 10],
        );
      },
    );

    test(
      'resolve keeps explicit HLS candidates without a Range preflight',
      () async {
        const streamUrl = 'https://cdn.example/episode/master.m3u8';
        final transport = _FakeTransport(
          pages: <String, String>{
            '/movie/demo': '<a class="link-show" href="/watch/one">Watch</a>',
            '/watch/one': '<video><source src="$streamUrl"></video>',
          },
        );
        final connector = CinemaAkwamConnector(transport: transport);
        final streams = await connector.resolve('https://akwam.ss/movie/demo');

        expect(streams, hasLength(1));
        expect(
          streams.single.url,
          streamUrl.replaceFirst('https://', 'http://'),
        );
        expect(streams.single.fallbackUrls, <String>[streamUrl]);
        expect(streams.single.format, CinemaStreamFormat.hls);
        expect(
          streams.single.headers[HttpHeaders.refererHeader],
          'https://akwam.ss/watch/one',
        );
        expect(
          transport.requested.any((uri) => uri.toString() == streamUrl),
          isFalse,
          reason:
              'Explicit stream URLs must not be Range-probed before playback.',
        );
      },
    );

    test('resolve ignores unrelated social/catalog links and reaches the real server', () async {
      const streamUrl = 'https://cdn.example/final/real.mp4';
      final transport = _FakeTransport(
        pages: <String, String>{
          '/movie/noise': '''
            <a href="https://www.facebook.com/akwam">Facebook</a>
            <a href="https://www.themoviedb.org/movie/123">TheMovieDB</a>
            <a class="link-show" href="/watch/server">مشاهدة 720p</a>
          ''',
          '/watch/server': '<video><source src="$streamUrl"></video>',
        },
        probes: const <String, CinemaProbeResponse>{
          streamUrl: CinemaProbeResponse(
            statusCode: 206,
            contentType: 'video/mp4',
            prefix: '....ftypisom',
          ),
        },
      );
      final connector = CinemaAkwamConnector(transport: transport);
      final streams = await connector.resolve('https://akwam.ss/movie/noise');

      expect(
        streams.any(
          (item) =>
              item.url == streamUrl ||
              item.url == streamUrl.replaceFirst('https://', 'http://') ||
              item.fallbackUrls.contains(streamUrl),
        ),
        isTrue,
      );
      expect(
        transport.requested.where(
          (uri) =>
              uri.host == 'www.facebook.com' ||
              uri.host == 'www.themoviedb.org',
        ),
        isEmpty,
      );
    });

    test('resolve follows an external iframe player but ignores external metadata anchors', () async {
      const playerUrl = 'https://player.example/custom-path-123';
      const streamUrl = 'https://cdn.example/iframe.mp4';
      final transport = _FakeTransport(
        pages: <String, String>{
          '/movie/iframe':
              '''
            <a href="https://www.themoviedb.org/movie/321">metadata</a>
            <iframe src="$playerUrl"></iframe>
          ''',
          playerUrl: '<video><source src="$streamUrl"></video>',
        },
        probes: const <String, CinemaProbeResponse>{
          streamUrl: CinemaProbeResponse(
            statusCode: 206,
            contentType: 'video/mp4',
            prefix: '....ftypisom',
          ),
        },
      );
      final connector = CinemaAkwamConnector(transport: transport);
      final streams = await connector.resolve('https://akwam.ss/movie/iframe');

      expect(streams.map((item) => item.url), contains(streamUrl));
      expect(
        transport.requested.any((uri) => uri.toString() == playerUrl),
        isTrue,
      );
      expect(
        transport.requested.any((uri) => uri.host == 'www.themoviedb.org'),
        isFalse,
      );
    });

    test('resolve follows nested Akwam quality pages', () async {
      const streamUrl = 'https://cdn.example/final/movie.mp4';
      final transport = _FakeTransport(
        pages: <String, String>{
          '/movie/nested':
              '<a class=\"link-show\" href=\"/watch/server-one\">مشاهدة</a>',
          '/watch/server-one': '<a href=\"/watch/quality-720\">720p</a>',
          '/watch/quality-720': '<video><source src=\"$streamUrl\"></video>',
        },
        probes: const <String, CinemaProbeResponse>{
          streamUrl: CinemaProbeResponse(
            statusCode: 206,
            contentType: 'video/mp4',
            prefix: '....ftypisom',
          ),
        },
      );
      final connector = CinemaAkwamConnector(transport: transport);
      final streams = await connector.resolve('https://akwam.ss/movie/nested');
      expect(streams, hasLength(1));
      expect(streams.single.url, streamUrl);
      expect(
        transport.requested.any((uri) => uri.path == '/watch/quality-720'),
        isTrue,
      );
    });

    test(
      'resolve extracts Akwam watch URL from button data-url and onclick',
      () async {
        const streamUrl = 'https://cdn.example/watch/final.mp4';
        final transport = _FakeTransport(
          pages: <String, String>{
            '/movie/js-watch': '<button class="link-show" href="#" data-url="/watch/js-server" onclick="openServer(\'/watch/js-server\')">مشاهدة</button>',
            '/watch/js-server': '<script>player.src = "$streamUrl";</script>',
          },
          probes: const <String, CinemaProbeResponse>{
            streamUrl: CinemaProbeResponse(
              statusCode: 206,
              contentType: 'video/mp4',
              prefix: '....ftypisom',
            ),
          },
        );
        final connector = CinemaAkwamConnector(transport: transport);
        final streams = await connector.resolve(
          'https://akwam.ss/movie/js-watch',
        );
        expect(streams, hasLength(1));
        expect(streams.single.url, streamUrl);
        expect(
          transport.requested.any((uri) => uri.path == '/watch/js-server'),
          isTrue,
        );
      },
    );

    test(
      'media classifier rejects HTML with a misleading video content type',
      () {
        const streamUrl = 'https://cdn.example/redirected/page.mp4';
        final engine = CinemaPlaybackResolutionEngine(
          _FakeTransport(pages: <String, String>{}),
        );
        final classified = engine.classify(
          Uri.parse(streamUrl),
          const CinemaProbeResponse(
            statusCode: 200,
            contentType: 'video/mp4',
            prefix: '<html><body>advertisement</body></html>',
          ),
          explicitMedia: true,
        );
        expect(classified, isNull);
      },
    );

    test('media classifier identifies extensionless HLS and DASH from manifest bodies', () {
      final engine = CinemaPlaybackResolutionEngine(
        _FakeTransport(pages: <String, String>{}),
      );
      final hls = engine.classify(
        Uri.parse('https://cdn.example/live/master?id=extensionless'),
        const CinemaProbeResponse(
          statusCode: 200,
          contentType: 'text/plain',
          prefix: '#EXTM3U\n#EXT-X-VERSION:3',
        ),
        explicitMedia: true,
      );
      expect(hls, isNotNull);
      expect(hls?.format, CinemaStreamFormat.hls);
      expect(hls?.verified, isTrue);

      final dash = engine.classify(
        Uri.parse('https://cdn.example/live/manifest?id=extensionless'),
        const CinemaProbeResponse(
          statusCode: 200,
          contentType: 'text/plain',
          prefix: '<?xml version="1.0"?><MPD xmlns="urn:mpeg:dash:schema:mpd:2011"></MPD>',
        ),
        explicitMedia: true,
      );
      expect(dash, isNotNull);
      expect(dash?.format, CinemaStreamFormat.dash);
      expect(dash?.verified, isTrue);
    });

    test('resolve retains signed MP4 when the server rejects Range', () async {
      const streamUrl = 'https://cdn.example/signed/video.mp4?token=temporary';
      final transport = _FakeTransport(
        pages: <String, String>{
          '/movie/demo': '<video><source src="$streamUrl"></video>',
        },
        probes: const <String, CinemaProbeResponse>{
          streamUrl: CinemaProbeResponse(
            statusCode: 416,
            contentType: 'video/mp4',
            prefix: '',
          ),
        },
      );
      final connector = CinemaAkwamConnector(transport: transport);
      final streams = await connector.resolve('https://akwam.ss/movie/demo');
      expect(streams, hasLength(1));
      expect(streams.single.verified, isFalse);
      expect(streams.single.url, streamUrl);
      expect(
        streams.single.headers.entries.any(
          (entry) =>
              entry.key.toLowerCase() == 'referer' &&
              entry.value == 'https://akwam.ss/movie/demo',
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
      'resolve continues to the next server after a bad first candidate',
      () async {
        const valid = 'https://cdn.example/final/alt.mp4';
        final transport = _FakeTransport(
          pages: <String, String>{
            '/movie/multi': '<a class="link-show" href="/watch/bad">1</a><a class="link-show" href="/watch/good">2</a>',
            '/watch/bad':
                '<video><source src="https://cdn.example/expired.mp4"></video>',
            '/watch/good': '<video><source src="$valid"></video>',
          },
          probes: const <String, CinemaProbeResponse>{
            'https://cdn.example/expired.mp4': CinemaProbeResponse(
              statusCode: 404,
              contentType: 'text/html',
              prefix: '<html>not found</html>',
            ),
            valid: CinemaProbeResponse(
              statusCode: 206,
              contentType: 'video/mp4',
              prefix: '....ftypisom',
            ),
          },
        );
        final connector = CinemaAkwamConnector(transport: transport);
        final streams = await connector.resolve('https://akwam.ss/movie/multi');
        expect(
          streams.any(
            (item) =>
                item.url == valid ||
                item.url == valid.replaceFirst('https://', 'http://') ||
                item.fallbackUrls.contains(valid),
          ),
          isTrue,
        );
      },
    );

    test('resolve preserves an explicit media candidate when the probe is forbidden', () async {
      const streamUrl = 'https://cdn.example/private/video.mp4';
      final transport = _FakeTransport(
        pages: <String, String>{
          '/movie/demo': '<a class="link-show" href="/watch/one">Watch</a>',
          '/watch/one': '<video><source src="$streamUrl"></video>',
        },
        probes: const <String, CinemaProbeResponse>{
          streamUrl: CinemaProbeResponse(
            statusCode: 403,
            contentType: 'video/mp4',
            prefix: 'ftyp',
          ),
        },
      );
      final connector = CinemaAkwamConnector(transport: transport);
      final streams = await connector.resolve('https://akwam.ss/movie/demo');
      expect(streams, hasLength(1));
      expect(streams.single.url, streamUrl.replaceFirst('https://', 'http://'));
      expect(streams.single.fallbackUrls, <String>[streamUrl]);
      expect(streams.single.verified, isFalse);
      expect(streams.single.verificationNote, isNotNull);
      expect(
        transport.requestHeaders.any(
          (headers) =>
              headers.keys.any((key) => key.toLowerCase() == 'referer'),
        ),
        isTrue,
      );
    });
  });

  test('Dima Toon connector supports cartoon and anime catalog items', () {
    expect(
      CinemaDimaToonConnector.instance.supports(CinemaCategory.cartoon),
      isTrue,
    );
    expect(
      CinemaDimaToonConnector.instance.supports(CinemaCategory.anime),
      isTrue,
    );
    expect(
      CinemaDimaToonConnector.instance.supports(CinemaCategory.movie),
      isFalse,
    );
    expect(
      CinemaCatalogConnectors.forCategory(CinemaCategory.cartoon)
          .map((item) => item.id),
      contains('dima-toon'),
    );
  });

  test('saved work maps reject invalid URL data', () {
    expect(
      CinemaWork.tryFromMap(<String, dynamic>{
        'title': 'bad',
        'url': 'javascript:alert(1)',
        'category': 'movie',
      }),
      isNull,
    );
  });
}
