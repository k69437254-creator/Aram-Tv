import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('live broadcast hub routes all four channel sections to their existing screens', () {
    final phoneShell = File('lib/presentation/phone/phone_shell.dart')
        .readAsStringSync();
    final tvShell = File('lib/presentation/tv/tv_shell.dart')
        .readAsStringSync();
    final hub = File('lib/presentation/broadcast/live_broadcast_screen.dart')
        .readAsStringSync();
    final sourcePicker = File(
      'lib/presentation/matches/sports_source_picker_screen.dart',
    ).readAsStringSync();
    final matchScreen = File('lib/presentation/matches/majed_sport_screen.dart')
        .readAsStringSync();

    // Live broadcast now lives inside the Sports section of both shells.
    expect(phoneShell, contains('SportsHubScreen(isTv: false'));
    expect(tvShell, contains('SportsHubScreen(isTv: true'));
    final sportsHub = File(
      'lib/presentation/sports/sports_hub_screen.dart',
    ).readAsStringSync();
    expect(
      sportsHub,
      contains("import '../broadcast/live_broadcast_screen.dart';"),
    );
    expect(sportsHub, contains('LiveBroadcastScreen(isTv: widget.isTv)'));

    expect(
      hub,
      contains("import '../matches/sports_source_picker_screen.dart';"),
    );
    expect(hub, contains('SportsSourcePickerScreen(isTv: widget.isTv)'));
    expect(hub, contains('const PhoneHomeScreen()'));
    expect(hub, contains('const TvHomeScreen()'));
    expect(hub, contains('BeinSportsScreen(isTv: widget.isTv)'));
    expect(hub, contains('VipScreen(isTv: widget.isTv, onExit: _returnToHub)'));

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

    expect(sourcePicker, contains('المصدر الأول'));
    expect(sourcePicker, contains('المصدر الثاني'));
    expect(sourcePicker, contains('MajedSportScreen'));
    expect(sourcePicker, contains('LiveHdScreen'));
    expect(matchScreen, contains('widget.service ?? MajedSportService()'));
  });

  test("source one uses source two's stadium, match-card design and Majed-site crests", () {
    final screen = File('lib/presentation/matches/majed_sport_screen.dart')
        .readAsStringSync();
    final service = File('lib/services/sports/majed_sport_service.dart')
        .readAsStringSync();

    expect(screen, contains('AramStadiumBackground()'));
    expect(screen, contains('const Color(0xFFB59A63)'));
    expect(screen, contains('match.teamLogoUrls'));
    expect(screen, contains('Image.network('));
    expect(screen, contains('Icons.shield_moon_rounded'));
    expect(screen, contains('Icons.home_rounded'));
    expect(screen, isNot(contains('Icons.arrow_back_rounded')));
    expect(service, contains("card.querySelectorAll('img')"));
    expect(service, contains('_teamLogoUrlsFromCard(card, base)'));

    // Source one resolves the provider behind an opaque cover; the Majed page
    // is never passed to the playback screen as if it were a player URL.
    expect(screen, contains('PageRouteBuilder<void>('));
    expect(screen, contains('opaque: true'));
    expect(screen, contains('_MajedSportMatchSession('));
    expect(screen, contains('_MajedSportPlayerResolver('));
    expect(screen, contains('MajedSportService.parsePlayerUri('));
    expect(screen, contains('MajedSportPlayerScreen('));
    expect(screen, contains('autoStartPlayback: true'));
    expect(screen, contains('جارٍ تجهيز مشغل المباراة'));
    expect(screen, isNot(contains('await _service.loadPlayerSource(match)')));
    expect(screen, isNot(contains('nativeProviderControls: true')));

    final playerScreen = File(
      'lib/presentation/matches/majed_sport_player_screen.dart',
    ).readAsStringSync();
    expect(playerScreen, contains('final bool autoStartPlayback;'));
    expect(playerScreen, contains('widget.autoStartPlayback'));
    expect(playerScreen, contains('ARAM_AUTO_START_PLAYBACK'));
  });
}
