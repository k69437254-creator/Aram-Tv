import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every beIN section exposes a local, normalized channel search', () {
    final screen = File('lib/presentation/bein_sports_screen.dart')
        .readAsStringSync();

    expect(screen, contains('extends ConsumerStatefulWidget'));
    expect(screen, contains('TextEditingController _searchController'));
    expect(screen, contains("hintText: 'ابحث عن قناة beIN SPORTS...'"));
    expect(screen, contains('_normalizeChannelSearch'));
    expect(screen, contains('final visibleChannels = channels.where((channel)'));
    expect(screen, contains('channel.transponderId == widget.transponderId'));
    expect(screen, contains('_premiumRoute<void>'));
  });
}
