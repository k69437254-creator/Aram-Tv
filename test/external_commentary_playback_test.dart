import 'package:flutter_test/flutter_test.dart';
import 'package:aram_tv/services/commentary/external_commentary_playback_options.dart';

void main() {
  test('external commentary permits concurrent video playback', () {
    expect(externalCommentaryVideoPlayerOptions.mixWithOthers, isTrue);
  });
}
