import 'dart:convert';
import 'dart:io';

import 'package:aram_tv/services/sports/league_standings_service.dart';
import 'package:aram_tv/services/sports/tvevents_match_service.dart';
import 'package:flutter_test/flutter_test.dart';

String _read(String path) => File(path).readAsStringSync();

void main() {
  test('parses ESPN standings entries with stats and logos', () {
    final body = jsonEncode(<String, dynamic>{
      'children': <dynamic>[
        <String, dynamic>{
          'standings': <String, dynamic>{
            'entries': <dynamic>[
              <String, dynamic>{
                'team': <String, dynamic>{
                  'displayName': 'Arsenal',
                  'logos': <dynamic>[
                    <String, dynamic>{
                      'href':
                          'https://a.espncdn.com/i/teamlogos/soccer/500/359.png',
                    },
                  ],
                },
                'stats': <dynamic>[
                  {'name': 'gamesPlayed', 'value': 15.0},
                  {'name': 'wins', 'value': 10.0},
                  {'name': 'ties', 'value': 4.0},
                  {'name': 'losses', 'value': 1.0},
                  {'name': 'pointDifferential', 'value': 13.0},
                  {'name': 'points', 'value': 34.0},
                  {'name': 'rank', 'value': 1.0},
                ],
              },
              <String, dynamic>{
                'team': <String, dynamic>{'displayName': 'Chelsea'},
                'stats': <dynamic>[
                  {'name': 'gamesPlayed', 'displayValue': '15'},
                  {'name': 'wins', 'displayValue': '8'},
                  {'name': 'ties', 'displayValue': '3'},
                  {'name': 'losses', 'displayValue': '4'},
                  {'name': 'pointDifferential', 'displayValue': '+9'},
                  {'name': 'points', 'displayValue': '27'},
                  {'name': 'rank', 'displayValue': '2'},
                ],
              },
            ],
          },
        },
      ],
    });

    final entries = LeagueStandingsService.parseEspnJson(body);
    expect(entries, hasLength(2));
    expect(entries.first.teamName, 'Arsenal');
    expect(entries.first.rank, 1);
    expect(entries.first.played, 15);
    expect(entries.first.wins, 10);
    expect(entries.first.draws, 4);
    expect(entries.first.losses, 1);
    expect(entries.first.goalDifference, 13);
    expect(entries.first.points, 34);
    expect(entries.first.logoUrl, contains('359.png'));
    expect(entries[1].goalDifference, 9);
    expect(entries[1].logoUrl, isNull);
  });

  test('parses Iraq standings table (# Team Pts P W D L GD)', () {
    const html = '''
<html><body><table class="tbl">
<tr><th>#</th><th>Team</th><th>Pts</th><th>P</th><th>W</th><th>D</th><th>L</th><th>GD</th></tr>
<tr><td>1</td><td>Al-Karma</td><td>36</td><td>17</td><td>11</td><td>3</td><td>3</td><td>13</td></tr>
<tr><td>2</td><td>Al Zawra'a</td><td>33</td><td>17</td><td>10</td><td>3</td><td>4</td><td>12</td></tr>
<tr><td>20</td><td>Al Hudod</td><td>5</td><td>17</td><td>1</td><td>2</td><td>14</td><td>-21</td></tr>
</table></body></html>''';

    final entries = LeagueStandingsService.parseIraqHtml(html);
    expect(entries, hasLength(3));
    expect(entries.first.teamName, 'Al-Karma');
    expect(entries.first.points, 36);
    expect(entries.first.played, 17);
    expect(entries.first.wins, 11);
    expect(entries.first.draws, 3);
    expect(entries.first.losses, 3);
    expect(entries.first.goalDifference, 13);
    expect(entries.last.rank, 20);
    expect(entries.last.goalDifference, -21);
  });

  test('Roshn and Iraqi leagues are selectable, Qatar Stars is not Iraq', () {
    expect(
      TvEventsCompetitionFilter.majorLeagueOrder,
      containsAll(<String>['roshnleague', 'iraqleague']),
    );
    expect(TvEventsCompetitionFilter.majorLeagueOrder, hasLength(9));
    expect(
      TvEventsCompetitionFilter.majorLeagueKey('Saudi Pro League'),
      'roshnleague',
    );
    expect(
      TvEventsCompetitionFilter.majorLeagueKey('Roshn Saudi League'),
      'roshnleague',
    );
    expect(
      TvEventsCompetitionFilter.majorLeagueKey('Iraq Stars League'),
      'iraqleague',
    );
    expect(
      TvEventsCompetitionFilter.majorLeagueKey('Iraqi Premier League'),
      'iraqleague',
    );
    expect(
      TvEventsCompetitionFilter.majorLeagueKey('Qatar Stars League'),
      isNull,
    );
    expect(
      TvEventsCompetitionFilter.majorLeagueLabels['roshnleague'],
      'دوري روشن السعودي',
    );
    expect(
      TvEventsCompetitionFilter.majorLeagueLabels['iraqleague'],
      'الدوري العراقي',
    );
    expect(LeagueStandingsService.espnCodes['roshnleague'], 'ksa.1');
    expect(LeagueStandingsService.espnCodes, hasLength(8));
  });

  test('screen is white on translucent black with automatic league table', () {
    final screen = _read('lib/presentation/matches/match_guide_screen.dart');
    // White text on translucent black cards, no dominant gold.
    expect(screen, contains('Colors.black.withOpacity(0.55)'));
    expect(screen, contains('static const Color _text = Colors.white'));
    expect(screen, isNot(contains('GoldenBackground')));
    expect(screen, isNot(contains('golden_design')));
    // League selector above the table opens the leagues sheet.
    expect(screen, contains('اختيار الدوري'));
    expect(screen, contains('_leagueSelectorButton()'));
    expect(screen, contains('_openLeaguePicker()'));
    expect(screen, contains('showModalBottomSheet'));
    expect(
      screen.indexOf('_leagueSelectorButton()'),
      lessThan(screen.indexOf('_standingsTable()')),
    );
    // Automatic default league table on open.
    expect(screen, contains('_defaultLeagueKey(loaded)'));
    expect(screen, contains('_userPickedLeague'));
    expect(screen, contains('ترتيب '));
    expect(screen, contains('مباريات ونتائج اليوم'));
    // Standings columns.
    for (final label in ['الفريق', 'لعب', 'فاز', 'تعادل', 'خسر', 'نقاط']) {
      expect(screen, contains(label), reason: label);
    }
    // Search/date/filters/auto-refresh/logos preserved.
    expect(screen, contains('_searchBar()'));
    expect(screen, contains('_dateSelector()'));
    expect(screen, contains('Timer.periodic(const Duration(seconds: 10)'));
    expect(screen, contains('teamLogosFor(match)'));
    for (final label in ['الكل', 'مباشرة', 'قادمة', 'انتهت']) {
      expect(screen, contains(label), reason: label);
    }
  });
}
