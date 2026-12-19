import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String path) => File(path).readAsStringSync();

void main() {
  test('live broadcast hub uses the golden cinema style', () {
    final hub = _read('lib/presentation/broadcast/live_broadcast_screen.dart');
    expect(hub, contains('GoldenBackground'));
    expect(hub, contains('GoldenHeader'));
    expect(hub, contains('Golden.card'));
    // Same sections and destinations are preserved.
    expect(hub, contains('قنوات آرام'));
    expect(hub, contains('القنوات المفتوحة'));
    expect(hub, contains('beIN SPORTS'));
    expect(hub, contains('VIP2'));
    expect(hub, contains('Flash'));
    expect(hub, contains('قنوات رياضية عربية'));
    expect(hub, contains('VIP3'));
    // No visible back arrow over broadcast sections; system back steps back.
    expect(hub, isNot(contains('العودة إلى بث مباشر')));
    expect(hub, contains('PopScope'));
    expect(hub, contains('_returnToHub'));
  });

  test('open channels page is golden without a visible back arrow', () {
    final home = _read('lib/presentation/phone/screens/phone_home_screen.dart');
    expect(home, contains('GoldenBackground'));
    expect(home, contains('GoldenPill'));
    expect(home, contains('Golden.card'));
  });

  test('aram channels source picker has no visible back button', () {
    final picker = _read(
      'lib/presentation/matches/sports_source_picker_screen.dart',
    );
    expect(picker, isNot(contains('arrow_back')));
    expect(picker, contains('اختر مصدر المباريات'));
  });

  test('bein sports pages use the golden style', () {
    final bein = _read('lib/presentation/bein_sports_screen.dart');
    expect(bein, contains('GoldenBackground'));
    expect(bein, contains('GoldenHeader'));
    expect(bein, contains('Golden.card'));
  });

  test('vip2 and vip3 are golden without visible back arrows', () {
    final vip = _read('lib/presentation/phone/screens/vip_screen.dart');
    final oscar = _read('lib/presentation/broadcast/oscar_tv_screen.dart');
    expect(vip, contains('GoldenBackground'));
    expect(vip, contains('Golden.card'));
    expect(vip, isNot(contains('arrow_back')));
    expect(oscar, contains('GoldenBackground'));
    expect(oscar, contains('Golden.card'));
    expect(oscar, isNot(contains('arrow_back')));
  });

  test('flash matches the approved aram channels match-card design', () {
    final flash = _read('lib/presentation/broadcast/syria_live_screen.dart');
    expect(flash, contains('GoldenBackground'));
    expect(flash, contains('GoldenPill'));
    expect(flash, contains('الأمس'));
    expect(flash, contains('اليوم'));
    expect(flash, contains('الغد'));
    expect(flash, contains('مباراة'));
  });

  test('arabic sports channels are golden without a back arrow', () {
    final arabic = _read(
      'lib/presentation/broadcast/arabic_sports_channels_screen.dart',
    );
    expect(arabic, contains('GoldenBackground'));
    expect(arabic, contains('Golden.card'));
    expect(arabic, isNot(contains('arrow_back')));
  });
}
