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
  group('TVEvents channel matching', () {
    test('shows only channels present in the local library', () {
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

    test('matches regional labels and playlist quality suffixes safely', () {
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

  test('accepts only the English Premier League first team', () {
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

    expect(
      TvEventsCompetitionFilter.isRelevant(fixture('Premier League')),
      isTrue,
    );
    expect(
      TvEventsCompetitionFilter.isRelevant(fixture('English Premier League')),
      isTrue,
    );
    expect(
      TvEventsCompetitionFilter.isRelevant(fixture('Premier League 2')),
      isFalse,
    );
    expect(
      TvEventsCompetitionFilter.isRelevant(fixture('U21 Premier League')),
      isFalse,
    );
    expect(
      TvEventsCompetitionFilter.isRelevant(fixture('Championship')),
      isFalse,
    );
    expect(
      TvEventsCompetitionFilter.isRelevant(
        fixture('Premier League', home: 'Duhok', away: 'Naft Maysan'),
      ),
      isFalse,
    );

    expect(TvEventsTeamNames.arabicName('Real Madrid'), 'ريال مدريد');
    expect(TvEventsTeamNames.arabicName('Coventry City'), 'كوفنتري سيتي');
    expect(TvEventsTeamNames.arabicName('An Unknown Club'), 'An Unknown Club');
    expect(
      TvEventsTeamNames.normalizeSearch('ريال مدريد'),
      TvEventsTeamNames.normalizeSearch(
        TvEventsTeamNames.arabicName('Real Madrid'),
      ),
    );
    expect(
      TvEventsTeamNames.normalizeSearch('Brighton & Hove Albion'),
      TvEventsTeamNames.normalizeSearch('Brighton and Hove Albion'),
    );
  });

  test('parses the documented match fields', () {
    final match = TvEventsMatch.fromJson({
      'id': 42,
      'home_team': 'Real Madrid',
      'away_team': 'Barcelona',
      'league': 'LaLiga',
      'kickoff_utc': '2026-12-11T19:45:00Z',
      'status': 'prematch',
      'tv_channels': ['NRT Sport', 'NRT Sport'],
    });

    expect(match.id, '42');
    expect(match.homeTeam, 'Real Madrid');
    expect(match.awayTeam, 'Barcelona');
    expect(match.kickoffUtc.isUtc, isTrue);
    expect(match.tvChannels, ['NRT Sport']);
  });
}
