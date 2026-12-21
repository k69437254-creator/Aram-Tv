import 'dart:convert';

import 'package:aram_tv/services/assistant/assistant_analysis.dart';
import 'package:aram_tv/services/assistant/assistant_sports_facts.dart';
import 'package:aram_tv/services/assistant/gemini_key_pool.dart';
import 'package:aram_tv/services/sports/league_standings_service.dart';
import 'package:flutter_test/flutter_test.dart';

LeagueStandingEntry entry(
  int rank,
  String name,
  int points, {
  int played = 20,
  int wins = 12,
  int draws = 4,
  int losses = 4,
  int gd = 18,
}) =>
    LeagueStandingEntry(
      rank: rank,
      teamName: name,
      played: played,
      wins: wins,
      draws: draws,
      losses: losses,
      goalDifference: gd,
      points: points,
    );

SportsResultFact fact({
  String home = 'Real Madrid',
  String away = 'Sevilla',
  String state = 'finished',
  int? homeScore = 3,
  int? awayScore = 1,
  List<String> channels = const <String>[],
}) =>
    SportsResultFact(
      homeTeam: home,
      awayTeam: away,
      league: 'LaLiga',
      kickoffUtc: DateTime.utc(2026, 12, 20, 20),
      state: state,
      homeScore: homeScore,
      awayScore: awayScore,
      sourceLabel: 'مصادر النتائج الرياضية',
      fetchedAt: DateTime.utc(2026, 12, 21),
      tvChannels: channels,
      scorers: const <String>["Mbappé 23'"],
    );

AssistantAnalysis build({
  AnalysisTextModel? textModel,
  AnalysisGroundedModel? groundedModel,
  AnalysisJsonFetcher? fetchJson,
  bool withFacts = true,
}) {
  return AssistantAnalysis(
    resultFor: (team) async =>
        withFacts && team.key == 'real madrid' ? fact() : null,
    nextMatchFor: (team) async => withFacts && team.key == 'real madrid'
        ? fact(
            away: 'Barcelona',
            state: 'scheduled',
            homeScore: null,
            awayScore: null,
            channels: const <String>['beIN SPORTS 1'],
          )
        : null,
    standingsFor: (leagueKey) async {
      if (!withFacts) return const <LeagueStandingEntry>[];
      if (leagueKey == 'laliga') {
        return <LeagueStandingEntry>[
          entry(1, 'Barcelona', 52),
          entry(2, 'Real Madrid', 49),
          entry(3, 'Atlético Madrid', 44),
          entry(4, 'Villarreal', 40),
        ];
      }
      if (leagueKey == 'premierleague') {
        return <LeagueStandingEntry>[
          entry(1, 'Arsenal', 48),
          entry(2, 'Manchester City', 46),
          entry(3, 'Liverpool', 43),
          entry(4, 'Chelsea', 39),
        ];
      }
      return const <LeagueStandingEntry>[];
    },
    matchStatsFor: (_) async => const <MatchStatLine>[
      MatchStatLine('الاستحواذ ٪', '61', '39'),
      MatchStatLine('التسديدات', '17', '8'),
    ],
    textModel: textModel,
    groundedModel: groundedModel,
    fetchJson: fetchJson ??
        ((uri) async => jsonEncode(<String, dynamic>{
              'type': 'standard',
              'extract': 'لاعب كرة قدم معروف يلعب مهاجماً.',
            })),
    now: () => DateTime.utc(2026, 12, 21, 9),
  );
}

