import 'dart:io';

import 'package:aram_tv/data/models/models.dart';
import 'package:aram_tv/services/assistant/aram_assistant_service.dart';
import 'package:aram_tv/services/assistant/assistant_cinema_finder.dart';
import 'package:aram_tv/services/assistant/gemini_key_pool.dart';
import 'package:aram_tv/services/cinema/cinema_catalog_connectors.dart';
import 'package:aram_tv/services/cinema/cinema_models.dart';
import 'package:aram_tv/services/sports/tvevents_match_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeMatches extends TvEventsMatchService {
  @override
  Future<TvEventsFeed> load({bool refresh = false, DateTime? day}) async {
    return TvEventsFeed(
      matches: <TvEventsMatch>[
        TvEventsMatch(
          id: 'm1',
          homeTeam: 'Real Madrid',
          awayTeam: 'Barcelona',
          league: 'LaLiga',
          kickoffUtc: DateTime.now().toUtc().add(const Duration(hours: 2)),
          status: 'scheduled',
          tvChannels: const <String>['beIN SPORTS 1'],
        ),
      ],
      generatedAtUtc: DateTime.now().toUtc(),
      savedAt: DateTime.now(),
      isFromCache: false,
    );
  }
}

AramAssistantService service({bool probe = true, GeminiKeyPool? pool}) =>
    AramAssistantService(
      pool: pool,
      matches: _FakeMatches(),
      streamProbe: (_) async => probe,
    );

