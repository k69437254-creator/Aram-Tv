import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('main cinema and search screens use internal catalogue connectors, not a source browser', () {
    final screen = File('lib/presentation/cinema/cinema_screen.dart').readAsStringSync();
    final search = File('lib/presentation/cinema/cinema_search_screen.dart').readAsStringSync();
    final details = File('lib/presentation/cinema/cinema_details_screen.dart').readAsStringSync();

    expect(screen, contains('CinemaCatalogConnectors.forCategory'));
    expect(screen, contains('CinemaDetailsScreen'));
    expect(search, contains('connector.search'));
    expect(details, contains('connector.details'));
    expect(details, contains('connector.resolve'));
    expect(screen, isNot(contains('CinemaSourceBrowserScreen')));
    expect(search, isNot(contains('CinemaSourceBrowserScreen')));
  });

  test('cinema player sends request headers to the native-backed network video controller and restores position', () {
    final player = File('lib/presentation/cinema/cinema_player_screen.dart').readAsStringSync();
    final library = File('lib/services/cinema/cinema_library_service.dart').readAsStringSync();
    expect(player, contains('VideoPlayerController.networkUrl'));
    expect(player, contains('httpHeaders: candidate.headers'));
    expect(player, contains('add(selectedUrl, widget.headers, widget.title)'));
    expect(player, contains('watchPositionMilliseconds'));
    expect(library, contains('saveWatchPosition'));
  });
}
