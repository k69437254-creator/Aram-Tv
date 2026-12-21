import 'dart:convert';

import 'package:aram_tv/data/models/models.dart';
import 'package:aram_tv/services/assistant/aram_assistant_service.dart';
import 'package:aram_tv/services/assistant/assistant_analysis.dart';
import 'package:aram_tv/services/assistant/assistant_cinema_finder.dart';
import 'package:aram_tv/services/assistant/assistant_sports_facts.dart';
import 'package:aram_tv/services/assistant/gemini_key_pool.dart';
import 'package:aram_tv/services/cinema/cinema_catalog_connectors.dart';
import 'package:aram_tv/services/cinema/cinema_models.dart';
import 'package:aram_tv/services/news/football_news_service.dart';
import 'package:aram_tv/services/sports/league_standings_service.dart';
import 'package:aram_tv/services/sports/tvevents_match_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// موجّه المجال: سؤال رياضة/سينما/تطبيق بلا قصد صريح يُربط
/// بمصدره الحقيقي (أرقام لاعب مفتوحة/جدول التطبيق/مكتبة
/// السينما/بحث مُسند) قبل المحادثة العامة، دون سرقة كلام عام.
/// كل البيانات هنا محاكاة محلية؛ لا شبكة حقيقية أبداً.

class _FakeMatches extends TvEventsMatchService {
  _FakeMatches(this.matches);
  final List<TvEventsMatch> matches;

  @override
  Future<TvEventsFeed> load({bool refresh = false, DateTime? day}) async =>
      TvEventsFeed(
        matches: matches,
        generatedAtUtc: DateTime.now().toUtc(),
        savedAt: DateTime.now(),
        isFromCache: false,
      );
}

class _FakeStandings extends LeagueStandingsService {
  @override
  Future<List<LeagueStandingEntry>> standingsFor(
    String leagueKey, {
    bool refresh = false,
  }) async =>
      const <LeagueStandingEntry>[
        LeagueStandingEntry(
          rank: 1,
          teamName: 'Arsenal',
          played: 20,
          wins: 14,
          draws: 3,
          losses: 3,
          goalDifference: 28,
          points: 45,
        ),
        LeagueStandingEntry(
          rank: 2,
          teamName: 'Real Madrid',
          played: 20,
          wins: 13,
          draws: 4,
          losses: 3,
          goalDifference: 25,
          points: 43,
        ),
      ];
}

String _playerPage({
  required String name,
  required String country,
  required String club,
  required String league,
  required int goals,
  required int assists,
}) =>
    '''
<html><head><title>$name stats, goals this season and games</title></head>
<body><h1>$name</h1>
<p>$name (forward, $country) plays for $club in the $league.
This season he has made 29 appearances (28 starts) and played
2532 minutes in all matches for club and country, with $goals
goals and $assists assists: a goal or assist every 74 minutes.
His average match rating is 7.64.</p>
<p>Across his career he has 340 appearances, 290 goals and
55 assists, 48 caps for $country and 14 trophies.</p>
</body></html>''';

String _infobox({
  required String name,
  required String club,
  required int age,
}) {
  final html = '''
<table class="infobox vcard">
<tr><th colspan="2">$name</th></tr>
<tr><th>Date of birth</th><td>21 July 2000 (age $age)</td></tr>
<tr><th>Height</th><td>1.94 m (6 ft 4 in)</td></tr>
<tr><th>Position(s)</th><td>Forward</td></tr>
<tr><th>Current team</th><td>$club</td></tr>
<tr><th colspan="4">Senior career</th></tr>
<tr><td>2022–</td><td>$club</td><td>100</td><td>(90)</td></tr>
<tr><th colspan="4">National team</th></tr>
<tr><td>2019–</td><td>Norway</td><td>48</td><td>(40)</td></tr>
</table><p>$name is a professional footballer.</p>''';
  return jsonEncode(<String, dynamic>{
    'parse': <String, dynamic>{
      'text': <String, dynamic>{'*': html},
    },
  });
}

