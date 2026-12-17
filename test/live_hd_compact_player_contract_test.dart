import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('source two resolves server iframes before opening the shared Aram player', () {
    final liveHd = File('lib/presentation/matches/live_hd_screen.dart').readAsStringSync();
    final player = File('lib/presentation/matches/majed_sport_player_screen.dart').readAsStringSync();

    expect(liveHd, contains('_LiveHdPlayerResolver'));
    expect(liveHd, contains('_collectPlayerFramesScript'));
    expect(liveHd, contains('_collectServerControlsScript'));
    expect(liveHd, contains('_discoverServerOptions'));
    expect(liveHd, contains('class _LiveHdMatchSession extends StatefulWidget'));
    expect(liveHd, contains('onResolved: (found) {'));
    expect(liveHd, contains('_serverOptions = List<MatchPlayerServerOption>.unmodifiable(found);'));
    expect(liveHd, contains('playerUri: options.first.uri'));
    expect(liveHd, contains('serverOptions: options'));
    expect(player, contains('class MatchPlayerServerOption'));
    expect(player, contains('widget.serverOptions.length > 1'));
    expect(player, contains('_selectExternalServer'));
    expect(player, isNot(contains('sourcePagePlayerOnly')));
    expect(player, contains(RegExp(r'mediaPlaybackRequiresUserGesture:\s*widget\.nativeProviderControls\s*\|\|\s*widget\.autoStartPlayback\s*\?\s*false\s*:\s*true')));
    expect(player, contains('function installManualPlaybackAudioHandler()'));
    expect(player, contains('required this.referrerUri'));
  });

  test('source two normalizes SEO titles into team names for native match cards', () {
    final liveHd = File('lib/presentation/matches/live_hd_screen.dart').readAsStringSync();

    expect(liveHd, contains('normaliseTitle'));
    expect(liveHd, contains('×'));
    expect(liveHd, contains('livehd7'));
  });

  test('source two stays in native Aram UI and exposes only the three day choices', () {
    final liveHd = File('lib/presentation/matches/live_hd_screen.dart').readAsStringSync();

    expect(liveHd, contains('Positioned.fill(child: _buildNativeMatchList())'));
    expect(liveHd, contains('for (final day in _LiveHdDay.values)'));
    expect(liveHd, contains("Icons.downloading_rounded"));
    expect(liveHd, contains("'جارٍ التحميل'"));
    expect(liveHd, isNot(contains('جارٍ تحميل مباريات المصدر الثاني')));
    expect(liveHd, isNot(contains('CircularProgressIndicator')));
    expect(liveHd, isNot(contains('LinearProgressIndicator')));
    expect(liveHd, isNot(contains("tooltip: 'تحديث المباريات'")));
    expect(liveHd, isNot(contains('_LiveHdStatusFilter')));
    expect(liveHd, isNot(contains('DropdownButton<String>')));
  });

  test('source two excludes the known Go4kora site-promotion card', () {
    final liveHd = File('lib/presentation/matches/live_hd_screen.dart').readAsStringSync();

    expect(liveHd, contains('isSiteNoiseTitle'));
    expect(liveHd, contains(r'go\s*4?\s*kora'));
    expect(liveHd, contains(r'مواقع\s+(?:بث|لبث)\s+المباريات'));
  });

  test('source two player replaces provider server UI with native Aram controls', () {
    final liveHd = File('lib/presentation/matches/live_hd_screen.dart').readAsStringSync();
    final player = File('lib/presentation/matches/majed_sport_player_screen.dart').readAsStringSync();

    expect(liveHd, contains('nativeProviderControls: true'));
    expect(player, contains('ARAM_NATIVE_PROVIDER_CONTROLS'));
    expect(player, contains('aramLiveHdProviderServersFound'));
    expect(player, contains('publishNativeProviderServers(collectServerButtons())'));
    expect(player, contains('Positioned.fill('));
    expect(player, contains('جارٍ تجهيز مشغل المباراة'));
  });

  test('source two player resolver shows only concise loading and unavailable messages', () {
    final liveHd = File('lib/presentation/matches/live_hd_screen.dart').readAsStringSync();
    final resolver = liveHd.substring(liveHd.indexOf('class _LiveHdPlayerResolverState'));

    expect(resolver, contains('جارٍ تجهيز مشغل المباراة'));
    expect(resolver, contains('المباراة غير متاحة حاليًا'));
    expect(resolver, isNot(contains('يتم فحص إطارات البث فقط')));
    expect(resolver, isNot(contains('لم نعثر على مشغّل صالح')));
    expect(resolver, isNot(contains('إعادة المحاولة')));
  });

  test('source two resolves and plays inside one opaque route', () {
    final liveHd = File('lib/presentation/matches/live_hd_screen.dart').readAsStringSync();
    expect(liveHd, contains('class _LiveHdMatchSession extends StatefulWidget'));
    expect(liveHd, contains('transitionDuration: Duration.zero'));
    expect(liveHd, contains('reverseTransitionDuration: Duration.zero'));
    expect(liveHd, contains('widget.onResolved(List<MatchPlayerServerOption>.unmodifiable(options));'));
    expect(
      liveHd,
      isNot(contains('Navigator.of(context).pop<List<MatchPlayerServerOption>>(options);')),
    );
    expect(liveHd, isNot(contains('_LiveHdPlayerResolver(matchUri: uri)')));
  });

  test('source two keeps the site covered until actual playback or unavailable state', () {
    final player = File('lib/presentation/matches/majed_sport_player_screen.dart').readAsStringSync();
    expect(player, contains('Future<bool> _waitForAutomaticPlayback('));
    expect(player, contains('Future<void> _monitorAutomaticPlayback('));
    expect(player, isNot(contains('_sourceTwoPlaybackPending')));
    expect(player, contains('await _waitForAutomaticPlayback(controller, generation);'));
    expect(player, isNot(contains('_failed = !ready;')));
    expect(player, isNot(contains('IgnorePointer(')));
    expect(
      player,
      contains(RegExp(r'if \(_loading &&\s*\(widget\.nativeProviderControls \|\| widget\.autoStartPlayback\)\)')),
    );
    expect(player, contains('المباراة غير متاحة حاليًا'));
    expect(
      player,
      isNot(contains("await Future<void>.delayed(const Duration(milliseconds: 900));")),
    );
    expect(player, contains(RegExp(r'mediaPlaybackRequiresUserGesture:\s*widget\.nativeProviderControls\s*\|\|\s*widget\.autoStartPlayback\s*\?\s*false\s*:\s*true')));
  });



