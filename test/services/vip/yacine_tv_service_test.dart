import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:aram_tv/services/vip/yacine_tv_service.dart';

void main() {
  test('accepts plain JSON from a Yacine-compatible response', () {
    final decoded = YacineTvService.decodeApiPayload(
      '{"data":[{"id":"news","name":"أخبار"}]}',
    );
    expect(decoded['data'][0]['id'], 'news');
  });

  test('decodes the public provider Base64/XOR response format', () {
    const json = '{"data":[{"id":"sports","name":"الرياضة"}]}';
    const tHeader = 'test-t-header';
    const baseKey = 'c!xZj+N9&G@Ev@vw';
    final key = utf8.encode('$baseKey$tHeader');
    final plain = utf8.encode(json);
    final encrypted = List<int>.generate(
      plain.length,
      (i) => plain[i] ^ key[i % key.length],
    );
    final body = base64.encode(encrypted);

    final decoded = YacineTvService.decodeApiPayload(body, tHeader);
    expect(decoded['data'][0]['id'], 'sports');
    expect(decoded['data'][0]['name'], 'الرياضة');
  });

  test(
    'normalizes stream headers and preserves the upstream fallback Referer',
    () {
      final explicit = YacineTvService.normalizeStreamHeaders({
        'Cookie': 'session=abc',
        'referer': 'https://origin.example/watch',
        'user-agent': 'Custom-Agent/1.0',
      });
      expect(explicit['Referer'], 'https://origin.example/watch');
      expect(explicit['User-Agent'], 'Custom-Agent/1.0');
      expect(explicit['Cookie'], 'session=abc');
      expect(
        explicit.keys.any((key) => key.toLowerCase() == 'referrer'),
        isFalse,
      );

      final fallback = YacineTvService.normalizeStreamHeaders({
        'Cookie': 'x=1',
      });
      expect(fallback['Referer'], contains('yacinneeee.live'));
      expect(fallback['User-Agent'], isNotEmpty);
    },
  );

  test('Yacine redirect resolver sends the upstream navigation headers', () {
    final source = File('lib/services/vip/yacine_tv_service.dart')
        .readAsStringSync();
    expect(source, contains("request.headers.set('sec-fetch-dest', 'video')"));
    expect(
      source,
      contains("request.headers.set('sec-fetch-mode', 'navigate')"),
    );
    expect(source, contains("request.headers.set('sec-fetch-user', '?1')"));
    expect(
      source,
      contains('request.headers.set(HttpHeaders.refererHeader, referer)'),
    );
  });

  test('stable channel IDs are deterministic and distinguish stream URLs', () {
    expect(
      YacineTvService.stableChannelId(
        'channel-1|https://example.test/live.m3u8',
      ),
      YacineTvService.stableChannelId(
        'channel-1|https://example.test/live.m3u8',
      ),
    );
    expect(
      YacineTvService.stableChannelId('channel-1|https://example.test/a.m3u8'),
      isNot(
        YacineTvService.stableChannelId(
          'channel-1|https://example.test/b.m3u8',
        ),
      ),
    );
  });
}
