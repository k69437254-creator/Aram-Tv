import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:aram_tv/services/cinema/cinema_catalog_connectors.dart';

void main() {
  group('Akwam CloudStream-compatible source extraction', () {
    test('follows download/watch pages and preserves the page Referer without Range probing', () async {
      final transport = _FakeCinemaTransport(<String, String>{
        'https://akwam.ss/episode/test': '''
          <html><body>
            <a class="link-download" href="/download/test">
              <span class="font-size-14">962.6 MB</span> تنزيل
            </a>
            <a class="link-show" href="/watch/test">مشاهدة 720</a>
          </body></html>
        ''',
        'https://akwam.ss/download/test': '''
          <html><body>
            <a class="link-btn" href="https://downet.net/files/movie.mp4?token=abc">
              movie.mp4
            </a>
          </body></html>
        ''',
        'https://akwam.ss/watch/test': '''
          <html><body>
            <video><source src="https://cdn.akwam.ss/video.m3u8" label="1080p"></video>
          </body></html>
        ''',
      });
      final connector = CinemaAkwamConnector(transport: transport);

      final sources = await connector.resolve('https://akwam.ss/episode/test');

      expect(sources, hasLength(2));
      expect(sources.first.url, 'http://downet.net/files/movie.mp4?token=abc');
      expect(
        sources.first.fallbackUrls,
        <String>['https://downet.net/files/movie.mp4?token=abc'],
      );
      expect(
        sources.first.headers[HttpHeaders.refererHeader],
        'https://akwam.ss/download/test',
      );
      expect(sources.last.url, 'http://cdn.akwam.ss/video.m3u8');
      expect(
        sources.last.fallbackUrls,
        <String>['https://cdn.akwam.ss/video.m3u8'],
      );
      expect(
        sources.last.headers[HttpHeaders.refererHeader],
        'https://akwam.ss/watch/test',
      );
      expect(sources.last.format, CinemaStreamFormat.hls);
      expect(transport.probeCount, 0,
          reason: 'Explicit Akwam links must not be discarded by a Range preflight.');
    });

    test('does not fail if an individual download mirror is broken', () async {
      final transport = _FakeCinemaTransport(<String, String>{
        'https://akwam.ss/episode/test': '''
          <a class="link-download" href="/download/broken">تحميل</a>
          <a class="link-show" href="/watch/works">مشاهدة</a>
        ''',
        'https://akwam.ss/watch/works':
            '<video><source src="https://cdn.akwam.ss/ok.mp4" label="720p"></video>',
      }, failingPaths: const <String>{'/download/broken'});
      final connector = CinemaAkwamConnector(transport: transport);

      final sources = await connector.resolve('https://akwam.ss/episode/test');

      expect(sources, hasLength(1));
      expect(sources.single.url, 'http://cdn.akwam.ss/ok.mp4');
      expect(
        sources.single.fallbackUrls,
        <String>['https://cdn.akwam.ss/ok.mp4'],
      );
    });
  });
}

class _FakeCinemaTransport implements CinemaTransport {
  _FakeCinemaTransport(this.pages, {this.failingPaths = const <String>{}});

  final Map<String, String> pages;
  final Set<String> failingPaths;
  int probeCount = 0;

  @override
  Future<CinemaHttpResponse> get(
    Uri uri, {
    required Map<String, String> headers,
  }) async {
    if (failingPaths.contains(uri.path)) {
      throw HttpException('simulated mirror failure', uri: uri);
    }
    final body = pages[uri.toString()];
    if (body == null) {
      throw HttpException('missing fake response', uri: uri);
    }
    return CinemaHttpResponse(
      statusCode: 200,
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
    probeCount++;
    return const CinemaProbeResponse(
      statusCode: 403,
      contentType: 'text/html',
      prefix: '<html>Range blocked</html>',
    );
  }
}
