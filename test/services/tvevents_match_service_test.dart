import 'package:aram_tv/data/models/models.dart';
import 'package:aram_tv/services/sports/tvevents_match_service.dart';
import 'package:flutter_test/flutter_test.dart';

Channel _channel(String id, String name) => Channel(
  id: id,
  name: name,
  transponderId: 'tp_iptv_internet',
  category: ChannelCategory.sports,
  streamUrl: 'https://example.com/live.m3u8',
);

void main() {
  group('TVEvents legacy channel matcher remains isolated and compatible', () {
    test('matches exact broadcaster aliases present in the library', () {
      final library = [
        _channel('nrt', 'NRT Sport'),
        _channel('bein-xtra', 'beIN SPORTS XTRA'),
        _channel('iraqia', 'Al Iraqia Sport'),
      ];
      final matches = TvEventsChannelMatcher.availableChannelsFor([
        'NRT Sport (Irq)',
        'beIN SPORTS XTRA (Usa)',
        'beIN Sports 1 (Hkg)',
        'Unknown Broadcaster (Irq)',
        'Al Iraqia Sport (Irq)',
      ], library);
      expect(matches.map((channel) => channel.id).toList(), [
        'nrt',
        'bein-xtra',
        'iraqia',
      ]);
    });

    test('matches known regional labels and quality suffixes', () {
      final library = [
        _channel('sky-pl', 'Sky Sports PL HD UK'),
        _channel('bein-one', 'beIN SPORTS 1 FHD [MENA]'),
      ];
      final matches = TvEventsChannelMatcher.availableChannelsFor([
        'Sky Sports Premier League (Gbr)',
        'beIN SPORTS 1 (Mena)',
      ], library);
      expect(matches.map((channel) => channel.id).toSet(), {
        'sky-pl',
        'bein-one',
      });
    });

    test('rejects web pages and malformed stream URLs', () {
      final library = [
        _channel('page', 'Channel Page')
          ..streamUrl = 'https://stream.example.org/pages/player.html',
        _channel('bad', 'Broken URL')..streamUrl = 'not-a-url',
        _channel('good', 'Good Stream'),
      ];
      final matches = TvEventsChannelMatcher.availableChannelsFor([
        'Channel Page',
        'Broken URL',
        'Good Stream',
      ], library);
      expect(matches.map((channel) => channel.id).toList(), ['good']);
    });

    test('does not fuzzy-match a different numbered channel', () {
      final library = [_channel('bein-xtra', 'beIN SPORTS XTRA')];
      final matches = TvEventsChannelMatcher.availableChannelsFor([
        'beIN Sports 1 (Hkg)',
      ], library);
      expect(matches, isEmpty);
    });
  });

  TvEventsMatch fixture(
    String league, {
    String home = 'Arsenal',
    String away = 'Liverpool',
  }) => TvEventsMatch.fromJson({
    'home_team': home,
    'away_team': away,
    'league': league,
    'kickoff_utc': '2026-12-11T19:45:00Z',
    'tv_channels': <String>[],
  });

  test('accepts the seven selected major domestic soccer leagues only', () {
    const expected = <String, String>{
      'English Premier League': 'premierleague',
      'LaLiga EA Sports': 'laliga',
      'Italian Serie A': 'seriea',
      'German Bundesliga': 'bundesliga',
      'French Ligue 1': 'ligue1',
      'Portuguese Primeira Liga': 'primeiraliga',
      'Dutch Eredivisie': 'eredivisie',
    };
    for (final entry in expected.entries) {
      final match = fixture(entry.key);
      expect(
        TvEventsCompetitionFilter.isRelevant(match),
        isTrue,
        reason: entry.key,
      );
      expect(TvEventsCompetitionFilter.majorLeagueKey(entry.key), entry.value);
    }

    for (final league in [
      'UEFA Champions League',
      'UEFA Europa League',
      'Qatar Stars League',
      'EFL Championship',
      'Ligue 2',
      'Serie B',
      'Major League Soccer',
      'J1 League',
      'Unknown Cup',
    ]) {
      expect(
        TvEventsCompetitionFilter.majorLeagueKey(league),
        isNull,
        reason: league,
      );
      expect(
        TvEventsCompetitionFilter.isRelevant(fixture(league)),
        isFalse,
        reason: league,
      );
    }

    expect(
      () => fixture('English Premier League', home: '', away: 'Liverpool'),
      throwsA(isA<FormatException>()),
    );
  });

  test('rejects secondary competitions instead of folding them into top leagues', () {
    for (final league in [
      'Premier League Cup',
      'Premier League International Cup',
      'Premier League 2 U21',
      'LaLiga Youth',
      'Ligue 1 Reserve',
      'Serie A Primavera',
      'Bundesliga Academy',
      'Primeira Liga 2',
      'Eredivisie Women',
    ]) {
      expect(
        TvEventsCompetitionFilter.majorLeagueKey(league),
        isNull,
        reason: league,
      );
    }

    expect(
      TvEventsCompetitionFilter.majorLeagueKey('LaLiga EA Sports 2026/27'),
      'laliga',
    );
    expect(
      TvEventsCompetitionFilter.majorLeagueKey("Ligue 1 McDonald's"),
      'ligue1',
    );
    expect(
      TvEventsCompetitionFilter.majorLeagueKey('VriendenLoterij Eredivisie'),
      'eredivisie',
    );
  });

  test('maps major leagues to distinct Arabic competition sections', () {
    expect(
      TvEventsCompetitionFilter.arabicLabel('Premier League'),
      'الدوري الإنجليزي الممتاز',
    );
    expect(TvEventsCompetitionFilter.arabicLabel('LaLiga'), 'الدوري الإسباني');
    expect(TvEventsCompetitionFilter.arabicLabel('Serie A'), 'الدوري الإيطالي');
    expect(TvEventsCompetitionFilter.arabicLabel('Ligue 1'), 'الدوري الفرنسي');
    expect(
      TvEventsCompetitionFilter.arabicLabel('Bundesliga'),
      'الدوري الألماني',
    );
    expect(
      TvEventsCompetitionFilter.arabicLabel('UEFA Champions League'),
      'دوري أبطال أوروبا',
    );
    expect(
      TvEventsCompetitionFilter.arabicLabel('Saudi Pro League'),
      'دوري روشن السعودي',
    );
    expect(
      TvEventsCompetitionFilter.arabicLabel('LaLiga EA Sports'),
      'الدوري الإسباني',
    );
    expect(
      TvEventsCompetitionFilter.arabicLabel("Ligue 1 McDonald's"),
      'الدوري الفرنسي',
    );
  });

  test('provides Arabic names for known clubs and a safe Arabic fallback', () {
    expect(TvEventsTeamNames.arabicName('Real Madrid'), 'ريال مدريد');
    expect(TvEventsTeamNames.arabicName('Barcelona'), 'برشلونة');
    expect(TvEventsTeamNames.arabicName('Manchester City'), 'مانشستر سيتي');
    expect(
      TvEventsTeamNames.arabicName('Paris Saint-Germain'),
      'باريس سان جيرمان',
    );
    expect(
      RegExp(r'[\u0600-\u06FF]')
          .hasMatch(TvEventsTeamNames.arabicName('An Unknown Club')),
      isTrue,
    );
  });

  test(
    'Arabic search normalization ignores common Arabic spelling differences',
    () {
      expect(
        TvEventsTeamNames.normalizeSearch('ريال مدريد'),
        TvEventsTeamNames.normalizeSearch(
          TvEventsTeamNames.arabicName('Real Madrid'),
        ),
      );
      expect(
        TvEventsTeamNames.normalizeSearch('إشبيلية'),
        TvEventsTeamNames.normalizeSearch('اشبيليه'),
      );
      expect(
        TvEventsTeamNames.normalizeSearch('Brighton & Hove Albion'),
        TvEventsTeamNames.normalizeSearch('Brighton and Hove Albion'),
      );
    },
  );

  test('parses stable match identity, UTC time and deduplicated broadcaster payload', () {
    final match = TvEventsMatch.fromJson({
      'id': 42,
      'home_team': 'Real Madrid',
      'away_team': 'Barcelona',
      'league': 'LaLiga',
      'kickoff_utc': '2026-12-11T19:45:00Z',
      'tv_channels': ['NRT Sport', 'NRT Sport'],
      'country': 'Spain',
      'match_url':
          'https://tvevents.org/Soccer.php/Real-Madrid---Barcelona/42/',
      'score': {'final': '2:1', 'live': null},
    });
    expect(match.id, '42');
    expect(match.kickoffUtc.isUtc, isTrue);
    expect(match.tvChannels, ['NRT Sport']);
    expect(match.country, 'Spain');
    expect(match.matchPageUrl, contains('/Soccer.php/'));
    expect(match.scoreText, '2:1');
  });
}
