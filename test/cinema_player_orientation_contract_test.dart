import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Cinema player respects device rotation instead of forcing landscape only',
    () {
      final player = File('lib/presentation/cinema/cinema_player_screen.dart')
          .readAsStringSync();

      expect(
        player,
        contains('setPreferredOrientations(const <DeviceOrientation>[]);'),
      );
      expect(player, isNot(contains('DeviceOrientation.landscapeLeft')));
      expect(player, isNot(contains('DeviceOrientation.landscapeRight')));
    },
  );
}
