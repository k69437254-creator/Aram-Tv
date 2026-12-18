import 'package:flutter_test/flutter_test.dart';
import 'package:aram_tv/services/live/syria_live_service.dart';

void main() {
  test(
    'Flash follows hidden data-player links and sets the media page as Referer',
    () async {
      const matchUrl = 'https://getkoora.quest/match/aram-fixture-2026';
      const finalPlayerUrl = 'https://getkoora.quest/player/final';
      const mediaUrl = 'https://cdn.example/live.m3u8?token=fixture';
      final pages = <String, String>{
        matchUrl: '''
        <div class="match-stream-box">
          <iframe id="stream-iframe" src="/player/primary"></iframe>
        </div>
      ''',
        'https://getkoora.quest/player/primary': '''
        <iframe src="/ads/frame"></iframe>
        <div id="active-player" data-player="/player/final"></div>
      ''',
        'https://getkoora.quest/player/final': '''
        <script>const player = {"file":"https:\\/\\/cdn.example\\/live.m3u8?token=fixture"};</script>
      ''',
      };
      final service = SyriaLiveService(
        pageFetcher: (url, {required referer}) async {
          final body = pages[url];
          if (body == null) return null;
          return SyriaLiveFetchedPage(body: body, url: url);
        },
      );
      const match = SyriaLiveMatch(
        id: matchUrl,
        title: 'فريق أ ضد فريق ب',
        url: matchUrl,
        day: 'today',
        status: 'live',
      );

      final streams = await service.fetchStreams(match);
      expect(streams.map((stream) => stream.url), contains(mediaUrl));
      final stream = streams.firstWhere(
        (candidate) => candidate.url == mediaUrl,
      );
      expect(stream.headers['Referer'], finalPlayerUrl);
      expect(stream.headers['Origin'], 'https://getkoora.quest');
    },
  );

  test('Flash resolves protocol-relative and encoded player paths', () async {
    const matchUrl = 'https://getkoora.quest/match/aram-fixture-encoded';
    const mediaUrl = 'https://cdn.example/live2.m3u8?key=encoded';
    final pages = <String, String>{
      matchUrl: '<div class="servers"><a onclick="setURL(\'//embed.example/player\')">السيرفر</a></div>',
      'https://embed.example/player': '<script>var file = "https:\\u002f\\u002fcdn.example\\u002flive2.m3u8?key=encoded";</script>',
    };
    final service = SyriaLiveService(
      pageFetcher: (url, {required referer}) async {
        final body = pages[url];
        return body == null ? null : SyriaLiveFetchedPage(body: body, url: url);
      },
    );
    const match = SyriaLiveMatch(
      id: matchUrl,
      title: 'فريق ج ضد فريق د',
      url: matchUrl,
      day: 'today',
      status: 'live',
    );
    final streams = await service.fetchStreams(match);
    expect(streams.map((stream) => stream.url), contains(mediaUrl));
  });

  test('Flash accepts relative media URLs from HTML5 source elements', () async {
    const matchUrl = 'https://getkoora.quest/match/aram-fixture-relative';
    const mediaUrl = 'https://getkoora.quest/streams/live.m3u8?token=relative';
    final service = SyriaLiveService(
      pageFetcher: (url, {required referer}) async {
        if (url != matchUrl) return null;
        return const SyriaLiveFetchedPage(
          body:
              '<video><source src="/streams/live.m3u8?token=relative"></video>',
          url: matchUrl,
        );
      },
    );
    const match = SyriaLiveMatch(
      id: matchUrl,
      title: 'فريق هـ ضد فريق و',
      url: matchUrl,
      day: 'today',
      status: 'live',
    );
    final streams = await service.fetchStreams(match);
    expect(streams.map((stream) => stream.url), contains(mediaUrl));
  });
}
