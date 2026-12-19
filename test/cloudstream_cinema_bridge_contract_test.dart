import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:aram_tv/services/cinema/cinema_catalog_connectors.dart';
import 'package:aram_tv/services/cinema/cloudstream_cinema_bridge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('aramtv/cloudstream');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('preserves exact provider-defined Episode.data across different providers', () async {
    final forwarded = <Map<dynamic, dynamic>>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'resolve') {
        forwarded.add(Map<dynamic, dynamic>.from(call.arguments as Map));
        return <String, dynamic>{
          'api': 'test-provider',
          'pluginId': 'test-plugin',
          'streams': <Map<String, dynamic>>[
            <String, dynamic>{
              'name': 'Test HLS',
              'url': 'https://cdn.example/test.m3u8',
              'format': 'hls',
              'quality': 720,
              'headers': <String, String>{'Referer': 'https://source.example/episode'},
            },
          ],
        };
      }
      throw MissingPluginException('Unexpected method ${call.method}');
    });

    final scenarios = <Map<String, String>>[
      <String, String>{
        'providerId': 'dima-toon',
        'title': 'Cartoon Series A',
        'pageUrl': 'https://www.dima-toon.com/series/a',
        'episodeData': 'https://www.dima-toon.com/cartoon-episode/a-03',
      },
      <String, String>{
        'providerId': 'anime-phoenix',
        'title': 'Anime Series B',
        'pageUrl': 'https://anime-phoenix.com/anime/b',
        'episodeData': r'{"episodeId":"b-04","server":"main"}',
      },
      <String, String>{
        'providerId': 'anime3rb',
        'title': 'Anime Series C',
        'pageUrl': 'https://anime3rb.com/anime/c',
        'episodeData': 'https://anime3rb.com/watch/c-05?token=raw%2Fvalue',
      },
    ];

    for (final scenario in scenarios) {
      final result = await CloudStreamCinemaBridge.resolve(
        providerId: scenario['providerId']!,
        title: scenario['title']!,
        pageUrl: scenario['pageUrl']!,
        episodeData: scenario['episodeData'],
      );
      expect(result, hasLength(1));
      expect(result.single.headers['Referer'], 'https://source.example/episode');
    }

    expect(forwarded, hasLength(3));
    for (var index = 0; index < scenarios.length; index++) {
      expect(forwarded[index]['providerId'], scenarios[index]['providerId']);
      expect(forwarded[index]['pageUrl'], scenarios[index]['pageUrl']);
      expect(forwarded[index]['episodeData'], scenarios[index]['episodeData']);
    }
  });

  test('surfaces a native plugin failure instead of converting it to an empty list', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(
        code: 'CLOUDSTREAM_RESOLUTION_FAILED',
        message: 'Dima toon.loadLinks returned false',
        details: <String, String>{'api': 'Dima Toon'},
      );
    });

    await expectLater(
      CloudStreamCinemaBridge.resolve(
        providerId: 'dima-toon',
        title: 'Sample work',
        pageUrl: 'https://www.dima-toon.com/series/sample',
        episodeData: 'https://www.dima-toon.com/cartoon-episode/sample-1',
      ),
      throwsA(
        isA<CloudStreamCinemaException>().having(
          (error) => error.message,
          'message',
          contains('Dima toon.loadLinks returned false'),
        ),
      ),
    );
  });
}
