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

  test('Shabakaty has no section/tab; its content lives inside cinema', () {
    final phone = File('lib/presentation/phone/phone_shell.dart')
        .readAsStringSync();
    final tv = File('lib/presentation/tv/tv_shell.dart').readAsStringSync();
    final strings = File('lib/core/utils/constants.dart').readAsStringSync();
    final connectors = File(
      'lib/services/cinema/cinema_catalog_connectors.dart',
    ).readAsStringSync();
    final models = File(
      'lib/services/cinema/cinema_models.dart',
    ).readAsStringSync();

    // No Shabakaty tab/name in either shell or the string table.
    expect(phone, isNot(contains("labelKey: 'shabakaty'")));
    expect(phone, isNot(contains('ShabakatyScreen(')));
    expect(tv, isNot(contains("label: 'شبكتي'")));
    expect(tv, isNot(contains('ShabakatyScreen(')));
    expect(strings, isNot(contains("'shabakaty':")));
    // The assistant is back at tab index 2 on phone and TV.
    expect(phone, contains('bottomNavigationBar: _index == 2'));
    expect(tv, contains('if (_index != 2)'));
    // Shabakaty content is prioritised inside cinema, badge stays visible.
    expect(connectors, contains('prioritizeShabakatyWorks'));
    expect(models, contains("return 'شبكتي';"));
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
