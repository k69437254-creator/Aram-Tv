import 'dart:io';

import 'package:aram_tv/services/assistant/aram_assistant_service.dart';
import 'package:aram_tv/services/assistant/assistant_sports_facts.dart';
import 'package:aram_tv/services/assistant/assistant_understanding.dart';
import 'package:aram_tv/services/assistant/gemini_key_pool.dart';
import 'package:aram_tv/services/cinema/cinema_catalog_connectors.dart';
import 'package:aram_tv/services/cinema/cinema_cover_identity.dart';
import 'package:aram_tv/services/cinema/cinema_models.dart';
import 'package:aram_tv/services/live/flash_autoplay_policy.dart';
import 'package:aram_tv/services/live/syria_live_service.dart';
import 'package:flutter_test/flutter_test.dart';

SyriaLiveStream stream(String name) =>
    SyriaLiveStream(name: name, url: 'https://example.com/$name.m3u8');

class _FakeTransport implements CinemaTransport {
  _FakeTransport(this.pages);
  final Map<String, String> pages;

  @override
  Future<CinemaHttpResponse> get(
    Uri uri, {
    required Map<String, String> headers,
  }) async {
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
  }) async => const CinemaProbeResponse(
    statusCode: 404,
    contentType: 'text/html',
    prefix: '<html>not found</html>',
  );
}

