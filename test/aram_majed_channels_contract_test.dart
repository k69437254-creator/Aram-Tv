import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('phone and TV channel tabs open the two-source picker', () {
    final phoneShell = File('lib/presentation/phone/phone_shell.dart').readAsStringSync();
    final tvShell = File('lib/presentation/tv/tv_shell.dart').readAsStringSync();
    final matchScreen = File('lib/presentation/matches/majed_sport_screen.dart').readAsStringSync();
    final sourcePicker = File('lib/presentation/matches/sports_source_picker_screen.dart').readAsStringSync();

    expect(phoneShell, contains("import '../matches/sports_source_picker_screen.dart';"));
    expect(phoneShell, contains('const SportsSourcePickerScreen()'));
    expect(tvShell, contains("import '../matches/sports_source_picker_screen.dart';"));
    expect(tvShell, contains('const SportsSourcePickerScreen(isTv: true)'));
    expect(sourcePicker, contains('المصدر الأول'));
    expect(sourcePicker, contains('المصدر الثاني'));
    expect(sourcePicker, contains('MajedSportScreen'));
    expect(sourcePicker, contains('LiveHdScreen'));
    expect(matchScreen, contains('widget.service ?? MajedSportService()'));
  });

  test("source one uses source two's stadium, match-card design and Majed-site crests", () {
    final screen = File('lib/presentation/matches/majed_sport_screen.dart').readAsStringSync();
    final service = File('lib/services/sports/majed_sport_service.dart').readAsStringSync();

    expect(screen, contains('AramStadiumBackground()'));
    expect(screen, contains('const Color(0xFFB59A63)'));
    expect(screen, contains('match.teamLogoUrls'));
    expect(screen, contains('Image.network('));
    expect(screen, contains('Icons.shield_moon_rounded'));
    expect(screen, contains('Icons.home_rounded'));
    expect(screen, contains('Icons.arrow_back_rounded'));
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

    final playerScreen = File('lib/presentation/matches/majed_sport_player_screen.dart').readAsStringSync();
    expect(playerScreen, contains('final bool autoStartPlayback;'));
    expect(playerScreen, contains('widget.autoStartPlayback'));
    expect(playerScreen, contains('ARAM_AUTO_START_PLAYBACK'));
  });

}
