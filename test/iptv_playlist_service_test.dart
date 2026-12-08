import 'package:flutter_test/flutter_test.dart';
import 'package:aram_tv/services/iptv/iptv_playlist_service.dart';

void main() {
  group('IptvPlaylistService.parsePlaylist', () {
    test('parses channel name, logo, group and stream URL', () {
      const playlist = '''#EXTM3U
#EXTINF:-1 tvg-id="iraq-sport" tvg-logo="https://example.com/logo.png" group-title="Sports",Iraq Sport HD
https://example.com/live.m3u8
''';

      final entries = IptvPlaylistService.parsePlaylist(
        playlist,
        sportsOnly: true,
      );

      expect(entries, hasLength(1));
      expect(entries.single.name, 'Iraq Sport HD');
      expect(entries.single.tvgId, 'iraq-sport');
      expect(entries.single.logoUrl, 'https://example.com/logo.png');
      expect(entries.single.groupTitle, 'Sports');
      expect(entries.single.streamUrl, 'https://example.com/live.m3u8');
    });

    test('filters non-sports entries from a mixed playlist', () {
      const playlist = '''#EXTM3U
#EXTINF:-1 group-title="News",Example News
https://example.com/news.m3u8
#EXTINF:-1 group-title="Sports",Example Tennis
https://example.com/tennis.m3u8
''';

      final entries = IptvPlaylistService.parsePlaylist(
        playlist,
        sportsOnly: false,
      );

      expect(entries, hasLength(1));
      expect(entries.single.name, 'Example Tennis');
    });

    test('ignores bad URLs and duplicate stream URLs', () {
      const playlist = '''#EXTM3U
#EXTINF:-1 group-title="Sports",Good Channel
https://example.com/live.m3u8
#EXTINF:-1 group-title="Sports",Duplicate Name
https://example.com/live.m3u8
#EXTINF:-1 group-title="Sports",Bad Channel
file:///tmp/live.m3u8
''';

      final entries = IptvPlaylistService.parsePlaylist(
        playlist,
        sportsOnly: true,
      );

      expect(entries, hasLength(1));
      expect(entries.single.name, 'Good Channel');
    });

    test('rejects a media HLS manifest instead of importing segments as channels', () {
      const mediaManifest = '''#EXTM3U
#EXT-X-TARGETDURATION:10
#EXT-X-MEDIA-SEQUENCE:0
#EXTINF:10,
segment001.ts
''';

      expect(
        () => IptvPlaylistService.parsePlaylist(
          mediaManifest,
          sportsOnly: true,
        ),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