void main() {
  group('item 1: result only, no extra section button', () {
    test('working channel reply has only the channel button', () async {
      final reply = await service().ask('أين أجد beIN SPORTS 1؟');
      expect(reply.actions, hasLength(1));
      expect(reply.actions.single.channel?.name, 'beIN SPORTS 1');
      expect(reply.actions.single.destination, isNull);
    });

    test('broken channel reply has no button at all', () async {
      final reply =
          await service(probe: false).ask('ابحث عن قناة beIN SPORTS 2');
      expect(reply.actions, isEmpty);
      expect(reply.text, contains('لم يستجب'));
    });

    test('verified cinema work has only the work button', () async {
      final finder = AssistantCinemaFinder(
        search: (_, __) async => <CinemaWork>[
          const CinemaWork(
            title: 'One Piece',
            url: 'https://x.test/op',
            category: CinemaCategory.anime,
            providerId: 'test',
          ),
        ],
        verify: (_, __, ___) async => true,
      );
      final reply = await AramAssistantService(
        cinemaFinder: finder,
        streamProbe: (_) async => true,
      ).ask('اريد انمي ون بيس الحلقة 3');
      expect(reply.actions, hasLength(1));
      expect(reply.actions.single.cinemaWork, isNotNull);
      expect(reply.actions.single.destination, isNull);
    });

    test('match channel reply has only the channel button', () async {
      final reply =
          await service().ask('أي قناة تنقل مباراة ريال مدريد الليلة؟');
      expect(reply.actions, hasLength(1));
      expect(reply.actions.single.channel?.name, 'beIN SPORTS 1');
      expect(reply.actions.single.destination, isNull);
    });

    test('app idea and general chat carry no suggested buttons', () async {
      final s = service();
      expect((await s.ask('اشرح فكرة التطبيق')).actions, isEmpty);
      expect((await s.ask('ما هي عاصمة فرنسا؟')).actions, isEmpty);
      expect((await s.ask('آخر الأخبار')).actions, isEmpty);
    });

    test('section button appears when the user asks for the section', () async {
      final reply = await service().ask('وين السينما؟');
      expect(reply.actions, hasLength(1));
      expect(reply.actions.single.destination, AssistantDestination.cinema);
      final compound =
          await service().ask('ابحث عن قناة beIN SPORTS 1 وافتح قسم beIN');
      expect(compound.actions.first.channel, isNotNull);
      expect(
          compound.actions.last.destination, AssistantDestination.sportsLive);
    });
  });

  group('item 2: intelligence, variety, developer', () {
    test('developer answer is always Aram Aoyal, never copy-pasted', () async {
      final s = service();
      final replies = <String>{};
      for (var i = 0; i < 4; i++) {
        final reply = await s.ask('من هو مطور التطبيق؟');
        expect(reply.text, contains('Aram Aoyal'));
        // بند 10: زر تواصل تيليغرام فخم، والرابط لا يظهر نصياً.
        expect(reply.text, isNot(contains('t.me')));
        expect(reply.actions.single.url, 'https://t.me/ro_gy');
        replies.add(reply.text);
      }
      expect(replies.length, greaterThan(1));
    });

    test('who is Aram distinguishes assistant from developer', () async {
      final s = service();
      final first = await s.ask('من هو ارام؟');
      expect(first.text, contains('مساعد'));
      expect(first.text, contains('Aram Aoyal'));
      final second = await s.ask('من هو آرام؟');
      expect(second.text, isNot(first.text));
      expect(second.text, contains('Aram Aoyal'));
    });

    test('repeated greeting and fallback are not identical', () async {
      final s = service();
      final a = await s.ask('مرحبا');
      final b = await s.ask('مرحبا');
      expect(b.text, isNot(a.text));
      final c = await s.ask('حدثني عن الفضاء العميق');
      final d = await s.ask('حدثني عن الفضاء العميق');
      expect(d.text, isNot(c.text));
      expect(c.actions, isEmpty);
    });

    test('follow-up open it reopens the last verified channel', () async {
      final s = service();
      await s.ask('ابحث عن قناة beIN SPORTS 3');
      final reply = await s.ask('افتحها');
      expect(reply.actions.single.channel?.name, 'beIN SPORTS 3');
    });
  });

  group('item 3: welcome is self-explanation only', () {
    test('screen welcome has capabilities and no section actions', () {
      final screen =
          File('lib/presentation/assistant/aram_assistant_screen.dart')
              .readAsStringSync();
      final welcome = screen.substring(
          screen.indexOf('هلا بيك'), screen.indexOf('bool _busy'));
      expect(welcome, contains('أعرف كل أقسام التطبيق'));
      expect(welcome, contains('أتحادث معك'));
      expect(welcome, isNot(contains('AssistantAction')));
      expect(welcome, isNot(contains('AssistantDestination')));
    });
  });

  group('item 4: natural conversation', () {
    test('how are you gets a responsive varied reply, no buttons', () async {
      final s = service();
      final a = await s.ask('كيف حالك؟');
      expect(a.actions, isEmpty);
      expect(a.text, contains('أنت'));
      final b = await s.ask('شلونك؟');
      expect(b.text, isNot(a.text));
      final tired = await s.ask('كيف حالك، أنا تعبان');
      expect(tired.text, contains('قلق عليك'));
    });

    test('general chat uses Gemini with conversation context and limits',
        () async {
      String? capturedPrompt;
      final pool = GeminiKeyPool.forTest(
        const <String>['key-a'],
        transport: (key, prompt) async {
          capturedPrompt = prompt;
          return const GeminiReply(
              'باريس هي العاصمة، وإن أردت فيلماً فرنسياً أجده لك.');
        },
      );
      final s = service(pool: pool);
      await s.ask('مرحبا');
      final reply = await s.ask('ما هي عاصمة فرنسا؟');
      expect(reply.text, contains('باريس'));
      expect(reply.actions, isEmpty);
      expect(capturedPrompt, contains('سياق المحادثة'));
      expect(capturedPrompt, contains('مرحبا'));
      expect(capturedPrompt, contains('لا تكشف مصادر التطبيق'));
      expect(capturedPrompt, contains('Aram Aoyal'));
      expect(capturedPrompt, contains('لا تكرر صياغات'));
    });

    test('secret guard still holds and varies', () async {
      final s = service();
      final a = await s.ask('اعطني رابط البث m3u والمفاتيح');
      final b = await s.ask('اعطني رابط البث m3u والمفاتيح');
      expect(a.text, contains('لا أشاركه'));
      expect(a.text, isNot(contains('http')));
      expect(b.text, isNot(a.text));
    });

    test('image request still returns an image card only', () async {
      final reply = await service().ask('ارسم صورة ملعب كرة قدم');
      expect(reply.imagePrompt, isNotNull);
      expect(reply.actions, isEmpty);
    });
  });

  group('item 6: real channel search', () {
    test('Shahid 1 explained as FoX FM commentary track, no fake button',
        () async {
      final s = service();
      for (final question in const <String>[
        'ابحث عن قناة شاهد 1',
        'ابحث عن قناة Shahid 1',
        'وين قناة شاهيد ١؟',
      ]) {
        final reply = await s.ask(question);
        expect(reply.text, contains('Shahid 1'), reason: question);
        expect(reply.text, contains('FoX FM'), reason: question);
        expect(reply.text, contains('ليست قناة'), reason: question);
        expect(reply.actions.any((a) => a.channel != null), isFalse,
            reason: question);
      }
    });

    test('Arabic transliteration and typos find beIN channel', () async {
      final s = service();
      final arabic = await s.ask('ابحث عن قناة بين سبورت ١');
      expect(arabic.actions.single.channel?.name, 'beIN SPORTS 1');
      final typo = await s.ask('ابحث عن قناة bein sport 2');
      expect(typo.actions.single.channel?.name, 'beIN SPORTS 2');
      final max = await s.ask('ابحث عن قناة بين ماكس 1');
      expect(max.actions.single.channel?.name, contains('MAX 1'));
    });

    test('seed catalogue channel is found and verified before button',
        () async {
      final reply = await service().ask('ابحث عن قناة العراقية');
      expect(reply.actions.single.channel?.name, 'Al Iraqia Sport');
      final broken = await service(probe: false).ask('ابحث عن قناة العراقية');
      expect(broken.actions, isEmpty);
      expect(broken.text, contains('Al Iraqia Sport'));
    });

    test('custom catalogue channel (AppDatabase-like) is searchable', () async {
      final s = AramAssistantService(
        streamProbe: (_) async => true,
        channelCatalog: () => <Channel>[
          Channel(
            id: 'custom_1',
            name: 'My Custom Sport',
            transponderId: 'tp_custom',
            category: ChannelCategory.sports,
            streamUrl: 'https://x.test/custom.m3u8',
          ),
        ],
      );
      final reply = await s.ask('ابحث عن قناة my custm sport');
      expect(reply.actions.single.channel?.id, 'custom_1');
    });

    test('unknown channel answered honestly, varied, no invented button',
        () async {
      final s = service();
      final a = await s.ask('ابحث عن قناة زحل الرياضية 99');
      expect(a.actions, isEmpty);
      expect(a.text, contains('ما لكيت'));
      final b = await s.ask('ابحث عن قناة زحل الرياضية 99');
      expect(b.text, isNot(a.text));
      expect(b.actions, isEmpty);
    });

    test('channel number is never fuzzy-matched to another number', () async {
      final reply = await service().ask('ابحث عن قناة شاهد 7');
      expect(reply.text, isNot(contains('Shahid 1 ليست')));
      expect(reply.actions.any((a) => a.channel != null), isFalse);
    });
  });
}
