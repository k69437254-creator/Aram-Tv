import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String path) => File(path).readAsStringSync();

void main() {
  test('match schedule does not render channel broadcasters or players', () {
    final screen = _read('lib/presentation/matches/match_guide_screen.dart');
    for (final forbidden in [
      'TvEventsChannelMatcher',
      'allChannelsProvider',
      'PhonePlayerScreen',
      'TvPlayerScreen',
      '_buildLibraryNote',
      'القنوات الناقلة',
      'القنوات المتوفرة في مكتبتك',
      'نعمل على توفير قناة',
    ]) {
      expect(screen, isNot(contains(forbidden)), reason: forbidden);
    }
  });

  test(
    'match schedule refreshes every 10 seconds and supports Arabic search',
    () {
      final screen = _read('lib/presentation/matches/match_guide_screen.dart');
      final service = _read('lib/services/sports/tvevents_match_service.dart');
      expect(screen, contains('Timer.periodic(const Duration(seconds: 10)'));
      expect(screen, contains('TvEventsTeamNames.normalizeSearch'));
      expect(screen, contains('textDirection: TextDirection.rtl'));
      expect(screen, contains('جدول المباريات'));
      expect(service, contains("'sport': 'soccer'"));
      expect(service, contains("'date': date"));
      expect(service, isNot(contains("'league': 'Premier League'")));
    },
  );

  test(
    'phone navigation order is Aram Channels, Open Channels, Match Schedule',
    () {
      final shell = _read('lib/presentation/phone/phone_shell.dart');
      expect(
        shell.indexOf('const MajedSportScreen()'),
        lessThan(shell.indexOf('const PhoneHomeScreen()')),
      );
      expect(
        shell.indexOf('const PhoneHomeScreen()'),
        lessThan(shell.indexOf('MatchGuideScreen(isActive: _index == 2)')),
      );
      final strings = _read('lib/core/utils/constants.dart');
      expect(strings, contains("'open_channels':"));
      expect(strings, contains("'match_schedule':"));
    },
  );

  test('TV navigation order matches the first three phone sections', () {
    final shell = _read('lib/presentation/tv/tv_shell.dart');
    expect(
      shell.indexOf('const MajedSportScreen(isTv: true)'),
      lessThan(shell.indexOf('const TvHomeScreen()')),
    );
    expect(
      shell.indexOf('const TvHomeScreen()'),
      lessThan(
        shell.indexOf('MatchGuideScreen(isTv: true, isActive: _index == 2)'),
      ),
    );
  });
}
