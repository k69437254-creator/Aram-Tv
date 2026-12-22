import 'package:flutter_test/flutter_test.dart';
import 'package:aram_tv/services/cinema/cinema_catalog_connectors.dart';
import 'package:aram_tv/services/cinema/cinema_playback_resolver.dart';

void main() {
  CinemaStreamSource source(String name, String url) => CinemaStreamSource(
        name: name,
        url: url,
        format: CinemaStreamFormat.hls,
        headers: const <String, String>{'Referer': 'https://source.example/episode'},
        verified: false,
      );

  group('Generic anime playback fallback pipeline', () {
    test('keeps the CloudStream result primary when it returns candidates', () async {
      var connectorCalled = false;
      var webViewCalled = false;
      final result = await CinemaPlaybackResolver.resolve(
        providerId: 'dima-toon',
        cloudStream: () async => <CinemaStreamSource>[
          source('CloudStream', 'https://cdn.example/a.m3u8'),
        ],
        sourceConnector: () async {
          connectorCalled = true;
          return <CinemaStreamSource>[];
        },
        concealedWebView: () async {
          webViewCalled = true;
          return <CinemaStreamSource>[];
        },
      );
      expect(result.single.name, 'CloudStream');
      expect(connectorCalled, isFalse);
      expect(webViewCalled, isFalse);
    });

    test('uses the source connector after an extension failure', () async {
      var webViewCalled = false;
      final result = await CinemaPlaybackResolver.resolve(
        providerId: 'anime-phoenix',
        cloudStream: () async => throw StateError('loadLinks failed'),
        sourceConnector: () async => <CinemaStreamSource>[
          source('Dart connector', 'https://cdn.example/b.m3u8'),
        ],
        concealedWebView: () async {
          webViewCalled = true;
          return <CinemaStreamSource>[];
        },
      );
      expect(result.single.name, 'Dart connector');
      expect(webViewCalled, isFalse);
    });

    test('uses concealed WebView after both first paths return no links', () async {
      var webViewCalled = false;
      final result = await CinemaPlaybackResolver.resolve(
        providerId: 'anime3rb',
        cloudStream: () async => <CinemaStreamSource>[],
        sourceConnector: () async => <CinemaStreamSource>[],
        concealedWebView: () async {
          webViewCalled = true;
          return <CinemaStreamSource>[
            source('Internal WebView', 'https://cdn.example/c.m3u8'),
          ];
        },
      );
      expect(webViewCalled, isTrue);
      expect(result.single.name, 'Internal WebView');
    });

    test('reports each failure and completes when every path fails', () async {
      await expectLater(
        CinemaPlaybackResolver.resolve(
          providerId: 'anime4up',
          cloudStream: () async => throw StateError('plugin loadLinks exception'),
          sourceConnector: () async => throw FormatException('episode page blocked'),
          concealedWebView: () async => <CinemaStreamSource>[],
        ),
        throwsA(
          isA<CinemaResolutionException>().having(
            (error) => error.toString(),
            'diagnostics',
            allOf(
              contains('plugin loadLinks exception'),
              contains('episode page blocked'),
              contains('WebView'),
            ),
          ),
        ),
      );
    });

    test('records that an absent connector is distinct from a failed connector', () async {
      await expectLater(
        CinemaPlaybackResolver.resolve(
          providerId: 'animerift',
          cloudStream: () async => <CinemaStreamSource>[],
          concealedWebView: () async => <CinemaStreamSource>[],
        ),
        throwsA(
          isA<CinemaResolutionException>().having(
            (error) => error.toString(),
            'diagnostics',
            contains('مسار احتياطي غير متاح'),
          ),
        ),
      );
    });
  });
}