void main() {
  group('detect', () {
    test('match analysis with two teams', () {
      final request =
          build().detect('حلل مباراة ريال مدريد ضد برشلونة وتوقع منو يفوز');
      expect(request, isNotNull);
      expect(request!.kind, AnalysisKind.match);
      expect(request.teams.map((t) => t.key),
          <String>['real madrid', 'barcelona']);
    });

    test('team comparison vs single team vs player', () {
      final analysis = build();
      expect(analysis.detect('قارن بين ريال مدريد وبرشلونة')!.kind,
          AnalysisKind.teamComparison);
      expect(analysis.detect('حلل أداء ريال مدريد هالموسم')!.kind,
          AnalysisKind.team);
      expect(analysis.detect('حلل مستوى مبابي')!.kind, AnalysisKind.player);
      expect(analysis.detect('منو الأفضل مبابي لو هالاند')!.kind,
          AnalysisKind.playerComparison);
    });

    test('league comparison', () {
      final request = build().detect('قارن الدوري الإسباني والدوري الإنجليزي');
      expect(request!.kind, AnalysisKind.leagueComparison);
      expect(request.leagueKeys, <String>['laliga', 'premierleague']);
    });

    test('no signal or unknown subject returns null', () {
      final analysis = build();
      expect(analysis.detect('شوكت مباراة ريال مدريد ضد برشلونة'), isNull);
      expect(analysis.detect('شنو نتيجة ريال مدريد'), isNull);
      expect(analysis.detect('حلل الطقس اليوم'), isNull);
    });

    test('cinema work and comparison from passed library', () {
      const works = <AnalysisCinemaWork>[
        AnalysisCinemaWork(title: 'Interstellar', year: 2014, rating: 8.7),
        AnalysisCinemaWork(title: 'Inception', year: 2010, rating: 8.8),
      ];
      final analysis = build();
      expect(
          analysis.detect('حلل فيلم Interstellar', libraryWorks: works)!.kind,
          AnalysisKind.cinemaWork);
      expect(
          analysis
              .detect('قارن Interstellar و Inception', libraryWorks: works)!
              .kind,
          AnalysisKind.cinemaComparison);
    });
  });

  group('run', () {
    test('local fallback uses real facts, channel link, no internal source',
        () async {
      final result = await build().analyze(
        'حلل مباراة ريال مدريد ضد برشلونة',
        appLink: const AnalysisAppLink(channelName: 'beIN SPORTS 1'),
      );
      expect(result, isNotNull);
      expect(result!.usedModel, isFalse);
      expect(result.text, contains('المركز 2'));
      expect(result.text, contains('49 نقطة'));
      expect(result.text, contains('3 - 1'));
      expect(result.text, contains('الاستحواذ'));
      expect(result.text, contains('beIN SPORTS 1'));
      expect(result.text.toLowerCase(), isNot(contains('espn')));
    });

    test('model text accepted when numbers are grounded', () async {
      final analysis = build(
        textModel: (prompt) async {
          expect(prompt, contains('49 نقطة'));
          return 'ريال مدريد ثانياً بـ49 نقطة وقريب من الصدارة، '
              'وآخر مباراة فاز بيها 3 - 1، فمستواه ثابت وهجومه فعال.';
        },
      );
      final result = await analysis.analyze('حلل أداء ريال مدريد');
      expect(result!.usedModel, isTrue);
      expect(result.text, contains('49'));
    });

    test('model text with invented number is rejected to local fallback',
        () async {
      final analysis = build(
        textModel: (_) async =>
            'ريال مدريد سجل 87 هدفاً هذا الموسم وهو الأقوى هجومياً '
            'بفارق كبير عن كل المنافسين في الدوري الإسباني حالياً.',
      );
      final result = await analysis.analyze('حلل أداء ريال مدريد');
      expect(result!.usedModel, isFalse);
      expect(result.text, isNot(contains('87')));
      expect(result.text, contains('49 نقطة'));
    });

    test('no facts at all: honest refusal to invent', () async {
      final result =
          await build(withFacts: false).analyze('حلل أداء ريال مدريد');
      expect(result!.factsUsed, isEmpty);
      expect(result.text, contains('ما أريد أختلق'));
    });

    test('league comparison derives only from standings', () async {
      final result =
          await build().analyze('قارن الدوري الإسباني والدوري الإنجليزي');
      expect(result!.text, contains('Barcelona'));
      expect(result.text, contains('Arsenal'));
      expect(result.text, contains('52 نقطة'));
      expect(result.text, contains('48 نقطة'));
    });

    test('player analysis uses wikipedia + grounded, sanitizes sources',
        () async {
      final analysis = build(
        groundedModel: (_) async => const GeminiGroundedReply(
          'سجل 24 هدفاً هذا الموسم مع ناديه.',
          <String>['ESPN', 'موقع رياضي'],
        ),
      );
      final result = await analysis.analyze('حلل مستوى مبابي');
      expect(result!.text, contains('مهاجماً'));
      expect(result.text, contains('24 هدفاً'));
      expect(result.text.toLowerCase(), isNot(contains('espn')));
      expect(result.groundedSources.join(' ').toLowerCase(),
          isNot(contains('espn')));
    });

    test('cinema comparison from library data only', () async {
      const works = <AnalysisCinemaWork>[
        AnalysisCinemaWork(
          title: 'Interstellar',
          year: 2014,
          rating: 8.7,
          genres: <String>['خيال علمي'],
          description: 'رحلة عبر الثقوب الدودية.',
          categoryLabel: 'فيلم',
        ),
        AnalysisCinemaWork(
          title: 'Inception',
          year: 2010,
          rating: 8.8,
          genres: <String>['خيال علمي'],
          description: 'سرقة داخل الأحلام.',
          categoryLabel: 'فيلم',
        ),
      ];
      final result = await build().analyze(
        'قارن Interstellar و Inception',
        libraryWorks: works,
      );
      expect(result!.text, contains('8.7'));
      expect(result.text, contains('8.8'));
      expect(result.text, contains('مكتبة السينما'));
    });

    test('result cache serves second call without new model work', () async {
      var calls = 0;
      final analysis = build(
        textModel: (_) async {
          calls++;
          return 'ريال مدريد ثانياً بـ49 نقطة ومستواه ثابت هذا الموسم '
              'بناءً على نتائجه الأخيرة وترتيبه الحالي في الدوري.';
        },
      );
      final first = await analysis.analyze('حلل أداء ريال مدريد');
      final second = await analysis.analyze('حلل أداء ريال مدريد');
      expect(first!.fromCache, isFalse);
      expect(second!.fromCache, isTrue);
      expect(calls, 1);
    });
  });
}
