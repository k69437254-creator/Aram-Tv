import 'package:aram_tv/services/assistant/aram_assistant_service.dart';
import 'package:aram_tv/services/assistant/assistant_sports_facts.dart';
import 'package:aram_tv/services/assistant/gemini_key_pool.dart';
import 'package:aram_tv/services/sports/league_standings_service.dart';
import 'package:aram_tv/services/sports/tvevents_match_service.dart';
import 'package:flutter_test/flutter_test.dart';

TvEventsMatch match({
  required String home,
  required String away,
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
          kickoff ?? DateTime.now().toUtc().add(const Duration(hours: 20)),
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

LeagueStandingEntry entry(int rank, String name, int points) =>
    LeagueStandingEntry(
      rank: rank,
      teamName: name,
      played: 18,
      wins: 10,
      draws: 4,
      losses: 4,
      goalDifference: 12,
      points: points,
    );

class _FakeStandings extends LeagueStandingsService {
  static final Map<String, List<LeagueStandingEntry>> tables =
      <String, List<LeagueStandingEntry>>{
    'laliga': <LeagueStandingEntry>[
      entry(1, 'Real Madrid', 43),
      entry(2, 'Barcelona', 41),
      entry(9, 'Sevilla', 24),
      entry(12, 'Valencia', 20),
    ],
    'premierleague': <LeagueStandingEntry>[
      entry(1, 'Arsenal', 44),
      entry(3, 'Liverpool', 38),
      entry(5, 'Chelsea', 34),
    ],
    'seriea': <LeagueStandingEntry>[
      entry(1, 'Internazionale', 42),
      entry(2, 'Napoli', 40),
      entry(4, 'AC Milan', 35),
    ],
    'bundesliga': <LeagueStandingEntry>[
      entry(1, 'Bayern Munich', 45),
      entry(3, 'Borussia Dortmund', 36),
    ],
    'ligue1': <LeagueStandingEntry>[
      entry(1, 'Paris Saint-Germain', 43),
      entry(2, 'Marseille', 37),
    ],
    'primeiraliga': <LeagueStandingEntry>[
      entry(1, 'FC Porto', 40),
      entry(2, 'Benfica', 38),
      entry(3, 'Sporting CP', 36),
    ],
    'eredivisie': <LeagueStandingEntry>[
      entry(1, 'Ajax', 39),
      entry(2, 'PSV Eindhoven', 37),
    ],
    'roshnleague': <LeagueStandingEntry>[
      entry(1, 'Al-Hilal', 41),
      entry(2, 'Al-Nassr', 38),
    ],
    'iraqleague': <LeagueStandingEntry>[
      entry(1, 'الزوراء', 33),
      entry(2, 'الشرطة', 31),
    ],
  };

  @override
  Future<List<LeagueStandingEntry>> standingsFor(
    String leagueKey, {
    bool refresh = false,
  }) async =>
      tables[leagueKey] ?? const <LeagueStandingEntry>[];
}

AramAssistantService service({
  List<TvEventsMatch>? matches,
  GeminiKeyPool? pool,
}) {
  final fake = _FakeMatches(matches ??
      <TvEventsMatch>[
        match(
          home: 'Sevilla',
          away: 'Valencia',
          status: 'finished',
          score: '2-0',
          kickoff: DateTime.now().toUtc().subtract(const Duration(hours: 20)),
        ),
        match(home: 'Sevilla', away: 'Real Betis'),
        match(home: 'Real Madrid', away: 'Barcelona'),
      ]);
  return AramAssistantService(
    pool: pool ??
        GeminiKeyPool.forTest(
          const <String>[],
          transport: (_, __) async => const GeminiReply(''),
        ),
    matches: fake,
    sportsFacts: AssistantSportsFacts(
      matches: fake,
      standings: _FakeStandings(),
      fetchJson: (_) async => '{"events":[]}',
    ),
    streamProbe: (_) async => true,
    newsItems: () => const [],
  );
}

void expectRank(String text, int rank) {
  expect(
    RegExp('(?:المركز|هو) $rank\\b').hasMatch(text),
    isTrue,
    reason: text,
  );
}

void expectNoEspn(String text) {
  expect(text.toUpperCase(), isNot(contains('ESPN')), reason: text);
  expect(text, isNot(contains('إسبن')), reason: text);
}

void main() {
  const classifier = AssistantIntentClassifier();

  group('item 11: any team recognised, not only Sevilla', () {
    test('standings phrases resolve the exact team in many leagues', () {
      final cases = <String, String>{
        'ترتيب اشبيليه': 'sevilla',
        'ترتيب فالنسيا': 'valencia',
        'مركز تشيلسي': 'chelsea',
        'ترتيب ميلان': 'milan',
        'ترتيب انتر ميلان': 'inter',
        'ترتيب اتلتيكو مدريد': 'atlético madrid',
        'ترتيب ريال بيتيس': 'real betis',
        'ترتيب مانشستر سيتي': 'manchester city',
        'ترتيب دورتموند': 'dortmund',
        'ترتيب مارسيليا': 'marseille',
        'ترتيب بورتو': 'porto',
        'ترتيب سبورتينغ براغا': 'braga',
        'ترتيب اياكس': 'ajax',
        'ترتيب الهلال': 'al-hilal',
        'ترتيب الزوراء': 'al-zawraa',
        'ترتيب غلطه سراي': 'galatasaray',
        'ترتيب الارجنتين': 'argentina',
        'ترتيب سلتيك': 'celtic',
        'standings sevilla': 'sevilla',
        'chelsea position': 'chelsea',
      };
      for (final entry in cases.entries) {
        final result = classifier.classify(entry.key);
        expect(result.intent, AssistantIntent.statistics, reason: entry.key);
        expect(result.team?.key, entry.value, reason: entry.key);
      }
    });

    test('arabic/english spelling variants and typos still resolve', () {
      final cases = <String, String>{
        'ترتيب اشبيليا': 'sevilla',
        'ترتيب برشلونا': 'barcelona',
        'ترتيب تشلسي': 'chelsea',
        'ترتيب يوفنتس': 'juventus',
        'ترتيب مانشستر ستي': 'manchester city',
        'ترتيب ليفر بول': 'liverpool',
        'standings sevila': 'sevilla',
        'ترتيب اتلتيك بلباو': 'athletic club',
        'ترتيب باريس سان جيرمان': 'paris saint',
        'ترتيب القوه الجويه': 'al-quwa al-jawiya',
      };
      for (final entry in cases.entries) {
        expect(classifier.classify(entry.key).team?.key, entry.value,
            reason: entry.key);
      }
    });

    test('team name alone is team info, or follows sports context', () {
      for (final phrase in <String>[
        'اشبيليه',
        'فالنسيا',
        'chelsea',
        'الزوراء',
        'معلومات عن اشبيليه',
        'شنو وضع تشيلسي',
      ]) {
        final result = classifier.classify(phrase);
        expect(result.intent, AssistantIntent.teamInfo, reason: phrase);
        expect(result.team, isNotNull, reason: phrase);
      }
      final sevilla = classifier.findTeam('اشبيليه');
      final afterStandings = classifier.classify(
        'اشبيليه',
        contextTeam: classifier.findTeam('ريال مدريد'),
        contextIntent: AssistantIntent.statistics,
      );
      expect(afterStandings.intent, AssistantIntent.statistics);
      expect(afterStandings.team?.key, sevilla?.key);
      final afterNext = classifier.classify(
        'فالنسيا',
        contextTeam: classifier.findTeam('ريال مدريد'),
        contextIntent: AssistantIntent.nextMatch,
      );
      expect(afterNext.intent, AssistantIntent.nextMatch);
      expect(afterNext.team?.key, 'valencia');
    });

    test('explicit subject never inherits the context team', () {
      final real = classifier.findTeam('ريال مدريد');
      final sevilla = classifier.classify(
        'ترتيب اشبيليه',
        contextTeam: real,
        contextIntent: AssistantIntent.statistics,
      );
      expect(sevilla.team?.key, 'sevilla');
      expect(sevilla.fromContext, isFalse);

      final unknown = classifier.classify(
        'ترتيب فريق مجهول',
        contextTeam: real,
        contextIntent: AssistantIntent.statistics,
      );
      expect(unknown.intent, AssistantIntent.statistics);
      expect(unknown.team, isNull);

      final league = classifier.classify(
        'ترتيب الدوري الاسباني',
        contextTeam: real,
        contextIntent: AssistantIntent.statistics,
      );
      expect(league.team, isNull);
      expect(league.leagueKey, 'laliga');

      final today = classifier.classify(
        'نتائج اليوم',
        contextTeam: real,
        contextIntent: AssistantIntent.matchResult,
      );
      expect(today.team, isNull);

      final followUp = classifier.classify(
        'وترتيبه',
        contextTeam: real,
        contextIntent: AssistantIntent.nextMatch,
      );
      expect(followUp.team?.key, 'real madrid');
      expect(followUp.fromContext, isTrue);
    });

    test('english name matching never crosses to a similar team', () {
      final milan = classifier.findTeam('ميلان')!;
      expect(milan.matchesEnglishName('AC Milan'), isTrue);
      expect(milan.matchesEnglishName('Inter Milan'), isFalse);
      expect(milan.matchesEnglishName('Internazionale'), isFalse);
      final inter = classifier.findTeam('انتر ميلان')!;
      expect(inter.matchesEnglishName('Internazionale'), isTrue);
      expect(inter.matchesEnglishName('Inter Miami'), isFalse);
      final sevilla = classifier.findTeam('اشبيليه')!;
      expect(sevilla.matchesEnglishName('Sevilla FC'), isTrue);
      final athletic = classifier.findTeam('اتلتيك بلباو')!;
      expect(athletic.matchesEnglishName('Athletic Club'), isTrue);
      expect(athletic.matchesEnglishName('Atlético de Madrid'), isFalse);
      final betis = classifier.findTeam('ريال بيتيس')!;
      expect(betis.matchesEnglishName('Real Betis'), isTrue);
      expect(betis.matchesEnglishName('Real Madrid'), isFalse);

      final facts = AssistantSportsFacts(
        standings: _FakeStandings(),
        fetchJson: (_) async => '{"events":[]}',
      );
      final entry = facts.entryForTeam(_FakeStandings.tables['seriea']!, milan);
      expect(entry?.rank, 4);
      expect(entry?.teamName, 'AC Milan');
    });
  });

  group('item 11: exact-team answers from the app table', () {
    test('screenshot sequence: Sevilla after Real Madrid, no ESPN', () async {
      final s = service();
      final real = await s.ask('ترتيب ريال مدريد');
      expect(real.text, contains('ريال مدريد'));
      expect(real.text, contains('المركز 1'));
      expectNoEspn(real.text);

      final alone = await s.ask('اشبيلية');
      expect(alone.text, contains('إشبيلية'));
      expectRank(alone.text, 9);
      expect(alone.text, isNot(contains('المركز 1')));
      expect(alone.text, isNot(contains('أفهم قصدك')));
      expectNoEspn(alone.text);

      final ranking = await s.ask('ترتيب اشبيلية');
      expect(ranking.text, contains('إشبيلية'));
      expectRank(ranking.text, 9);
      expect(ranking.text, contains('24 نقطة'));
      expect(ranking.text, isNot(contains('ريال مدريد')));
      expectNoEspn(ranking.text);

      final inLeague = await s.ask('ترتيب اشبيلية في الدوري');
      expectRank(inLeague.text, 9);
      expectNoEspn(inLeague.text);
    });

    test('team alone gives ranking, last result, next match and channel',
        () async {
      final reply = await service().ask('اشبيلية');
      expect(reply.text, contains('إشبيلية'));
      expect(reply.text, contains('المركز 9'));
      expect(reply.text, contains('Sevilla 2 - 0 Valencia'));
      expect(reply.text, contains('Sevilla × Real Betis'));
      expect(reply.text, contains('beIN SPORTS 1'));
      expect(reply.channelCard?.channel.name, 'beIN SPORTS 1');
      expectNoEspn(reply.text);
    });

    test('many teams answered exactly in one conversation chain', () async {
      final s = service();
      final cases = <String, (String, int)>{
        'ترتيب ميلان': ('ميلان', 4),
        'ترتيب تشيلسي': ('تشيلسي', 5),
        'ترتيب الزوراء': ('الزوراء', 1),
        'ترتيب بورتو': ('بورتو', 1),
        'ترتيب دورتموند': ('بوروسيا دورتموند', 3),
        'ترتيب مارسيليا': ('مارسيليا', 2),
        'ترتيب الهلال': ('الهلال', 1),
        'ترتيب فالنسيا': ('فالنسيا', 12),
      };
      for (final entry in cases.entries) {
        final reply = await s.ask(entry.key);
        expect(reply.text, contains(entry.value.$1), reason: entry.key);
        expectRank(reply.text, entry.value.$2);
        expectNoEspn(reply.text);
      }
      // متابعة ضميرية بعد آخر فريق صريح تبقى عليه هو.
      final followUp = await s.ask('وترتيبه؟');
      expect(followUp.text, contains('فالنسيا'));
      expectRank(followUp.text, 12);
    });

    test('team outside app leagues: grounded internet, exact team', () async {
      final prompts = <String>[];
      final pool = GeminiKeyPool.forTest(
        const <String>['key-a'],
        transport: (_, __) async => const GeminiReply(''),
        groundedTransport: (_, prompt) async {
          prompts.add(prompt);
          return const GeminiGroundedReply(
            'الأرجنتين في المركز 1 بتصنيف الفيفا حسب ESPN.',
            <String>['ESPN', 'كووورة'],
          );
        },
      );
      final reply = await service(pool: pool).ask('ترتيب الأرجنتين');
      expect(reply.text, contains('الأرجنتين'));
      expect(reply.text, contains('المركز 1'));
      expect(prompts.single, contains('الأرجنتين'));
      expectNoEspn(reply.text);
    });

    test('unknown explicit team is never replaced by context team', () async {
      final s = service();
      await s.ask('ترتيب ريال مدريد');
      final reply = await s.ask('ترتيب فريق مجهول');
      expect(reply.text, contains('مجهول'));
      expect(reply.text, isNot(contains('المركز 1')));
      expect(reply.text, isNot(contains('43 نقطة')));
      expectNoEspn(reply.text);
    });
  });
}
