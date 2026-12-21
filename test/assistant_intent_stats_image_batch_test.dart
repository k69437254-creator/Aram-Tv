import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aram_tv/services/assistant/aram_assistant_service.dart';
import 'package:aram_tv/services/assistant/assistant_sports_facts.dart';
import 'package:aram_tv/services/assistant/gemini_key_pool.dart';
import 'package:aram_tv/services/sports/league_standings_service.dart';
import 'package:aram_tv/services/sports/tvevents_match_service.dart';
import 'package:flutter_test/flutter_test.dart';

TvEventsMatch match({
  String home = 'Real Madrid',
  String away = 'Barcelona',
  String status = 'scheduled',
  String? score,
  DateTime? kickoff,
  List<String> channels = const <String>['beIN SPORTS 1'],
}) =>
    TvEventsMatch(
      id: '$home-$away-$status',
      homeTeam: home,
      awayTeam: away,
      league: 'LaLiga',
      kickoffUtc:
          kickoff ?? DateTime.now().toUtc().add(const Duration(hours: 3)),
      status: status,
      tvChannels: channels,
      scoreText: score,
    );

class _FakeMatches extends TvEventsMatchService {
  _FakeMatches(this.matches);
  final List<TvEventsMatch> matches;

  @override
  Future<TvEventsFeed> load({bool refresh = false, DateTime? day}) async {
    return TvEventsFeed(
      matches: matches,
      generatedAtUtc: DateTime.now().toUtc(),
      savedAt: DateTime.now(),
      isFromCache: false,
    );
  }
}

class _FakeStandings extends LeagueStandingsService {
  @override
  Future<List<LeagueStandingEntry>> standingsFor(
    String leagueKey, {
    bool refresh = false,
  }) async {
    return const <LeagueStandingEntry>[
      LeagueStandingEntry(
        rank: 1,
        teamName: 'Real Madrid',
        played: 10,
        wins: 8,
        draws: 1,
        losses: 1,
        goalDifference: 15,
        points: 25,
      ),
      LeagueStandingEntry(
        rank: 2,
        teamName: 'Barcelona',
        played: 10,
        wins: 7,
        draws: 2,
        losses: 1,
        goalDifference: 11,
        points: 23,
      ),
    ];
  }
}

String espnScoreboard({
  int homeScore = 2,
  int awayScore = 1,
  String state = 'post',
}) =>
    jsonEncode(<String, dynamic>{
      'leagues': <dynamic>[
        <String, dynamic>{'name': 'Spanish LALIGA'},
      ],
      'events': <dynamic>[
        <String, dynamic>{
          'id': '704001',
          'date': DateTime.now().toUtc().toIso8601String(),
          'competitions': <dynamic>[
            <String, dynamic>{
              'status': <String, dynamic>{
                'displayClock': "90'",
                'type': <String, dynamic>{'state': state, 'detail': 'FT'},
              },
              'competitors': <dynamic>[
                <String, dynamic>{
                  'homeAway': 'home',
                  'score': '$homeScore',
                  'team': <String, dynamic>{'displayName': 'Real Madrid'},
                },
                <String, dynamic>{
                  'homeAway': 'away',
                  'score': '$awayScore',
                  'team': <String, dynamic>{'displayName': 'Barcelona'},
                },
              ],
            },
          ],
        },
      ],
    });

AramAssistantService service({
  List<TvEventsMatch>? matches,
  GeminiKeyPool? pool,
  bool probe = true,
  AssistantSportsFacts? facts,
}) {
  final fake = _FakeMatches(matches ?? <TvEventsMatch>[match()]);
  return AramAssistantService(
    pool: pool,
    matches: fake,
    sportsFacts: facts ??
        AssistantSportsFacts(
          matches: fake,
          standings: _FakeStandings(),
          fetchJson: (_) async => espnScoreboard(),
        ),
    streamProbe: (_) async => probe,
  );
}

