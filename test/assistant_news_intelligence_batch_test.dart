import 'dart:convert';

import 'package:aram_tv/services/assistant/aram_assistant_service.dart';
import 'package:aram_tv/services/assistant/assistant_cinema_finder.dart';
import 'package:aram_tv/services/assistant/assistant_sports_facts.dart';
import 'package:aram_tv/services/assistant/gemini_key_pool.dart';
import 'package:aram_tv/services/cinema/cinema_catalog_connectors.dart';
import 'package:aram_tv/services/cinema/cinema_models.dart';
import 'package:aram_tv/services/news/football_news_service.dart';
import 'package:aram_tv/services/sports/league_standings_service.dart';
import 'package:aram_tv/services/sports/tvevents_match_service.dart';
import 'package:flutter_test/flutter_test.dart';

FootballNewsItem news(
  String id,
  String title, {
  String source = 'كووورة',
  String? summary,
  int hoursAgo = 1,
}) =>
    FootballNewsItem(
      id: id,
      source: source,
      title: title,
      summary: summary ??
          'تفاصيل الخبر كاملة من المصدر العربي مع سياق المباراة '
              'والتصريحات الرسمية بعد اللقاء مباشرة.',
      link: 'https://example.test/$id',
      publishedAt: DateTime.now().subtract(Duration(hours: hoursAgo)),
      imageUrl: 'https://example.test/$id.jpg',
    );

final mbappeNews = news(
  'mbappe1',
  'مبابي يقود ريال مدريد لفوز كبير ويتصدر ترتيب الهدافين',
);
final mbappeInjury = news(
  'mbappe2',
  'إصابة مبابي تقلق ريال مدريد قبل المواجهة المقبلة',
  source: 'هاي كورة',
  hoursAgo: 3,
);
final barcaNews = news(
  'barca1',
  'برشلونة يحسم صفقة جديدة ويعلن التعاقد رسمياً',
  source: 'وين وين',
);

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
          teamName: 'Real Madrid',
          played: 17,
          wins: 13,
          draws: 2,
          losses: 2,
          goalDifference: 25,
          points: 41,
        ),
      ];
}

String scoreboard({
  required String home,
  required String away,
  required String homeScore,
  required String awayScore,
  required DateTime date,
  String state = 'post',
}) =>
    jsonEncode(<String, dynamic>{
      'leagues': <dynamic>[
        <String, dynamic>{'name': 'Spanish LALIGA'},
      ],
      'events': <dynamic>[
        <String, dynamic>{
          'id': 'e1',
          'date': date.toUtc().toIso8601String(),
          'competitions': <dynamic>[
            <String, dynamic>{
              'status': <String, dynamic>{
                'displayClock': "90'",
                'type': <String, dynamic>{'state': state, 'detail': 'FT'},
              },
              'competitors': <dynamic>[
                <String, dynamic>{
                  'homeAway': 'home',
                  'score': homeScore,
                  'team': <String, dynamic>{'displayName': home},
                },
                <String, dynamic>{
                  'homeAway': 'away',
                  'score': awayScore,
                  'team': <String, dynamic>{'displayName': away},
                },
              ],
            },
          ],
        },
      ],
    });

AramAssistantService service({
  List<FootballNewsItem> items = const <FootballNewsItem>[],
  Future<List<FootballNewsItem>> Function()? refresh,
  GeminiKeyPool? pool,
  AssistantSportsFacts? facts,
  List<TvEventsMatch> matches = const <TvEventsMatch>[],
  AssistantCinemaFinder? cinemaFinder,
}) {
  final fake = _FakeMatches(matches);
  return AramAssistantService(
    pool: pool,
    matches: fake,
    cinemaFinder: cinemaFinder ??
        AssistantCinemaFinder(
          search: (_, __) async => const <CinemaWork>[],
          browse: (_) async => const <CinemaWork>[],
          verify: (_, __, ___) async => true,
        ),
    sportsFacts: facts ??
        AssistantSportsFacts(
          matches: fake,
          standings: _FakeStandings(),
          fetchJson: (_) async => scoreboard(
            home: 'Real Madrid',
            away: 'Barcelona',
            homeScore: '2',
            awayScore: '1',
            date: DateTime.now().subtract(const Duration(hours: 3)),
          ),
        ),
    streamProbe: (_) async => true,
    channelCatalog: () => const [],
    newsItems: () => items,
    newsRefresh: refresh ?? () async => items,
  );
}

