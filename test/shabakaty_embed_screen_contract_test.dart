import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Shabakaty is embedded, refreshes safely, and attempts native playback', () {
    final screen = File(
      'lib/presentation/shabakaty/shabakaty_screen.dart',
    ).readAsStringSync();

    expect(screen, contains('https://cinemana.shabakaty.com/home'));
    expect(screen, contains('Duration(minutes: 5)'));
    expect(screen, contains('CinemaPlayerScreen('));
    expect(screen, contains('onLoadResource:'));
    expect(screen, contains('aramShabakatyBridge'));
    expect(screen, contains('externalSubtitleUrl: _subtitleUrl'));
    expect(screen, contains('fallbackSources: fallbackSources'));
    expect(screen, contains('streamFormat: _streamFormatFor(selected.url)'));
    expect(screen, contains('_qualityFor(candidate.url)'));
    expect(screen, contains('useShouldInterceptRequest: true'));
    expect(screen, contains('WebResourceResponse('));
    expect(screen, contains('onEnterFullscreen'));
    expect(screen, contains('onExitFullscreen'));
    expect(screen, contains('NavigationActionPolicy.CANCEL'));
  });

  test('Shabakaty is a first-class phone and TV section', () {
    final phone = File('lib/presentation/phone/phone_shell.dart')
        .readAsStringSync();
    final tv = File('lib/presentation/tv/tv_shell.dart').readAsStringSync();
    final strings = File('lib/core/utils/constants.dart').readAsStringSync();

    expect(phone, contains("labelKey: 'shabakaty'"));
    expect(phone, contains('ShabakatyScreen(isTv: false)'));
    expect(phone, contains('if (_index == 2) return;'));
    expect(tv, contains("label: 'شبكتي'"));
    expect(tv, contains('ShabakatyScreen(isTv: true)'));
    expect(strings, contains("'shabakaty': {'ar': 'شبكتي', 'en': 'Shabakaty'}"));
  });

  test('native Cinema player accepts timed external subtitles for Shabakaty', () {
    final player = File('lib/presentation/cinema/cinema_player_screen.dart')
        .readAsStringSync();
    expect(player, contains('externalSubtitleUrl'));
    expect(player, contains('skipIntroStartMilliseconds'));
    expect(player, contains('_startIntroSkipMonitoring'));
    expect(player, contains('_parseExternalSubtitleCues'));
    expect(player, contains('_currentExternalSubtitle'));
    expect(player, contains('Duration(milliseconds: 130)'));
  });
}
