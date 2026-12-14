import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final player = File('lib/presentation/matches/majed_sport_player_screen.dart')
      .readAsStringSync();

  test('initial embedded player request preserves the original match referrer', () {
    expect(player, contains('required this.referrerUri'));
    expect(player, contains("'Referer': widget.referrerUri.toString()"));
  });

  test('source changes never trigger automatic playback or recovery', () {
    expect(player, contains('function sourceSignature()'));
    expect(player, contains('sourceSignature:sourceSignature()'));
    expect(player, contains('data-src'));
    expect(player, contains('data-player'));
    expect(player, contains('const states=Object.values(window.__aramFrameStates||{}).filter'));
    expect(player, isNot(contains('scheduleAutoplayRecovery();')));
    expect(player, isNot(contains('setTimeout(tryAutoplay')));
  });

  test('custom player overlays include common play-button selectors', () {
    expect(player, contains('.ytp-large-play-button'));
    expect(player, contains('[class*="playButton" i]'));
    expect(player, contains('isVisible(element) && isPlaybackStartControl(element)'));
  });

  test('manual playback controls remain available and automatic activation is disabled', () {
    expect(player, contains('function isPlaybackStartControl(element)'));
    expect(player, contains('mediaPlaybackRequiresUserGesture: true'));
    expect(player, isNot(contains('function activateDefaultServerIfNeeded()')));
    expect(player, isNot(contains('removeProviderControlsAfterPlay();')));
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

  test('server selection does not trigger playback or hide server controls', () {
    expect(player, contains("if(command==='server')"));
    expect(player, contains('clickServer(payload&&payload.number)'));
    expect(player, isNot(contains('hideServerRows(buttons);')));
    expect(player, isNot(contains('removeProviderControlsAfterPlay();')));
    expect(player, isNot(contains("command==='autoplay'")));
    expect(player, contains('window.__aramDispatch'));
  });

  test('phone fullscreen control forces landscape and can restore portrait', () {
    expect(player, contains('DeviceOrientation.landscapeLeft'));
    expect(player, contains('DeviceOrientation.landscapeRight'));
    expect(player, contains('DeviceOrientation.portraitUp'));
    expect(player, contains('_toggleLandscape'));
    expect(player, contains('Icons.fullscreen_rounded'));
    expect(player, contains('Icons.fullscreen_exit_rounded'));
  });

  test('provider cleanup preserves playback controls while removing provider tools', () {
    final start = player.indexOf('function removeShareAndUtilityButtons()');
    final end = player.indexOf('function removeGenericPlayerControlBars()', start);
    expect(start, greaterThanOrEqualTo(0));
    expect(end, greaterThan(start));
    final cleanup = player.substring(start, end);
    // These helpers are intentionally declared before the cleanup routine.
    // Assert their definitions in the full embedded script, and their use in
    // the cleanup routine, rather than requiring declarations inside the block.
    final playbackGuard = player.indexOf('function isPlaybackStartControl(element)');
    final overlapGuard = player.indexOf('function overlapsPlayerSurface(element)');
    expect(playbackGuard, greaterThanOrEqualTo(0));
    expect(overlapGuard, greaterThanOrEqualTo(0));
    expect(playbackGuard, lessThan(start));
    expect(overlapGuard, lessThan(start));
    expect(cleanup, contains('if (server || isPlaybackStartControl(element)) continue;'));
    expect(cleanup, contains('!overlapsPlayerSurface(element)'));
    expect(cleanup, isNot(contains('const edgeChrome = topLeft || topRight || bottomRight;')));
  });

  test('loading or selecting a server never issues automatic play commands', () {
    expect(player, isNot(contains('scheduleAutoplayRecovery();')));
    expect(player, isNot(contains('setTimeout(tryAutoplay')));
    expect(player, isNot(contains("else if(command==='play'||command==='autoplay')")));
    expect(player, isNot(contains('_startAutoplay')));
  });

  test('Telegram and betting overlays receive repeated cleanup', () {
    expect(player, contains('setInterval(()=>{'));
    expect(player, contains('removeFloatingPromoFrames();'));
    expect(player, contains('removePromotionalOverlays();'));
    expect(player, contains('removeShareAndUtilityButtons();'));
    expect(player, contains('depth < 12;'));
  });

  test('playback is confirmed only after decoded video time advances', () {
    expect(player, contains('video.readyState < 2'));
    expect(player, contains('video.videoWidth <= 0 || video.videoHeight <= 0'));
    expect(player, contains('currentTime - progress.anchorTime >= 0.35'));
    expect(player, contains('now - progress.startedAt >= 900'));
    expect(player, contains('player.getPosition()'));
  });

  test('Arabic main broadcast is recognized but never activated automatically', () {
    expect(player, contains('function serverNumber(element)'));
    expect(player, contains('function collectServerButtons()'));
    expect(player, contains('البث الرئيسي'));
    expect(player, isNot(contains('function activateDefaultServerIfNeeded()')));
    expect(player, isNot(contains('window.__aramDefaultServerActivated')));
  });

  test('promotional cleanup never hides an ancestor containing the player', () {
    expect(player, contains('if (isPlayerContainer(node)) break;'));
    expect(player, contains('isPlayerContainer(root)) continue;'));
    expect(
      player,
      isNot(contains('(!isPlayerContainer(node) || explicitOverlay || floating)')),
    );
  });
}
