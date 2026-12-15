import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _source(String path) => File(path).readAsStringSync();

void main() {
  test('channel search includes a persisted favorite control', () {
    final home = _source(
      'lib/presentation/phone/screens/phone_home_screen.dart',
    );
    expect(home, contains('onFavoriteToggle'));
    expect(home, contains('Icons.favorite_border_rounded'));
    expect(home, contains('showResults(context)'));
    expect(home, isNot(contains('بث عبر الإنترنت')));
  });

  test('playlist refresh UI does not render provider names or URLs', () {
    final page = _source(
      'lib/presentation/phone/screens/iptv_import_screen.dart',
    );
    expect(page, isNot(contains('SelectableText')));
    expect(page, isNot(contains('source.title')));
    expect(page, isNot(contains('source.url')));
    expect(page, contains('_refreshAllSources'));
  });

  test('studio never preloads or exports stored playback addresses', () {
    final studio = _source(
      'lib/presentation/phone/screens/studio_hub_screen.dart',
    );
    expect(
      studio,
      isNot(contains('TextEditingController(text: channel?.streamUrl')),
    );
    expect(
      studio,
      isNot(contains('TextEditingController(text: channel?.logoUrl')),
    );
    expect(studio, contains('obscureText: true'));
    expect(studio, isNot(contains('exportToFile(path)')));
    expect(studio, isNot(contains('result.errors.join')));
    expect(studio, contains('s.displayName'));
    expect(studio, isNot(contains("satellite?.name ?? ''")));
    expect(studio, isNot(contains("transponder?.label ?? ''")));
    expect(studio, contains("t.id == 'tp_iptv_internet'"));
    expect(studio, contains("t.id.startsWith('tp_sport_')"));
  });

  test('pairing page bounds extreme text scaling and long status labels', () {
    final pairing = _source(
      'lib/presentation/phone/screens/phone_pairing_screen.dart',
    );
    expect(pairing, contains('TextScaler.linear(scaleFactor)'));
    expect(pairing, contains('maxLines: 2'));
    expect(pairing, contains('overflow: TextOverflow.ellipsis'));
  });

  test('phone and TV playback errors do not print raw error details', () {
    final phone = _source(
      'lib/presentation/phone/player/phone_player_screen.dart',
    );
    final tv = _source('lib/presentation/tv/player/tv_player_screen.dart');
    expect(phone, isNot(contains('التفاصيل التقنية:')));
    expect(phone, isNot(contains('debugPrintStack(stackTrace: stackTrace)')));
    expect(tv, isNot(contains(r'$error')));
  });

  test(
    'visible grouping labels no longer identify the playlist source type',
    () {
      final models = _source('lib/data/models/models.dart');
      final seed = _source('lib/data/local/seed_data.dart');
      expect(models, isNot(contains('IPTV / الإنترنت')));
      expect(models, contains("id.startsWith('tp_sport_')"));
      expect(models, contains('String get displayName'));
      expect(seed, isNot(contains('مصدر HLS مفتوح')));
      expect(seed, isNot(contains('قائمة رياضية —')));
    },
  );


  test('Sir TV uses the shared native match list and protected Aram player', () {
    final picker = _source('lib/presentation/matches/aram_source_picker_screen.dart');
    final player = _source('lib/presentation/matches/majed_sport_player_screen.dart');
    final matchScreen = _source('lib/presentation/matches/majed_sport_screen.dart');
    final sirService = _source('lib/services/sports/sir_tv_service.dart');
    expect(picker, contains('service: SirTvService()'));
    expect(picker, contains('isSirTvSource: true'));
    expect(picker, isNot(contains('playerUri: _sirTvUri')));
    expect(matchScreen, contains('widget.service ?? MajedSportService()'));
    expect(matchScreen, contains('isSirTvSource: widget.isSirTvSource'));
    expect(sirService, contains('loadPlayerUri(MajedSportMatch match)'));
    expect(player, contains('mediaPlaybackRequiresUserGesture: true'));
    expect(player, contains('supportZoom: false'));
    expect(player, contains('safeBrowsingEnabled: true'));
  });
}
