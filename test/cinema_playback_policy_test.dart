import 'dart:io';

import 'package:aram_tv/services/cinema/cinema_playback_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('playback error classification', () {
    test('HEVC Main10 decoder rejection is unsupportedCodec', () {
      const error = 'PlatformException(VideoError, Video player had error '
          'androidx.media3.exoplayer.ExoPlaybackException: '
          'MediaCodecVideoRenderer error, index=0, format=Format(1, Japanese, '
          'null, video/hevc, hvc1.2.4.L120.90, -1, ja, [1920, 1080, -1.0, '
          'null], [-1, -1]), format_supported=NO_EXCEEDS_CAPABILITIES)';
      expect(
        classifyCinemaPlaybackError(error),
        CinemaPlaybackFailureKind.unsupportedCodec,
      );
    });

    test('403 and timeout are not codec failures', () {
      expect(
        classifyCinemaPlaybackError('HTTP 403 Forbidden'),
        CinemaPlaybackFailureKind.httpForbidden,
      );
      expect(
        classifyCinemaPlaybackError('TimeoutException: timed out'),
        CinemaPlaybackFailureKind.timeout,
      );
    });
  });

  group('HLS variant selection', () {
    test('prefers AVC 720p over HEVC Main10 1080p', () {
      const master = '''
#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=8000000,RESOLUTION=1920x1080,CODECS="hvc1.2.4.L120.90,mp4a.40.2"
hevc1080/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=2500000,RESOLUTION=1280x720,CODECS="avc1.640028,mp4a.40.2"
avc720/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=900000,RESOLUTION=854x480,CODECS="avc1.4d401f,mp4a.40.2"
avc480/index.m3u8
''';
      expect(
        chooseCompatibleHlsVariant(
          master,
          Uri.parse('https://cdn.example.com/show/master.m3u8'),
        ),
        'https://cdn.example.com/show/avc720/index.m3u8',
      );
    });

    test('media playlist is left unchanged', () {
      const media = '#EXTM3U\n#EXTINF:6.0,\nsegment1.ts\n';
      expect(
        chooseCompatibleHlsVariant(
          media,
          Uri.parse('https://cdn.example.com/show/index.m3u8'),
        ),
        isNull,
      );
    });
  });

  group('candidate identity', () {
    test('same URL with different cookies stays a distinct candidate', () {
      final a = cinemaCandidateDedupeKey(
        'https://cdn.example.com/v.mp4',
        const {'Cookie': 'a=1', 'Referer': 'https://example.com/'},
      );
      final b = cinemaCandidateDedupeKey(
        'https://cdn.example.com/v.mp4',
        const {'Cookie': 'a=2', 'Referer': 'https://example.com/'},
      );
      expect(a, isNot(b));
    });

    test('explicit HEVC markers are detected', () {
      expect(
          cinemaCandidateLooksHevc('Server 1', 'https://x/v-hevc.mp4'), isTrue);
      expect(cinemaCandidateLooksHevc('Server 2', 'https://x/v.mp4'), isFalse);
    });
  });

  group('anime engine contracts', () {
    test('host APK ships kotlinx-serialization for CloudStream plugins', () {
      final gradle = File('android/app/build.gradle').readAsStringSync();
      expect(
        gradle,
        contains(
          'implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.10.0")',
        ),
      );
    });

    test('zero-link loadLinks falls back to server harvest + loadExtractor',
        () {
      final runtime = File(
        'android/app/src/main/kotlin/com/aramtv/app/cloudstream/'
        'CloudStreamCinemaRuntime.kt',
      ).readAsStringSync();
      expect(runtime, contains('harvestServerLinks(api, playbackData)'));
      expect(runtime, contains('loadExtractor('));
      expect(runtime, contains('[data-server], .server-link'));
      expect(runtime, contains('decodeServerPayload'));
    });

    test('WebView harvests server targets before clicking anything', () {
      final resolver = File(
        'lib/presentation/widgets/web_stream_resolver_screen.dart',
      ).readAsStringSync();
      expect(resolver, contains('const unharvested = phoenixServers.filter'));
      expect(resolver, contains('inspectServerLink(server)'));
      expect(resolver, contains('_pageDepth < 12'));
    });

    test('playback failure reopens connector before WebView', () {
      final details = File(
        'lib/presentation/cinema/cinema_details_screen.dart',
      ).readAsStringSync();
      final connectorIndex = details.indexOf(
        'Cinema playback-failure connector retry failed',
      );
      final webViewIndex =
          details.indexOf('_resolveInsideAram(', connectorIndex);
      expect(connectorIndex, greaterThan(-1));
      expect(webViewIndex, greaterThan(connectorIndex));
    });
  });
}
