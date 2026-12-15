import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String path) => File(path).readAsStringSync();

void main() {
  test('feed summary displays the currently filtered match count', () {
    final screen = _read('lib/presentation/matches/match_guide_screen.dart');
    expect(screen, contains(r"'${visibleCount} مباراة',"));
    expect(screen, isNot(contains('? total : visibleCount')));
  });

  test(
    'match schedule hides broadcasters, provider notes and source footer',
    () {
      final screen = _read('lib/presentation/matches/match_guide_screen.dart');
      for (final forbidden in [
        'TvEventsChannelMatcher',
        'allChannelsProvider',
        'PhonePlayerScreen',
        'TvPlayerScreen',
        'القنوات الناقلة',
        'نحافظ على حد طلبات المصدر',
        'مصدر بيانات المباريات: TVEvents.org',
      ]) {
        expect(screen, isNot(contains(forbidden)), reason: forbidden);
      }
    },
  );

  test(
    'search is above the single date selector and postponed chip is absent',
    () {
      final screen = _read('lib/presentation/matches/match_guide_screen.dart');
      expect(
        screen.indexOf('_searchBar()'),
        lessThan(screen.indexOf('_dateSelector()')),
      );
      expect(screen, contains('calendar_month_rounded'));
      expect(RegExp('calendar_month_rounded').allMatches(screen), hasLength(1));
      expect(screen, isNot(contains("tooltip: 'اختيار التاريخ'")));
      expect(screen, isNot(contains('مؤجلة')));
      expect(screen, isNot(contains("('postponed', 'مؤجلة')")));
      expect(screen, contains('Timer.periodic(const Duration(seconds: 10)'));
      expect(screen, contains('TvEventsTeamNames.normalizeSearch'));
    },
  );

  test('only the seven major domestic leagues are selectable', () {
    final screen = _read('lib/presentation/matches/match_guide_screen.dart');
    final service = _read('lib/services/sports/tvevents_match_service.dart');
    expect(screen, contains('TvEventsCompetitionFilter.majorLeagueOrder'));
    expect(screen, contains('_selectedLeagueKey'));
    expect(screen, contains('_leagueTile('));
    expect(screen, contains('teamLogosFor(match)'));
    expect(service, contains('static const List<String> majorLeagueOrder'));
    expect(service, contains('matchPageUrl'));
    expect(service, contains('scoreText'));
  });

  test(
    'phone navigation order is Aram Channels, Open Channels, beIN SPORTS, Match Schedule',
    () {
      final shell = _read('lib/presentation/phone/phone_shell.dart');
      expect(
        shell.indexOf('const MajedSportScreen()'),
        lessThan(shell.indexOf('const PhoneHomeScreen()')),
      );
      expect(
        shell.indexOf('const PhoneHomeScreen()'),
        lessThan(shell.indexOf('const BeinSportsScreen(isTv: false)')),
      );
      expect(
        shell.indexOf('const BeinSportsScreen(isTv: false)'),
        lessThan(shell.indexOf('MatchGuideScreen(isActive: _index == 3)')),
      );
      final strings = _read('lib/core/utils/constants.dart');
      expect(strings, contains("'open_channels':"));
      expect(strings, contains("'match_schedule':"));
    },
  );

  test('TV navigation order matches the first four phone sections', () {
    final shell = _read('lib/presentation/tv/tv_shell.dart');
    expect(
      shell.indexOf('const MajedSportScreen(isTv: true)'),
      lessThan(shell.indexOf('const TvHomeScreen()')),
    );
    expect(
      shell.indexOf('const TvHomeScreen()'),
      lessThan(shell.indexOf('const BeinSportsScreen(isTv: true)')),
    );
    expect(
      shell.indexOf('const BeinSportsScreen(isTv: true)'),
      lessThan(
        shell.indexOf('MatchGuideScreen(isTv: true, isActive: _index == 3)'),
      ),
    );
  });
}
