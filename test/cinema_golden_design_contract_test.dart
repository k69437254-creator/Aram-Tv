import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('cinema matches the golden reference design elements', () {
    final screen = File(
      'lib/presentation/cinema/cinema_screen.dart',
    ).readAsStringSync();
    // Ornate diamond logo, golden backdrop sparkles, theater hero.
    expect(screen, contains('_OrnateCinemaLogo'));
    expect(screen, contains('_GoldenBackdropPainter'));
    expect(screen, contains('_GoldenHeroBanner'));
    expect(screen, contains('_TheaterPainter'));
    // Circular gold action row with notification dot.
    expect(screen, contains('Icons.notifications_none_rounded'));
    expect(screen, contains('showDot: true'));
    // Category pills with icons and golden selected gradient.
    expect(screen, contains('_CategoryPill'));
    expect(screen, contains('Icons.theater_comedy_outlined'));
    expect(screen, contains('Icons.auto_awesome_rounded'));
    // Continue watching with play button, remaining chip and progress.
    expect(screen, contains('_ContinueWatchingCard'));
    expect(screen, contains('عرض الكل'));
    expect(screen, contains('متبقي'));
    expect(screen, contains('Icons.play_arrow_rounded'));
    // Poster rating badge and count pill.
    expect(screen, contains('Icons.star_rounded'));
    expect(screen, contains('Icons.tune_rounded'));
  });

  test('phone shell bottom navigation matches the golden reference', () {
    final shell = File(
      'lib/presentation/phone/phone_shell.dart',
    ).readAsStringSync();
    expect(shell, contains('Icons.weekend_rounded'));
    expect(shell, contains('Icons.sports_soccer_rounded'));
    expect(shell, contains('Icons.smart_toy_rounded'));
    expect(shell, isNot(contains('Icons.chevron_left_rounded')));
    expect(shell, contains("labelKey: 'cinema'"));
  });

  test('watch duration is stored for continue-watching progress', () {
    final service = File(
      'lib/services/cinema/cinema_library_service.dart',
    ).readAsStringSync();
    final player = File(
      'lib/presentation/cinema/cinema_player_screen.dart',
    ).readAsStringSync();
    expect(service, contains('watchDurationMilliseconds'));
    expect(player, contains('duration: controller.value.duration'));
  });
}
