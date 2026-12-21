import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Shabakaty uses native Cinema cards and never renders the source website', () {
    final screen = File(
      'lib/presentation/shabakaty/shabakaty_screen.dart',
    ).readAsStringSync();

    expect(screen, contains('https://cinemana.shabakaty.com/home'));
    expect(screen, contains('CinemaCatalogScreen('));
    expect(screen, contains('CinemaCatalogConnectors.all'));
    expect(screen, contains("connector.id == 'cinemana'"));
    expect(screen, contains('CinemaCategory.movie'));
    expect(screen, contains('CinemaCategory.series'));
    expect(screen, contains('CinemaCategory.anime'));
    expect(screen, contains('Duration(minutes: 5)'));
    expect(screen, contains('phoneBottomBarVisibility: phoneBottomBarVisible'));
    expect(screen, isNot(contains('InAppWebView(')));
    expect(screen, isNot(contains('package:flutter_inappwebview')));
  });

  test('Shabakaty is a first-class phone and TV section', () {
    final phone = File('lib/presentation/phone/phone_shell.dart')
        .readAsStringSync();
    final tv = File('lib/presentation/tv/tv_shell.dart').readAsStringSync();
    final strings = File('lib/core/utils/constants.dart').readAsStringSync();

    expect(phone, contains("labelKey: 'shabakaty'"));
    expect(phone, contains('ShabakatyScreen(isTv: false, isActive: _index == 2)'));
    expect(phone, contains('if (_index == 2) return;'));
    expect(tv, contains("label: 'شبكتي'"));
    expect(tv, contains('ShabakatyScreen(isTv: true, isActive: _index == 2)'));
    expect(strings, contains("'shabakaty': {'ar': 'شبكتي', 'en': 'Shabakaty'}"));
  });

  test('Cinemana subtitle tracks are passed to the native player', () {
    final connector = File(
      'lib/services/cinema/cinema_catalog_connectors.dart',
    ).readAsStringSync();
    final details = File(
      'lib/presentation/cinema/cinema_details_screen.dart',
    ).readAsStringSync();
    final player = File('lib/presentation/cinema/cinema_player_screen.dart')
        .readAsStringSync();

    expect(connector, contains('translationFiles/id/'));
    expect(connector, contains('arabicSubtitleFor'));
    expect(details, contains("if (connector?.id != 'cinemana')"));
    expect(details, contains("cloudStream: details.work.providerId == 'cinemana'"));
    expect(details, contains('externalSubtitleUrl: subtitle?.url'));
    expect(details, contains('episode?.skipIntroStartMilliseconds'));
    expect(details, contains("details.work.providerId == 'cinemana'"));
    expect(player, contains('externalSubtitleUrl'));
    expect(player, contains('skipIntroStartMilliseconds'));
    expect(player, contains('_startIntroSkipMonitoring'));
    expect(player, contains('_parseExternalSubtitleCues'));
    expect(player, contains('_currentExternalSubtitle'));
    expect(player, contains('Duration(milliseconds: 130)'));
  });
}
