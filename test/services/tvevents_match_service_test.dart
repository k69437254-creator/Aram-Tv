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

    test('normalizes broadcast quality and singular/plural sport aliases', () {
      final library = [
        _channel('iraqia', 'Al Iraqia Sport HD'),
        _channel('nrt', 'NRT Sport'),
      ];
      final matches = TvEventsChannelMatcher.availableChannelsFor([
        'Al Iraqia Sports (Irq)',
        'NRT Sports HD (Irq)',
      ], library);
      expect(matches.map((channel) => channel.id).toSet(), {'iraqia', 'nrt'});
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

  test('filters relevant competitions and displays team names in Arabic', () {
    TvEventsMatch fixture(String league) => TvEventsMatch.fromJson({
      'home_team': 'Real Madrid',
      'away_team': 'Arsenal',
      'league': league,
      'kickoff_utc': '2026-12-11T19:45:00Z',
      'tv_channels': <String>[],
    });

    expect(TvEventsCompetitionFilter.isRelevant(fixture('LaLiga')), isTrue);
    expect(
      TvEventsCompetitionFilter.isRelevant(fixture('Premier League')),
      isTrue,
    );
    expect(
      TvEventsCompetitionFilter.isRelevant(fixture('UEFA Champions League')),
      isTrue,
    );
    expect(TvEventsCompetitionFilter.isRelevant(fixture('Serie A')), isFalse);
    expect(TvEventsTeamNames.arabicName('Real Madrid'), 'ريال مدريد');
    expect(TvEventsTeamNames.arabicName('Arsenal'), 'أرسنال');
    expect(
      RegExp(r'[A-Za-z]')
          .hasMatch(TvEventsTeamNames.arabicName('Unknown FC Town')),
      isFalse,
    );
    expect(
      TvEventsTeamNames.normalizeSearch('ريال مدريد'),
      TvEventsTeamNames.normalizeSearch(
        TvEventsTeamNames.arabicName('Real Madrid'),
      ),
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