Future<String> _fakePlayerFetch(Uri uri) async {
  final text = uri.toString();
  if (text.contains('futbaly.com')) {
    if (text.contains('haaland')) {
      return _playerPage(
        name: 'Erling Haaland',
        country: 'Norway',
        club: 'Manchester City',
        league: 'Premier League',
        goals: 27,
        assists: 1,
      );
    }
    if (text.contains('salah')) {
      return _playerPage(
        name: 'Mohamed Salah',
        country: 'Egypt',
        club: 'Liverpool',
        league: 'Premier League',
        goals: 18,
        assists: 9,
      );
    }
    throw Exception('HTTP 404');
  }
  if (text.contains('en.wikipedia.org')) {
    if (text.contains('Haaland')) {
      return _infobox(name: 'Erling Haaland', club: 'Manchester City', age: 25);
    }
    if (text.contains('Salah')) {
      return _infobox(name: 'Mohamed Salah', club: 'Liverpool', age: 33);
    }
    throw Exception('HTTP 404');
  }
  throw Exception('no network in tests: $uri');
}

const _dune = CinemaWork(
  title: 'Dune',
  url: 'https://example.test/dune',
  category: CinemaCategory.movie,
  providerId: 'test',
  year: 2021,
  rating: 8.0,
  description: 'شاب يسافر إلى كوكب صحراوي خطير لحماية مستقبل شعبه.',
  genres: <String>['خيال علمي', 'مغامرات'],
);

AramAssistantService _service({
  List<String>? groundedPrompts,
  List<String>? generalPrompts,
  String groundedText = 'جواب مؤكد من المصادر.',
  bool hasKeys = true,
  List<TvEventsMatch> matches = const <TvEventsMatch>[],
  List<Channel> channels = const <Channel>[],
  List<FootballNewsItem> news = const <FootballNewsItem>[],
}) {
  final fake = _FakeMatches(matches);
  return AramAssistantService(
    pool: GeminiKeyPool.forTest(
      hasKeys ? const <String>['k1'] : const <String>[],
      transport: (_, prompt) async {
        generalPrompts?.add(prompt);
        return const GeminiReply('رد محادثة عامة.');
      },
      groundedTransport: (_, prompt) async {
        groundedPrompts?.add(prompt);
        return GeminiGroundedReply(
            groundedText, const <String>['كووورة', 'هاي كورة']);
      },
    ),
    matches: fake,
    cinemaFinder: AssistantCinemaFinder(
      search: (query, _) async =>
          query.toLowerCase().contains('dune') ? <CinemaWork>[_dune] : const [],
      browse: (_) async => const <CinemaWork>[],
      verify: (_, __, ___) async => true,
    ),
    sportsFacts: AssistantSportsFacts(
      matches: fake,
      standings: _FakeStandings(),
      fetchJson: (_) async => '{"events":[]}',
    ),
    analysis: AssistantAnalysis(fetchJson: _fakePlayerFetch),
    streamProbe: (_) async => true,
    channelCatalog: () => channels,
    newsItems: () => news,
    newsRefresh: () async => news,
  );
}

