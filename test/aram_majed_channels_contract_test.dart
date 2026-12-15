import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('phone and TV channel tabs open Majed matches directly', () {
    final phoneShell = File('lib/presentation/phone/phone_shell.dart').readAsStringSync();
    final tvShell = File('lib/presentation/tv/tv_shell.dart').readAsStringSync();
    final matchScreen = File('lib/presentation/matches/majed_sport_screen.dart').readAsStringSync();

    expect(phoneShell, contains("import '../matches/majed_sport_screen.dart';"));
    expect(phoneShell, contains('const MajedSportScreen()'));
    expect(tvShell, contains("import '../matches/majed_sport_screen.dart';"));
    expect(tvShell, contains('const MajedSportScreen(isTv: true)'));
    expect(matchScreen, contains('widget.service ?? MajedSportService()'));
  });

}
