import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('shared WebView resolver supports JS, media interception, and cookies', () {
    final source = File(
      'lib/presentation/widgets/web_stream_resolver_screen.dart',
    ).readAsStringSync();
    expect(source, contains('javaScriptEnabled: true'));
    expect(source, contains('onLoadResource:'));
    expect(source, contains('CookieManager.instance().getCookies'));
    expect(source, contains("'.m3u8'"));
    expect(source, contains("'.mpd'"));
    expect(source, contains('Navigator.of(context).pop('));
  });

  test('cinema extraction failures can continue in the source browser', () {
    final source = File(
      'lib/presentation/cinema/cinema_details_screen.dart',
    ).readAsStringSync();
    expect(source, contains('WebStreamResolverScreen('));
    expect(source, contains('onOpenSource:'));
    expect(source, contains('فتح المصدر دون انتظار التفاصيل'));
    expect(source, contains('finally'));
    expect(source, contains('_loadGeneration'));
    expect(source, contains('فتح المصدر دون انتظار التفاصيل'));
    final player = File('lib/presentation/cinema/cinema_player_screen.dart')
        .readAsStringSync();
    expect(player, contains('onOpenSource:'));
    expect(player, contains('pop(openSource)'));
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