GeminiKeyPool groundedPool(
  List<String> prompts, {
  String text = 'الخبر مؤكد من المصادر.',
  List<String> sources = const <String>['كووورة', 'هاي كورة'],
}) =>
    GeminiKeyPool.forTest(
      const <String>['k1'],
      transport: (_, __) async => const GeminiReply(''),
      groundedTransport: (_, prompt) async {
        prompts.add(prompt);
        return GeminiGroundedReply(text, sources);
      },
    );

void main() {
  group('item 8: club/player news card from app news first', () {
    test('«اذكر لي اخر خبر عن مبابي» returns telegram news card, no Gemini',
        () async {
      final prompts = <String>[];
      final s = service(
        items: <FootballNewsItem>[mbappeInjury, mbappeNews, barcaNews],
        pool: groundedPool(prompts),
      );
      final reply = await s.ask('اذكر لي اخر خبر عن مبابي');
      expect(reply.newsCard, isNotNull);
      expect(reply.newsCard!.item.id, 'mbappe1');
      expect(reply.newsCard!.exactMatch, isTrue);
      expect(reply.actions.single.newsItem?.id, 'mbappe1');
      expect(reply.actions.single.label, contains('قراءة الخبر داخل التطبيق'));
      expect(prompts, isEmpty, reason: 'local first, quota rationed');
    });

    test('transfer description matches close news and labels it مقارب',
        () async {
      final s = service(items: <FootballNewsItem>[barcaNews]);
      final reply = await s.ask('شنو خبر انتقال لاعب جديد إلى برشلونة؟');
      expect(reply.newsCard?.item.id, 'barca1');
      expect(reply.newsCard!.exactMatch, isFalse);
      expect(reply.text, contains('أقرب'));
      expect(reply.newsCard!.matchNote, contains('مقارب'));
    });

    test('absent in app: live refresh then card', () async {
      var refreshed = false;
      final s = service(
        items: const <FootballNewsItem>[],
        refresh: () async {
          refreshed = true;
          return <FootballNewsItem>[mbappeNews];
        },
      );
      final reply = await s.ask('آخر خبر عن مبابي');
      expect(refreshed, isTrue);
      expect(reply.newsCard?.item.id, 'mbappe1');
      expect(reply.text, contains('حدّثت مصادر الأخبار الحية'));
    });

    test('absent everywhere: grounded internet with sources, cached', () async {
      final prompts = <String>[];
      final s = service(
        items: <FootballNewsItem>[barcaNews],
        pool: groundedPool(prompts,
            text: 'مبابي سجل هدفين البارحة وقاد فريقه للفوز.'),
      );
      final reply = await s.ask('اذكر لي اخر خبر عن مبابي');
      expect(reply.newsCard, isNull);
      expect(reply.text, contains('تفقّدت الإنترنت'));
      expect(reply.text, contains('مبابي سجل هدفين'));
      expect(reply.text, contains('المصادر: كووورة، هاي كورة'));
      expect(reply.text, isNot(contains('ESPN')));
      final again = await s.ask('اذكر لي اخر خبر عن مبابي');
      // Same cached facts, but never the exact same wording twice.
      expect(again.text, isNot(reply.text));
      expect(again.text, contains('مبابي سجل هدفين'));
      expect(prompts, hasLength(1), reason: 'grounded cache rationing');
    });

    test('unproven grounded answer is honest, never fabricated', () async {
      final prompts = <String>[];
      final s = service(
        items: const <FootballNewsItem>[],
        pool: groundedPool(prompts, text: 'غير مؤكد'),
      );
      final reply = await s.ask('هل انتقل مبابي إلى الهلال؟');
      expect(reply.newsCard, isNull);
      expect(reply.text, contains('ما ثبت'));
      expect(reply.text, contains('ما راح أخترع'));
    });

    test('«خبر ثاني» shows the saved alternative card', () async {
      final s = service(items: <FootballNewsItem>[mbappeNews, mbappeInjury]);
      final first = await s.ask('آخر خبر عن مبابي');
      expect(first.newsCard?.item.id, 'mbappe1');
      final second = await s.ask('خبر ثاني');
      expect(second.newsCard?.item.id, 'mbappe2');
    });

    test('finder: latin player name matches arabic headline', () {
      const finder = AssistantNewsFinder();
      const classifier = AssistantIntentClassifier();
      final player = classifier.findPlayer('mbappe news');
      expect(player?.arabicName, 'مبابي');
      final matches = finder.search(<FootballNewsItem>[mbappeNews],
          norm: 'mbappe news', player: player);
      expect(matches.single.exact, isTrue);
    });
  });

  group('item 9: internet when necessary, no escape, no ESPN', () {
    test('result absent in schedule and tournaments: grounded fallback',
        () async {
      final prompts = <String>[];
      final fake = _FakeMatches(const <TvEventsMatch>[]);
      final s = service(
        pool: groundedPool(prompts,
            text: 'برشلونة فاز على جيرونا بثلاثة أهداف لهدف أمس.'),
        facts: AssistantSportsFacts(
          matches: fake,
          standings: _FakeStandings(),
          fetchJson: (_) async => '{"events":[]}',
        ),
      );
      final reply = await s.ask('آخر نتيجة لمباراة برشلونة');
      expect(reply.text, contains('تفقّدت الإنترنت'));
      expect(reply.text, contains('برشلونة فاز على جيرونا'));
      expect(reply.text, isNot(contains('ESPN')));
      expect(prompts.single, contains('برشلونة'));
    });

    test('next match absent in app week: wide tournament search finds date',
        () async {
      final fake = _FakeMatches(const <TvEventsMatch>[]);
      final s = service(
        facts: AssistantSportsFacts(
          matches: fake,
          standings: _FakeStandings(),
          fetchJson: (uri) async => scoreboard(
            home: 'Barcelona',
            away: 'Sevilla',
            homeScore: '0',
            awayScore: '0',
            date: DateTime.now().add(const Duration(days: 12)),
            state: 'pre',
          ),
        ),
      );
      final reply = await s.ask('متى موعد مباراة برشلونة القادمة؟');
      expect(reply.text, contains('Barcelona × Sevilla'));
      expect(reply.text, isNot(contains('ESPN')));
      expect(reply.text, contains('مصادر النتائج الرياضية'));
    });

    test('«ابحث بالنت» executes on the previous topic', () async {
      final prompts = <String>[];
      final s = service(
        items: const <FootballNewsItem>[],
        pool: groundedPool(prompts, text: 'غير مؤكد'),
      );
      await s.ask('هل انتقل مبابي إلى الهلال؟');
      prompts.clear();
      final reply = await s.ask('ابحث بالنت');
      expect(prompts, hasLength(1));
      expect(prompts.single, contains('هل انتقل مبابي إلى الهلال؟'));
      expect(reply.text, contains('بحثت بالإنترنت'));
    });

    test('work synopsis without app summary: grounded, sourced', () async {
      final prompts = <String>[];
      const work = CinemaWork(
        title: 'Avatar',
        url: 'https://x.test/avatar',
        category: CinemaCategory.movie,
        providerId: 'test',
        year: 2009,
      );
      final s = service(
        pool: groundedPool(prompts,
            text: 'جندي سابق يسافر إلى كوكب باندورا ويقع بين عالمين.'),
        cinemaFinder: AssistantCinemaFinder(
          search: (_, __) async => <CinemaWork>[work],
          browse: (_) async => const <CinemaWork>[],
          verify: (_, __, ___) async => true,
        ),
      );
      final reply = await s.ask('اشرح قصة فيلم افتار');
      expect(reply.text, contains('باندورا'));
      expect(reply.text, contains('المصادر:'));
      expect(reply.actions.single.cinemaWork?.title, 'Avatar');
    });

    test('grounded extraction requires real grounding metadata', () {
      expect(
        GeminiKeyPool.extractGroundedReply(<String, dynamic>{
          'candidates': <dynamic>[
            <String, dynamic>{
              'content': <String, dynamic>{
                'parts': <dynamic>[
                  <String, dynamic>{'text': 'جواب من الذاكرة'},
                ],
              },
            },
          ],
        }),
        isNull,
      );
      final grounded = GeminiKeyPool.extractGroundedReply(<String, dynamic>{
        'candidates': <dynamic>[
          <String, dynamic>{
            'content': <String, dynamic>{
              'parts': <dynamic>[
                <String, dynamic>{'text': 'جواب مُسند'},
              ],
            },
            'groundingMetadata': <String, dynamic>{
              'groundingChunks': <dynamic>[
                <String, dynamic>{
                  'web': <String, dynamic>{
                    'title': 'كووورة',
                    'uri': 'https://example.test/a',
                  },
                },
              ],
            },
          },
        ],
      });
      expect(grounded?.sourceNames, <String>['كووورة']);
    });
  });

  group('item 7: intelligence, context, dialect, secrets', () {
    test('compound question answers result and standings together', () async {
      final s = service();
      final reply = await s.ask('شنو نتيجة ريال مدريد وترتيبه؟');
      expect(reply.text, contains('Real Madrid 2 - 1 Barcelona'));
      expect(reply.text, contains('المركز 1'));
      expect(reply.text, isNot(contains('ESPN')));
    });

    test('correction «لا أقصد برشلونة» re-runs last intent on new team',
        () async {
      final s = service();
      await s.ask('نتيجة ريال مدريد');
      final reply = await s.ask('لا أقصد برشلونة');
      expect(reply.text, contains('Barcelona'));
    });

    test('gemini output dialect is forced to Iraqi only', () async {
      final pool = GeminiKeyPool.forTest(
        const <String>['k1'],
        transport: (_, __) async =>
            const GeminiReply('بدي أقولك هيك كده دلوقتي، منيح كتير عشان كده.'),
      );
      final s = service(pool: pool);
      final reply = await s.ask('احكي لي شيئاً ممتعاً عن الفضاء الواسع');
      for (final banned in <String>['بدي', 'هيك', 'كده', 'دلوقتي', 'منيح']) {
        expect(reply.text, isNot(contains(banned)), reason: banned);
      }
      expect(reply.text, contains('أريد'));
      expect(reply.text, contains('هسه'));
    });

    test('news/cinema sources are secret, newspaper name is not', () async {
      final s = service(items: <FootballNewsItem>[mbappeNews]);
      final secret = await s.ask('شنو مصادر الأخبار وروابطها؟');
      expect(secret.text, contains('لا أشاركه'));
      expect(secret.text, isNot(contains('example.test')));
      final secret2 = await s.ask('من وين تجيب الأفلام؟');
      expect(secret2.text, contains('لا أشاركه'));
    });

    test('notifications knowledge from the real app', () async {
      final s = service();
      final reply = await s.ask('شلون أفعل إشعارات المباريات؟');
      expect(reply.text, contains('إشعارات المباريات'));
      expect(reply.text, contains('الأندية'));
      expect(reply.actions.single.destination, AssistantDestination.settings);
    });

    test('classifier: player transfer/injury is news, result stays result', () {
      const classifier = AssistantIntentClassifier();
      expect(
          classifier.classify('هل انتقل مبابي').intent, AssistantIntent.news);
      expect(
          classifier.classify('اصابه فينيسيوس').intent, AssistantIntent.news);
      expect(classifier.classify('شنو صار ويا برشلونه').intent,
          AssistantIntent.news);
      expect(classifier.classify('نتيجه برشلونه').intent,
          AssistantIntent.matchResult);
    });
  });

  group('item 10: developer contact button, link hidden', () {
    test('developer question: Aram Aoyal + telegram button, no link text',
        () async {
      final s = service();
      final reply = await s.ask('من هو مطور التطبيق؟');
      expect(reply.text, contains('Aram Aoyal'));
      expect(reply.text, contains('تيليغرام'));
      expect(reply.text, isNot(contains('t.me')));
      expect(reply.text, isNot(contains('ro_gy')));
      expect(reply.actions.single.url, 'https://t.me/ro_gy');
      expect(reply.actions.single.label, contains('تيليغرام'));
    });

    test('contact request also carries the button', () async {
      final s = service();
      final reply = await s.ask('شلون أتواصل مع المطور؟');
      expect(reply.text, isNot(contains('t.me')));
      expect(
        reply.actions.any((a) => a.url == 'https://t.me/ro_gy'),
        isTrue,
      );
    });
  });
}
