import 'dart:convert';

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
