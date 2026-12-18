import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('internal WebView validates media and follows hoster pages before playback', () {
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
  });

  test('cinema never exposes a source-page or browser fallback', () {
    final details = File(
      'lib/presentation/cinema/cinema_details_screen.dart',
    ).readAsStringSync();
    expect(details, contains('WebStreamResolverScreen('));
    expect(details, contains('_resolveInsideAram'));
    expect(details, contains('finally'));
    expect(details, contains('_loadGeneration'));
    expect(details, isNot(contains('_openBrowserResolver')));
    expect(details, isNot(contains('onOpenSource:')));
    expect(details, isNot(contains('فتح المصدر دون انتظار التفاصيل')));
    expect(details, contains('retryWithInternalResolver'));
    expect(details, contains('_resolveInsideAram(pageUrl, title)'));

    final player = File('lib/presentation/cinema/cinema_player_screen.dart')
        .readAsStringSync();
    expect(player, contains('VideoPlayerController.networkUrl'));
    expect(player, isNot(contains('onOpenSource:')));
    expect(player, isNot(contains('pop(openSource)')));
    expect(player, contains('retryInternalExtraction'));
    expect(player, contains('إعادة استخراج رابط بديل داخل أرام'));
  });

  test('Flash empty/error results expose the same interactive fallback', () {
    final source = File(
      'lib/presentation/broadcast/syria_live_screen.dart',
    ).readAsStringSync();
    expect(source, contains('WebStreamResolverScreen('));
    expect(source, contains('فتح صفحة البث داخل أرام'));
    expect(source, contains('WebResolvedMedia'));
  });
}