test('source two hides its provider document without disabling match extraction', () {
    final liveHd = File('lib/presentation/matches/live_hd_screen.dart').readAsStringSync();

    expect(liveHd, contains('_hideOriginalSiteUiScript'));
    expect(liveHd, contains('initialUserScripts: UnmodifiableListView<UserScript>(['));
    expect(liveHd, contains('UserScriptInjectionTime.AT_DOCUMENT_START'));
    expect(liveHd, contains('forMainFrameOnly: false'));
    expect(liveHd, contains('opacity: 0 !important;'));
    expect(liveHd, contains('pointer-events: none !important;'));

    // The document remains loaded and scriptable for the native match list.
    expect(liveHd, contains('_syncCurrentPageState();'));
    expect(liveHd, contains('_extractMatches'));
    expect(liveHd, contains('_LiveHdPlayerResolver'));
    expect(liveHd, contains('MajedSportPlayerScreen('));
  });

  test('source two opens and closes on an opaque zero-duration route', () {
    final picker = File('lib/presentation/matches/sports_source_picker_screen.dart')
        .readAsStringSync();

    expect(picker, contains('PageRouteBuilder<void>('));
    expect(picker, contains('opaque: true'));
    expect(picker, contains('transitionDuration: Duration.zero'));
    expect(picker, contains('reverseTransitionDuration: Duration.zero'));
    expect(picker, contains('LiveHdScreen(isTv: isTv)'));

    // Source one keeps its own screen and the existing MaterialPageRoute.
    expect(picker, contains('MajedSportScreen(isTv: isTv)'));
    expect(picker, contains('MaterialPageRoute<void>('));
  });

