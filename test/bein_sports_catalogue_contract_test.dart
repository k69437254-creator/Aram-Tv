import 'package:flutter_test/flutter_test.dart';
import 'package:aram_tv/data/local/bein_sports_channels.dart';

void main() {
  test('beIN catalogue contains 29 ordered rows and retains duplicate URL', () {
    final channels = BeinSportsChannels.build();
    expect(channels, hasLength(29));
    expect(channels.first.name, 'beIN SPORTS 1');
    expect(channels[12].name, 'beIN Sports Xtra 2 (1080p)');
    expect(channels[24].name, 'beIN SPORTS MAX 4 RAW');
    expect(channels[26].name, 'beIN SPORTS MAX 4 RAW');
    expect(channels[24].streamUrl, channels[26].streamUrl);
    expect(channels.map((c) => c.id).toSet(), hasLength(29));
    expect(channels.every((c) => c.transponderId == 'tp_bein_sports'), isTrue);
  });
}
