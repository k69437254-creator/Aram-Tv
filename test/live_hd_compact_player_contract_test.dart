import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('LiveHD match opens in the Aram player-only surface', () {
    final liveHd = File('lib/presentation/matches/live_hd_screen.dart').readAsStringSync();
    final player = File('lib/presentation/matches/majed_sport_player_screen.dart').readAsStringSync();

    expect(liveHd, contains('sourcePagePlayerOnly: true'));
    expect(player, contains('this.sourcePagePlayerOnly = false'));
    expect(player, contains('_sourcePagePlayerOnlyScript'));
    expect(player, contains('if (widget.sourcePagePlayerOnly)'));
    expect(player, contains('window.top !== window'));
    expect(player, contains('__aramLiveHdPlayerOnlyInstalled'));
    expect(player, contains('MutationObserver'));
    expect(player, contains('mediaPlaybackRequiresUserGesture: true'));
    expect(player, contains('function installManualPlaybackAudioHandler()'));
  });
}
