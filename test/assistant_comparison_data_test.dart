import 'dart:convert';

import 'package:aram_tv/services/assistant/assistant_analysis.dart';
import 'package:aram_tv/services/assistant/assistant_cards.dart';
import 'package:aram_tv/services/assistant/assistant_intent.dart';
import 'package:aram_tv/services/assistant/assistant_sports_facts.dart';
import 'package:aram_tv/services/assistant/gemini_key_pool.dart';
import 'package:aram_tv/services/sports/league_standings_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// عينة HTML ببنية صفحة إحصائيات لاعب منظمة (جملة موسم + جملة مسيرة).
String futbalyPage({
  required String name,
  required String position,
  required String country,
  required String club,
  required String league,
  required int apps,
  required int minutes,
  required int goals,
  required int assists,
  required String rating,
  required int careerApps,
  required int careerGoals,
  required int careerAssists,
  required int caps,
  required int trophies,
}) {
  return '''
<html><head><title>$name stats, goals this season and games</title></head>
<body>
<h1>$name</h1>
<p>$name ($position, $country) plays for $club in the $league.
This season he has made $apps appearances (28 starts) and played
$minutes minutes in all matches for club and country, with $goals
goals and $assists assists: a goal or assist every 74 minutes.
His average match rating is $rating.</p>
<p>Across his career he has $careerApps appearances, $careerGoals
goals and $careerAssists assists, $caps caps for $country and
$trophies trophies.</p>
</body></html>''';
}

final String mbappePage = futbalyPage(
  name: 'Kylian Mbappé',
  position: 'forward',
  country: 'France',
  club: 'Real Madrid',
  league: 'LaLiga',
  apps: 30,
  minutes: 2447,
  goals: 27,
  assists: 6,
  rating: '7.87',
  careerApps: 601,
  careerGoals: 455,
  careerAssists: 132,
  caps: 102,
  trophies: 20,
);

final String haalandPage = futbalyPage(
  name: 'Erling Haaland',
  position: 'forward',
  country: 'Norway',
  club: 'Manchester City',
  league: 'Premier League',
  apps: 29,
  minutes: 2532,
  goals: 27,
  assists: 1,
  rating: '7.64',
  careerApps: 340,
  careerGoals: 290,
  careerAssists: 55,
  caps: 48,
  trophies: 14,
);

/// عينة infobox ويكيبيديا إنجليزية داخل غلاف API القسم الأول.
String wikipediaInfobox({
  required String name,
  required String club,
  required String position,
  required String country,
}) {
  final html = '''
<table class="infobox vcard">
<tr><th colspan="2">$name</th></tr>
<tr><th>Date of birth</th><td>20 December 1998 (age 27)</td></tr>
<tr><th>Height</th><td>1.78 m (5 ft 10 in)</td></tr>
<tr><th>Position(s)</th><td>$position</td></tr>
<tr><th>Current team</th><td>$club</td></tr>
<tr><th colspan="4">Senior career</th></tr>
<tr><td>2015–2017</td><td>Monaco</td><td>41</td><td>(16)</td></tr>
<tr><td>2017–2024</td><td>Paris Saint-Germain</td><td>178</td><td>(162)</td></tr>
<tr><td>2024–</td><td>Real Madrid</td><td>50</td><td>(44)</td></tr>
<tr><th colspan="4">National team</th></tr>
<tr><td>2017–</td><td>$country</td><td>102</td><td>(55)</td></tr>
</table>
<p>$name is a professional footballer.</p>''';
  return jsonEncode(<String, dynamic>{
    'parse': <String, dynamic>{
      'text': <String, dynamic>{'*': html},
    },
  });
}

