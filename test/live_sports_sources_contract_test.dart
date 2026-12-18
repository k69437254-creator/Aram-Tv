import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'live broadcast hub exposes the new sports sources as separate sections',
    () {
      final hub = File('lib/presentation/broadcast/live_broadcast_screen.dart')
          .readAsStringSync();

      expect(hub, contains("import 'syria_live_screen.dart';"));
      expect(hub, contains("import 'tv_garden_sports_screen.dart';"));
      expect(hub, contains('_BroadcastDestination.syriaLive'));
      expect(hub, contains('_BroadcastDestination.arabSports'));
      expect(hub, contains('_BroadcastDestination.worldSports'));
      expect(hub, contains("title: 'مباريات سوريا لايف'"));
      expect(hub, contains("title: 'قنوات رياضية عربية'"));
      expect(hub, contains("title: 'قنوات رياضية عالمية'"));
      expect(hub, contains('SyriaLiveScreen(isTv: widget.isTv)'));
      expect(
        hub,
        contains('TvGardenSportsScreen(isTv: widget.isTv, arabicOnly: true)'),
      );
      expect(
        hub,
        contains('TvGardenSportsScreen(isTv: widget.isTv, arabicOnly: false)'),
      );

      // Keep the existing four sections and their order stable.
      final aram = hub.indexOf("title: 'قنوات آرام'");
      final open = hub.indexOf("title: 'القنوات المفتوحة'");
      final bein = hub.indexOf("title: 'beIN SPORTS'");
      final vip = hub.indexOf("title: 'VIP'");
      final syria = hub.indexOf("title: 'مباريات سوريا لايف'");
      final arabSports = hub.indexOf("title: 'قنوات رياضية عربية'");
      final worldSports = hub.indexOf("title: 'قنوات رياضية عالمية'");
      expect(aram, greaterThanOrEqualTo(0));
      expect(open, greaterThan(aram));
      expect(bein, greaterThan(open));
      expect(vip, greaterThan(bein));
      expect(syria, greaterThan(vip));
      expect(arabSports, greaterThan(syria));
      expect(worldSports, greaterThan(arabSports));
    },
  );

  test('TVgarden sports feed only accepts direct media URLs', () {
    final service = File('lib/services/live/tv_garden_sports_service.dart')
        .readAsStringSync();
    expect(
      service,
      contains(
        'https://raw.githubusercontent.com/famelack/famelack-data/refs/heads/main/tv/categories/sports.json',
      ),
    );
    expect(
      RegExp(r'fetchChannels\(\{\s*required bool arabicOnly,?\s*\}\)\s*async')
          .hasMatch(service),
      isTrue,
      reason: 'TvGardenSportsService must expose fetchChannels with required arabicOnly argument',
    );
    expect(service, contains("path.endsWith('.m3u8')"));
    expect(service, contains("path.endsWith('.m3u')"));
    expect(service, contains("path.endsWith('.mp4')"));
    expect(service, contains('sources[\'streams\']'));
  });

  test(
    'SyriaLive provider exposes day lists and direct public media sources',
    () {
      final service = File('lib/services/live/syria_live_service.dart')
          .readAsStringSync();
      expect(service, contains('https://getkoora.quest'));
      expect(service, contains("'/matches-today/'"));
      expect(service, contains("'/matches-tomorrow/'"));
      expect(service, contains("'/matches-yesterday/'"));
      expect(service, contains('Future<List<SyriaLiveStream>> fetchStreams'));
      expect(service, contains("path.endsWith('.m3u8')"));
      expect(service, contains("path.endsWith('.mp4')"));
      expect(service, contains("path.endsWith('.mpd')"));
    },
  );
}
