import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final picker = File('lib/presentation/matches/aram_source_picker_screen.dart')
      .readAsStringSync();
  final phoneShell = File('lib/presentation/phone/phone_shell.dart')
      .readAsStringSync();
  final tvShell = File('lib/presentation/tv/tv_shell.dart').readAsStringSync();
  final player = File('lib/presentation/matches/majed_sport_player_screen.dart')
      .readAsStringSync();
  final backup = File('lib/presentation/matches/majed_sport_screen.dart')
      .readAsStringSync();
  final adFilter = File('lib/services/sports/majed_sport_ad_filter.dart')
      .readAsStringSync();

  test('Sir TV is the primary source and tvsiiir.co opens inside the shared player', () {
    expect(picker, contains("Uri.parse('https://tvsiiir.co/')"));
    expect(picker, contains("title: 'Sir TV'"));
    expect(picker, contains('playerUri: _sirTvUri'));
    expect(picker, contains('referrerUri: _sirTvUri'));
    expect(picker, contains('المصدر الأساسي'));
    expect(picker, contains('الدخول إلى المصدر الأول'));
  });

  test('Majed Sport remains a separately selectable backup using its original screen', () {
    expect(picker, contains("title: 'Majed Sport'"));
    expect(picker, contains('المصدر الاحتياطي'));
    expect(picker, contains('MajedSportScreen(isTv: isTv)'));
    expect(backup, contains('class MajedSportScreen'));
    expect(backup, contains('MajedSportService'));
  });

  test('both phone and TV enter the source selector without changing other shell tabs', () {
    expect(phoneShell, contains("import '../matches/aram_source_picker_screen.dart';"));
    expect(phoneShell, contains('const AramSourcePickerScreen()'));
    expect(tvShell, contains("import '../matches/aram_source_picker_screen.dart';"));
    expect(tvShell, contains('const AramSourcePickerScreen(isTv: true)'));
    expect(phoneShell, contains('const PhoneHomeScreen()'));
    expect(tvShell, contains('const TvHomeScreen()'));
  });

  test('Sir TV reuses Aram player branding, orientation, server and playback protections', () {
    expect(picker, contains('MajedSportPlayerScreen('));
    expect(player, contains('_playerDomScriptWithAssets'));
    expect(player, contains('_loadBroadcastBrandAssets();'));
    expect(player, contains('mediaPlaybackRequiresUserGesture: true'));
    expect(player, contains('onCreateWindow: (controller, action) async {'));
    expect(player, contains('if (!widget.isSirTvSource || action.hasGesture != true)'));
    expect(player, contains('_adFilter.shouldBlock(uri)'));
    expect(player, contains('await controller.loadUrl('));
    expect(player, contains('function setQuality'));
    expect(player, contains('function clickServer'));
    expect(player, contains('function removeKnownAdContainers'));
    expect(player, contains('function updateAramBroadcastIdentity'));
  });

  test('Sir TV and its observed in-site player portal are protected from domain blocking', () {
    expect(adFilter, contains("'tvsiiir.co'"));
    expect(adFilter, contains("'www.tvsiiir.co'"));
    expect(adFilter, contains("'w8.siiir.tv'"));
  });

  test('Sir TV user-selected links stay in the same WebView while automated popups remain blocked', () {
    expect(player, contains('function routeSirTvPortalInSameWebView()'));
    expect(
      player,
      contains(r'const sirTvHostPattern = /^(?:(?:www\.)?tvsiiir\.co|w8\.siiir\.tv)$/i;'),
    );
    expect(player, contains('sirTvHostPattern.test(target.hostname)'));
    expect(player, contains('if (event.isTrusted !== true) return;'));
    expect(player, contains("anchor.target = '_self'"));
    expect(player, contains('const recentTrustedClick = Date.now() - lastTrustedSirTvClickAt <= 1200;'));
    expect(player, contains('if (isSirTvPortal(target.href) || (webUrl && recentTrustedClick))'));
    expect(player, contains('return null;'));
    expect(player, contains('if (!widget.isSirTvSource || action.hasGesture != true)'));
  });
}
