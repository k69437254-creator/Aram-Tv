import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String path) => File(path).readAsStringSync();

void main() {
  test('phone shell has no floating back button over main screens', () {
    final shell = _read('lib/presentation/phone/phone_shell.dart');
    expect(shell, isNot(contains('الرجوع إلى قنوات آرام')));
    expect(shell, isNot(contains('Icons.chevron_left_rounded')));
    expect(shell, isNot(contains('PositionedDirectional')));
  });

  test('system back steps back to home tab instead of exiting', () {
    final shell = _read('lib/presentation/phone/phone_shell.dart');
    expect(shell, contains('PopScope('));
    expect(shell, contains('canPop: _index == 0'));
    expect(shell, contains('onPopInvokedWithResult'));
    expect(shell, contains('else if (!didPop && _index != 0) {'));
    // Home tab is Sports (live broadcast, schedule and news inside it).
    expect(
      shell.indexOf('SportsHubScreen(isTv: false'),
      lessThan(shell.indexOf('CinemaScreen(isTv: false')),
    );
  });

  test('settings and announcements use the golden cinema design', () {
    final settings = _read(
      'lib/presentation/phone/screens/phone_settings_screen.dart',
    );
    final announcements = _read(
      'lib/presentation/announcements/announcements_screen.dart',
    );
    for (final source in [settings, announcements]) {
      expect(source, contains('GoldenBackground'));
      expect(source, contains('GoldenHeader'));
      expect(source, contains('Golden.card'));
    }
    // Settings reordered, studio removed completely.
    expect(settings, isNot(contains('استوديو')));
    expect(settings, isNot(contains('StudioHubScreen')));
    for (final label in [
      'الرقابة الأبوية',
      'الربط بالتلفاز',
      'منفذ الربط المحلي',
      'DeveloperSettingsTile',
      'PhonePairingScreen',
      'NewsNotificationsSettingsTile',
    ]) {
      expect(settings, contains(label), reason: label);
    }
    expect(
      settings.indexOf('NewsNotificationsSettingsTile'),
      lessThan(settings.indexOf('_pairingAction(context)')),
    );
    // Announcements content and link opening preserved.
    for (final label in [
      'تنبيهات القنوات الناقلة للمباريات',
      'الإعلانات السابقة',
      'فتح الرابط',
      'launchUrl(uri, mode: LaunchMode.externalApplication)',
    ]) {
      expect(announcements, contains(label), reason: label);
    }
    expect(announcements, isNot(contains('AppBar(')));
  });

  test('match schedule is white on translucent black with league table', () {
    final screen = _read('lib/presentation/matches/match_guide_screen.dart');
    expect(screen, contains('Colors.black.withOpacity(0.55)'));
    expect(screen, isNot(contains('GoldenBackground')));
    expect(screen, contains('اختيار الدوري'));
    expect(screen, contains('_standingsTable()'));
    expect(screen, contains('_leagueTile('));
    expect(screen, contains('_matchTable('));
    expect(screen, contains('_matchRow('));
    expect(screen, contains('الوقت'));
    expect(screen, contains('النتيجة / الحالة'));
    expect(screen, contains('teamLogosFor(match)'));
    // Status filters preserved.
    for (final label in ['الكل', 'مباشرة', 'قادمة', 'انتهت']) {
      expect(screen, contains(label), reason: label);
    }
  });

  test('match search and date are icon buttons, not large bars', () {
    final screen = _read('lib/presentation/matches/match_guide_screen.dart');
    expect(screen, contains('_iconButton('));
    expect(screen, contains('Icons.search_rounded'));
    expect(screen, contains('Icons.calendar_month_rounded'));
    expect(
      screen.indexOf('_searchBar()'),
      lessThan(screen.indexOf('_dateSelector()')),
    );
    // Search opens a dialog; date opens the existing date picker.
    expect(screen, contains('_openSearch()'));
    expect(screen, contains('showDialog<void>'));
    expect(screen, contains('_chooseDate()'));
    expect(screen, contains('showDatePicker'));
  });
}