void main() {
  group('player domain questions use open player numbers first', () {
    test('«كم عمر هالاند؟» from open stats, no grounded/general quota',
        () async {
      final grounded = <String>[];
      final general = <String>[];
      final s = _service(groundedPrompts: grounded, generalPrompts: general);
      final reply = await s.ask('كم عمر هالاند؟');
      expect(reply.text, contains('عمره: 25 سنة'));
      expect(reply.text, contains('ناديه الحالي: مانشستر سيتي'));
      expect(reply.text, isNot(contains('ESPN')));
      expect(grounded, isEmpty);
      expect(general, isEmpty);
    });

    test('«وين يلعب صلاح هسه؟» current club from open stats', () async {
      final grounded = <String>[];
      final s = _service(groundedPrompts: grounded);
      final reply = await s.ask('وين يلعب صلاح هسه؟');
      expect(reply.text, contains('ناديه الحالي: ليفربول'));
      expect(grounded, isEmpty);
    });

    test('follow-up «وكم سجل؟» after a player resolves from context', () async {
      final s = _service();
      await s.ask('كم عمر هالاند؟');
      final reply = await s.ask('وكم سجل؟');
      expect(reply.text, contains('هذا الموسم'));
      expect(reply.text, contains('27 هدف'));
    });

    test('english player question: how old is Haaland?', () async {
      final s = _service();
      final reply = await s.ask('how old is Haaland?');
      expect(reply.text, contains('عمره: 25 سنة'));
    });

    test('unknown named player goes to precise grounded search', () async {
      final grounded = <String>[];
      final s = _service(
        groundedPrompts: grounded,
        groundedText: 'زيدان عمره 53 سنة.',
      );
      final reply = await s.ask('كم عمر اللاعب زيدان؟');
      expect(reply.text, contains('زيدان عمره 53 سنة'));
      expect(grounded.single, contains('زيدان'));
      expect(grounded.single, contains('كم عمر اللاعب زيدان؟'));
    });
  });

  group('team and league domain questions', () {
    test('«منو هداف الدوري الإنجليزي؟» grounded with league pinned', () async {
      final grounded = <String>[];
      final general = <String>[];
      final s = _service(
        groundedPrompts: grounded,
        generalPrompts: general,
        groundedText: 'هالاند هداف الدوري بـ27 هدفاً.',
      );
      final reply = await s.ask('منو هداف الدوري الإنجليزي؟');
      expect(reply.text, contains('هالاند هداف الدوري'));
      expect(reply.text, contains('المصادر:'));
      expect(reply.text, isNot(contains('ESPN')));
      expect(grounded.single, contains('هداف الدوري الإنجليزي'));
      expect(general, isEmpty);
    });

    test('league follow-up «ومنو متصدره؟» from app standings', () async {
      final grounded = <String>[];
      final s = _service(groundedPrompts: grounded);
      await s.ask('منو هداف الدوري الإنجليزي؟');
      grounded.clear();
      final reply = await s.ask('ومنو متصدره؟');
      expect(reply.text, contains('متصدر الدوري الإنجليزي'));
      expect(reply.text, contains('Arsenal'));
      expect(reply.text, contains('جدول ترتيب التطبيق'));
      expect(grounded, isEmpty);
    });

    test('«منو متصدر الدوري الإنجليزي؟» local live standings', () async {
      final grounded = <String>[];
      final s = _service(groundedPrompts: grounded);
      final reply = await s.ask('منو متصدر الدوري الإنجليزي؟');
      expect(reply.text, contains('Arsenal'));
      expect(reply.text, contains('45 نقطة'));
      expect(grounded, isEmpty);
    });

    test('«شنو تشكيلة الريال المتوقعة؟» grounded, expected not official',
        () async {
      final grounded = <String>[];
      final s = _service(
        groundedPrompts: grounded,
        groundedText: 'التشكيلة المتوقعة لريال مدريد بقيادة مبابي.',
      );
      final reply = await s.ask('شنو تشكيلة الريال المتوقعة؟');
      expect(reply.text, contains('التشكيلة المتوقعة لريال مدريد'));
      expect(grounded.single, contains('تشكيلة ريال مدريد'));
      expect(grounded.single, contains('متوقعة'));
      expect(grounded.single, contains('رسمية'));
    });

    test('team follow-up «وتشكيلتهم؟» after coach question', () async {
      final grounded = <String>[];
      final s = _service(groundedPrompts: grounded);
      await s.ask('منو مدرب برشلونة؟');
      grounded.clear();
      await s.ask('وتشكيلتهم؟');
      expect(grounded.single, contains('تشكيلة برشلونة'));
    });

    test('«منو مدرب برشلونة؟» grounded with team pinned', () async {
      final grounded = <String>[];
      final s = _service(
        groundedPrompts: grounded,
        groundedText: 'مدرب برشلونة الحالي هو هانزي فليك.',
      );
      final reply = await s.ask('منو مدرب برشلونة؟');
      expect(reply.text, contains('هانزي فليك'));
      expect(grounded.single, contains('مدربه الحالي'));
      expect(grounded.single, contains('برشلونة حصراً'));
    });

    test('champions league standings use grounded, not a fake table', () async {
      final grounded = <String>[];
      final s = _service(
        groundedPrompts: grounded,
        groundedText: 'ترتيب دوري أبطال أوروبا الحالي مؤكد من المصادر.',
      );
      final reply = await s.ask('ترتيب دوري أبطال أوروبا');
      expect(reply.text, contains('دوري أبطال أوروبا'));
      expect(grounded.single, contains('دوري أبطال أوروبا'));
    });

    test('clasico from app schedule with verified channel', () async {
      final match = TvEventsMatch(
        id: 'm1',
        homeTeam: 'Real Madrid',
        awayTeam: 'Barcelona',
        league: 'LaLiga',
        kickoffUtc: DateTime.now().toUtc().add(const Duration(days: 2)),
        status: 'scheduled',
        tvChannels: const <String>['beIN SPORTS 1'],
      );
      final channel = Channel(
        id: 'c1',
        name: 'beIN SPORTS 1',
        transponderId: 't1',
        category: ChannelCategory.sports,
        streamUrl: 'https://example.test/bein1.m3u8',
      );
      final s = _service(matches: [match], channels: [channel]);
      final reply = await s.ask('متى الكلاسيكو القادم؟');
      expect(reply.text, contains('الكلاسيكو القادم بجدول التطبيق'));
      expect(reply.actions.single.channel?.name, 'beIN SPORTS 1');
      expect(reply.channelCard, isNotNull);
    });

    test('best player in the world: grounded with a stated criterion',
        () async {
      final grounded = <String>[];
      final s = _service(
        groundedPrompts: grounded,
        groundedText: 'بحسب أرقام الموسم والجوائز، الأبرز حالياً مؤكد.',
      );
      final reply = await s.ask('منو أفضل لاعب بالعالم هسه؟');
      expect(reply.text, contains('المصادر:'));
      expect(grounded.single, contains('المعيار'));
    });
  });

  group('football rules are local and exact', () {
    test('«شنو قانون التسلل؟» no quota, no escape', () async {
      final grounded = <String>[];
      final general = <String>[];
      final s = _service(groundedPrompts: grounded, generalPrompts: general);
      final reply = await s.ask('شنو قانون التسلل؟');
      expect(reply.text, contains('ثاني آخر مدافع'));
      expect(grounded, isEmpty);
      expect(general, isEmpty);
    });

    test('offside misspelling «اوفسايد» is understood', () async {
      final s = _service();
      final reply = await s.ask('شنو يعني اوفسايد؟');
      expect(reply.text, contains('التسلل'));
    });
  });

  group('cinema domain questions: library first, then grounded', () {
    test('«منو مخرج فيلم Dune؟» library verified + grounded director',
        () async {
      final grounded = <String>[];
      final s = _service(
        groundedPrompts: grounded,
        groundedText: 'مخرج Dune هو دينيس فيلنوف.',
      );
      final reply = await s.ask('منو مخرج فيلم Dune؟');
      expect(reply.text, contains('موجود بمكتبة سينما التطبيق'));
      expect(reply.text, contains('دينيس فيلنوف'));
      expect(reply.workCards.single.work.title, 'Dune');
      expect(reply.actions.single.cinemaWork?.title, 'Dune');
      expect(grounded.single, contains('مخرجه'));
      expect(grounded.single, contains('Dune'));
    });

    test('work follow-ups: «ومنو مخرجه؟» then «ووين ألكاه بالتطبيق؟»',
        () async {
      final grounded = <String>[];
      final s = _service(
        groundedPrompts: grounded,
        groundedText: 'مخرجه دينيس فيلنوف.',
      );
      await s.ask('كم تقييم فيلم Dune؟');
      final director = await s.ask('ومنو مخرجه؟');
      expect(director.text, contains('دينيس فيلنوف'));
      expect(grounded.single, contains('Dune'));
      final where = await s.ask('ووين ألكاه بالتطبيق؟');
      expect(where.text, contains('موجود بمكتبة سينما التطبيق'));
      expect(where.actions.single.cinemaWork?.title, 'Dune');
    });

    test('rating from library data without grounded quota', () async {
      final grounded = <String>[];
      final s = _service(groundedPrompts: grounded);
      final reply = await s.ask('كم تقييم فيلم Dune؟');
      expect(reply.text, contains('8.0'));
      expect(reply.workCards, isNotEmpty);
      expect(grounded, isEmpty);
    });

    test('work absent from library: honest note plus grounded answer',
        () async {
      final grounded = <String>[];
      final s = _service(
        groundedPrompts: grounded,
        groundedText: 'بطل Breaking Bad هو برايان كرانستون.',
      );
      final reply = await s.ask('منو بطل مسلسل Breaking Bad؟');
      expect(reply.text, contains('ما لكيته متوفراً برابط شغال'));
      expect(reply.text, contains('برايان كرانستون'));
      expect(reply.workCards, isEmpty);
      expect(reply.actions, isEmpty);
    });

    test('«شنو أفضل أفلام السنة؟» grounded list, not library recommend',
        () async {
      final grounded = <String>[];
      final s = _service(
        groundedPrompts: grounded,
        groundedText: 'أبرز أفلام السنة مؤكدة من المصادر مع تقييماتها.',
      );
      final reply = await s.ask('شنو أفضل أفلام السنة؟');
      expect(reply.text, contains('أبرز أفلام السنة'));
      expect(reply.text, contains('المصادر:'));
      expect(grounded.single, contains('معيار الاختيار'));
    });

    test('english: who directed the movie Dune?', () async {
      final grounded = <String>[];
      final s = _service(
        groundedPrompts: grounded,
        groundedText: 'Dune was directed by Denis Villeneuve.',
      );
      final reply = await s.ask('who directed the movie Dune?');
      expect(reply.workCards.single.work.title, 'Dune');
      expect(grounded.single, contains('Dune'));
    });
  });

  group('app sections in new phrasings', () {
    test('channel categories difference and locked Aram channels', () async {
      final s = _service();
      final reply = await s.ask('شنو الفرق بين VIP2 وFlash؟');
      expect(reply.text, contains('سبع خانات'));
      expect(reply.text, contains('مقفلة مؤقتاً للصيانة'));
      expect(reply.actions.single.destination, AssistantDestination.sportsLive);
    });

    test('what is inside the cinema section', () async {
      final s = _service();
      final reply = await s.ask('شنو بيه قسم السينما؟');
      expect(reply.text, contains('أفلام ومسلسلات وأنمي'));
      expect(reply.actions.single.destination, AssistantDestination.cinema);
    });

    test('goal notifications not arriving: app settings diagnosis', () async {
      final s = _service();
      final reply = await s.ask('ليش ما توصلني إشعارات الهدف؟');
      expect(reply.text, contains('إشعارات المباريات'));
      expect(reply.actions.single.destination, AssistantDestination.settings);
    });

    test('where are my downloads in new phrasing', () async {
      final s = _service();
      final reply = await s.ask('وين ألكى اللي نزلته؟');
      expect(reply.text, contains('مكتبة التنزيلات'));
      expect(reply.actions.single.destination, AssistantDestination.cinema);
    });
  });

  group('no stealing social or general talk, explicit intents kept', () {
    test('greeting stays social, no grounded/general quota', () async {
      final grounded = <String>[];
      final general = <String>[];
      final s = _service(groundedPrompts: grounded, generalPrompts: general);
      final reply = await s.ask('شلونك اليوم؟');
      expect(reply.text, isNot(contains('تفقّدت الإنترنت')));
      expect(grounded, isEmpty);
      expect(general, isEmpty);
    });

    test('«كم عمرك؟» is general chat, not a player question', () async {
      final grounded = <String>[];
      final general = <String>[];
      final s = _service(groundedPrompts: grounded, generalPrompts: general);
      await s.ask('كم عمرك؟');
      expect(grounded, isEmpty);
      expect(general, hasLength(1));
    });

    test('best restaurant and traffic law stay general', () async {
      final grounded = <String>[];
      final general = <String>[];
      final s = _service(groundedPrompts: grounded, generalPrompts: general);
      await s.ask('شنو أفضل مطعم بالمدينة؟');
      await s.ask('قانون المرور شنو عقوبته؟');
      expect(grounded, isEmpty);
      expect(general, hasLength(2));
    });

    test('explicit work request still searches the library', () async {
      final grounded = <String>[];
      final s = _service(groundedPrompts: grounded);
      final reply = await s.ask('أريد فيلم Dune');
      expect(reply.workCards.single.work.title, 'Dune');
      expect(grounded, isEmpty);
    });

    test('explicit player news still returns the app news card', () async {
      final grounded = <String>[];
      final item = FootballNewsItem(
        id: 'h1',
        source: 'كووورة',
        title: 'هالاند يقود مانشستر سيتي لفوز كبير',
        summary: 'تفاصيل الخبر كاملة من المصدر العربي مع سياق المباراة.',
        link: 'https://example.test/h1',
        publishedAt: DateTime.now().subtract(const Duration(hours: 1)),
        imageUrl: 'https://example.test/h1.jpg',
      );
      final s = _service(groundedPrompts: grounded, news: [item]);
      final reply = await s.ask('آخر خبر عن هالاند');
      expect(reply.newsCard?.item.id, 'h1');
      expect(grounded, isEmpty);
    });

    test('explicit team standings still use the statistics path', () async {
      final grounded = <String>[];
      final s = _service(groundedPrompts: grounded);
      final reply = await s.ask('ترتيب ريال مدريد');
      expect(reply.text, contains('المركز 2'));
      expect(grounded, isEmpty);
    });
  });

  group('domain precision edges', () {
    test('top scorer of a team is not top scorer of its league', () async {
      final grounded = <String>[];
      final s = _service(groundedPrompts: grounded);
      await s.ask('منو هداف ريال مدريد؟');
      expect(grounded.single, contains('هداف فريق ريال مدريد'));
      expect(grounded.single, isNot(contains('هداف دوري ريال مدريد')));
    });

    test('adding a channel: studio removed, honest settings answer', () async {
      final s = _service();
      final reply = await s.ask('شلون أضيف قناة جديدة؟');
      expect(reply.text, contains('انحذف'));
      expect(reply.text, contains('استوديو آرام'));
      expect(reply.actions.single.destination, AssistantDestination.settings);
    });
  });

  group('honest domain failure, never a generic escape', () {
    test('top scorer with no keys: specific honesty plus app alternative',
        () async {
      final s = _service(hasKeys: false);
      final reply = await s.ask('منو هداف الدوري الإنجليزي؟');
      expect(reply.text, contains('ما ثبت عندي'));
      expect(reply.text, contains('بديل داخل التطبيق'));
      expect(reply.text, isNot(contains('سمعتك')));
      expect(reply.text, isNot(contains('ESPN')));
    });

    test('director with unproven grounded answer keeps library card', () async {
      final s = _service(groundedText: 'غير مؤكد');
      final reply = await s.ask('منو مخرج فيلم Dune؟');
      expect(reply.text, contains('ما ثبت عندي جواب مؤكد'));
      expect(reply.text, contains('موجود بالمكتبة'));
      expect(reply.workCards.single.work.title, 'Dune');
    });
  });
}
