import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Cinema player respects device rotation and offers opt-in landscape mode',
    () {
      final player = File('lib/presentation/cinema/cinema_player_screen.dart')
          .readAsStringSync();

      // Playback leaves rotation unlocked by default, while landscape remains an explicit user action.
      expect(
        player,
        contains('setPreferredOrientations(const <DeviceOrientation>[]);'),
      );
      expect(player, contains('Future<void> _toggleLandscape() async'));
      expect(player, contains('DeviceOrientation.landscapeLeft'));
      expect(player, contains('DeviceOrientation.landscapeRight'));
    },
  );
}
