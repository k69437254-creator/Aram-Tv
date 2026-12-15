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
  final sirService = File('lib/services/sports/sir_tv_service.dart')
      .readAsStringSync();
  final adFilter = File('lib/services/sports/majed_sport_ad_filter.dart')
      .readAsStringSync();

  test('Sir TV is the primary source and opens the native Aram match list', () {
    expect(picker, contains("title: 'Sir TV'"));
    expect(picker, contains('service: SirTvService()'));
    expect(picker, contains('isSirTvSource: true'));
    expect(picker, isNot(contains('playerUri: _sirTvUri')));
    expect(picker, contains('المصدر الأساسي'));
    expect(picker, contains('عرض مباريات Sir داخل التطبيق'));
    expect(sirService, contains('static List<MajedSportMatch> parseSirMatchList'));
    expect(sirService, contains('static Uri parseSirPlayerUri'));
    expect(sirService, contains('today-matches/'));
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

  test('Sir TV selected matches reuse Aram player branding and native playback protections', () {
    expect(backup, contains('isSirTvSource: widget.isSirTvSource'));
    expect(player, contains('_playerDomScriptWithAssets'));
    expect(player, contains('_loadBroadcastBrandAssets();'));
    expect(player, contains('mediaPlaybackRequiresUserGesture: true'));
    expect(player, contains('function setQuality'));
    expect(player, contains('function clickServer'));
    expect(player, contains('function removeKnownAdContainers'));
    expect(player, contains('function updateAramBroadcastIdentity'));
  });

  test('Sir TV listing never opens the provider homepage as the first screen', () {
    expect(picker, contains('service: SirTvService()'));
    expect(picker, isNot(contains('MajedSportPlayerScreen(')));
    expect(picker, isNot(contains('playerUri: _sirTvUri')));
    expect(picker, isNot(contains("Uri.parse('https://tvsiiir.co/')")));
  });
}
