import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'live broadcast hub exposes the new sports sources as separate sections',
    () {
      final hub = File('lib/presentation/broadcast/live_broadcast_screen.dart')
          .readAsStringSync();

      expect(hub, contains("import 'syria_live_screen.dart';"));
      expect(hub, contains("import 'arabic_sports_channels_screen.dart';"));
      expect(hub, contains('_BroadcastDestination.syriaLive'));
      expect(hub, contains('_BroadcastDestination.arabSports'));
      expect(hub, isNot(contains('_BroadcastDestination.worldSports')));
      expect(hub, contains("title: 'Flash'"));
      expect(hub, contains("title: 'قنوات رياضية عربية'"));
      expect(hub, isNot(contains("title: 'قنوات رياضية عالمية'")));
      expect(hub, isNot(contains('TVgarden')));
      expect(hub, isNot(contains('Yacine TV')));
      expect(hub, isNot(contains('أوسكار')));
      expect(hub, isNot(contains('سوريا لايف')));
      expect(hub, contains("title: 'VIP3'"));
      expect(hub, contains('SyriaLiveScreen(isTv: widget.isTv)'));
      expect(
        hub,
        contains(
          'ArabicSportsChannelsScreen(isTv: widget.isTv, arabicOnly: true)',
        ),
      );
      expect(
        hub,
        isNot(
          contains(
            'ArabicSportsChannelsScreen(isTv: widget.isTv, arabicOnly: false)',
          ),
        ),
      );

      // beIN SPORTS وVIP3 في الصدارة، والمقفلتان في الأسفل جداً.
      final bein = hub.indexOf("title: 'beIN SPORTS'");
      final vip3 = hub.indexOf("title: 'VIP3'");
      final open = hub.indexOf("title: 'القنوات المفتوحة'");
      final flash = hub.indexOf("title: 'Flash'");
      final arabSports = hub.indexOf("title: 'قنوات رياضية عربية'");
      final aram = hub.indexOf("title: 'قنوات آرام'");
      final vip2 = hub.indexOf("title: 'VIP2'");
      expect(bein, greaterThanOrEqualTo(0));
      expect(vip3, greaterThan(bein));
      expect(open, greaterThan(vip3));
      expect(flash, greaterThan(open));
      expect(arabSports, greaterThan(flash));
      expect(aram, greaterThan(arabSports));
      expect(vip2, greaterThan(aram));
    },
  );

  test('Arabic sports feed only accepts direct media URLs', () {
    final service = File(
      'lib/services/live/arabic_sports_channels_service.dart',
    ).readAsStringSync();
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
      reason: 'ArabicSportsChannelsService must expose fetchChannels with required arabicOnly argument',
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
