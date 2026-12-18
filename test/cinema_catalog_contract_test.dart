import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Cinema is a dedicated tab immediately after Live TV on phone and TV',
    () {
      final phone = File('lib/presentation/phone/phone_shell.dart')
          .readAsStringSync();
      final tv = File('lib/presentation/tv/tv_shell.dart').readAsStringSync();
      expect(phone, contains("labelKey: 'cinema'"));
      expect(
        phone.indexOf('const LiveBroadcastScreen(isTv: false)'),
        lessThan(phone.indexOf('const CinemaScreen(isTv: false)')),
      );
      expect(tv, contains("label: 'سينما'"));
      expect(
        tv.indexOf('const LiveBroadcastScreen(isTv: true)'),
        lessThan(tv.indexOf('const CinemaScreen(isTv: true)')),
      );
    },
  );

  test('Cinema keeps media categories explicit and excludes live sources already in Aram', () {
    final catalogue = File('lib/services/cinema/cinema_models.dart')
        .readAsStringSync();
    expect(catalogue, contains('CinemaCategory.movie'));
    expect(catalogue, contains('CinemaCategory.series'));
    expect(catalogue, contains('CinemaCategory.anime'));
    expect(catalogue, contains('CinemaCategory.cartoon'));
    expect(catalogue, isNot(contains("CinemaProvider(id: 'yacintv'")));
    expect(catalogue, isNot(contains("CinemaProvider(id: 'oscar'")));
    expect(catalogue, isNot(contains("CinemaProvider(id: 'syria-live'")));
    expect(catalogue, isNot(contains("CinemaProvider(id: 'tvgarden'")));
  });

  test(
    'Direct-download implementation does not treat HLS/DASH playlists as files',
    () {
      final library = File('lib/services/cinema/cinema_library_service.dart')
          .readAsStringSync();
      expect(library, contains("'.mp4', '.m4v', '.webm', '.mov'"));
      // Verify the actual URL policy instead of depending on an obsolete error-message sentence.
      expect(library, contains('supportsDirectMediaUrl'));
      expect(library, contains('!supportsDirectMediaUrl(url)'));
    },
  );
}
