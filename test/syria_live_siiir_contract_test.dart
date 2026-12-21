import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:aram_tv/services/live/syria_live_service.dart';

void main() {
  test('Syria Live keeps signed CFW HLS URLs that intentionally have no extension', () async {
    const matchUrl = 'https://getkoora.quest/match/aram-siiir-cfw-fixture';
    const xorKey = 'aram-test-key';
    const secret = 'syria-test-secret';
    final config = <String, dynamic>{
      'tabs': <Map<String, String>>[
        <String, String>{'name': 'CF Server', 'path': 'cfw1/arena/channel-123'},
      ],
      'activeDomains': <String>[],
      'cfDomains': <String>[],
      'cfPools': <String, dynamic>{
        'cfw1': <String>[
          'https://cf-pool-a.example',
          'https://cf-pool-b.example',
        ],
      },
    };
    final plainBytes = utf8.encode(jsonEncode(config));
    final keyBytes = utf8.encode(xorKey);
    final encrypted = List<int>.generate(
      plainBytes.length,
      (index) => plainBytes[index] ^ keyBytes[index % keyBytes.length],
    );
    final encodedConfig = base64Encode(encrypted);
    final encodedSecret = base64Encode(utf8.encode(secret));
    final html = '<script>'
        'var tabsConfig = {}; '
        'var _0x = "$encodedConfig"; '
        'var k = "$xorKey"; '
        'var _e = "$encodedSecret";'
        '</script>';

    final service = SyriaLiveService(
      streamVerifier: (url, {required headers}) async => true,
      pageFetcher: (url, {required referer}) async {
        if (url != matchUrl) return null;
        return SyriaLiveFetchedPage(body: html, url: matchUrl);
      },
    );
    const match = SyriaLiveMatch(
      id: matchUrl,
      title: 'CF fixture',
      url: matchUrl,
      day: 'today',
      status: 'live',
    );

    final streams = await service.fetchStreams(match);

    expect(streams, hasLength(1));
    final stream = streams.single;
    final uri = Uri.parse(stream.url);
    expect(uri.host, anyOf('cf-pool-a.example', 'cf-pool-b.example'));
    expect(uri.path, '/kooora/arena/channel-123');
    expect(uri.path, isNot(endsWith('.m3u8')));
    expect(stream.forceHls, isTrue);
  });
}
