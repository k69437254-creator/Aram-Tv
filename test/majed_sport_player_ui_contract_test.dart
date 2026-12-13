import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final player = File('lib/presentation/matches/majed_sport_player_screen.dart')
      .readAsStringSync();

  test('provider play controls stay available until playback is active', () {
    final start = player.indexOf('function removeProviderControlsAfterPlay()');
    final end = player.indexOf('function collectQualityOptions()', start);
    expect(start, greaterThanOrEqualTo(0));
    expect(end, greaterThan(start));
    final cleanup = player.substring(start, end);
    expect(cleanup, contains('if (!playerIsPlaying()) return;'));
    expect(player, contains('const start = nodes.find(isVisible)'));
    expect(player.contains('nodes.find(el=>el&&'), isFalse);
  });

  test('ad-block notices and betting promotions have explicit cleanup', () {
    expect(player, contains('const antiAdblockText = /'));
    expect(player, contains('function promotionalRoot(element)'));
    expect(
      player,
      contains('promoText.test(text) || antiAdblockText.test(text)'),
    );
    expect(player, contains('نرجو'));
    expect(player, contains('مانع'));
    expect(player, contains('telegram'));
    expect(player, contains('615'));
    expect(player, contains('characterData:true'));
  });

  test('provider UI hides after playback; Aram controls stay available', () {
    expect(player, contains('hideServerRows(buttons);'));
    expect(player, contains('removeGenericPlayerControlBars();'));
    expect(player, contains("if(command==='server')"));
    expect(player, contains("else if(command==='play'||command==='autoplay')"));
    expect(player, contains(r"'السيرفر $number'"));
    expect(player, contains('window.__aramDispatch'));
  });
}
