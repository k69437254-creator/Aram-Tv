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

  test('source one uses source two's stadium, match-card design and Majed-site crests', () {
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

    // The match-page lookup and existing in-app player route remain intact.
    expect(screen, contains('await _service.loadPlayerSource(match)'));
    expect(screen, contains('MajedSportPlayerScreen('));
    expect(screen, contains('playerUri: playerSource.playerUri'));
  });

}