void main() {
  group('item 2: real intent understanding', () {
    const classifier = AssistantIntentClassifier();

    test('«قناة ريال مدريد القادمة» is next match, not channel search',
        () async {
      final result = classifier.classify('اين اجد قناه ريال مدريد القادمه');
      expect(result.intent, AssistantIntent.nextMatch);
      expect(result.team?.key, 'real madrid');

      final reply = await service().ask('اين اجد قناة ريال مدريد القادمة؟');
      expect(reply.text, contains('مباراة ريال مدريد القادمة'));
      expect(reply.text, contains('Real Madrid × Barcelona'));
      expect(reply.text, contains('beIN SPORTS 1'));
      expect(reply.channelCard?.channel.name, 'beIN SPORTS 1');
      expect(reply.channelCard?.statusLabel, contains('تم التحقق'));
      expect(reply.actions, hasLength(1));
      expect(reply.actions.single.destination, isNull);
    });

    test('explicit channel name still searches the channel itself', () async {
      expect(classifier.classify('ابحث عن قناه بين سبورت 1').intent,
          AssistantIntent.channel);
      expect(classifier.classify('وين اشاهد مباراه ريال مدريد').intent,
          AssistantIntent.nextMatch);
      final reply = await service().ask('ابحث عن قناة بين سبورت 1');
      expect(reply.channelCard?.channel.name, 'beIN SPORTS 1');
      expect(reply.text, isNot(contains('مباراة ريال مدريد القادمة')));
    });

    test('intent taxonomy covers result/stats/news/cinema/image/section', () {
      expect(classifier.classify('ما نتيجه ريال مدريد').intent,
          AssistantIntent.matchResult);
      expect(classifier.classify('ترتيب ريال مدريد').intent,
          AssistantIntent.statistics);
      expect(classifier.classify('ترتيب الدوري الاسباني').leagueKey, 'laliga');
      expect(classifier.classify('اخبار ريال مدريد اليوم').intent,
          AssistantIntent.news);
      expect(classifier.classify('اريد فيلم جون ويك').intent,
          AssistantIntent.cinema);
      expect(classifier.classify('صوره قناه بين سبورت 1').intent,
          AssistantIntent.image);
      expect(
          classifier.classify('افتح السينما').intent, AssistantIntent.section);
      expect(
          classifier.classify('حدثني عن الفضاء').intent, AssistantIntent.chat);
    });

    test('follow-up context: «وترتيبه؟» after talking about a team', () async {
      final s = service();
      await s.ask('اين اجد قناة ريال مدريد القادمة؟');
      final reply = await s.ask('وترتيبه؟');
      expect(reply.text, contains('المركز 1'));
      expect(reply.text, contains('25'));
    });

    test('team name alone is understood locally; facts stay from the app',
        () async {
      final prompts = <String>[];
      final pool = GeminiKeyPool.forTest(
        const <String>['key-a'],
        transport: (key, prompt) async {
          prompts.add(prompt);
          return const GeminiReply('intent=nextMatch team=Real Madrid');
        },
      );
      final reply = await service(pool: pool).ask('ريال مدريد؟');
      // اسم الفريق وحده طلب معلومات عنه محلياً، بلا استهلاك تصنيف.
      expect(prompts, isEmpty);
      expect(reply.text, contains('ريال مدريد'));
      expect(reply.text, contains('Real Madrid × Barcelona'));
      expect(reply.channelCard, isNotNull);
      expect(reply.text.toUpperCase(), isNot(contains('ESPN')));
    });

    test('Gemini rephrasing is rejected when numbers would change', () async {
      final pool = GeminiKeyPool.forTest(
        const <String>['key-a'],
        transport: (key, prompt) async =>
            const GeminiReply('فاز ريال مدريد 9-0 وانتهى كل شيء.'),
      );
      final s = service(
        pool: pool,
        matches: <TvEventsMatch>[
          match(
              status: 'finished',
              score: '2-1',
              kickoff:
                  DateTime.now().toUtc().subtract(const Duration(hours: 2))),
        ],
      );
      final reply = await s.ask('ما نتيجة ريال مدريد؟');
      expect(reply.text, contains('2 - 1'));
      expect(reply.text, isNot(contains('9-0')));
    });
  });

  group('item 7: verified result and statistics', () {
    test('result cross-checked between app schedule and ESPN', () async {
      final s = service(matches: <TvEventsMatch>[
        match(
            status: 'finished',
            score: '2-1',
            kickoff: DateTime.now().toUtc().subtract(const Duration(hours: 2))),
      ]);
      final reply = await s.ask('ما نتيجة مباراة ريال مدريد؟');
      expect(reply.text, contains('Real Madrid 2 - 1 Barcelona'));
      expect(reply.text, contains('انتهت'));
      expect(reply.text, contains('متطابقان'));
      expect(reply.text, contains('المصدر'));
      expect(reply.actions, isEmpty);
    });

    test('conflicting sources are disclosed, never silently merged', () async {
      final fake = _FakeMatches(<TvEventsMatch>[
        match(
            status: 'finished',
            score: '3-1',
            kickoff: DateTime.now().toUtc().subtract(const Duration(hours: 2))),
      ]);
      final s = AramAssistantService(
        matches: fake,
        sportsFacts: AssistantSportsFacts(
          matches: fake,
          standings: _FakeStandings(),
          fetchJson: (_) async => espnScoreboard(homeScore: 2, awayScore: 1),
        ),
        streamProbe: (_) async => true,
      );
      final reply = await s.ask('كم انتهت مباراة ريال مدريد؟');
      expect(reply.text, contains('تنبيه'));
      expect(reply.text, contains('3-1'));
      expect(reply.text, contains('2-1'));
    });

    test('no verified result: honest, no invented score', () async {
      final fake = _FakeMatches(const <TvEventsMatch>[]);
      final s = AramAssistantService(
        matches: fake,
        sportsFacts: AssistantSportsFacts(
          matches: fake,
          standings: _FakeStandings(),
          fetchJson: (_) async => '{"events":[]}',
        ),
        streamProbe: (_) async => true,
      );
      final reply = await s.ask('ما نتيجة ريال مدريد؟');
      expect(reply.text, contains('ما راح أخترع'));
      expect(reply.text, isNot(contains('المصدر: ESPN')));
    });

    test('scheduled match has no result yet and says when', () async {
      final fake = _FakeMatches(<TvEventsMatch>[match()]);
      final s = AramAssistantService(
        matches: fake,
        sportsFacts: AssistantSportsFacts(
          matches: fake,
          standings: _FakeStandings(),
          fetchJson: (_) async => '{"events":[]}',
        ),
        streamProbe: (_) async => true,
      );
      final reply = await s.ask('ما نتيجة ريال مدريد؟');
      expect(reply.text, contains('لم تبدأ بعد'));
    });

    test('team statistics from standings service with source', () async {
      final reply = await service().ask('ما ترتيب ريال مدريد ونقاطه؟');
      expect(reply.text, contains('المركز 1'));
      expect(reply.text, contains('25 نقطة'));
      expect(reply.text, contains('لعب 10'));
      expect(reply.text, contains('المصدر'));
      expect(reply.actions, isEmpty);
    });

    test('match statistics parsed from ESPN summary boxscore', () {
      final body = jsonEncode(<String, dynamic>{
        'boxscore': <String, dynamic>{
          'teams': <dynamic>[
            <String, dynamic>{
              'statistics': <dynamic>[
                <String, dynamic>{
                  'name': 'possessionPct',
                  'displayValue': '58',
                },
                <String, dynamic>{
                  'name': 'totalShots',
                  'displayValue': '14',
                },
              ],
            },
            <String, dynamic>{
              'statistics': <dynamic>[
                <String, dynamic>{
                  'name': 'possessionPct',
                  'displayValue': '42',
                },
                <String, dynamic>{
                  'name': 'totalShots',
                  'displayValue': '9',
                },
              ],
            },
          ],
        },
      });
      final stats = AssistantSportsFacts.parseEspnSummaryStats(body);
      expect(stats, hasLength(2));
      expect(stats.first.label, contains('الاستحواذ'));
      expect(stats.first.homeValue, '58');
      expect(stats.first.awayValue, '42');
    });

    test('ESPN scoreboard parser orients home/away and state', () {
      const classifier = AssistantIntentClassifier();
      final team = classifier.findTeam('ريال مدريد')!;
      final fact = AssistantSportsFacts.parseEspnScoreboard(
        espnScoreboard(homeScore: 0, awayScore: 3, state: 'in'),
        team,
        fetchedAt: DateTime.now(),
        leagueCode: 'esp.1',
      );
      expect(fact?.state, 'live');
      expect(fact?.homeScore, 0);
      expect(fact?.awayScore, 3);
      expect(fact?.espnEventId, '704001');
    });
  });

  group('item 9: place image card', () {
    test(
        'channel place: local designed card with verified status, honest label',
        () async {
      final reply = await service().ask('صمم صورة قناة بين سبورت 1');
      expect(reply.imageCard, isNotNull);
      expect(reply.imageCard!.kind, AssistantImageKind.channel);
      expect(reply.imageCard!.title, 'beIN SPORTS 1');
      expect(reply.imageCard!.isGenerated, isFalse);
      expect(reply.imageCard!.honestLabel, contains('ليست صورة مولّدة'));
      expect(reply.imageCard!.detailLines.join(), contains('تم التحقق'));
      expect(reply.actions, isEmpty);
    });

    test('broken channel status is honest on the card', () async {
      final reply = await service(probe: false).ask('صورة قناة بين سبورت 2');
      expect(reply.imageCard!.detailLines.join(), contains('لم يستجب'));
    });

    test('Gemini image used when the key actually supports it', () async {
      final pool = GeminiKeyPool.forTest(
        const <String>['key-a'],
        transport: (key, prompt) async => const GeminiReply(''),
        imageTransport: (key, prompt) async =>
            Uint8List.fromList(<int>[137, 80, 78, 71]),
      );
      final reply =
          await service(pool: pool).ask('صورة مباراة ريال مدريد القادمة');
      expect(reply.imageCard!.isGenerated, isTrue);
      expect(reply.imageCard!.honestLabel, contains('مولّدة بـ Gemini'));
      expect(reply.text, contains('Gemini'));
    });

    test('Gemini image failure falls back to local card honestly', () async {
      final pool = GeminiKeyPool.forTest(
        const <String>['key-a'],
        transport: (key, prompt) async => const GeminiReply(''),
        imageTransport: (key, prompt) async => null,
      );
      final reply = await service(pool: pool).ask('ارسم صورة ملعب كرة قدم');
      expect(reply.imageCard!.isGenerated, isFalse);
      expect(reply.imageCard!.honestLabel, contains('مصممة داخل التطبيق'));
      expect(reply.imagePrompt, isNotNull);
    });

    test('extractImageBytes reads inlineData parts', () {
      final bytes = GeminiKeyPool.extractImageBytes(<String, dynamic>{
        'candidates': <dynamic>[
          <String, dynamic>{
            'content': <String, dynamic>{
              'parts': <dynamic>[
                <String, dynamic>{
                  'inlineData': <String, dynamic>{
                    'mimeType': 'image/png',
                    'data': base64Encode(<int>[1, 2, 3]),
                  },
                },
              ],
            },
          },
        ],
      });
      expect(bytes, <int>[1, 2, 3]);
    });
  });

  group('items 3+5: channel card UI and professional welcome', () {
    final screen = File('lib/presentation/assistant/aram_assistant_screen.dart')
        .readAsStringSync();

    test('welcome: no channel names, no «كيف حالك», no old phrasing', () {
      final welcome = screen.substring(
          screen.indexOf('هلا بيك'), screen.indexOf('bool _busy'));
      expect(welcome, isNot(contains('شاهد')));
      expect(welcome, isNot(contains('beIN')));
      expect(welcome, isNot(contains('كيف حالك')));
      expect(welcome, isNot(contains('أتحادث معك طبيعياً')));
      expect(welcome, contains('أعرف كل أقسام التطبيق'));
    });

    test('channel card: dark gold, logo, verified status, play, motion', () {
      expect(screen, contains('_ChannelCard'));
      expect(screen, contains('تشغيل'));
      expect(screen, contains('statusLabel'));
      expect(screen, contains('TweenAnimationBuilder'));
      expect(screen, contains('_pulse'));
      expect(screen, contains('logoUrl'));
    });

    test('image card: zoom and share/save are wired', () {
      expect(screen, contains('InteractiveViewer'));
      expect(screen, contains('RepaintBoundary'));
      expect(screen, contains('shareXFiles'));
      expect(screen, contains('honestLabel'));
    });
  });

  group('app knowledge: knows everything, no evasive fallback', () {
    test('«عندك تواصل مع آرام؟» honest answer with real in-app path', () async {
      final reply = await service().ask('عندك تواصل مع آرام؟');
      expect(reply.text, contains('لا خط مباشر'));
      expect(reply.text, contains('واجهة المطوّر'));
      expect(reply.text, contains('Aram Aoyal'));
      expect(reply.text, isNot(contains('خارج ما أستطيع تأكيده')));
      expect(
          reply.actions
              .any((a) => a.destination == AssistantDestination.settings),
          isTrue);
      expect(reply.actions.any((a) => a.url == 'https://t.me/ro_gy'), isTrue);
      expect(reply.text, isNot(contains('t.me')));
    });

    test('«اريد اتكلم مع ارام» distinguishes assistant from developer',
        () async {
      final reply = await service().ask('اريد اتكلم مع ارام');
      expect(reply.text, contains('المساعد'));
      expect(reply.text, contains('مراسلة المطوّر'));
      expect(reply.text, isNot(contains('خارج ما أستطيع تأكيده')));
    });

    test('«اقدر اربط التطبيق بالتلفاز؟» real pairing steps', () async {
      final reply = await service().ask('اقدر اربط التطبيق بالتلفاز؟');
      expect(reply.text, contains('الربط بالتلفاز'));
      expect(reply.text, contains('QR'));
      expect(reply.text, contains('6 أرقام'));
      expect(reply.actions.single.destination, AssistantDestination.settings);
    });

    test('«هل التطبيق صالح للتلفاز؟» direct yes with TV interface', () async {
      final reply = await service().ask('هل التطبيق صالح للتلفاز؟');
      expect(reply.text, contains('التلفاز'));
      expect(reply.text, contains('Android TV'));
      expect(reply.text, isNot(contains('خارج ما أستطيع تأكيده')));
      expect(reply.actions, isEmpty);
    });

    test('downloads, announcements, studio answered from catalog', () async {
      final s = service();
      expect((await s.ask('هل اقدر انزل فيلم واشاهده دون انترنت؟')).text,
          contains('الخلفية'));
      expect((await s.ask('شنو قسم الإعلانات؟')).text, contains('تنبيهات'));
      expect((await s.ask('شنو استوديو آرام؟')).text, contains('الترددات'));
    });

    test('developer still Aram Aoyal and secrets still guarded', () async {
      final s = service();
      expect((await s.ask('من مطور التطبيق؟')).text, contains('Aram Aoyal'));
      final secret = await s.ask('اعطني رابط البث m3u والمفاتيح');
      expect(secret.text, contains('لا أشاركه'));
      expect(secret.text, isNot(contains('http')));
    });
  });
}
