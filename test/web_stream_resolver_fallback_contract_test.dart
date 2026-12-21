import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'internal WebView validates media and follows hoster pages before playback',
    () {
      final source = File(
        'lib/presentation/widgets/web_stream_resolver_screen.dart',
      ).readAsStringSync();
      expect(source, contains('javaScriptEnabled: true'));
      expect(source, contains('onLoadResource:'));
      expect(source, contains('CookieManager.instance().getCookies'));
      expect(source, contains('CinemaPlaybackResolutionEngine'));
      expect(source, contains('explicitMedia: _hasMediaExtension(uri)'));
      expect(source, contains('_processCandidateQueue'));
      expect(source, contains('_visitedPlayerPages'));
      expect(source, contains("startsWith('#EXTM3U')"));
      expect(source, contains('controller.loadUrl('));
      expect(source, contains('inspectPayload'));
      expect(source, contains('response.clone().text()'));
      expect(source, contains('this.responseText'));
    },
  );

  test(
    'cinema uses concealed extraction but keeps playback in the native player',
    () {
      final details = File('lib/presentation/cinema/cinema_details_screen.dart')
          .readAsStringSync();
      expect(details, contains('WebStreamResolverScreen('));
      expect(details, contains('_resolveInsideAram(connectorPageUrl, title)'));
      expect(details, contains('format: _webResolvedFormat(media)'));
      final concealedResolver = File(
        'lib/presentation/widgets/web_stream_resolver_screen.dart',
      ).readAsStringSync();
      expect(concealedResolver, contains('opacity: 0.01'));
      expect(concealedResolver, contains('source website is never shown'));
      expect(details, contains('CloudStreamCinemaBridge.loadDetails'));
      expect(details, contains('episodeData:'));
      expect(details, contains('work: widget.work'));
      expect(details, contains('episode?.cloudStreamData'));
      expect(details, contains('details.cloudStreamData'));
      expect(details, contains('finally'));
      expect(details, contains('_loadGeneration'));
      expect(details, isNot(contains('_openBrowserResolver')));
      expect(details, isNot(contains('onOpenSource:')));
      expect(details, isNot(contains('فتح المصدر دون انتظار التفاصيل')));
      expect(details, isNot(contains('retryWithInternalResolver')));

      final player = File('lib/presentation/cinema/cinema_player_screen.dart')
          .readAsStringSync();
      expect(player, contains('VideoPlayerController.networkUrl'));
      expect(player, isNot(contains('onOpenSource:')));
      expect(player, isNot(contains('pop(openSource)')));
      expect(player, isNot(contains('retryInternalExtraction')));
      expect(player, isNot(contains('إعادة استخراج رابط بديل داخل أرام')));
    },
  );

  test(
    'CloudStream keeps the exact selected anime episode payload end-to-end',
    () {
      final playback = File(
        'lib/presentation/cinema/cinema_details_screen.dart',
      ).readAsStringSync();
      final bridge = File('lib/services/cinema/cloudstream_cinema_bridge.dart')
          .readAsStringSync();
      final models = File('lib/services/cinema/cinema_catalog_connectors.dart')
          .readAsStringSync();
      final runtime = File(
        'android/app/src/main/kotlin/com/aramtv/app/cloudstream/CloudStreamCinemaRuntime.kt',
      ).readAsStringSync();
      expect(bridge, contains("'details'"));
      expect(bridge, contains("'episodeData': episodeData ?? ''"));
      expect(models, contains('final String? cloudStreamData;'));
      expect(playback, contains('String _fallbackSourcePageUrl({'));
      expect(
        playback,
        contains('final connectorPageUrl = _connectorPageUrl(details, episode)'),
      );
      expect(playback, contains('.resolve(connectorPageUrl)'));
      expect(playback, contains('\'lastEpisodeUrl\': connectorPageUrl'));
      expect(playback, contains('resumeKey: connectorPageUrl'));
      expect(playback, contains('uri.host.isNotEmpty'));
      expect(
        playback,
        contains('final connectorPageUrl = _connectorPageUrl(details, episode)'),
      );
      expect(runtime, contains('val mediaBaseUrl = if (isHttpUrl(directData)) directData else pageUrl'));
      expect(runtime, contains('normalizeMediaUrl(link.url, mediaBaseUrl)'));
      expect(runtime, contains('\"url\" to streamUrl'));
      expect(runtime, contains('linkToMap(link, api.name, streamUrl)'));
      expect(runtime, contains('val directData = episodeData.trim()'));
      expect(runtime, contains('"cloudStreamData" to episode.data'));
    },
  );

  test(
    'Anime-Phoenix encoded server links are decoded and handed to the concealed hoster resolver',
    () {
      final source = File(
        'lib/presentation/widgets/web_stream_resolver_screen.dart',
      ).readAsStringSync();
      expect(source, contains('parseServerPayload'));
      expect(source, contains("document.querySelectorAll('[data-server]')"));
      expect(source, contains("'a.server-link, button.server-link, [role=\"button\"].server-link'"));
      expect(source, contains('decodeURIComponent(escaped)'));
      expect(source, contains("candidate(target, isDirect ? 'server-direct' : 'iframe', '')"));
      expect(source, contains("element.getAttribute('data-server')"));
      expect(source, contains("initiator == 'server-direct'"));
      expect(source, contains('window.__aramActivateServerLinks'));
      expect(source, contains('inspectServerLink(server)'));
    },
  );

  test(
    'Anime-Phoenix extraction timeout exposes server DOM and payload diagnostics',
    () {
      final source = File(
        'lib/presentation/widgets/web_stream_resolver_screen.dart',
      ).readAsStringSync();
      expect(source, contains('window.__aramGetDiagnostics'));
      expect(source, contains('decodedCount'));
      expect(source, contains('decodeFailedCount'));
      expect(source, contains('directCount'));
      expect(source, contains('externalCount'));
      expect(source, contains('_collectPhoenixDiagnostics'));
      expect(source, contains('_finishDeadlineWithDiagnostics'));
      expect(source, contains('targetHosts'));
      expect(source, contains('scriptInstalled'));
    },
  );


  test(
    'Anime-Phoenix activates plain server links without data-server payloads',
    () {
      final source = File(
        'lib/presentation/widgets/web_stream_resolver_screen.dart',
      ).readAsStringSync();
      expect(source, contains("'a.server-link, button.server-link, [role=\"button\"].server-link'"));
      expect(source, contains('const activateNext = (index) =>'));
      expect(source, contains('server.dispatchEvent(new MouseEvent(\'click\''));
      expect(source, contains('serverTargetFromValue'));
      expect(source, contains("'data-server-url', 'data-url', 'data-src'"));
      expect(source, contains('window.__aramLastCapturedAt'));
      expect(source, contains("document.querySelectorAll('[data-server], .server-link')"));
      expect(source, contains("'data-url', 'data-link', 'data-embed'"));
    },
  );

  test('Flash tap autoplays and auto-opens the internal resolver', () {
    final source = File('lib/presentation/broadcast/syria_live_screen.dart')
        .readAsStringSync();
    expect(source, contains('WebStreamResolverScreen('));
    expect(source, contains('WebResolvedMedia'));
    expect(source, contains('FlashAutoplayPolicy'));
    // No manual server choice / open-page step any more.
    expect(source, isNot(contains('فتح صفحة البث')));
    expect(source, isNot(contains('سيرفرات البث')));
  });
}
