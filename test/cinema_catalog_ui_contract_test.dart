import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
      'main cinema and search screens use internal catalogue connectors, not a source browser',
      () {
    final screen =
        File('lib/presentation/cinema/cinema_screen.dart').readAsStringSync();
    final search = File('lib/presentation/cinema/cinema_search_screen.dart')
        .readAsStringSync();
    final details = File('lib/presentation/cinema/cinema_details_screen.dart')
        .readAsStringSync();
    final compactDetails = details.replaceAll(RegExp(r'\s+'), '');

    final loader = File('lib/services/cinema/cinema_catalog_loader.dart')
        .readAsStringSync();
    expect(screen, contains('CinemaCatalogLoader'));
    expect(loader, contains('CinemaCatalogConnectors.forCategory'));
    expect(screen, contains('CinemaDetailsScreen'));
    expect(search, contains('connector.search'));
    expect(compactDetails, contains('connector.details'));
    expect(compactDetails, contains('connector.resolve'));
    expect(screen, isNot(contains('CinemaSourceBrowserScreen')));
    expect(search, isNot(contains('CinemaSourceBrowserScreen')));
  });

  test(
      'cinema player sends request headers to the native-backed network video controller and restores position',
      () {
    final player = File('lib/presentation/cinema/cinema_player_screen.dart')
        .readAsStringSync();
    final library = File('lib/services/cinema/cinema_library_service.dart')
        .readAsStringSync();
    expect(player, contains('VideoPlayerController.networkUrl'));
    expect(player, contains('httpHeaders: candidate.headers'));
    expect(player,
        contains('add(primaries, selectedUrl, widget.headers, widget.title,'));
    expect(player, contains('watchPositionMilliseconds'));
    expect(library, contains('saveWatchPosition'));
  });
  test(
      'cinema play starts automatically and download is a separate library action',
      () {
    final details = File('lib/presentation/cinema/cinema_details_screen.dart')
        .readAsStringSync();
    final library = File('lib/services/cinema/cinema_library_service.dart')
        .readAsStringSync();
    expect(details, contains('final selected = sortedSources.first;'));
    expect(details, isNot(contains('_chooseSource(')));
    expect(details, isNot(contains('سيُجرّب رابط غير مؤكد')));
    expect(details, contains('جارٍ التشغيل'));
    expect(details, contains('CinemaLibraryService.downloadDirectMedia'));
    expect(details, contains('_download(episode)'));
    expect(library, contains("await _downloads.put(id, record)"));
  });

  test(
      'cinema player exposes a landscape full-screen control for every section',
      () {
    final player = File('lib/presentation/cinema/cinema_player_screen.dart')
        .readAsStringSync();
    expect(player, contains('_toggleLandscape'));
    expect(player, contains('DeviceOrientation.landscapeLeft'));
    expect(player, contains('DeviceOrientation.landscapeRight'));
    expect(player, contains('DeviceOrientation.portraitUp'));
    expect(player, contains('_restorePlaybackOrientation'));
    expect(player, contains('عرض أفقي بملء الشاشة'));
    expect(player, contains('SystemUiMode.immersiveSticky'));
  });
}