void main() {
  group('Flash autoplay policy', () {
    test('tries servers in order until one plays, no resolver needed',
        () async {
      final tried = <String>[];
      final outcome = await FlashAutoplayPolicy().run(
        matchId: 'm1',
        fetchStreams: () async => [stream('a'), stream('b'), stream('c')],
        play: (s) async {
          tried.add(s.name);
          if (s.name != 'c') throw StateError('dead');
        },
        resolveViaWeb: () async => fail('resolver must not open'),
      );
      expect(outcome, FlashAutoplayOutcome.playedDirect);
      expect(tried, ['a', 'b', 'c']);
    });

    test('empty extraction opens the internal resolver automatically',
        () async {
      var resolverOpened = false;
      final outcome = await FlashAutoplayPolicy().run(
        matchId: 'm2',
        fetchStreams: () async => const <SyriaLiveStream>[],
        play: (_) async => fail('nothing to play'),
        resolveViaWeb: () async {
          resolverOpened = true;
          return true;
        },
      );
      expect(resolverOpened, isTrue);
      expect(outcome, FlashAutoplayOutcome.playedViaResolver);
    });

    test('fetch failure also falls to the resolver; all-fail is failed',
        () async {
      final outcome = await FlashAutoplayPolicy().run(
        matchId: 'm3',
        fetchStreams: () async => throw StateError('offline'),
        play: (_) async {},
        resolveViaWeb: () async => false,
      );
      expect(outcome, FlashAutoplayOutcome.failed);
    });

    test('next tap starts from the next server (rotation)', () async {
      final policy = FlashAutoplayPolicy();
      final streams = [stream('a'), stream('b')];
      await policy.run(
        matchId: 'm4',
        fetchStreams: () async => streams,
        play: (_) async {},
        resolveViaWeb: () async => false,
      );
      expect(
        policy.orderedStreams('m4', streams).first.name,
        'b',
      );
    });

    test('Flash screen has no server panel or manual open-page button', () {
      final source = File(
        'lib/presentation/broadcast/syria_live_screen.dart',
      ).readAsStringSync();
      expect(source, contains('_autoPlay(match)'));
      expect(source, contains('WebStreamResolverScreen('));
      expect(source, isNot(contains('سيرفرات البث')));
      expect(source, isNot(contains('فتح صفحة البث')));
      expect(source, isNot(contains('_serverPanel')));
      // No duplicate top SafeArea under the sports header.
      expect(source, contains('top: false'));
    });
  });

  group('web resolver silent wait', () {
    test('found-link phrase and explanation are gone, processing is '
        'immediate', () {
      final source = File(
        'lib/presentation/widgets/web_stream_resolver_screen.dart',
      ).readAsStringSync();
      expect(source, isNot(contains('تم العثور على رابط، يجري فتح المشغّل')));
      expect(source, isNot(contains('جارٍ فحص روابط البث')));
      expect(source, isNot(contains('تُحلّل طلبات المشغّل')));
      expect(source, isNot(contains('milliseconds: 450')));
      // Empty-src video players (carateen) get activated.
      expect(source, contains('__aramEmptyVideoActivated'));
    });
  });

  group('cover identity verification', () {
    test('exact title + year picks the cover', () {
      final picked = pickVerifiedCover(
        title: 'Zombieland Saga',
        year: 2018,
        candidates: const [
          CinemaCoverCandidate(
            titles: ['Zombieland Saga'],
            imageUrl: 'https://img.example/z.jpg',
            year: 2018,
          ),
        ],
      );
      expect(picked?.imageUrl, 'https://img.example/z.jpg');
    });

    test('same title, wrong year: no cover', () {
      final picked = pickVerifiedCover(
        title: 'Zombieland Saga',
        year: 2025,
        candidates: const [
          CinemaCoverCandidate(
            titles: ['Zombieland Saga'],
            imageUrl: 'https://img.example/z.jpg',
            year: 2018,
          ),
        ],
      );
      expect(picked, isNull);
    });

    test('different work with shared prefix does not match', () {
      expect(coverTitlesMatch('Naruto', 'Naruto Shippuden'), isFalse);
      expect(coverTitlesMatch('Naruto', 'Naruto Season 2'), isTrue);
      expect(
        coverTitlesMatch('One Piece: Heroines', 'One Piece Heroines'),
        isTrue,
      );
    });

    test('synonym title matches; one-year difference tolerated', () {
      final picked = pickVerifiedCover(
        title: 'Kimetsu no Yaiba',
        year: 2020,
        candidates: const [
          CinemaCoverCandidate(
            titles: ['Demon Slayer', 'Kimetsu no Yaiba'],
            imageUrl: 'https://img.example/k.jpg',
            year: 2019,
          ),
        ],
      );
      expect(picked, isNotNull);
    });

    test('resolver uses verified open sources, not generic image search',
        () {
      final source = File(
        'lib/services/cinema/cinema_catalog_connectors.dart',
      ).readAsStringSync();
      expect(source, contains('graphql.anilist.co'));
      expect(source, contains('api.jikan.moe'));
      expect(source, contains('api.tvmaze.com'));
      expect(source, contains('pickVerifiedCover'));
      expect(source, isNot(contains('bing.com/images')));
    });
  });

  group('carateen parsing', () {
    test('episode-row links become episodes; related shows excluded',
        () async {
      const html = '''
<html><head><title>شاهد دراغون بول دايما - كراتين</title>
<meta property="og:image" content="https://cdn.example/poster.jpg"></head>
<body><h1>دراغون بول دايما</h1>
<a href="/watch/1121/15435" dir="rtl" class="episode-row"><span>1. الحلقة الأولى</span></a>
<a href="/watch/1121/15436" dir="rtl" class="episode-row"><span>2. الحلقة الثانية</span></a>
<a href="/watch/1039" class="show-card"><span>عمل مقترح</span></a>
<a href="/watch/sp/445" class="show-card"><span>عمل آخر</span></a>
</body></html>''';
      final provider = cinemaProviders.firstWhere((p) => p.id == 'carateen');
      final connector = CinemaConfiguredProviderConnector(
        provider,
        transport: _FakeTransport(const {'/watch/1121': html}),
      );
      final details = await connector.details(
        const CinemaWork(
          title: 'دراغون بول دايما',
          url: 'https://carateen.tv/watch/1121',
          category: CinemaCategory.anime,
          providerId: 'carateen',
        ),
      );
      final episodes = details.seasons.expand((s) => s.episodes).toList();
      expect(episodes, hasLength(2));
      expect(episodes.first.url, 'https://carateen.tv/watch/1121/15435');
      expect(episodes.first.number, 1);
    });
  });

  group('pairing screen', () {
    test('has Scaffold/Material so text is not yellow-underlined', () {
      final source = File(
        'lib/presentation/phone/screens/phone_pairing_screen.dart',
      ).readAsStringSync();
      expect(source, contains('Scaffold('));
      expect(source, contains('TextDecoration.none'));
      // QR / discovery / manual entry preserved.
      expect(source, contains('MobileScanner'));
      expect(source, contains('discoverTvs'));
      expect(source, contains('_ipCtrl'));
    });
  });

  group('assistant flash knowledge + understanding', () {
    test('typos for flash normalize to the known word', () {
      const engine = AssistantUnderstandingEngine();
      final understood = engine.understand('شلون اشغل الفلاشش');
      expect(understood.corrected, contains('فلاش'));
    });

    test('assistant explains Flash autoplay and follow-up', () async {
      final service = AramAssistantService(
        pool: GeminiKeyPool.forTest(
          const <String>[],
          transport: (_, __) async => const GeminiReply(''),
        ),
        sportsFacts: AssistantSportsFacts(
          fetchJson: (_) async => '{"events":[]}',
        ),
        streamProbe: (_) async => true,
        newsItems: () => const [],
      );
      final first = await service.ask('شلون اشغل مباراة بالفلاش؟');
      expect(first.text, contains('ضغطة'));
      expect(first.text, contains('تلقائياً'));
      expect(first.text, isNot(contains('اختر أحد سيرفرات')));
      final followUp = await service.ask('واذا ما تشتغل؟');
      expect(followUp.text, contains('السيرفر التالي'));
      expect(followUp.text, isNot(first.text));
    });
  });
}
