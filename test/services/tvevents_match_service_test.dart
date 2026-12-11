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

    test('does not fuzzy-match a different channel name', () {
      final library = [_channel('bein-xtra', 'beIN SPORTS XTRA')];
      final matches = TvEventsChannelMatcher.availableChannelsFor([
        'beIN Sports 1 (Hkg)',
      ], library);
      expect(matches, isEmpty);
    });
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
