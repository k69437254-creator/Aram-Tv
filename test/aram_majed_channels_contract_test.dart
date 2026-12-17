import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('phone and TV channel tabs open the two-source picker', () {
    final phoneShell = File('lib/presentation/phone/phone_shell.dart').readAsStringSync();
    final tvShell = File('lib/presentation/tv/tv_shell.dart').readAsStringSync();
    final matchScreen = File('lib/presentation/matches/majed_sport_screen.dart').readAsStringSync();
    final sourcePicker = File('lib/presentation/matches/sports_source_picker_screen.dart').readAsStringSync();

    expect(phoneShell, contains("import '../matches/sports_source_picker_screen.dart';"));
    expect(phoneShell, contains('const SportsSourcePickerScreen()'));
    expect(tvShell, contains("import '../matches/sports_source_picker_screen.dart';"));
    expect(tvShell, contains('const SportsSourcePickerScreen(isTv: true)'));
    expect(sourcePicker, contains('المصدر الأول'));
    expect(sourcePicker, contains('المصدر الثاني'));
    expect(sourcePicker, contains('MajedSportScreen'));
    expect(sourcePicker, contains('LiveHdScreen'));
    expect(matchScreen, contains('widget.service ?? MajedSportService()'));
  });

}
