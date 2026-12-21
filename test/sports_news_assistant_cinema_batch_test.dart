import 'dart:io';

import 'package:aram_tv/services/assistant/aram_assistant_service.dart';
import 'package:aram_tv/services/assistant/gemini_key_pool.dart';
import 'package:aram_tv/services/cinema/cinema_playback_policy.dart';
import 'package:aram_tv/services/news/football_news_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('football news', () {
    test('parses RSS and keeps source, link and image', () {
      const xml = '''
<rss version="2.0"><channel>
<item><title>Real Madrid win &amp; celebrate</title>
<link>https://example.com/real</link>
<description>&lt;p&gt;Los Blancos &lt;b&gt;win&lt;/b&gt; again&lt;/p&gt;</description>
<pubDate>Mon, 21 Dec 2026 03:00:00 GMT</pubDate>
<enclosure url="https://example.com/real.jpg" type="image/jpeg"/>
<guid>real-1</guid></item>
<item><title>Local chess club meets</title>
<link>https://example.com/chess</link><description>Chess</description>
<pubDate>Mon, 21 Dec 2026 02:00:00 GMT</pubDate><guid>chess-1</guid></item>
</channel></rss>''';
      final items = FootballNewsService.parseFeed(xml, 'ماركا');
      expect(items, hasLength(2));
      expect(items.first.source, 'ماركا');
      expect(items.first.title, 'Real Madrid win & celebrate');
      expect(items.first.imageUrl, 'https://example.com/real.jpg');
      expect(FootballNewsFilter.isRelevant(items.first), isTrue);
      expect(items.first.isRealMadrid, isTrue);
      expect(FootballNewsFilter.isRelevant(items.last), isFalse);
    });

    test('notification scope filters by favourite team', () {
      final barca = FootballNewsItem(
        id: 'b',
        source: 'سبورت',
        title: 'Barcelona prepare for El Clasico',
        summary: '',
        link: 'https://example.com/b',
        publishedAt: DateTime(2026),
      );
      const prefs =
          FootballNewsPrefs(notificationsEnabled: true, scope: 'real');
      expect(prefs.accepts(barca), isFalse);
      expect(
        const FootballNewsPrefs(notificationsEnabled: true, scope: 'barca')
            .accepts(barca),
        isTrue,
      );
      // إشعارات الأخبار مفعّلة افتراضياً عن برشلونة وريال مدريد.
      expect(const FootballNewsPrefs().accepts(barca), isTrue);
    });
  });

  group('gemini key pool', () {
    test('fails over instantly to the next key', () async {
      final tried = <String>[];
      final pool = GeminiKeyPool.forTest(
        const <String>['key-a', 'key-b', 'key-c'],
        transport: (key, prompt) async {
          tried.add(key);
          if (key == 'key-a') throw Exception('429 RESOURCE_EXHAUSTED');
          return const GeminiReply('ok');
        },
      );
      expect(await pool.generateText('hi'), 'ok');
      expect(tried, <String>['key-a', 'key-b']);
      expect(pool.activeIndex, 1);
    });
  });

  group('assistant local catalog', () {
    test('guides to beIN SPORTS 1 with a real channel action', () async {
      final reply = await AramAssistantService(streamProbe: (_) async => true)
          .ask('أين أجد beIN SPORTS 1؟');
      expect(reply.text, contains('رياضة'));
      expect(reply.actions.first.channel?.name, 'beIN SPORTS 1');
    });

    test('explains cinema seasons and episodes', () async {
      final reply = await AramAssistantService().ask('وين السينما؟');
      expect(reply.text, contains('الموسم والحلقة'));
      expect(reply.actions.first.destination, AssistantDestination.cinema);
    });
  });

  group('cinema quality and seek', () {
    test('highest declared quality first, HEVC after AVC', () {
      final candidates = <({int? quality, bool hevc, int index})>[
        (quality: 720, hevc: false, index: 0),
        (quality: 2160, hevc: true, index: 1),
        (quality: 1080, hevc: false, index: 2),
        (quality: null, hevc: false, index: 3),
      ]..sort(compareCinemaCandidates);
      expect(candidates.map((c) => c.index), <int>[2, 0, 3, 1]);
      expect(cinemaQualityLabel(2160), '4K');
    });

    test('double tap accumulates like YouTube', () {
      expect(
        cinemaDoubleTapSeekSeconds(previousSeconds: 0, forward: true),
        10,
      );
      expect(
        cinemaDoubleTapSeekSeconds(previousSeconds: 20, forward: true),
        30,
      );
      expect(
        cinemaDoubleTapSeekSeconds(previousSeconds: 30, forward: false),
        -10,
      );
    });

    test('HLS picks highest AVC rendition', () {
      const master = '''
#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=2500000,RESOLUTION=1280x720,CODECS="avc1.640028"
avc720/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=9000000,RESOLUTION=1920x1080,CODECS="avc1.640032"
avc1080/index.m3u8
''';
      expect(
        chooseCompatibleHlsVariant(
          master,
          Uri.parse('https://cdn.example.com/show/master.m3u8'),
        ),
        'https://cdn.example.com/show/avc1080/index.m3u8',
      );
    });
  });

  group('batch contracts', () {
    test('Aram channels locked with exact message, content preserved', () {
      final broadcast = File(
        'lib/presentation/broadcast/live_broadcast_screen.dart',
      ).readAsStringSync();
      expect(
        broadcast,
        contains(
            'تم قفل هذا القسم مؤقتًا من قبل المطور لغرض الصيانة، يُفتح لاحقًا'),
      );
      expect(broadcast, contains('SportsSourcePickerScreen'));
      expect('Icons.live_tv_rounded'.allMatches(broadcast).length,
          greaterThanOrEqualTo(7));
    });

    test('bottom order is sports, cinema, assistant', () {
      final shell =
          File('lib/presentation/phone/phone_shell.dart').readAsStringSync();
      final sports = shell.indexOf("labelKey: 'sports'");
      final cinema = shell.indexOf("labelKey: 'cinema'");
      final assistant = shell.indexOf("labelKey: 'assistant'");
      expect(sports, greaterThan(-1));
      expect(cinema, greaterThan(sports));
      expect(assistant, greaterThan(cinema));
    });

    test('no Gemini key value is stored in source', () {
      final pool = File('lib/services/assistant/gemini_key_pool.dart')
          .readAsStringSync();
      expect(pool, contains("String.fromEnvironment('GEMINI_API_KEY_1')"));
      expect(pool, contains("String.fromEnvironment('GEMINI_API_KEY_10')"));
      expect(RegExp(r'AIza[0-9A-Za-z_-]{20,}').hasMatch(pool), isFalse);
    });
  });
}
