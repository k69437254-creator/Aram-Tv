import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final player = File('lib/presentation/matches/majed_sport_player_screen.dart')
      .readAsStringSync();
  final pubspec = File('pubspec.yaml').readAsStringSync();
  final matchScreen = File('lib/presentation/matches/majed_sport_screen.dart')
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
    expect(player, contains('[aria-label*="تشغيل"]'));
  });

  test('WebView native gesture policy is used without intercepting media play', () {
    expect(player, contains(RegExp(r'mediaPlaybackRequiresUserGesture:\s*widget\.nativeProviderControls\s*\|\|\s*widget\.autoStartPlayback\s*\?\s*false\s*:\s*true')));
    expect(player, isNot(contains('prototype.play = function (...args)')));
    expect(player, isNot(contains('window.__aramUserPlaybackRequested')));
    expect(player, isNot(contains('function enforceManualPlaybackPolicy()')));
    expect(player, isNot(contains('function enforceManualPolicy()')));
    expect(player, contains('function installManualPlaybackAudioHandler()'));
  });

  test('source one autoplay is opt-in while configured playback starts with audio enabled', () {
    expect(player, contains('this.autoStartPlayback = false'));
    expect(matchScreen, contains('autoStartPlayback: true'));
    expect(player, contains('const ARAM_AUTO_START_PLAYBACK = __ARAM_AUTO_START_PLAYBACK__;'));
    expect(player, contains('function setMediaAudioEnabled()'));
    expect(player, contains('media.muted = false;'));
    expect(player, contains('media.volume = 1;'));
    expect(player, contains('player.setMute(false)'));
    expect(player, contains('player.setVolume(100)'));
    expect(player, contains('player.muted(false)'));
    expect(player, contains('function attemptConfiguredAutoplay()'));
    expect(player, contains('if (!ARAM_NATIVE_PROVIDER_CONTROLS && !ARAM_AUTO_START_PLAYBACK) return false;'));
    expect(player, contains("command==='auto-start-playback'"));
  });

  test('server selection pauses only the previous source without a JavaScript play gate', () {
    expect(player, contains('function pauseMediaForServerChange()'));
    expect(player, contains('function notifyServerSelection()'));
    expect(player, contains('pauseMediaForServerChange();'));
    expect(player, contains("command:'server-selected'"));
    expect(player, isNot(contains('window.__aramUserPlaybackRequested')));
  });

  test('same-URL scripted main-frame reloads are blocked, user navigation remains allowed', () {
    expect(player, contains('_currentMainFrameUrl = url?.toString();'));
    expect(player, contains('navigationAction.hasGesture != true'));
    expect(player, contains('navigationAction.isRedirect != true'));
    expect(player, contains('_allowManualMainFrameReload = true;'));
  });

  test('player cleanup uses DOM changes instead of recurring polling loops', () {
    expect(player, isNot(contains('Timer.periodic(const Duration(seconds: 2)')));
    expect(player, isNot(contains('setInterval(()=>{')));
    expect(player, contains('new MutationObserver((records)=>'));
    expect(player, contains('installManualPlaybackAudioHandler();'));
    expect(player, isNot(contains('enforceManualPlaybackPolicy();')));
  });


  test('trusted player gestures are captured before provider pointer and touch handlers', () {
    expect(player, contains('if (event.isTrusted !== true) return;'));
    expect(player, contains("['pointerdown', 'touchstart', 'mousedown', 'click']"));
    expect(player, contains('function notifyServerSelection()'));
    expect(player, contains("command:'server-selected'"));
    expect(player, contains('if (serverTarget)'));
    expect(player, contains('if (!playbackTarget || now - lastMediaGestureAt < 180) return;'));
  });


  test('media autoplay is restricted by native WebView policy instead of an early JS gate', () {
    expect(player, contains(RegExp(r'mediaPlaybackRequiresUserGesture:\s*widget\.nativeProviderControls\s*\|\|\s*widget\.autoStartPlayback\s*\?\s*false\s*:\s*true')));
    expect(player, isNot(contains('_manualPlaybackGateScript')));
    expect(player, isNot(contains('UserScriptInjectionTime.AT_DOCUMENT_START')));
    expect(player, contains('source: _playerDomScript'));
    expect(player, contains('injectionTime: UserScriptInjectionTime.AT_DOCUMENT_END'));
  });

  test('anti-adblock retry remains manual and is never clicked by cleanup', () {
    expect(player, isNot(contains('retry.click()')));
    expect(player, contains('if (antiAdblock) {'));
    expect(player, contains('leave that action to the user'));
  });

  test('manual play preserves the provider start position without a forced live-edge seek', () {
    expect(player, isNot(contains('function seekMediaToLiveEdge(media)')));
    expect(player, isNot(contains('media.seekable.end(lastRange)')));
    expect(player, isNot(contains('media.currentTime = target;')));
    expect(player, isNot(contains('seekMediaToLiveEdge(this);')));
    expect(player, isNot(contains('seekVisibleLiveMedia();')));
    expect(player, isNot(contains('prototype.play = function (...args)')));
    expect(player, contains(RegExp(r'mediaPlaybackRequiresUserGesture:\s*widget\.nativeProviderControls\s*\|\|\s*widget\.autoStartPlayback\s*\?\s*false\s*:\s*true')));
    expect(player, contains('function installManualPlaybackAudioHandler()'));
  });

  test('custom provider play surfaces accept a trusted manual tap', () {
    expect(player, contains('function isPlayerSurfaceClick(element)'));
    expect(
      RegExp(r'if \(!playbackTarget && isPlayerSurfaceClick\(node\)\)')
          .allMatches(player)
          .length,
      1,
    );
    expect(player, contains('if (event.isTrusted !== true) return;'));
    expect(player, contains('serverTarget')); // Server selection remains a separate, higher-priority action.
  });

  test('pinch zoom is disabled in the embedded player WebView', () {
    expect(player, contains('supportZoom: false'));
    expect(player, contains('builtInZoomControls: false'));
    expect(player, contains('displayZoomControls: false'));
    expect(player, contains('enableViewportScale: false'));
  });

  test('one provider fit-fullscreen control is retained along with the outer Aram control', () {
    expect(player, contains('function isPreferredFitFullscreenControl(element)'));
    expect(player, contains(r'ملء\s*الشاشة\s*بدون\s*تقطيع'));
    expect(player, contains('let keptPreferredFitFullscreen = false;'));
    expect(player, contains('preserveVideoAspectRatio();'));
    expect(player, contains('_toggleLandscape'));
  });

  test('landscape hides only the main source control and restores it in portrait', () {
    expect(player, contains('function updateLandscapePresentation()'));
    expect(player, contains('const serverButtons = collectServerButtons()'));
    expect(player, contains('setLandscapeServerVisibility(button, true)'));
    expect(player, contains('resetLandscapePlayerLayout()'));
    expect(player, contains('isPlayerContainer(button)'));
    expect(player, contains("window.addEventListener('orientationchange'"));
  });

  test('landscape player is enlarged without cropping the source aspect ratio', () {
    expect(player, contains('aram-landscape-player-media'));
    expect(player, contains('width:min(100vw,177.7778vh)'));
    expect(player, contains('height:min(100vh,56.25vw)'));
    expect(player, contains('object-fit:contain!important'));
    expect(player, contains('aram-landscape-player-host'));
  });

  test('provider start controls remain available and autoplay is opt-in by playback mode', () {
    expect(player, contains('function isPlaybackStartControl(element)'));
    expect(player, contains(RegExp(r'mediaPlaybackRequiresUserGesture:\s*widget\.nativeProviderControls\s*\|\|\s*widget\.autoStartPlayback\s*\?\s*false\s*:\s*true')));
    expect(player, contains('function attemptConfiguredAutoplay()'));
    expect(player, contains('if (!ARAM_NATIVE_PROVIDER_CONTROLS && !ARAM_AUTO_START_PLAYBACK) return false;'));
    expect(player, contains("else if(command==='auto-start-playback' &&\n          (ARAM_NATIVE_PROVIDER_CONTROLS || ARAM_AUTO_START_PLAYBACK)) attemptConfiguredAutoplay();"));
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

  test('server selection stays manual and only source two hides native provider controls', () {
    expect(player, contains("if(command==='server')"));
    expect(player, contains('clickServer(payload&&payload.number)'));
    expect(player, contains('function hideNativeProviderServerRows(buttons)'));
    final start = player.indexOf('function hideNativeProviderServerRows(buttons)');
    final end = player.indexOf('function publishNativeProviderServers(buttons)', start);
    expect(start, greaterThanOrEqualTo(0));
    expect(end, greaterThan(start));
    final nativeServerCleanup = player.substring(start, end);
    expect(nativeServerCleanup, contains('if (!ARAM_NATIVE_PROVIDER_CONTROLS) return;'));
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

  test('Telegram and betting overlays are cleaned on DOM changes', () {
    expect(player, contains('new MutationObserver((records)=>'));
    expect(player, contains('removeFloatingPromoFrames();'));
    expect(player, contains('removePromotionalOverlays();'));
    expect(player, contains('removeBettingTelegramOverlays();'));
    expect(player, contains('removeShareAndUtilityButtons();'));
    expect(player, contains('depth < 12;'));
    expect(player, contains('function isBettingTelegramMutationTarget(target)'));
    expect(player, contains('const shouldRescan = records.some(record => {'));
    expect(player, contains("if (name !== 'style' && name !== 'href') return true;"));
    expect(player, contains('return isBettingTelegramMutationTarget(record.target);'));
    expect(player, isNot(contains('setInterval(()=>{')));
  });

  test('Telegram betting promo cards are removed without hiding the player', () {
    expect(player, contains('function removeBettingTelegramOverlays()'));
    expect(player, contains('a[href*="t.me/" i]'));
    expect(player, contains('a[href*="telegram.me/" i]'));
    expect(player, contains('615\\s*ألف'));
    expect(player, contains('نسبة\\s*نجاح\\s*95'));
    expect(player, contains('if (isPlayerContainer(node)) break;'));
    expect(player, contains('hideElement(overlay);'));
    expect(player, contains('removeBettingTelegramOverlays();'));
    expect(player, contains("'style','href'"));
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

  test('Aram broadcast branding is disabled without changing playback', () {
    expect(player, contains('await _loadBroadcastBrandAssets();'));
    expect(player, contains('_playerDomScriptWithAssets'));

    final start = player.indexOf('Future<void> _loadBroadcastBrandAssets()');
    final end = player.indexOf('String get _playerDomScriptWithAssets', start);
    expect(start, greaterThanOrEqualTo(0));
    expect(end, greaterThan(start));

    final loader = player.substring(start, end);
    expect(loader, contains('_broadcastLogoDataUri = null;'));
    expect(loader, contains('_broadcastBannerDataUri = null;'));
    expect(loader, isNot(contains('rootBundle.load')));
    expect(loader, isNot(contains('base64Encode(')));

    expect(player, contains('function playerIsPlaying()'));
    expect(player, contains('function collectQualityOptions()'));
    expect(player, contains('function clickServer(number)'));
  });

  test('broadcast identity is a non-interactive layer limited to the actual top-level player surface', () {
    final start = player.indexOf('function findAramBroadcastSurface()');
    final end = player.indexOf('function ensureLandscapePlayerStyles()', start);
    expect(start, greaterThanOrEqualTo(0));
    expect(end, greaterThan(start));
    final branding = player.substring(start, end);
    expect(branding, contains('window.top !== window'));
    expect(branding, contains("document.querySelectorAll('video,iframe,canvas')"));
    expect(branding, contains('const directMedia = candidates.filter(element =>'));
    expect(branding, contains("candidates.filter(element => element.matches('iframe'))"));
    expect(branding, contains('getBoundingClientRect()'));
    expect(branding, contains('pointer-events:none!important'));
    expect(branding, contains('right:2.2%!important'));
    expect(branding, contains('bottom:1.1%!important'));
    expect(branding, contains('width:94%!important'));
    expect(branding, contains('new ResizeObserver('));
  });

  test('broadcast identity tracks size, rotation, scrolling and fullscreen without touching playback', () {
    expect(player, contains('function updateAramBroadcastIdentity()'));
    expect(player, contains('function scheduleAramBroadcastUpdate()'));
    expect(player, contains('updateAramBroadcastIdentity();'));
    expect(player, contains('scheduleAramBroadcastUpdate();'));
    expect(player, contains("window.addEventListener('scroll', scheduleAramBroadcastUpdate, true)"));
    expect(player, contains("document.addEventListener('fullscreenchange', scheduleAramBroadcastUpdate, true)"));
    expect(player, contains("window.addEventListener('orientationchange'"));
    expect(player, contains("window.addEventListener('resize'"));
    expect(player, contains(RegExp(r'mediaPlaybackRequiresUserGesture:\s*widget\.nativeProviderControls\s*\|\|\s*widget\.autoStartPlayback\s*\?\s*false\s*:\s*true')));
    final identityStart = player.indexOf('function findAramBroadcastSurface()');
    final identityEnd = player.indexOf('function ensureLandscapePlayerStyles()', identityStart);
    expect(identityStart, greaterThanOrEqualTo(0));
    expect(identityEnd, greaterThan(identityStart));
    expect(player.substring(identityStart, identityEnd), isNot(contains('media.play()')));
  });


  test('match list uses only the Majed feed and the protected Aram player', () {
    expect(matchScreen, contains('widget.service ?? MajedSportService()'));
    expect(matchScreen, contains('MajedSportPlayerScreen('));
    expect(player, contains(RegExp(r'mediaPlaybackRequiresUserGesture:\s*widget\.nativeProviderControls\s*\|\|\s*widget\.autoStartPlayback\s*\?\s*false\s*:\s*true')));
    expect(player, contains('function installManualPlaybackAudioHandler()'));
  });

  test('automatic playback checks do not cover the player when playback cannot be confirmed', () {
    expect(player, contains('Future<void> _monitorAutomaticPlayback('));
    expect(player, isNot(contains('_sourceTwoPlaybackPending')));
    expect(player, isNot(contains('لم يتأكد التشغيل التلقائي')));
    expect(player, contains('await _waitForAutomaticPlayback(controller, generation);'));
    expect(player, isNot(contains('_failed = !ready;')));
    expect(player, isNot(contains('IgnorePointer(')));
    expect(player, contains('await Future<void>.delayed(const Duration(milliseconds: 180));'));
  });
}
