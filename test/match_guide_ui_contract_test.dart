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

  test('phone navigation opens Live Broadcast before Match Schedule', () {
    final shell = _read('lib/presentation/phone/phone_shell.dart');
    expect(shell, contains('const LiveBroadcastScreen(isTv: false)'));
    expect(
      shell.indexOf('const LiveBroadcastScreen(isTv: false)'),
      lessThan(shell.indexOf('MatchGuideScreen(isActive: _index == 1)')),
    );

    final strings = _read('lib/core/utils/constants.dart');
    expect(strings, contains("'live_broadcasts':"));
    expect(strings, contains("'match_schedule':"));

    final hub = _read('lib/presentation/broadcast/live_broadcast_screen.dart');
    final aramIndex = hub.indexOf("title: 'قنوات آرام'");
    final openIndex = hub.indexOf("title: 'القنوات المفتوحة'");
    final beinIndex = hub.indexOf("title: 'beIN SPORTS'");
    final vipIndex = hub.indexOf("title: 'VIP2'");
    expect(aramIndex, greaterThanOrEqualTo(0));
    expect(openIndex, greaterThan(aramIndex));
    expect(beinIndex, greaterThan(openIndex));
    expect(vipIndex, greaterThan(beinIndex));
  });

  test('TV navigation opens Live Broadcast before Match Schedule', () {
    final shell = _read('lib/presentation/tv/tv_shell.dart');
    expect(shell, contains('const LiveBroadcastScreen(isTv: true)'));
    expect(
      shell.indexOf('const LiveBroadcastScreen(isTv: true)'),
      lessThan(
        shell.indexOf('MatchGuideScreen(isTv: true, isActive: _index == 1)'),
      ),
    );
  });
}