LeagueStandingEntry entry(
  int rank,
  String name,
  int points, {
  int played = 20,
  int wins = 12,
  int draws = 4,
  int losses = 4,
  int gd = 18,
  String? logoUrl,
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
      logoUrl: logoUrl,
    );

String wikiPageImages(List<(String, String, String)> pages) {
  return jsonEncode(<String, dynamic>{
    'query': <String, dynamic>{
      'pages': <Map<String, dynamic>>[
        for (final page in pages)
          <String, dynamic>{
            'title': page.$1,
            'description': page.$2,
            'thumbnail': <String, dynamic>{
              'source': page.$3,
              'width': 240,
              'height': 240,
            },
          },
      ],
    },
  });
}

SportsResultFact resultFact({
  required String home,
  required String away,
  String state = 'finished',
  int? homeScore = 3,
  int? awayScore = 1,
}) =>
    SportsResultFact(
      homeTeam: home,
      awayTeam: away,
      league: 'LaLiga',
      kickoffUtc: DateTime.utc(2026, 12, 24, 20),
      state: state,
      homeScore: homeScore,
      awayScore: awayScore,
      sourceLabel: 'مصادر النتائج الرياضية',
      fetchedAt: DateTime.utc(2026, 12, 21),
    );

AssistantAnalysis build({
  AnalysisJsonFetcher? fetchJson,
  AnalysisGroundedModel? groundedModel,
}) {
  return AssistantAnalysis(
    resultFor: (team) async {
      if (team.key == 'real madrid') {
        return resultFact(home: 'Real Madrid', away: 'Sevilla');
      }
      if (team.key == 'barcelona') {
        return resultFact(
            home: 'Barcelona', away: 'Valencia', homeScore: 2, awayScore: 2);
      }
      return null;
    },
    nextMatchFor: (team) async {
      if (team.key == 'real madrid' || team.key == 'barcelona') {
        return resultFact(
            home: 'Real Madrid',
            away: 'Barcelona',
            state: 'scheduled',
            homeScore: null,
            awayScore: null);
      }
      return null;
    },
    standingsFor: (leagueKey) async {
      if (leagueKey == 'laliga') {
        return <LeagueStandingEntry>[
          entry(1, 'Barcelona', 52,
              wins: 17,
              draws: 1,
              losses: 2,
              gd: 34,
              logoUrl: 'https://example.com/barcelona.png'),
          entry(2, 'Real Madrid', 49,
              wins: 16,
              draws: 1,
              losses: 3,
              gd: 28,
              logoUrl: 'https://example.com/real-madrid.png'),
          entry(3, 'Atlético Madrid', 44),
        ];
      }
      return const <LeagueStandingEntry>[];
    },
    groundedModel: groundedModel,
    fetchJson: fetchJson ??
        ((uri) async {
          if (uri.host == 'futbaly.com' && uri.path.contains('kylian-mbappe')) {
            return mbappePage;
          }
          if (uri.host == 'futbaly.com' &&
              uri.path.contains('erling-haaland')) {
            return haalandPage;
          }
          if (uri.host == 'en.wikipedia.org' &&
              (uri.queryParameters['prop'] ?? '').contains('pageimages')) {
            final titles = uri.queryParameters['titles'] ?? '';
            if (titles.contains('Kylian Mbappe')) {
              return wikiPageImages(<(String, String, String)>[
                (
                  'Kylian Mbappé',
                  'French professional footballer',
                  'https://upload.wikimedia.org/mbappe.jpg'
                ),
              ]);
            }
            if (titles.contains('Erling Haaland')) {
              return wikiPageImages(<(String, String, String)>[
                (
                  'Erling Haaland',
                  'Norwegian professional footballer',
                  'https://upload.wikimedia.org/haaland.jpg'
                ),
              ]);
            }
          }
          throw Exception('HTTP 404');
        }),
    now: () => DateTime.utc(2026, 12, 21, 9),
  );
}

AssistantComparisonRow rowOf(AssistantComparisonCardData card, String label) =>
    card.rows.firstWhere((r) => r.label == label);

void main() {
  group('englishName', () {
    test('all known players carry an english name', () {
      expect(
          AssistantIntentClassifier.players.length, greaterThanOrEqualTo(45));
      for (final player in AssistantIntentClassifier.players) {
        expect(player.englishName, isNotNull, reason: player.arabicName);
        expect(player.englishName!.trim(), isNotEmpty);
      }
      final byArabic = <String, String?>{
        for (final p in AssistantIntentClassifier.players)
          p.arabicName: p.englishName,
      };
      expect(byArabic['مبابي'], 'Kylian Mbappe');
      expect(byArabic['هالاند'], 'Erling Haaland');
    });
  });

  group('player comparison card', () {
    test('mbappe vs haaland: rows, winners, iraqi conclusion, no sources',
        () async {
      final result = await build().analyze('قارن بين مبابي وهالاند');
      expect(result, isNotNull);
      final card = result!.comparisonCard;
      expect(card, isNotNull);
      expect(card!.kind, AssistantComparisonKind.player);
      expect(card.firstName, 'مبابي');
      expect(card.secondName, 'هالاند');
      expect(card.firstSubtitle, contains('ريال مدريد'));
      expect(card.secondSubtitle, contains('مانشستر سيتي'));
      expect(card.firstImageUrl, 'https://upload.wikimedia.org/mbappe.jpg');
      expect(card.secondImageUrl, 'https://upload.wikimedia.org/haaland.jpg');

      expect(rowOf(card, 'النادي').firstValue, 'ريال مدريد');
      expect(rowOf(card, 'النادي').secondValue, 'مانشستر سيتي');
      expect(rowOf(card, 'النادي').winner, AssistantComparisonWinner.none);
      expect(rowOf(card, 'المركز').firstValue, 'مهاجم');
      expect(rowOf(card, 'المنتخب').firstValue, 'فرنسا');
      expect(rowOf(card, 'المنتخب').secondValue, 'النرويج');

      final goals = rowOf(card, 'أهداف هذا الموسم');
      expect(goals.firstValue, '27');
      expect(goals.secondValue, '27');
      expect(goals.winner, AssistantComparisonWinner.tie);

      final assists = rowOf(card, 'صناعات هذا الموسم');
      expect(assists.firstValue, '6');
      expect(assists.secondValue, '1');
      expect(assists.winner, AssistantComparisonWinner.first);

      final contributions = rowOf(card, 'مساهمات هذا الموسم');
      expect(contributions.firstValue, '33');
      expect(contributions.secondValue, '28');
      expect(contributions.winner, AssistantComparisonWinner.first);

      final perContribution = rowOf(card, 'دقيقة لكل مساهمة');
      expect(perContribution.firstValue, '74');
      expect(perContribution.secondValue, '90');
      expect(perContribution.winner, AssistantComparisonWinner.first);

      expect(rowOf(card, 'التقييم').firstValue, '7.87');
      expect(rowOf(card, 'التقييم').winner, AssistantComparisonWinner.first);
      expect(rowOf(card, 'أهداف المسيرة').firstValue, '455');
      expect(rowOf(card, 'صناعات المسيرة').secondValue, '55');
      expect(rowOf(card, 'مباريات دولية').firstValue, '102');
      expect(rowOf(card, 'ألقاب').firstValue, '20');
      expect(rowOf(card, 'ألقاب').winner, AssistantComparisonWinner.first);

      expect(card.conclusion, contains('مبابي'));
      expect(card.conclusion, contains('بالمجمل'));
      final everything = <String>[
        result.text,
        card.title,
        card.conclusion,
        card.footnote ?? '',
        ...card.rows
            .expand((r) => <String>[r.label, r.firstValue, r.secondValue]),
      ].join(' ').toLowerCase();
      expect(everything, isNot(contains('espn')));
      expect(everything, isNot(contains('futbaly')));
      expect(everything, isNot(contains('wikipedia')));
      expect(everything, isNot(contains('ويكيبيديا')));
    });

    test('wikipedia infobox fallback when stats page fails', () async {
      final analysis = build(fetchJson: (uri) async {
        if (uri.host == 'en.wikipedia.org') {
          final page = uri.queryParameters['page'] ?? '';
          if (page.contains('Mbappe')) {
            return wikipediaInfobox(
                name: 'Kylian Mbappe',
                club: 'Real Madrid',
                position: 'Forward',
                country: 'France');
          }
          if (page.contains('Haaland')) {
            return wikipediaInfobox(
                name: 'Erling Haaland',
                club: 'Manchester City',
                position: 'Striker',
                country: 'Norway');
          }
        }
        throw Exception('HTTP 404');
      });
      final result = await analysis.analyze('قارن بين مبابي وهالاند');
      final card = result!.comparisonCard;
      expect(card, isNotNull);
      expect(rowOf(card!, 'النادي').firstValue, 'ريال مدريد');
      expect(rowOf(card, 'المركز').secondValue, 'مهاجم صريح');
      expect(rowOf(card, 'العمر').firstValue, '27');
      expect(rowOf(card, 'الطول').firstValue, '1.78 م');
      // مجموع مباريات/أهداف الدوري من صفوف infobox.
      expect(rowOf(card, 'مباريات الدوري بالمسيرة').firstValue, '269');
      expect(rowOf(card, 'أهداف الدوري بالمسيرة').firstValue, '222');
      expect(rowOf(card, 'مباريات دولية').firstValue, '102');
      expect(rowOf(card, 'أهداف دولية').firstValue, '55');
      expect(card.conclusion, contains('بالمجمل'));
    });

    test('grounded fallback fills a missing side with strict labels', () async {
      final analysis = build(
        fetchJson: (uri) async {
          if (uri.host == 'futbaly.com' && uri.path.contains('kylian-mbappe')) {
            return mbappePage;
          }
          throw Exception('HTTP 404');
        },
        groundedModel: (prompt) async {
          expect(prompt, contains('هالاند'));
          return const GeminiGroundedReply(
            'النادي: مانشستر سيتي\n'
            'المركز: مهاجم\n'
            'مباريات هذا الموسم: 29\n'
            'أهداف هذا الموسم: 27\n'
            'صناعات هذا الموسم: 1\n'
            'مباريات دولية: 48\n'
            'ألقاب: 14',
            <String>['موقع رياضي'],
          );
        },
      );
      final result = await analysis.analyze('قارن بين مبابي وهالاند');
      final card = result!.comparisonCard;
      expect(card, isNotNull);
      expect(rowOf(card!, 'أهداف هذا الموسم').secondValue, '27');
      expect(rowOf(card, 'النادي').secondValue, 'مانشستر سيتي');
      expect(result.groundedSources, contains('موقع رياضي'));
    });

    test('unavailable source: honest, no card, no invented numbers', () async {
      final analysis = build(
        fetchJson: (uri) async => throw Exception('HTTP 404'),
      );
      final result = await analysis.analyze('قارن بين مبابي وهالاند');
      expect(result, isNotNull);
      expect(result!.comparisonCard, isNull);
      expect(result.text, contains('ما گدرت أتأكد'));
      expect(result.text, contains('مبابي'));
      expect(result.text, contains('هالاند'));
      expect(result.text, isNot(contains('27 هدف')));
    });

    test('wrong-identity page is rejected', () async {
      final analysis = build(fetchJson: (uri) async {
        if (uri.host == 'futbaly.com') {
          // صفحة لاعب آخر تماماً رغم طلب مبابي/هالاند.
          return futbalyPage(
            name: 'Somebody Else',
            position: 'forward',
            country: 'Spain',
            club: 'Sevilla',
            league: 'LaLiga',
            apps: 20,
            minutes: 1500,
            goals: 10,
            assists: 3,
            rating: '7.10',
            careerApps: 200,
            careerGoals: 80,
            careerAssists: 30,
            caps: 20,
            trophies: 2,
          );
        }
        throw Exception('HTTP 404');
      });
      final result = await analysis.analyze('قارن بين مبابي وهالاند');
      expect(result!.comparisonCard, isNull);
      expect(result.text, contains('ما گدرت أتأكد'));
    });

    test('wrong-identity player image is rejected, card still built', () async {
      final analysis = build(fetchJson: (uri) async {
        if (uri.host == 'futbaly.com' && uri.path.contains('kylian-mbappe')) {
          return mbappePage;
        }
        if (uri.host == 'futbaly.com' && uri.path.contains('erling-haaland')) {
          return haalandPage;
        }
        if (uri.host == 'en.wikipedia.org' &&
            (uri.queryParameters['prop'] ?? '').contains('pageimages')) {
          return wikiPageImages(<(String, String, String)>[
            (
              'Somebody Else',
              'Spanish professional footballer',
              'https://upload.wikimedia.org/somebody-else.jpg'
            ),
          ]);
        }
        throw Exception('HTTP 404');
      });
      final result = await analysis.analyze('قارن بين مبابي وهالاند');
      final card = result!.comparisonCard;
      expect(card, isNotNull);
      expect(card!.firstImageUrl, isNull);
      expect(card.secondImageUrl, isNull);
    });

    test('unknown english pair detected only in explicit compare form',
        () async {
      final analysis = build(fetchJson: (uri) async {
        if (uri.host == 'futbaly.com' && uri.path.contains('harry-kane')) {
          return futbalyPage(
            name: 'Harry Kane',
            position: 'striker',
            country: 'England',
            club: 'Bayern Munich',
            league: 'Bundesliga',
            apps: 25,
            minutes: 2100,
            goals: 24,
            assists: 5,
            rating: '7.90',
            careerApps: 600,
            careerGoals: 420,
            careerAssists: 110,
            caps: 110,
            trophies: 3,
          );
        }
        if (uri.host == 'futbaly.com' && uri.path.contains('son-heung-min')) {
          return futbalyPage(
            name: 'Son Heung-min',
            position: 'forward',
            country: 'South Korea',
            club: 'Tottenham Hotspur',
            league: 'Premier League',
            apps: 24,
            minutes: 1900,
            goals: 12,
            assists: 8,
            rating: '7.40',
            careerApps: 650,
            careerGoals: 300,
            careerAssists: 140,
            caps: 135,
            trophies: 1,
          );
        }
        throw Exception('HTTP 404');
      });
      final request = analysis.detect('قارن بين Harry Kane و Son Heung-min');
      expect(request, isNotNull);
      expect(request!.kind, AnalysisKind.playerComparison);
      expect(request.players.map((p) => p.englishName),
          <String>['Harry Kane', 'Son Heung-min']);
      // صيغة غير مقارنة لا تسرق قصداً آخر.
      expect(analysis.detect('شنو أخبار Harry Kane'), isNull);

      final result =
          await analysis.analyze('قارن بين Harry Kane و Son Heung-min');
      final card = result!.comparisonCard;
      expect(card, isNotNull);
      expect(rowOf(card!, 'أهداف هذا الموسم').firstValue, '24');
      expect(rowOf(card, 'المنتخب').secondValue, 'كوريا الجنوبية');
    });
  });

  group('club comparison card', () {
    test('real madrid vs barcelona from live standings data', () async {
      final result = await build().analyze('قارن بين ريال مدريد وبرشلونة');
      expect(result, isNotNull);
      final card = result!.comparisonCard;
      expect(card, isNotNull);
      expect(card!.kind, AssistantComparisonKind.club);
      expect(card.firstName, 'ريال مدريد');
      expect(card.secondName, 'برشلونة');
      expect(card.firstSubtitle, 'الدوري الإسباني');
      expect(card.firstImageUrl, 'https://example.com/real-madrid.png');
      expect(card.secondImageUrl, 'https://example.com/barcelona.png');

      final rank = rowOf(card, 'المركز بالدوري');
      expect(rank.firstValue, '2');
      expect(rank.secondValue, '1');
      expect(rank.winner, AssistantComparisonWinner.second);

      expect(rowOf(card, 'النقاط').firstValue, '49');
      expect(rowOf(card, 'النقاط').winner, AssistantComparisonWinner.second);
      expect(rowOf(card, 'لعب').winner, AssistantComparisonWinner.none);
      expect(rowOf(card, 'فوز').firstValue, '16');
      expect(rowOf(card, 'خسارة').winner, AssistantComparisonWinner.second);
      expect(rowOf(card, 'فارق الأهداف').firstValue, '+28');
      expect(rowOf(card, 'فارق الأهداف').secondValue, '+34');
      expect(rowOf(card, 'نقاط لكل مباراة').firstValue, '2.45');
      expect(rowOf(card, 'نقاط لكل مباراة').secondValue, '2.60');
      expect(rowOf(card, 'نسبة الفوز').firstValue, '80٪');
      expect(rowOf(card, 'نسبة الفوز').secondValue, '85٪');

      expect(rowOf(card, 'آخر نتيجة').firstValue, contains('فاز 3-1'));
      expect(rowOf(card, 'آخر نتيجة').secondValue, contains('تعادل 2-2'));
      expect(rowOf(card, 'المباراة القادمة').firstValue, contains('برشلونة'));
      expect(
          rowOf(card, 'المباراة القادمة').secondValue, contains('ريال مدريد'));

      expect(card.conclusion, contains('برشلونة'));
      expect(card.conclusion, contains('بالمجمل'));
      final everything = <String>[
        result.text,
        card.title,
        card.conclusion,
        card.footnote ?? '',
        ...card.rows
            .expand((r) => <String>[r.label, r.firstValue, r.secondValue]),
      ].join(' ').toLowerCase();
      expect(everything, isNot(contains('espn')));
    });

    test('club crest fallback rejects the city page for Barcelona', () async {
      final analysis = AssistantAnalysis(
        resultFor: (_) async => null,
        nextMatchFor: (_) async => null,
        standingsFor: (_) async => <LeagueStandingEntry>[
          entry(1, 'Barcelona', 52, wins: 17, draws: 1, losses: 2, gd: 34),
          entry(2, 'Real Madrid', 49, wins: 16, draws: 1, losses: 3, gd: 28),
        ],
        fetchJson: (uri) async {
          if (uri.host == 'en.wikipedia.org' &&
              (uri.queryParameters['prop'] ?? '').contains('pageimages')) {
            return wikiPageImages(<(String, String, String)>[
              (
                'Barcelona',
                'Capital city of Catalonia, Spain',
                'https://upload.wikimedia.org/barcelona-city.jpg'
              ),
              (
                'FC Barcelona',
                'Professional football club based in Barcelona',
                'https://upload.wikimedia.org/fc-barcelona.png'
              ),
              (
                'Real Madrid CF',
                'Spanish professional football club',
                'https://upload.wikimedia.org/real-madrid-cf.png'
              ),
            ]);
          }
          throw Exception('HTTP 404');
        },
        now: () => DateTime.utc(2026, 12, 21, 9),
      );
      final result = await analysis.analyze('قارن بين ريال مدريد وبرشلونة');
      final card = result!.comparisonCard;
      expect(card, isNotNull);
      expect(card!.firstImageUrl,
          'https://upload.wikimedia.org/real-madrid-cf.png');
      expect(
          card.secondImageUrl, 'https://upload.wikimedia.org/fc-barcelona.png');
    });

    test('missing standings falls back without a misleading card', () async {
      final analysis = AssistantAnalysis(
        resultFor: (_) async => null,
        nextMatchFor: (_) async => null,
        standingsFor: (_) async => const <LeagueStandingEntry>[],
        fetchJson: (uri) async => throw Exception('HTTP 404'),
        now: () => DateTime.utc(2026, 12, 21, 9),
      );
      final result = await analysis.analyze('قارن بين ريال مدريد وبرشلونة');
      expect(result, isNotNull);
      expect(result!.comparisonCard, isNull);
      expect(result.text, contains('ما أريد أختلق'));
    });
  });
}
