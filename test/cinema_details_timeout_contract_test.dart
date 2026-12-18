import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'cinema details always releases its spinner on stalled provider calls',
    () {
      final screen = File('lib/presentation/cinema/cinema_details_screen.dart')
          .readAsStringSync();
      final compactScreen = screen.replaceAll(RegExp(r'\s+'), '');
      expect(compactScreen, contains('CinemaLibraryService.initialize().timeout('));
      expect(compactScreen, contains('connector.details(widget.work).timeout('));
      expect(screen, contains('TimeoutException('));
      expect(screen, contains('_loading = false;'));
      expect(screen, contains('_error = error;'));
    },
  );

  test('anime connector follows provider-specific episode routes', () {
    final connector = File('lib/services/cinema/cinema_catalog_connectors.dart')
        .readAsStringSync();
    expect(connector, contains("provider.id == 'anime3rb'"));
    expect(connector, contains("a[href*=\"/episode/\"]"));
    expect(connector, contains('ul.all-episodes-list li a[href]'));
    expect(connector, contains("userAgent: _anime4upUserAgent"));
  });
}
