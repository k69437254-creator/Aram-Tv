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

  test('only the nine major domestic leagues are selectable', () {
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

  test('phone navigation is Sports, Cinema, Assistant; schedule inside Sports',
      () {
    final shell = _read('lib/presentation/phone/phone_shell.dart');
    expect(shell, contains('SportsHubScreen(isTv: false'));
    expect(
      shell.indexOf("labelKey: 'sports'"),
      lessThan(shell.indexOf("labelKey: 'cinema'")),
    );
    expect(
      shell.indexOf("labelKey: 'cinema'"),
      lessThan(shell.indexOf("labelKey: 'assistant'")),
    );
    final sportsHub =
        _read('lib/presentation/sports/sports_hub_screen.dart');
    expect(sportsHub, contains('LiveBroadcastScreen(isTv: widget.isTv)'));
    expect(
      sportsHub.indexOf('LiveBroadcastScreen'),
      lessThan(sportsHub.indexOf('MatchGuideScreen')),
    );
    expect(
      sportsHub.indexOf('MatchGuideScreen'),
      lessThan(sportsHub.indexOf('FootballNewsScreen')),
    );

    final strings = _read('lib/core/utils/constants.dart');
    expect(strings, contains("'sports':"));
    expect(strings, contains("'assistant':"));

    final hub = _read('lib/presentation/broadcast/live_broadcast_screen.dart');
    final beinIndex = hub.indexOf("title: 'beIN SPORTS'");
    final vip3Index = hub.indexOf("title: 'VIP3'");
    final openIndex = hub.indexOf("title: 'القنوات المفتوحة'");
    final aramIndex = hub.indexOf("title: 'قنوات آرام'");
    final vipIndex = hub.indexOf("title: 'VIP2'");
    expect(beinIndex, greaterThanOrEqualTo(0));
    expect(vip3Index, greaterThan(beinIndex));
    expect(openIndex, greaterThan(vip3Index));
    expect(aramIndex, greaterThan(openIndex));
    expect(vipIndex, greaterThan(aramIndex));
  });

  test('TV navigation is Sports, Cinema, Assistant', () {
    final shell = _read('lib/presentation/tv/tv_shell.dart');
    expect(shell, contains('SportsHubScreen(isTv: true'));
    expect(
      shell.indexOf("label: 'رياضة'"),
      lessThan(shell.indexOf("label: 'سينما'")),
    );
    expect(
      shell.indexOf("label: 'سينما'"),
      lessThan(shell.indexOf("label: 'المساعد'")),
    );
  });
}
