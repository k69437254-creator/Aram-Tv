import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Oscar preserves the upstream provider HLS versus MP4 decision', () {
    final screen = File('lib/presentation/broadcast/oscar_tv_screen.dart')
        .readAsStringSync();
    final source = File('lib/services/live/live_source_player.dart')
        .readAsStringSync();
    final hints = File('lib/services/live/live_stream_playback_hints.dart')
        .readAsStringSync();

    expect(
      screen,
      contains("forceHls: !stream.url.toLowerCase().contains('.mp4')"),
    );
    expect(source, contains('bool? forceHls'));
    expect(source, contains('LiveStreamPlaybackHints.saveForceHlsForChannel'));
    expect(hints, contains("'aram_live_stream_playback_hints_v1'"));
    expect(hints, contains('forceHlsForChannel(String channelId)'));
  });

  test(
    'phone and TV players apply stored HLS hints without changing defaults',
    () {
      for (final path in <String>[
        'lib/presentation/phone/player/phone_player_screen.dart',
        'lib/presentation/tv/player/tv_player_screen.dart',
      ]) {
        final player = File(path).readAsStringSync();
        expect(
          player,
          contains('LiveStreamPlaybackHints.forceHlsForChannel(channel.id)'),
        );
        expect(
          player,
          contains('(forcedHls ?? isAramHlsServerUrl(channel.streamUrl))'),
        );
        expect(player, contains('? VideoFormat.hls'));
      }
    },
  );
}
