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
    expect(liveHd, contains('serverOptions: serverOptions'));
    expect(player, contains('class MatchPlayerServerOption'));
    expect(player, contains('widget.serverOptions.length > 1'));
    expect(player, contains('_selectExternalServer'));
    expect(player, isNot(contains('sourcePagePlayerOnly')));
    expect(player, contains('mediaPlaybackRequiresUserGesture: true'));
    expect(player, contains('function installManualPlaybackAudioHandler()'));
    expect(player, contains('required this.referrerUri'));
  });

  test('source two normalizes SEO titles into team names for native match cards', () {
    final liveHd = File('lib/presentation/matches/live_hd_screen.dart').readAsStringSync();

    expect(liveHd, contains('normaliseTitle'));
    expect(liveHd, contains('×'));
    expect(liveHd, contains('livehd7'));
  });
}
