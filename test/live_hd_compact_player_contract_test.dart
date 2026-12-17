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
    expect(player, contains('mediaPlaybackRequiresUserGesture: widget.nativeProviderControls ? false : true'));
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
    expect(liveHd, contains('جارٍ تحميل مباريات المصدر الثاني'));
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
    expect(player, contains('Future<bool> _waitForSourceTwoPlayback('));
    expect(player, contains('final ready = await _waitForSourceTwoPlayback(controller, generation);'));
    expect(player, contains('_failed = !ready;'));
    expect(player, contains('if (_loading && widget.nativeProviderControls)'));
    expect(player, contains('المباراة غير متاحة حاليًا'));
    expect(
      player,
      isNot(contains("await Future<void>.delayed(const Duration(milliseconds: 900));")),
    );
    expect(player, contains('mediaPlaybackRequiresUserGesture: widget.nativeProviderControls ? false : true'));
  });

}
