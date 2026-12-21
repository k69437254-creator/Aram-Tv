import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:aram_tv/services/sports/match_notifications_service.dart';

MatchSnapshot _match({
  String state = 'pre',
  String statusName = 'STATUS_SCHEDULED',
  String statusDetail = '',
  int period = 0,
  String clock = '',
  int? homeScore,
  int? awayScore,
  List<MatchGoalDetail> goals = const <MatchGoalDetail>[],
}) =>
    MatchSnapshot(
      id: '704843',
      leagueKey: 'laliga',
      homeTeam: 'Barcelona',
      awayTeam: 'Sevilla',
      kickoffUtc: DateTime.utc(2026, 12, 21, 20),
      state: state,
      statusName: statusName,
      statusDetail: statusDetail,
      period: period,
      clockLabel: clock,
      homeTeamId: '83',
      awayTeamId: '243',
      homeScore: homeScore,
      awayScore: awayScore,
      goals: goals,
    );

MatchDetectionResult _detect(
  Map<String, MatchSnapshot> previous,
  List<MatchSnapshot> current,
  Set<String> seen,
) =>
    detectMatchEvents(
      previous: previous,
      current: current,
      seenKeys: seen,
      now: DateTime.utc(2026, 12, 21, 21),
    );

void main() {
  group('match event detection', () {
    test('kickoff, goal with scorer/minute, halftime, fulltime in order', () {
      final scheduled = _match();
      var result = _detect({}, [scheduled], {});
      expect(result.events, isEmpty);

      final live = _match(
        state: 'in',
        statusName: 'STATUS_FIRST_HALF',
        period: 1,
        clock: "2'",
        homeScore: 0,
        awayScore: 0,
      );
      result = _detect(result.snapshots, [live], result.seenKeys);
      expect(result.events.map((e) => e.kind), [MatchEventKind.kickoff]);
      var text = formatMatchNotification(result.events.single);
      expect(text.title, '✦ انطلاق المباراة: برشلونة ضد إشبيلية');
      expect(text.body, contains('الدوري الإسباني'));

      final goal = _match(
        state: 'in',
        statusName: 'STATUS_FIRST_HALF',
        period: 1,
        clock: "24'",
        homeScore: 1,
        awayScore: 0,
        goals: const [
          MatchGoalDetail(
            teamId: '83',
            scorer: 'Lamine Yamal',
            minuteLabel: "23'",
            minuteValue: 1380,
          ),
        ],
      );
      result = _detect(result.snapshots, [goal], result.seenKeys);
      expect(result.events.map((e) => e.kind), [MatchEventKind.goal]);
      text = formatMatchNotification(result.events.single);
      expect(text.title, contains('برشلونة'));
      expect(text.title, contains('إشبيلية'));
      expect(text.body, contains('لامين يامال'));
      expect(text.body, contains('الدقيقة 23'));
      expect(text.body, contains('ضد إشبيلية'));
      expect(text.body, contains('برشلونة 1 - 0 إشبيلية'));

      // Same poll again: no duplicate goal.
      final repeat = _detect(result.snapshots, [goal], result.seenKeys);
      expect(repeat.events, isEmpty);

      final halftime = _match(
        state: 'in',
        statusName: 'STATUS_HALFTIME',
        statusDetail: 'Halftime',
        period: 1,
        clock: "45'",
        homeScore: 1,
        awayScore: 0,
        goals: goal.goals,
      );
      result = _detect(result.snapshots, [halftime], result.seenKeys);
      expect(result.events.map((e) => e.kind), [MatchEventKind.halftime]);
      text = formatMatchNotification(result.events.single);
      expect(text.title, '✦ نهاية الشوط الأول: برشلونة ضد إشبيلية');
      expect(text.body, contains('برشلونة 1 - 0 إشبيلية'));

      final secondHalf = _match(
        state: 'in',
        statusName: 'STATUS_SECOND_HALF',
        period: 2,
        clock: "46'",
        homeScore: 1,
        awayScore: 0,
        goals: goal.goals,
      );
      result = _detect(result.snapshots, [secondHalf], result.seenKeys);
      expect(result.events, isEmpty);

      final fulltime = _match(
        state: 'post',
        statusName: 'STATUS_FULL_TIME',
        statusDetail: 'FT',
        period: 2,
        clock: "90'",
        homeScore: 1,
        awayScore: 0,
        goals: goal.goals,
      );
      result = _detect(result.snapshots, [fulltime], result.seenKeys);
      expect(result.events.map((e) => e.kind), [MatchEventKind.fulltime]);
      text = formatMatchNotification(result.events.single);
      expect(text.title, '✦ صافرة النهاية: برشلونة ضد إشبيلية');
      expect(text.body, contains('النتيجة النهائية: برشلونة 1 - 0 إشبيلية'));

      // Finished match re-polled: nothing repeats.
      final again = _detect(result.snapshots, [fulltime], result.seenKeys);
      expect(again.events, isEmpty);
    });

    test('first sight mid-match seeds silently, next goal still notifies', () {
      final midMatch = _match(
        state: 'in',
        statusName: 'STATUS_SECOND_HALF',
        period: 2,
        clock: "67'",
        homeScore: 2,
        awayScore: 1,
        goals: const [
          MatchGoalDetail(
              teamId: '83',
              scorer: 'Robert Lewandowski',
              minuteLabel: "10'",
              minuteValue: 600),
          MatchGoalDetail(
              teamId: '243',
              scorer: 'Isaac Romero',
              minuteLabel: "30'",
              minuteValue: 1800),
          MatchGoalDetail(
              teamId: '83',
              scorer: 'Raphinha',
              minuteLabel: "55'",
              minuteValue: 3300),
        ],
      );
      var result = _detect({}, [midMatch], {});
      expect(result.events, isEmpty);

      final another = _match(
        state: 'in',
        statusName: 'STATUS_SECOND_HALF',
        period: 2,
        clock: "70'",
        homeScore: 2,
        awayScore: 2,
        goals: [
          ...midMatch.goals,
          const MatchGoalDetail(
              teamId: '243',
              scorer: 'Isaac Romero',
              minuteLabel: "69'",
              minuteValue: 4140),
        ],
      );
      result = _detect(result.snapshots, [another], result.seenKeys);
      expect(result.events.map((e) => e.kind), [MatchEventKind.goal]);
      final text = formatMatchNotification(result.events.single);
      expect(text.body, contains('لصالح إشبيلية ضد برشلونة'));
      expect(text.body, contains('الدقيقة 69'));
      expect(text.body, contains('برشلونة 2 - 2 إشبيلية'));
    });

    test('first sight just after kickoff notifies the start', () {
      final justStarted = _match(
        state: 'in',
        statusName: 'STATUS_FIRST_HALF',
        period: 1,
        clock: "1'",
        homeScore: 0,
        awayScore: 0,
      );
      final result = _detect({}, [justStarted], {});
      expect(result.events.map((e) => e.kind), [MatchEventKind.kickoff]);
    });

    test('two goals between polls emit two events with running score', () {
      final before = _match(
        state: 'in',
        period: 1,
        clock: "20'",
        homeScore: 0,
        awayScore: 0,
      );
      var result = _detect({}, [before], {});
      // Seeded first sight at 20' is silent; goals after it notify.
      expect(result.events, isEmpty);
      final after = _match(
        state: 'in',
        period: 1,
        clock: "35'",
        homeScore: 1,
        awayScore: 1,
        goals: const [
          MatchGoalDetail(
              teamId: '83',
              scorer: 'Lamine Yamal',
              minuteLabel: "23'",
              minuteValue: 1380),
          MatchGoalDetail(
              teamId: '243',
              scorer: 'Isaac Romero',
              minuteLabel: "31'",
              minuteValue: 1860),
        ],
      );
      result = _detect(result.snapshots, [after], result.seenKeys);
      expect(result.events.length, 2);
      expect(result.events[0].homeScore, 1);
      expect(result.events[0].awayScore, 0);
      expect(result.events[1].homeScore, 1);
      expect(result.events[1].awayScore, 1);
      expect(result.events[0].dedupeKey, isNot(result.events[1].dedupeKey));
    });

    test('goal without scorer detail still notifies both teams', () {
      final before = _match(
          state: 'in', period: 2, clock: "80'", homeScore: 0, awayScore: 0);
      var result = _detect({}, [before], {});
      final after = _match(
          state: 'in', period: 2, clock: "82'", homeScore: 1, awayScore: 0);
      result = _detect(result.snapshots, [after], result.seenKeys);
      expect(result.events.single.kind, MatchEventKind.goal);
      final text = formatMatchNotification(result.events.single);
      expect(text.body, contains('هدف لصالح برشلونة ضد إشبيلية'));
    });

    test('postponed match emits nothing', () {
      final scheduled = _match();
      var result = _detect({}, [scheduled], {});
      final postponed = _match(state: 'pre', statusName: 'STATUS_POSTPONED');
      result = _detect(result.snapshots, [postponed], result.seenKeys);
      expect(result.events, isEmpty);
    });

    test('seen keys alone prevent repeats after state loss', () {
      // Snapshots lost (e.g. storage cleared) but seen keys kept:
      // a finished match first sight is seeded, never re-notified.
      final finished = _match(
        state: 'post',
        statusName: 'STATUS_FULL_TIME',
        period: 2,
        homeScore: 3,
        awayScore: 1,
      );
      final result = _detect({}, [finished], {'laliga:704843:fulltime'});
      expect(result.events, isEmpty);
      expect(result.seenKeys, contains('laliga:704843:kickoff'));
    });
  });

  group('notification wording', () {
    test('both teams in every kind and the source is never named', () {
      for (final kind in MatchEventKind.values) {
        final event = MatchEvent(
          kind: kind,
          match: _match(state: 'in', homeScore: 1, awayScore: 0),
          dedupeKey: 'x',
          scorer: 'Lamine Yamal',
          minuteLabel: "23'",
          scoringTeamIsHome: true,
          homeScore: 1,
          awayScore: 0,
        );
        final text = formatMatchNotification(event);
        expect(text.title, contains('برشلونة'), reason: '$kind title');
        expect(text.title, contains('إشبيلية'), reason: '$kind title');
        expect(
            '${text.title} ${text.body}'.toUpperCase(), isNot(contains('ESPN')),
            reason: '$kind must hide the results source');
      }
    });

    test('arabic names from the app dictionary and extras', () {
      expect(arabicTeamName('Barcelona'), 'برشلونة');
      expect(arabicTeamName('Sevilla'), 'إشبيلية');
      expect(arabicTeamName('Real Madrid'), 'ريال مدريد');
      expect(arabicTeamName('Newcastle United'), 'نيوكاسل يونايتد');
      expect(arabicTeamName('Al-Hilal'), 'الهلال');
      expect(arabicPlayerName('Kylian Mbappé'), 'كيليان مبابي');
      expect(arabicPlayerName('Unknown Player'), 'Unknown Player');
    });
  });

  group('scoreboard parsing and polling cadence', () {
    test('parses competitors, status and scoring details', () {
      final body = jsonEncode(<String, dynamic>{
        'events': [
          {
            'id': '704843',
            'date': '2026-12-21T20:00Z',
            'competitions': [
              {
                'status': {
                  'displayClock': "24'",
                  'period': 1,
                  'type': {
                    'state': 'in',
                    'name': 'STATUS_FIRST_HALF',
                    'detail': '1st Half',
                  },
                },
                'competitors': [
                  {
                    'homeAway': 'home',
                    'score': '1',
                    'team': {'id': '83', 'displayName': 'Barcelona'},
                  },
                  {
                    'homeAway': 'away',
                    'score': '0',
                    'team': {'id': '243', 'displayName': 'Sevilla'},
                  },
                ],
                'details': [
                  {
                    'scoringPlay': true,
                    'clock': {'value': 1380, 'displayValue': "23'"},
                    'team': {'id': '83'},
                    'athletesInvolved': [
                      {'displayName': 'Lamine Yamal'}
                    ],
                  },
                  {
                    'scoringPlay': false,
                    'clock': {'value': 600, 'displayValue': "10'"},
                    'team': {'id': '243'},
                    'athletesInvolved': [
                      {'displayName': 'Someone Else'}
                    ],
                  },
                ],
              }
            ],
          }
        ],
      });
      final matches = parseMatchScoreboard(body, 'laliga');
      expect(matches.length, 1);
      final match = matches.single;
      expect(match.homeTeam, 'Barcelona');
      expect(match.awayTeam, 'Sevilla');
      expect(match.isLive, isTrue);
      expect(match.homeScore, 1);
      expect(match.goals.length, 1);
      expect(match.goals.single.scorer, 'Lamine Yamal');
      expect(match.goals.single.minuteLabel, "23'");
    });

    test('fast only while live or near kickoff', () {
      final now = DateTime.utc(2026, 12, 21, 19);
      MatchSnapshot at(DateTime kickoff, String state) => MatchSnapshot(
            id: '1',
            leagueKey: 'laliga',
            homeTeam: 'Barcelona',
            awayTeam: 'Sevilla',
            kickoffUtc: kickoff,
            state: state,
          );
      expect(nextMatchPollDelay([at(now, 'in')], now),
          const Duration(seconds: 20));
      expect(
          nextMatchPollDelay(
              [at(now.add(const Duration(minutes: 5)), 'pre')], now),
          const Duration(seconds: 30));
      expect(
          nextMatchPollDelay(
              [at(now.add(const Duration(minutes: 40)), 'pre')], now),
          const Duration(minutes: 2));
      expect(
          nextMatchPollDelay(
              [at(now.add(const Duration(hours: 6)), 'pre')], now),
          const Duration(minutes: 10));
      expect(nextMatchPollDelay(const [], now), const Duration(minutes: 10));
    });

    test('league codes match the existing standings service', () {
      expect(matchLeagueCodesMatchStandingsService(), isTrue);
    });
  });

  group('preferences filter', () {
    test('enabled, league and favourite-team filtering', () {
      final match = _match();
      expect(const MatchNotificationPrefs().accepts(match), isTrue);
      expect(
          const MatchNotificationPrefs(enabled: false).accepts(match), isFalse);
      expect(
          const MatchNotificationPrefs(leagueKeys: {'premierleague'})
              .accepts(match),
          isFalse);
      expect(
          const MatchNotificationPrefs(teamKeys: {'barcelona'}).accepts(match),
          isTrue);
      expect(
          const MatchNotificationPrefs(teamKeys: {'real madrid'})
              .accepts(match),
          isFalse);
    });

    test('prefs json round trip keeps choices', () {
      const prefs = MatchNotificationPrefs(
        enabled: false,
        leagueKeys: {'laliga', 'seriea'},
        teamKeys: {'barcelona'},
      );
      final restored = MatchNotificationPrefs.fromJson(prefs.toJson());
      expect(restored.enabled, isFalse);
      expect(restored.leagueKeys, {'laliga', 'seriea'});
      expect(restored.teamKeys, {'barcelona'});
    });
  });
}