test('source two redesign uses local stadium artwork and the gold source cards', () {
  final picker = File('lib/presentation/matches/sports_source_picker_screen.dart').readAsStringSync();
  final stadium = File('lib/presentation/matches/aram_stadium_background.dart').readAsStringSync();
  expect(picker, contains('AramStadiumBackground()'));
  expect(picker, contains("ribbon: 'مشاهدة داخل التطبيق'"));
  expect(picker, isNot(contains('بث مباشر بجودة عالية')));
  expect(picker, contains('icon: Icons.live_tv_rounded'));
  expect(picker, contains('const border = Color(0xFFD1AE67);'));
  expect(RegExp("ribbon: 'مشاهدة داخل التطبيق'").allMatches(picker), hasLength(2));
  expect(picker, contains('مشاهدة داخل التطبيق'));
  expect(picker, contains('MaterialPageRoute<void>('));
  expect(picker, contains('transitionDuration: Duration.zero'));
  expect(stadium, contains('class _AramStadiumPainter extends CustomPainter'));
});

test('source two renders club crests captured from the site match-card images', () {
  final liveHd = File('lib/presentation/matches/live_hd_screen.dart').readAsStringSync();
  expect(liveHd, contains('teamLogoUrls: teamLogoUrls'));
  expect(liveHd, contains('img.getAttribute(\'data-src\')'));
  expect(liveHd, contains('Image.network('));
  expect(liveHd, contains('errorBuilder:'));
  expect(liveHd, contains('AramStadiumBackground()'));
  // The existing player route and server resolver remain part of the flow.
  expect(liveHd, contains('_LiveHdPlayerResolver'));
    expect(liveHd, contains('MajedSportPlayerScreen('));
    expect(liveHd, contains('options.first.uri'));
    expect(liveHd, contains('final largeVisibleFrame = row['));
    expect(liveHd, contains('attempt < 28'));
    expect(liveHd, contains("dataVideo: get('data-video')"));
    final player = File('lib/presentation/matches/majed_sport_player_screen.dart').readAsStringSync();
    // Arbitrary redirects must never become trusted player hosts.
    expect(player, isNot(contains('isProviderRedirect')));
    expect(player, contains('if (_adFilter.shouldBlock(uri) && !isKnownServerHost)'));
    expect(player, contains('_adFilter.registerPlayerDomain(widget.playerUri);'));
});

  test('source two waits for late and generic same-site player iframes', () {
    final liveHd = File('lib/presentation/matches/live_hd_screen.dart').readAsStringSync();
    expect(liveHd, contains('largeVisibleFrame'));
    expect(liveHd, contains('attempt < 28'));
    // The resolver scans repeatedly on its own; no manual retry control is rendered.
    expect(liveHd, contains('Future<void> _scanForPlayer() async {'));
    expect(liveHd, isNot(contains('_retryPlayerScan')));
    expect(liveHd, contains("uri.scheme != 'https' && uri.scheme != 'http'"));
  });

test('source two hides the autoplay notice but keeps playback confirmation active', () {
    final player = File('lib/presentation/matches/majed_sport_player_screen.dart').readAsStringSync();

    expect(player, isNot(contains('لم يتأكد التشغيل التلقائي')));
    expect(player, isNot(contains('_sourceTwoPlaybackPending')));
    expect(player, contains('Future<bool> _waitForAutomaticPlayback('));
    expect(player, contains('await _waitForAutomaticPlayback(controller, generation);'));
    expect(player, contains('unawaited(_monitorAutomaticPlayback(controller, generation));'));
  });

  test('source two hides its exact update control without hiding play controls', () {
    final player = File('lib/presentation/matches/majed_sport_player_screen.dart').readAsStringSync();

    expect(player, contains('function hideSourceTwoUpdateButtons()'));
    expect(player, contains('if (!ARAM_NATIVE_PROVIDER_CONTROLS) return;'));
    expect(player, contains(r'if (!/^تحديث(?:\s+المباريات)?$/u.test(label)) continue;'));
    expect(player, contains('serverNumber(element) > 0 || isPlaybackStartControl(element)'));
    expect(player, contains('hideSourceTwoUpdateButtons();'));
  });
}
